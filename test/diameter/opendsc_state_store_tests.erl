-module(opendsc_state_store_tests).
-include_lib("eunit/include/eunit.hrl").

basic_operations_test() ->
    with_store(fun() ->
        ?assertEqual(not_found, opendsc_state_store:get(alpha)),
        ?assertEqual(ok, opendsc_state_store:put(alpha, #{value => 1})),
        ?assertEqual({ok, #{value => 1}}, opendsc_state_store:get(alpha)),
        ?assertEqual(ok, opendsc_state_store:put(alpha, #{value => 2})),
        ?assertEqual({ok, #{value => 2}}, opendsc_state_store:get(alpha)),
        ?assertEqual(ok, opendsc_state_store:delete(alpha)),
        ?assertEqual(not_found, opendsc_state_store:get(alpha)),
        ?assertEqual(0, length(opendsc_state_store:all()))
    end).

atomic_create_and_concurrent_claim_test() ->
    with_store(fun() ->
        Parent = self(),
        lists:foreach(
            fun(_) ->
                spawn(fun() -> Parent ! {claim, opendsc_state_store:insert_new(shared, self())} end)
            end,
            lists:seq(1, 24)
        ),
        Results = [
            receive
                {claim, Result} -> Result
            after 1000 -> timeout
            end
         || _ <- lists:seq(1, 24)
        ],
        ?assertEqual(1, length([true || true <- Results])),
        ?assertEqual(23, length([false || false <- Results])),
        ?assertEqual(1, length(opendsc_state_store:all()))
    end).

restart_discards_volatile_state_test() ->
    {ok, First} = opendsc_state_store_ets:start_link(),
    try
        ?assertEqual(ok, opendsc_state_store:put(volatile, value))
    after
        ok = gen_server:stop(First)
    end,
    {ok, Second} = opendsc_state_store_ets:start_link(),
    try
        ?assertEqual(not_found, opendsc_state_store:get(volatile))
    after
        ok = gen_server:stop(Second)
    end.

table_identifier_is_not_exposed_test() ->
    with_store(fun() ->
        ?assertEqual(undefined, ets:whereis(opendsc_state_store_ets)),
        Exports = opendsc_state_store:module_info(exports),
        ?assertNot(lists:keymember(table, 1, Exports)),
        ?assertNot(lists:keymember(table_id, 1, Exports))
    end).

pseudonym_namespace_remains_separate_test() ->
    with_store(fun() ->
        ok = opendsc_state_store:put(duplicate, volatile),
        opendsc_pseudonym_store:purge(),
        ?assertEqual({ok, volatile}, opendsc_state_store:get(duplicate))
    end).

with_store(Fun) ->
    Path = filename:join(
        "/tmp",
        "opendsc-state-store-test-" ++
            integer_to_list(erlang:unique_integer([positive])) ++ ".dets"
    ),
    PreviousPath = application:get_env(opendsc, pseudonym_store_file),
    ok = application:set_env(opendsc, pseudonym_store_file, Path),
    {ok, Pid} = opendsc_state_store_ets:start_link(),
    try
        Fun()
    after
        ok = gen_server:stop(Pid),
        case PreviousPath of
            {ok, ConfiguredPath} ->
                ok = application:set_env(opendsc, pseudonym_store_file, ConfiguredPath);
            undefined ->
                ok = application:unset_env(opendsc, pseudonym_store_file)
        end,
        _ = file:delete(Path)
    end.
