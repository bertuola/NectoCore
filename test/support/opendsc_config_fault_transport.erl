-module(opendsc_config_fault_transport).
-moduledoc "Test-build-only, ordered Diameter transport-start faults; never an operational transport choice.".
-export([plan/1, release/1, stop/1, start/3]).

-doc "Create an owned controller for pass, fail, inverse_fail or {delay, Outcome} starts.".
plan(Actions) ->
    true = lists:all(fun valid_action/1, Actions),
    Owner = self(),
    {ok, spawn_link(fun() -> controller(Owner, Actions, []) end)}.

-doc "Release the oldest deliberately delayed start, or report that none is pending.".
release(Pid) ->
    control(Pid, release).

-doc "Stop and join the owned controller, failing any pending starts explicitly.".
stop(Pid) ->
    Monitor = monitor(process, Pid),
    ok = control(Pid, stop),
    receive
        {'DOWN', Monitor, process, Pid, normal} -> ok;
        {'DOWN', Monitor, process, Pid, Reason} -> error({fault_controller_exit, Reason})
    after 1000 ->
        error(fault_controller_stop_timeout)
    end.

-doc "Diameter start callback: consume one fault, otherwise delegate framing/FSMs to stock OTP.".
start(Transport, Service, Options) ->
    case proplists:get_value(fault_controller, Options) of
        Controller when is_pid(Controller) ->
            case control(Controller, next) of
                pass ->
                    Module = proplists:get_value(fault_transport_module, Options, diameter_tcp),
                    Config = proplists:delete(
                        fault_transport_module, proplists:delete(fault_controller, Options)
                    ),
                    case Module of
                        diameter_tcp ->
                            diameter_tcp:start(Transport, Service, Config);
                        diameter_sctp ->
                            diameter_sctp:start(Transport, Service, Config);
                        opendsc_transport ->
                            opendsc_transport:start(Transport, Service, Config);
                        opendsc_sctp_transport ->
                            opendsc_sctp_transport:start(Transport, Service, Config);
                        _ ->
                            {error, unsupported_test_transport}
                    end;
                fail ->
                    start_failed(Transport, injected_start_failure);
                inverse_fail ->
                    start_failed(Transport, injected_inverse_failure);
                {error, _} = Error ->
                    Error
            end;
        _ ->
            {error, missing_fault_controller}
    end.

start_failed({listen, _}, Reason) ->
    try opendsc_registry:listener_result({error, Reason}) of
        _ -> ok
    catch
        exit:{noproc, _} -> ok
    end,
    {error, Reason};
start_failed(_, Reason) ->
    {error, Reason}.

valid_action({delay, Outcome}) -> valid_outcome(Outcome);
valid_action(Outcome) -> valid_outcome(Outcome).

valid_outcome(pass) -> true;
valid_outcome(fail) -> true;
valid_outcome(inverse_fail) -> true;
valid_outcome(_) -> false.

control(Pid, Request) ->
    Ref = make_ref(),
    Monitor = monitor(process, Pid),
    Pid ! {Request, self(), Ref},
    receive
        {Ref, Result} ->
            demonitor(Monitor, [flush]),
            Result;
        {'DOWN', Monitor, process, Pid, _} ->
            {error, fault_controller_down}
    after 10000 ->
        demonitor(Monitor, [flush]),
        {error, fault_controller_timeout}
    end.

controller(Owner, Actions, Pending) ->
    receive
        {next, Caller, Ref} ->
            case Actions of
                [{delay, Outcome} | Rest] ->
                    Monitor = monitor(process, Caller),
                    Owner ! {fault_waiting, self(), Caller},
                    controller(Owner, Rest, Pending ++ [{Caller, Ref, Outcome, Monitor}]);
                [Outcome | Rest] ->
                    Caller ! {Ref, Outcome},
                    controller(Owner, Rest, Pending);
                [] ->
                    Caller ! {Ref, {error, unplanned_test_start}},
                    controller(Owner, [], Pending)
            end;
        {release, Caller, Ref} ->
            case Pending of
                [{Waiting, WaitingRef, Outcome, Monitor} | Rest] ->
                    demonitor(Monitor, [flush]),
                    Waiting ! {WaitingRef, Outcome},
                    Caller ! {Ref, ok},
                    controller(Owner, Actions, Rest);
                [] ->
                    Caller ! {Ref, {error, no_delayed_start}},
                    controller(Owner, Actions, [])
            end;
        {'DOWN', Monitor, process, _, _} ->
            controller(Owner, Actions, [Entry || {_, _, _, M} = Entry <- Pending, M =/= Monitor]);
        {stop, Caller, Ref} ->
            lists:foreach(
                fun({Waiting, WaitingRef, _, Monitor}) ->
                    demonitor(Monitor, [flush]),
                    Waiting ! {WaitingRef, {error, fault_controller_stopped}}
                end,
                Pending
            ),
            Caller ! {Ref, ok}
    end.
