-module(opendsc_backend_dispatch).
-moduledoc """
Run backend callbacks in monitored workers and normalize their outcomes.

## Configuration

This module reads no configuration.
""".
-include_lib("diameter/include/diameter.hrl").
%% Diameter map-format messages are intentionally improper lists with a map tail.
-dialyzer({nowarn_function, diameter_message/2}).

-export([invoke/5, invoke/6, reply/4]).

-type invoke_result() ::
    {ok, necto_diameter_backend:result()}
    | {error, timeout | invalid_backend_result | {backend_crashed, atom()}}.

-doc """
Invoke a backend callback under a bounded timeout. The worker is killed after
the deadline and late results are discarded. Introduced in 0.1.0.
""".
-spec invoke(module(), atom(), necto_diameter_backend:message(), map(), pos_integer()) ->
    invoke_result().
invoke(Module, Command, Message, Context, TimeoutMs) when
    is_atom(Module),
    is_atom(Command),
    is_integer(TimeoutMs),
    TimeoutMs > 0
->
    invoke(Module, Command, Message, Context, TimeoutMs, undefined);
invoke(_, _, _, _, _) ->
    {error, invalid_backend_result}.

-doc """
Invoke a backend callback and emit safe answer metrics when supplied a
normalized internal observation context. The metric context is never passed
to the backend callback. Introduced in 0.1.0.
""".
-spec invoke(module(), atom(), necto_diameter_backend:message(), map(), pos_integer(), term()) ->
    invoke_result().
invoke(Module, Command, Message, Context, TimeoutMs, MetricContext) when
    is_atom(Module),
    is_atom(Command),
    is_integer(TimeoutMs),
    TimeoutMs > 0
->
    Result = invoke_worker(Module, Command, Message, Context, TimeoutMs),
    emit_backend_answer_metrics(Result, MetricContext),
    Result;
invoke(_, _, _, _, _, _) ->
    {error, invalid_backend_result}.

invoke_worker(Module, Command, Message, Context, TimeoutMs) ->
    Ref = make_ref(),
    Parent = self(),
    TraceContext = necto_trace:current_context(),
    {Pid, Monitor} = spawn_monitor(fun() ->
        necto_trace:with_context(TraceContext, fun() ->
            proc_lib:set_label({opendsc_backend, maps:get(backend_id, Context, unknown)}),
            try Module:handle_request(Command, Message, Context) of
                Result -> Parent ! {Ref, {return, Result}}
            catch
                Class:_Reason -> Parent ! {Ref, {crash, Class}}
            end
        end)
    end),
    receive
        {Ref, {return, Result}} ->
            _ = demonitor(Monitor, [flush]),
            validate_result(Command, Message, Context, Result);
        {Ref, {crash, Class}} ->
            _ = demonitor(Monitor, [flush]),
            {error, {backend_crashed, Class}};
        {'DOWN', Monitor, process, Pid, Reason} ->
            {error, {backend_crashed, crash_class(Reason)}}
    after TimeoutMs ->
        exit(Pid, kill),
        receive
            {'DOWN', Monitor, process, Pid, _Reason} -> ok
        after 0 ->
            _ = demonitor(Monitor, [flush])
        end,
        receive
            {Ref, _LateResult} -> ok
        after 0 ->
            ok
        end,
        {error, timeout}
    end.

emit_backend_answer_metrics(
    Result,
    #{dimensions := Dimensions, started_at := Started}
) when is_map(Dimensions), is_integer(Started) ->
    ResultClass = necto_metrics:result_code_class(backend_result_code(Result)),
    Tags = Dimensions#{result_code_class => ResultClass},
    telemetry:execute([opendsc, diameter, answer], #{count => 1}, Tags),
    Duration = max(0, erlang:monotonic_time(microsecond) - Started) / 1000000,
    telemetry:execute(
        [opendsc, diameter, answer_latency],
        #{duration => Duration},
        Tags
    );
emit_backend_answer_metrics(_, _) ->
    ok.

backend_result_code({ok, {answer, [_Name | Avps]}}) when is_map(Avps) ->
    maps:get('Result-Code', Avps, undefined);
backend_result_code({ok, {result, Code}}) when is_integer(Code) ->
    Code;
backend_result_code({error, timeout}) ->
    3004;
backend_result_code({error, _}) ->
    5012;
backend_result_code(_) ->
    undefined.

-doc """
Convert a validated backend outcome into an OTP Diameter callback reply.
Introduced in 0.1.0.
""".
-spec reply(atom(), necto_diameter_backend:message(), invoke_result(), map()) ->
    {reply, necto_diameter_backend:message()} | {answer_message, 3004 | 5012}.
reply(_Command, _Request, {ok, {answer, Answer}}, _Context) ->
    {reply, Answer};
reply(Command, Request, {ok, {result, Code}}, Context) ->
    result_reply(Command, Request, Code, Context);
reply(Command, Request, {ok, {experimental_result, VendorId, Code}}, Context) ->
    result_reply(Command, Request, {experimental_result, VendorId, Code}, Context);
reply(_Command, Request, {error, timeout}, #{application_id := 16777216}) ->
    {answer_message, timeout_result_code(Request)};
reply(_Command, Request, {error, timeout}, #{application_id := 16777217}) ->
    {answer_message, timeout_result_code(Request)};
reply(_Command, _Request, {error, timeout}, _Context) ->
    {answer_message, 3004};
reply(_Command, _Request, {error, _Reason}, _Context) ->
    {answer_message, 5012}.

result_reply(Command, [Command | RequestAvps], Result, Context) when is_map(RequestAvps) ->
    Dictionary = application_dictionary(Context),
    case answer_name(Command, Dictionary) of
        AnswerName when is_atom(AnswerName), AnswerName =/= undefined, AnswerName =/= '' ->
            Base = #{
                'Origin-Host' => maps:get(local_identity, Context),
                'Origin-Realm' => maps:get(local_realm, Context)
            },
            Correlated =
                case maps:find('Session-Id', RequestAvps) of
                    {ok, SessionId} -> Base#{'Session-Id' => SessionId};
                    error -> Base
                end,
            ApplicationAvps =
                case maps:get(application_id, Context, undefined) of
                    16777251 ->
                        Correlated#{'Auth-Session-State' => 1};
                    16777252 ->
                        Correlated#{'Auth-Session-State' => 1};
                    16777255 ->
                        Correlated#{'Auth-Session-State' => 1};
                    16777291 ->
                        Correlated#{'Auth-Session-State' => 1};
                    16777216 ->
                        Correlated#{
                            'Auth-Session-State' => 1,
                            'Vendor-Specific-Application-Id' => #{
                                'Vendor-Id' => 10415,
                                'Auth-Application-Id' => [16777216]
                            }
                        };
                    16777217 ->
                        Correlated#{
                            'Auth-Session-State' => 1,
                            'Vendor-Specific-Application-Id' => #{
                                'Vendor-Id' => 10415,
                                'Auth-Application-Id' => [16777217]
                            }
                        };
                    _ ->
                        Correlated
                end,
            Avps = result_avps(Result, ApplicationAvps),
            Answer = diameter_message(AnswerName, Avps),
            case valid_application_answer(Answer, Context) of
                true -> {reply, Answer};
                false -> {answer_message, 5012}
            end;
        _ ->
            {answer_message, 5012}
    end;
result_reply(_Command, _Request, _Result, _Context) ->
    {answer_message, 5012}.

result_avps({experimental_result, VendorId, Code}, Base) ->
    Base#{
        'Experimental-Result' => [
            #{
                'Vendor-Id' => VendorId,
                'Experimental-Result-Code' => Code
            }
        ]
    };
result_avps(Code, Base) ->
    Base#{'Result-Code' => Code}.

timeout_result_code([_Command | RequestAvps]) when is_map(RequestAvps) ->
    case maps:get('Destination-Host', RequestAvps, undefined) of
        [Host] when is_binary(Host), byte_size(Host) > 0 -> 3004;
        Host when is_binary(Host), byte_size(Host) > 0 -> 3004;
        _ -> 5012
    end;
timeout_result_code(_) ->
    5012.

-spec diameter_message(atom(), map()) -> necto_diameter_backend:message().
diameter_message(Name, Avps) ->
    [Name | Avps].

validate_result(Command, Request, Context, {answer, Answer} = Result) ->
    case
        is_message(Answer) andalso
            answer_name(Command, application_dictionary(Context)) =:= message_name(Answer) andalso
            correlated_answer(Request, Answer, Context) andalso
            valid_application_answer(Answer, Context)
    of
        true -> {ok, Result};
        false -> {error, invalid_backend_result}
    end;
validate_result(_Command, _Request, #{application_id := 16777252}, {result, 2001}) ->
    {error, invalid_backend_result};
validate_result(_Command, _Request, _Context, {result, Code} = Result) when
    is_integer(Code), Code >= 1000, Code =< 5999
->
    {ok, Result};
validate_result(_Command, _Request, _Context, {experimental_result, VendorId, Code} = Result) when
    is_integer(VendorId),
    VendorId >= 0,
    VendorId =< 16#FFFFFFFF,
    is_integer(Code),
    Code >= 0,
    Code =< 16#FFFFFFFF
->
    {ok, Result};
validate_result(_Command, _Request, _Context, _) ->
    {error, invalid_backend_result}.

correlated_answer(
    [Command | RequestAvps],
    [AnswerName | AnswerAvps],
    #{
        local_identity := LocalIdentity,
        local_realm := LocalRealm
    }
) when
    is_atom(Command),
    is_map(RequestAvps),
    is_atom(AnswerName),
    is_map(AnswerAvps)
->
    case
        {
            maps:find('Session-Id', RequestAvps),
            maps:find('Session-Id', AnswerAvps),
            maps:find('Origin-Host', AnswerAvps),
            maps:find('Origin-Realm', AnswerAvps)
        }
    of
        {{ok, SessionId}, {ok, SessionId}, {ok, OriginHost}, {ok, OriginRealm}} ->
            opendsc_routing:identity_key(OriginHost) =:=
                opendsc_routing:identity_key(LocalIdentity) andalso
                opendsc_routing:identity_key(OriginRealm) =:=
                    opendsc_routing:identity_key(LocalRealm);
        _ ->
            false
    end;
correlated_answer(_, _, _) ->
    false.

valid_application_answer(Answer, Context) ->
    Dictionary = application_dictionary(Context),
    case maps:get(application_id, Context, 16777251) of
        16777251 -> valid_s6a_answer(Answer, Dictionary);
        16777252 -> valid_s13_answer(Answer, Dictionary);
        16777255 -> valid_slg_answer(Answer, Dictionary);
        16777291 -> valid_slh_answer(Answer, Dictionary);
        16777216 -> valid_cx_answer(Answer, Dictionary);
        16777217 -> valid_sh_answer(Answer, Dictionary);
        _ -> valid_dictionary_answer(Answer, Dictionary)
    end.

valid_s6a_answer(Answer, Dictionary) ->
    try diameter_codec:encode(Dictionary, Answer) of
        #diameter_packet{bin = Wire} when is_binary(Wire) ->
            Decoded = diameter_codec:decode(Dictionary, Wire),
            necto_diameter_s6a_validation:validate(Decoded, answer) =:= ok
    catch
        error:badarg -> false;
        exit:{diameter_codec, encode, _} -> false;
        error:{badmatch, _} -> false
    end.

valid_s13_answer(Answer, Dictionary) ->
    try diameter_codec:encode(Dictionary, Answer) of
        #diameter_packet{bin = Wire} when is_binary(Wire) ->
            Decoded = diameter_codec:decode(Dictionary, Wire),
            necto_diameter_s13_validation:validate(Decoded, answer) =:= ok
    catch
        _:_ -> false
    end.

valid_slg_answer(Answer, Dictionary) ->
    try diameter_codec:encode(Dictionary, Answer) of
        #diameter_packet{bin = Wire} when is_binary(Wire) ->
            Decoded = diameter_codec:decode(Dictionary, Wire),
            necto_diameter_slg_validation:validate(Decoded, answer) =:= ok
    catch
        _:_ -> false
    end.

valid_slh_answer(Answer, Dictionary) ->
    try diameter_codec:encode(Dictionary, Answer) of
        #diameter_packet{bin = Wire} when is_binary(Wire) ->
            Decoded = diameter_codec:decode(Dictionary, Wire),
            necto_diameter_slh_validation:validate(Decoded, answer) =:= ok
    catch
        _:_ -> false
    end.

valid_cx_answer(Answer, Dictionary) ->
    try diameter_codec:encode(Dictionary, Answer) of
        #diameter_packet{bin = Wire} when is_binary(Wire) ->
            Decoded = diameter_codec:decode(Dictionary, Wire),
            necto_diameter_cx_validation:validate(Decoded, answer, proxy) =:= ok
    catch
        _:_ -> false
    end.

valid_sh_answer(Answer, Dictionary) ->
    try diameter_codec:encode(Dictionary, Answer) of
        #diameter_packet{bin = Wire} when is_binary(Wire) ->
            Decoded = diameter_codec:decode(Dictionary, Wire),
            necto_diameter_sh_validation:validate(Decoded, answer, proxy) =:= ok
    catch
        _:_ -> false
    end.

valid_dictionary_answer(Answer, Dictionary) ->
    try diameter_codec:encode(Dictionary, Answer) of
        #diameter_packet{bin = Wire} when is_binary(Wire) ->
            is_record(diameter_codec:decode(Dictionary, Wire), diameter_packet)
    catch
        _:_ -> false
    end.

is_message([Name | Avps]) when is_atom(Name), is_map(Avps) ->
    true;
is_message(_) ->
    false.

message_name([Name | _Avps]) when is_atom(Name) ->
    Name;
message_name(_) ->
    undefined.

answer_name(Command, Dictionary) ->
    try Dictionary:msg_header(Command) of
        {Code, Flags, _ApplicationId} when Flags band 128 =/= 0 ->
            case Dictionary:msg_name(Code, false) of
                AnswerName when is_atom(AnswerName), AnswerName =/= '' -> AnswerName;
                _ -> undefined
            end;
        _ ->
            undefined
    catch
        _:_ -> undefined
    end.

application_dictionary(Context) ->
    maps:get(dictionary, Context, opendsc_s6a_r19).

crash_class({Reason, _Stack}) ->
    crash_class(Reason);
crash_class(Reason) when is_atom(Reason) ->
    Reason;
crash_class(_) ->
    backend_crashed.
