-module(necto_trace).
-include_lib("diameter/include/diameter.hrl").
-moduledoc """
Privacy-safe OpenTelemetry spans and explicit context propagation.

## Configuration

The OTLP HTTPS endpoint and authorization secret reference are read from the
validated bootstrap snapshot. The secret value is read from the referenced
environment variable and is never retained in configuration state.

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
| --- | --- | --- | --- | --- | --- | --- |
| otlp_endpoint | bootstrap | HTTPS URI | optional | HTTPS collector endpoint without userinfo or fragment; requires a secret reference | cold | startup failure |
| otlp_authorization_secret_ref | bootstrap | Deployment secret reference | optional | Uppercase environment-variable reference required with otlp_endpoint; reference only, not secret value | cold | startup failure |
""".

-export([configure/0, with_span/3, with_context/2, current_context/0, current_ids/0]).
-ifdef(TEST).
-export([test_start_provider/0, test_safe_attributes/1, test_report_export_unavailable/1]).
-endif.

-define(PROVIDER, opendsc_trace_provider).
-define(PROVIDER_SERVER, otel_tracer_provider_opendsc_trace_provider).
-define(INSTRUMENTATION_SCOPE, opendsc).
-define(TRACER_KEY, {?MODULE, tracer}).
-define(MAX_PEER_ID_BYTES, 128).

-doc "Start a dedicated always-on tracer provider with bounded asynchronous OTLP export when protected export settings are configured. Export setup failures are logged and do not prevent node startup. Introduced in 0.1.0.".
-spec configure() -> ok.
configure() ->
    Provider = necto_config_provider:configured_provider(),
    case Provider:observability_settings() of
        {ok, Settings} ->
            configure_export(
                maps:get(otlp_endpoint, Settings, undefined),
                maps:get(otlp_authorization_secret_ref, Settings, undefined)
            );
        _ ->
            report_export_unavailable(configuration_unavailable)
    end.

-doc "Run a function within a privacy-filtered span and restore the caller's context and logger metadata on every exit. The callback result and exception are unchanged. Introduced in 0.1.0.".
-spec with_span(binary(), map(), fun((term()) -> Result)) -> Result.
with_span(Name, Attributes, Fun) when is_binary(Name), is_map(Attributes), is_function(Fun, 1) ->
    case start_request_span(Name, Attributes) of
        {ok, Span, Token} ->
            try
                Result = Fun(Span),
                trace_action(fun() -> add_result_attributes(Span, Result) end),
                Result
            after
                trace_action(fun() -> otel_ctx:detach(Token) end),
                trace_action(fun() -> otel_span:end_span(Span) end)
            end;
        error ->
            Fun(otel_tracer_noop:noop_span_ctx())
    end.

start_request_span(Name, Attributes) ->
    try
        Tracer = persistent_term:get(?TRACER_KEY, {otel_tracer_noop, []}),
        Span = otel_tracer:start_span(Tracer, Name, #{
            attributes => safe_attributes(Attributes),
            kind => internal
        }),
        Context = otel_tracer:set_current_span(current_context(), Span),
        {ok, Span, otel_ctx:attach(Context)}
    catch
        _:_ ->
            report_export_unavailable(provider_start_failed),
            error
    end.

trace_action(Action) ->
    try Action() of
        _ -> ok
    catch
        _:_ -> report_export_unavailable(provider_start_failed)
    end.

-doc "Attach an explicit OpenTelemetry context for a worker callback and restore the worker's previous context and logger metadata afterward. Introduced in 0.1.0.".
-spec with_context(otel_ctx:t(), fun(() -> Result)) -> Result.
with_context(Context, Fun) when is_function(Fun, 0) ->
    Token = otel_ctx:attach(Context),
    try
        Fun()
    after
        _ = otel_ctx:detach(Token)
    end.

-doc "Return the current OpenTelemetry context for explicit worker propagation. Introduced in 0.1.0.".
-spec current_context() -> otel_ctx:t().
current_context() ->
    otel_ctx:get_current().

-doc "Return canonical trace and span identifiers for the current valid span, or an empty map. Introduced in 0.1.0.".
-spec current_ids() -> #{trace_id => binary(), span_id => binary()} | #{}.
current_ids() ->
    case code:ensure_loaded(otel_tracer) of
        {module, otel_tracer} -> current_span_ids();
        {error, nofile} -> #{}
    end.

current_span_ids() ->
    case otel_tracer:current_span_ctx() of
        Span when is_tuple(Span) ->
            case otel_span:is_valid(Span) of
                true ->
                    #{
                        trace_id => otel_span:hex_trace_id(Span),
                        span_id => otel_span:hex_span_id(Span)
                    };
                false ->
                    #{}
            end;
        _ ->
            #{}
    end.

-ifdef(TEST).
-doc "Start a non-exporting tracer provider for tests. Introduced in 0.1.0.".
test_start_provider() ->
    {ok, _StartedApps} = application:ensure_all_started(opentelemetry),
    start_provider(none).

-doc "Filter span attributes for tests. Introduced in 0.1.0.".
test_safe_attributes(Attributes) ->
    safe_attributes(Attributes).

-doc "Emit and return a bounded exporter diagnostic for tests. Introduced in 0.1.0.".
test_report_export_unavailable(Reason) ->
    report_export_unavailable(Reason),
    necto_core_log:event(<<"diameter.integration.error">>, #{
        reason => export_failure_reason(Reason)
    }).
-endif.

configure_export(undefined, _SecretRef) ->
    start_provider(none);
configure_export(Endpoint, SecretRef) when is_binary(Endpoint), is_binary(SecretRef) ->
    case os:getenv(binary_to_list(SecretRef)) of
        Secret when is_list(Secret), Secret =/= [] ->
            start_provider({Endpoint, Secret});
        _ ->
            report_export_unavailable(secret_unavailable)
    end;
configure_export(_, _) ->
    report_export_unavailable(configuration_unavailable).

start_provider(Exporter) ->
    case whereis(?PROVIDER_SERVER) of
        Pid when is_pid(Pid) ->
            cache_tracer();
        undefined ->
            Base = otel_configuration:merge_with_os([]),
            Processor = (processor_config(Exporter))#{name => ?PROVIDER},
            Config = Base#{
                create_application_tracers => false,
                processors => [{otel_batch_processor, Processor}],
                sampler => {parent_based, #{root => always_on}}
            },
            case
                otel_tracer_provider_sup:start(
                    ?PROVIDER, otel_resource:create([]), Config
                )
            of
                {ok, _Pid} ->
                    cache_tracer();
                {error, _Reason} ->
                    report_export_unavailable(provider_start_failed)
            end
    end.

cache_tracer() ->
    try
        Tracer = otel_tracer_provider:get_tracer(
            ?PROVIDER, ?INSTRUMENTATION_SCOPE, <<"0.1.0">>, undefined
        ),
        persistent_term:put(?TRACER_KEY, Tracer)
    catch
        _:_ -> report_export_unavailable(provider_start_failed)
    end.

processor_config(none) ->
    #{
        exporter => none,
        max_queue_size => 2048,
        scheduled_delay_ms => 5000,
        exporting_timeout_ms => 5000
    };
processor_config({Endpoint, Secret}) ->
    #{
        exporter =>
            {necto_trace_exporter, #{
                protocol => http_protobuf,
                endpoints => [binary_to_list(Endpoint)],
                headers => [{"authorization", Secret}]
            }},
        max_queue_size => 2048,
        scheduled_delay_ms => 5000,
        exporting_timeout_ms => 5000
    }.

safe_attributes(Attributes) ->
    maps:fold(
        fun(Key, Value, Acc) ->
            case safe_attribute(Key, Value) of
                {ok, SafeKey, SafeValue} -> Acc#{SafeKey => SafeValue};
                error -> Acc
            end
        end,
        #{},
        Attributes
    ).

safe_attribute(<<"peer.id">>, Value) when
    is_binary(Value), byte_size(Value) > 0, byte_size(Value) =< ?MAX_PEER_ID_BYTES
->
    {ok, <<"peer.id">>, Value};
safe_attribute(Key, Value) when
    (Key =:= <<"application">> orelse Key =:= <<"command">>),
    is_atom(Value),
    Value =/= undefined
->
    {ok, Key, atom_to_binary(Value, utf8)};
safe_attribute(Key, Value) when
    (Key =:= <<"application">> orelse Key =:= <<"command">>),
    is_binary(Value),
    byte_size(Value) > 0,
    byte_size(Value) =< ?MAX_PEER_ID_BYTES
->
    case re:run(Value, <<"^[A-Za-z0-9._-]+$">>, [{capture, none}]) of
        match -> {ok, Key, Value};
        nomatch -> error
    end;
safe_attribute(<<"stage">>, Value) when
    Value =:= request;
    Value =:= validation;
    Value =:= route;
    Value =:= screening;
    Value =:= relay_attempt;
    Value =:= proxy;
    Value =:= backend
->
    {ok, <<"stage">>, atom_to_binary(Value, utf8)};
safe_attribute(<<"outcome">>, Value) when
    Value =:= success; Value =:= rejected; Value =:= failed; Value =:= timeout
->
    {ok, <<"outcome">>, atom_to_binary(Value, utf8)};
safe_attribute(<<"result_code.class">>, Value) when
    Value =:= <<"2xxx">>;
    Value =:= <<"3xxx">>;
    Value =:= <<"4xxx">>;
    Value =:= <<"5xxx">>;
    Value =:= <<"unknown">>
->
    {ok, <<"result_code.class">>, Value};
safe_attribute(<<"session.id_hash">>, Value) when
    is_binary(Value), byte_size(Value) =:= 64
->
    case re:run(Value, <<"^[0-9a-f]{64}$">>, [{capture, none}]) of
        match -> {ok, <<"session.id_hash">>, Value};
        nomatch -> error
    end;
safe_attribute(_, _) ->
    error.

report_export_unavailable(Reason) ->
    necto_core_log:emit(<<"diameter.integration.error">>, #{
        reason => export_failure_reason(Reason)
    }),
    ok.

-spec export_failure_reason(
    configuration_unavailable | secret_unavailable | provider_start_failed
) ->
    configuration_unavailable | secret_unavailable | provider_start_failed.
export_failure_reason(configuration_unavailable) ->
    configuration_unavailable;
export_failure_reason(secret_unavailable) ->
    secret_unavailable;
export_failure_reason(provider_start_failed) ->
    provider_start_failed.

add_result_attributes(Span, {answer_message, Code}) when is_integer(Code) ->
    add_result_attributes(Span, Code);
add_result_attributes(Span, {reply, [_Name | Avps]}) when is_map(Avps) ->
    add_result_attributes(Span, maps:get('Result-Code', Avps, undefined));
add_result_attributes(Span, {reply, #diameter_packet{msg = Message}}) when is_list(Message) ->
    case [Code || {'Result-Code', Code} <- Message, is_integer(Code)] of
        [Code | _] -> add_result_attributes(Span, Code);
        [] -> ok
    end;
add_result_attributes(Span, Code) when is_integer(Code), Code >= 2000, Code =< 5999 ->
    Class = necto_metrics:result_code_class(Code),
    Outcome =
        case Code >= 3000 andalso Code < 4000 of
            true -> <<"rejected">>;
            false -> <<"success">>
        end,
    _ = otel_span:set_attribute(Span, <<"result_code.class">>, Class),
    _ = otel_span:set_attribute(Span, <<"outcome">>, Outcome),
    ok;
add_result_attributes(Span, {error, timeout}) ->
    _ = otel_span:set_attribute(Span, <<"outcome">>, <<"timeout">>),
    ok;
add_result_attributes(Span, {error, _}) ->
    _ = otel_span:set_attribute(Span, <<"outcome">>, <<"failed">>),
    ok;
add_result_attributes(Span, {error, _, _}) ->
    _ = otel_span:set_attribute(Span, <<"outcome">>, <<"failed">>),
    ok;
add_result_attributes(Span, ok) ->
    _ = otel_span:set_attribute(Span, <<"outcome">>, <<"success">>),
    ok;
add_result_attributes(_Span, _Result) ->
    ok.
