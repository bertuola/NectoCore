-module(opendsc_test_hook).
-moduledoc "Dispatch test-only hooks through short-lived process references.".
-export([install/2, clear/1, with_hook/3, dispatch/2]).

-doc "Install a two-argument test hook without retaining its function in persistent_term.".
-spec install(term(), fun((term(), term()) -> term())) -> ok.
install(Key, Hook) when is_function(Hook, 2) ->
    Previous = persistent_term:get(Key, undefined),
    Pid = start(Key, Hook),
    persistent_term:put(Key, Pid),
    stop_previous(Previous).

-doc "Clear an installed test hook and stop its owner process.".
-spec clear(term()) -> ok.
clear(Key) ->
    Previous = persistent_term:get(Key, undefined),
    _ = persistent_term:erase(Key),
    stop_previous(Previous).

-doc "Temporarily install a hook and restore the previous process reference afterward.".
-spec with_hook(term(), fun((term(), term()) -> term()), fun(() -> Result)) -> Result.
with_hook(Key, Hook, Fun) when is_function(Hook, 2), is_function(Fun, 0) ->
    Previous = persistent_term:get(Key, undefined),
    Pid = start(Key, Hook),
    persistent_term:put(Key, Pid),
    try
        Fun()
    after
        restore(Key, Previous),
        stop(Pid)
    end.

-doc "Dispatch an event to the installed test hook, or return undefined when absent.".
-spec dispatch(term(), [term()]) -> term() | undefined.
dispatch(Key, Args) when is_list(Args) ->
    case persistent_term:get(Key, undefined) of
        undefined -> undefined;
        Pid when is_pid(Pid) -> invoke(Pid, Args);
        Other -> error({invalid_test_hook_reference, Other})
    end.

start(Key, Hook) ->
    Owner = self(),
    spawn(fun() ->
        OwnerMonitor = monitor(process, Owner),
        loop(Key, Hook, Owner, OwnerMonitor)
    end).

loop(Key, Hook, Owner, OwnerMonitor) ->
    receive
        {lookup, Caller, Ref} ->
            Caller ! {test_hook_reference, self(), Ref, Hook},
            loop(Key, Hook, Owner, OwnerMonitor);
        {stop, Caller, Ref} ->
            Caller ! {test_hook_stopped, self(), Ref};
        {'DOWN', OwnerMonitor, process, Owner, _Reason} ->
            case persistent_term:get(Key, undefined) of
                Pid when Pid =:= self() -> _ = persistent_term:erase(Key);
                _ -> ok
            end
    end.

invoke(Pid, Args) ->
    Ref = make_ref(),
    Monitor = monitor(process, Pid),
    Pid ! {lookup, self(), Ref},
    receive
        {test_hook_reference, Pid, Ref, Hook} ->
            demonitor(Monitor, [flush]),
            apply(Hook, Args);
        {'DOWN', Monitor, process, Pid, Reason} ->
            error({test_hook_process_down, Reason})
    end.

restore(Key, undefined) ->
    _ = persistent_term:erase(Key),
    ok;
restore(Key, Previous) ->
    persistent_term:put(Key, Previous).

stop_previous(undefined) ->
    ok;
stop_previous(Pid) when is_pid(Pid) ->
    stop(Pid);
stop_previous(Other) ->
    error({invalid_test_hook_reference, Other}).

stop(Pid) ->
    Ref = make_ref(),
    Monitor = monitor(process, Pid),
    Pid ! {stop, self(), Ref},
    receive
        {test_hook_stopped, Pid, Ref} ->
            demonitor(Monitor, [flush]),
            ok;
        {'DOWN', Monitor, process, Pid, normal} ->
            ok;
        {'DOWN', Monitor, process, Pid, Reason} ->
            error({test_hook_stop_failed, Reason})
    after 1000 ->
        exit(Pid, kill),
        demonitor(Monitor, [flush]),
        error(test_hook_stop_timeout)
    end.
