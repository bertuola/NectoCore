-module(opendsc_audit_handler_tests).
-include_lib("eunit/include/eunit.hrl").

write_requires_exact_receipt_before_sync_test() ->
    Phase = atomics:new(1, []),
    with_transport(fun(Transport, _) ->
        Send = maps:get(send, Transport),
        Query = maps:get(query, Transport),
        Sync = maps:get(sync, Transport),
        Wrapped = Transport#{
            send => fun(Packet, D) ->
                ?assertEqual(0, atomics:get(Phase, 1)),
                atomics:put(Phase, 1, 1),
                Send(Packet, D)
            end,
            query => fun(Selectors, D) ->
                ?assertEqual(1, atomics:get(Phase, 1)),
                ?assertEqual(#{limit => 2, event_id => id(1), pid => 123}, Selectors),
                atomics:put(Phase, 1, 2),
                Query(Selectors, D)
            end,
            sync => fun(D) ->
                ?assertEqual(2, atomics:get(Phase, 1)),
                atomics:put(Phase, 1, 3),
                Sync(D)
            end
        },
        ?assertEqual(ok, write(Wrapped)),
        ?assertEqual(3, atomics:get(Phase, 1))
    end).

failed_send_and_receipt_never_synchronize_test() ->
    with_transport(fun(Transport, _) ->
        Forbidden = fun(_) -> erlang:error(forbidden_sync) end,
        BadSend = Transport#{
            send => fun(_, _) -> {error, synthetic_socket_failure} end,
            query => fun(_, _) -> erlang:error(forbidden_query) end,
            sync => Forbidden
        },
        ?assertEqual({error, audit_failure}, write(BadSend)),
        lists:foreach(
            fun(Reply) ->
                BadReceipt = Transport#{
                    query => fun(_, _) -> Reply end, sync => Forbidden
                },
                ?assertEqual({error, audit_failure}, write(BadReceipt))
            end,
            [{ok, <<"not-json\n">>}, {ok, <<"\n">>}, {error, synthetic_query_failure}]
        )
    end).

receipt_must_match_current_pid_and_exact_message_test() ->
    with_transport(fun(Transport, Store) ->
        lists:foreach(
            fun(Change) ->
                Query = fun(_, _) ->
                    [{message, Message}] = ets:lookup(Store, message),
                    {ok, journal(Message, Change)}
                end,
                ?assertEqual(
                    {error, audit_failure},
                    write(Transport#{
                        query => Query,
                        sync => fun(_) -> erlang:error(forbidden_sync) end
                    })
                )
            end,
            [#{<<"_PID">> => <<"124">>}, #{<<"MESSAGE">> => <<"{}">>}]
        )
    end).

receipt_poll_and_sync_share_one_deadline_test() ->
    with_transport(fun(Transport, _) ->
        Calls = atomics:new(1, []),
        Query = maps:get(query, Transport),
        Poll = fun(Selectors, D) ->
            case atomics:add_get(Calls, 1, 1) of
                1 -> {ok, <<>>};
                _ -> Query(Selectors, D)
            end
        end,
        ?assertEqual(ok, write(Transport#{query => Poll})),
        ?assertEqual(2, atomics:get(Calls, 1)),
        ?assertEqual(
            {error, audit_failure},
            write(Transport#{sync => fun(_) -> {error, synthetic_sync_failure} end})
        )
    end).

unobserved_receipt_and_invalid_request_are_explicit_test() ->
    with_transport(fun(Transport, _) ->
        ?assertEqual(
            {error, audit_timeout},
            opendsc_audit_handler:write_test(
                <<"audit.intent">>,
                fields(),
                get(audit_handler_deadline),
                Transport#{
                    query => fun(_, _) -> {ok, <<>>} end,
                    sync => fun(_) -> erlang:error(forbidden_sync) end
                }
            )
        ),
        ?assertEqual(
            {error, invalid_audit_record},
            opendsc_audit_handler:write_test(
                <<"audit.intent">>, maps:remove(actor_id, fields()), deadline(), Transport
            )
        ),
        ?assertEqual(
            {error, audit_timeout},
            opendsc_audit_handler:write(
                <<"audit.intent">>, fields(), erlang:monotonic_time(millisecond) - 1
            )
        )
    end).

handler_rejects_alternate_sinks_and_ignores_non_audit_reports_test() ->
    Config = #{config => #{}, formatter => {opendsc_json_formatter, #{}}},
    ?assertEqual({ok, Config}, opendsc_audit_handler:adding_handler(Config)),
    ?assertEqual(
        {error, invalid_audit_handler},
        opendsc_audit_handler:adding_handler(Config#{config => #{path => "/tmp/forbidden"}})
    ),
    ?assertEqual(ok, opendsc_audit_handler:log(#{msg => {string, "ignored"}}, Config)),
    ?assertEqual(
        ok,
        opendsc_audit_handler:log(
            #{msg => {report, opendsc_log:event(<<"node.ready">>, #{})}}, Config
        )
    ).

handler_installation_restores_preexisting_configuration_test() ->
    Before = logger:get_handler_config(opendsc_audit),
    case Before of
        {error, {not_found, opendsc_audit}} -> ok;
        _ -> erlang:error(unexpected_existing_audit_handler)
    end,
    try
        ?assertEqual(ok, opendsc_audit_handler:install()),
        {ok, Installed} = logger:get_handler_config(opendsc_audit),
        ?assertEqual(opendsc_audit_handler, maps:get(module, Installed)),
        ?assertEqual(ok, opendsc_audit_handler:install()),
        ?assertEqual(ok, opendsc_audit_handler:restore(Before)),
        ?assertEqual(Before, logger:get_handler_config(opendsc_audit)),
        ok = logger:add_handler(opendsc_audit, opendsc_capture_handler, #{
            config => #{owner => self()}
        }),
        {ok, Existing} = logger:get_handler_config(opendsc_audit),
        ?assertEqual({error, conflicting_audit_handler}, opendsc_audit_handler:install()),
        ?assertEqual(ok, opendsc_audit_handler:restore({ok, Existing})),
        ?assertEqual({ok, Existing}, logger:get_handler_config(opendsc_audit))
    after
        logger:remove_handler(opendsc_audit)
    end.

application_stop_restores_audit_and_default_logger_state_test() ->
    {ok, Default} = logger:get_handler_config(default),
    Primary = logger:get_primary_config(),
    PreviousAudit = logger:get_handler_config(opendsc_audit),
    State = #{
        logger => maps:get(formatter, Default),
        filters => maps:get(filters, Default, []),
        level => maps:get(level, Primary),
        audit_handler => PreviousAudit
    },
    try
        ok = opendsc_log:configure(),
        ok = opendsc_audit_handler:install(),
        ok = opendsc_app:stop(State),
        ?assertEqual(PreviousAudit, logger:get_handler_config(opendsc_audit)),
        {ok, Restored} = logger:get_handler_config(default),
        ?assertEqual(maps:get(formatter, Default), maps:get(formatter, Restored)),
        ?assertEqual(maps:get(filters, Default), maps:get(filters, Restored)),
        ?assertEqual(
            maps:get(level, Primary), maps:get(level, logger:get_primary_config())
        )
    after
        ok = opendsc_log:configure(),
        ok = opendsc_app:stop(State)
    end.

machine_id_is_canonical_and_bounded_test() ->
    Machine = binary:copy(<<"a">>, 32),
    ?assertEqual({ok, Machine}, opendsc_audit_handler:machine_id_test(Machine)),
    ?assertEqual({ok, Machine}, opendsc_audit_handler:machine_id_test(<<Machine/binary, "\n">>)),
    rand:seed(exsplus, {15, 45, 29}),
    lists:foreach(
        fun(_) ->
            Bytes = list_to_binary([rand:uniform(256) - 1 || _ <- lists:seq(1, rand:uniform(80))]),
            ?assertEqual({error, audit_failure}, opendsc_audit_handler:machine_id_test(Bytes))
        end,
        lists:seq(1, 1000)
    ),
    lists:foreach(
        fun(Bad) ->
            ?assertEqual({error, audit_failure}, opendsc_audit_handler:machine_id_test(Bad))
        end,
        [
            undefined,
            <<Machine/binary, "\r\n">>,
            <<"../", Machine/binary>>,
            binary:copy(<<"A">>, 32),
            binary:copy(<<"0">>, 4096)
        ]
    ).

with_transport(Test) ->
    Store = ets:new(audit_handler_test, [set, public]),
    D = deadline(),
    Transport = #{
        sender => #{uid => 1000, pid => 123, unit => <<"opendsc.service">>},
        send => fun(Packet, Deadline) ->
            ?assertEqual(D, Deadline),
            [_, WithNewline] = binary:split(Packet, <<"MESSAGE=">>),
            Message = binary:part(WithNewline, 0, byte_size(WithNewline) - 1),
            ets:insert(Store, {message, Message}),
            ok
        end,
        query => fun(_, Deadline) ->
            ?assertEqual(D, Deadline),
            [{message, Message}] = ets:lookup(Store, message),
            {ok, journal(Message, #{})}
        end,
        sync => fun(Deadline) ->
            ?assertEqual(D, Deadline),
            ok
        end
    },
    put(audit_handler_deadline, D),
    try
        Test(Transport, Store)
    after
        erase(audit_handler_deadline),
        ets:delete(Store)
    end.

write(Transport) ->
    opendsc_audit_handler:write_test(
        <<"audit.intent">>, fields(), get(audit_handler_deadline), Transport
    ).

journal(Message, Change) ->
    Record = #{
        <<"MESSAGE">> => Message,
        <<"__CURSOR">> => <<"fixture-cursor">>,
        <<"_UID">> => <<"1000">>,
        <<"_PID">> => <<"123">>,
        <<"_SYSTEMD_UNIT">> => <<"opendsc.service">>,
        <<"OPENDSC_AUDIT_EVENT_ID">> => id(1),
        <<"OPENDSC_AUDIT_OPERATION_ID">> => id(1)
    },
    iolist_to_binary([json:encode(maps:merge(Record, Change)), "\n"]).

fields() ->
    #{
        actor_id => <<"alice">>,
        actor_role => administrator,
        operation => <<"addPeer">>,
        result => pending,
        version => 1,
        target => <<"configuration">>,
        source => <<"local">>,
        sequence => 1,
        operation_id => id(1),
        event_id => id(1)
    }.

id(N) ->
    list_to_binary(lists:flatten(io_lib:format("~32.16.0b", [N]))).

deadline() ->
    erlang:monotonic_time(millisecond) + 1000.
