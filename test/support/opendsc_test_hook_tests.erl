-module(opendsc_test_hook_tests).
-include_lib("eunit/include/eunit.hrl").

with_hook_stores_only_process_reference_and_restores_test() ->
    Key = {?MODULE, test_hook},
    ExistingHook = fun(_, _) -> existing end,
    ok = opendsc_test_hook:install(Key, ExistingHook),
    ExistingPid = persistent_term:get(Key),
    try
        ?assert(is_pid(ExistingPid)),
        ok = opendsc_test_hook:with_hook(
            Key,
            fun(Event, Context) -> {observed, Event, Context, self()} end,
            fun() ->
                ActivePid = persistent_term:get(Key),
                ?assert(is_pid(ActivePid)),
                ?assertNotEqual(ExistingPid, ActivePid),
                ?assertEqual(
                    {observed, event, context, self()},
                    opendsc_test_hook:dispatch(Key, [event, context])
                )
            end
        ),
        ?assertEqual(ExistingPid, persistent_term:get(Key)),
        ?assertEqual(existing, opendsc_test_hook:dispatch(Key, [event, context]))
    after
        ok = opendsc_test_hook:clear(Key)
    end.

hook_owner_exit_clears_its_persistent_reference_test() ->
    Key = {?MODULE, owner_exit},
    Parent = self(),
    Owner = spawn(fun() ->
        ok = opendsc_test_hook:install(Key, fun(_, _) -> continue end),
        Parent ! {hook_installed, self()}
    end),
    receive
        {hook_installed, Owner} -> ok
    after 1000 ->
        error(hook_install_timeout)
    end,
    wait_until_cleared(Key, 20).

wait_until_cleared(Key, Attempts) when Attempts > 0 ->
    case persistent_term:get(Key, undefined) of
        undefined -> ok;
        _ ->
            timer:sleep(10),
            wait_until_cleared(Key, Attempts - 1)
    end;
wait_until_cleared(Key, 0) ->
    ?assertEqual(undefined, persistent_term:get(Key, undefined)).
