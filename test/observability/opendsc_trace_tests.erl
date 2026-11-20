-module(opendsc_trace_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("opentelemetry_api/include/opentelemetry.hrl").
-export([start_span/4, set_attribute/3, end_span/2]).

span_context_propagates_and_restores_test() ->
    ok = opendsc_trace:test_start_provider(),
    ?assertEqual(#{}, opendsc_trace:current_ids()),
    opendsc_trace:with_span(<<"opendsc.request">>, #{<<"stage">> => request}, fun(_) ->
        RootIds = opendsc_trace:current_ids(),
        ?assertMatch(#{trace_id := _, span_id := _}, RootIds),
        TraceId = maps:get(trace_id, RootIds),
        RootSpan = maps:get(span_id, RootIds),
        ?assertEqual(32, byte_size(TraceId)),
        ?assertEqual(16, byte_size(RootSpan)),
        opendsc_trace:with_span(
            <<"opendsc.validation">>,
            #{<<"stage">> => validation},
            fun(_) ->
                ChildIds = opendsc_trace:current_ids(),
                ?assertEqual(TraceId, maps:get(trace_id, ChildIds)),
                ?assertNotEqual(RootSpan, maps:get(span_id, ChildIds)),
                Parent = self(),
                Context = opendsc_trace:current_context(),
                _ = spawn(fun() ->
                    opendsc_trace:with_context(Context, fun() ->
                        Parent ! {worker_trace_ids, opendsc_trace:current_ids()}
                    end)
                end),
                receive
                    {worker_trace_ids, WorkerIds} ->
                        ?assertEqual(ChildIds, WorkerIds)
                after 1000 ->
                    ?assert(false)
                end
            end
        ),
        Event = opendsc_log:event(<<"diameter.routing.selected">>, #{}),
        ?assertEqual(TraceId, maps:get(trace_id, maps:get(details, Event))),
        ?assertEqual(RootSpan, maps:get(span_id, maps:get(details, Event)))
    end),
    ?assertEqual(#{}, opendsc_trace:current_ids()).

span_exception_restores_context_test() ->
    ok = opendsc_trace:test_start_provider(),
    ?assertError(
        deliberate_failure,
        opendsc_trace:with_span(<<"opendsc.request">>, #{}, fun(_) ->
            ?assert(maps:is_key(trace_id, opendsc_trace:current_ids())),
            erlang:error(deliberate_failure)
        end)
    ),
    ?assertEqual(#{}, opendsc_trace:current_ids()).

stalled_provider_does_not_block_or_repeat_callback_test_() ->
    {timeout, 10, fun stalled_provider_does_not_block_or_repeat_callback/0}.

stalled_provider_does_not_block_or_repeat_callback() ->
    ok = opendsc_trace:test_start_provider(),
    Provider = whereis(otel_tracer_provider_opendsc_trace_provider),
    ok = sys:suspend(Provider),
    try
        Start = erlang:monotonic_time(millisecond),
        ?assertEqual(
            unchanged,
            opendsc_trace:with_span(<<"opendsc.request">>, #{}, fun(_) ->
                self() ! trace_callback_executed,
                unchanged
            end)
        ),
        ?assert(erlang:monotonic_time(millisecond) - Start < 1000),
        receive
            trace_callback_executed -> ok
        after 1000 -> error(callback_not_called)
        end,
        receive
            trace_callback_executed -> error(callback_repeated)
        after 0 -> ok
        end
    after
        ok = sys:resume(Provider)
    end.

unregistered_provider_does_not_change_callback_test() ->
    ok = opendsc_trace:test_start_provider(),
    Name = otel_tracer_provider_opendsc_trace_provider,
    Provider = whereis(Name),
    true = unregister(Name),
    try
        ?assertEqual(
            unchanged,
            opendsc_trace:with_span(<<"opendsc.request">>, #{}, fun(_) ->
                self() ! trace_callback_executed,
                unchanged
            end)
        ),
        assert_callback_once()
    after
        true = register(Name, Provider)
    end.

tracing_failure_preserves_callback_result_and_exception_test() ->
    ok = opendsc_trace:test_start_provider(),
    Key = {opendsc_trace, tracer},
    Tracer = persistent_term:get(Key),
    try
        persistent_term:put(Key, {?MODULE, start_failure}),
        ?assertEqual(
            unchanged,
            opendsc_trace:with_span(<<"opendsc.request">>, #{}, fun(_) ->
                self() ! trace_callback_executed,
                unchanged
            end)
        ),
        assert_callback_once(),
        persistent_term:put(Key, {?MODULE, end_failure}),
        ?assertEqual(
            {answer_message, 3002},
            opendsc_trace:with_span(<<"opendsc.request">>, #{}, fun(_) ->
                self() ! trace_callback_executed,
                {answer_message, 3002}
            end)
        ),
        assert_callback_once(),
        ?assertError(
            deliberate_failure,
            opendsc_trace:with_span(<<"opendsc.request">>, #{}, fun(_) ->
                self() ! trace_callback_executed,
                error(deliberate_failure)
            end)
        ),
        assert_callback_once(),
        ?assertEqual(#{}, opendsc_trace:current_ids())
    after
        persistent_term:put(Key, Tracer)
    end.

start_span(_Context, {?MODULE, start_failure}, _Name, _Options) ->
    error(provider_unavailable);
start_span(_Context, {?MODULE, end_failure}, _Name, _Options) ->
    #span_ctx{
        trace_id = 1,
        span_id = 1,
        hex_trace_id = <<"00000000000000000000000000000001">>,
        hex_span_id = <<"0000000000000001">>,
        is_valid = true,
        is_recording = true,
        span_sdk = {?MODULE, undefined}
    }.

set_attribute(_Span, _Key, _Value) ->
    error(provider_unavailable).

end_span(_Span, _Timestamp) ->
    error(provider_unavailable).

assert_callback_once() ->
    receive
        trace_callback_executed -> ok
    after 1000 -> error(callback_not_called)
    end,
    receive
        trace_callback_executed -> error(callback_repeated)
    after 0 -> ok
    end.

attributes_reject_unbounded_or_sensitive_values_test() ->
    Safe = opendsc_trace:test_safe_attributes(#{
        <<"peer.id">> => <<"configured-peer">>,
        <<"application">> => s6a,
        <<"command">> => update_location,
        <<"stage">> => route,
        <<"session.id_hash">> => binary:copy(<<"a">>, 64),
        <<"imsi">> => <<"001010123456789">>,
        <<"session.id">> => <<"raw-session">>,
        <<"host.name">> => <<"network.example">>,
        <<"outcome">> => <<"subscriber-controlled">>,
        <<"session.id_hash.invalid">> => <<"x">>
    }),
    ?assertEqual(
        #{
            <<"peer.id">> => <<"configured-peer">>,
            <<"application">> => <<"s6a">>,
            <<"command">> => <<"update_location">>,
            <<"stage">> => <<"route">>,
            <<"session.id_hash">> => binary:copy(<<"a">>, 64)
        },
        Safe
    ),
    ?assertEqual(
        #{<<"application">> => <<"configured-app">>},
        opendsc_trace:test_safe_attributes(#{<<"application">> => <<"configured-app">>})
    ),
    ?assertEqual(
        #{},
        opendsc_trace:test_safe_attributes(#{<<"application">> => <<"raw application data">>})
    ).

exporter_diagnostics_use_bounded_failure_categories_test() ->
    Event = opendsc_trace:test_report_export_unavailable(secret_unavailable),
    ?assertEqual(
        secret_unavailable,
        maps:get(category, maps:get(reason, Event))
    ).
