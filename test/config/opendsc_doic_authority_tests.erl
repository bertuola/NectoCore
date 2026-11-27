-module(opendsc_doic_authority_tests).
-include_lib("eunit/include/eunit.hrl").

content_length_response_test() ->
    with_authority(fun(Body) -> response(Body, length) end, fun(Settings) ->
        ?assertEqual(
            {ok, #{generation => 1, owner => writer(Settings), marks => []}},
            inspect(Settings)
        )
    end).

startup_ledger_comparison_requires_exact_live_vector_test() ->
    with_authority(fun(Body) -> response(Body, length) end, fun(Settings) ->
        opendsc_config_test_support:with_fixture("/tmp", fun(#{config_state_dir := Directory}) ->
            Owner = writer(Settings),
            Ledger = #{
                format_version => 1,
                identity => <<"dra.example.net">>,
                generation => 1,
                owner => Owner,
                marks => []
            },
            {ok, Bytes} = opendsc_doic_sequence_store:encode_ledger(Ledger),
            Path = filename:join(Directory, "doic-sequence.etf"),
            ok = file:write_file(Path, Bytes),
            ok = file:change_mode(Path, 8#600),
            ?assertMatch(
                {ok, Ledger, _},
                opendsc_doic_startup:compare_live_ledger(
                    Directory, code:lib_dir(opendsc), Settings, <<"dra.example.net">>
                )
            )
        end)
    end).

startup_ledger_comparison_rejects_stale_file_test() ->
    with_authority(fun(Body) -> response(Body, length) end, fun(Settings) ->
        opendsc_config_test_support:with_fixture("/tmp", fun(#{config_state_dir := Directory}) ->
            Ledger = #{
                format_version => 1,
                identity => <<"dra.example.net">>,
                generation => 2,
                owner => writer(Settings),
                marks => []
            },
            {ok, Bytes} = opendsc_doic_sequence_store:encode_ledger(Ledger),
            Path = filename:join(Directory, "doic-sequence.etf"),
            ok = file:write_file(Path, Bytes),
            ok = file:change_mode(Path, 8#600),
            ?assertEqual(
                {error, ledger_mismatch},
                opendsc_doic_startup:compare_live_ledger(
                    Directory, code:lib_dir(opendsc), Settings, <<"dra.example.net">>
                )
            ),
            ?assertEqual({ok, Bytes}, file:read_file(Path))
        end)
    end).

startup_ledger_comparison_rechecks_after_inspection_test() ->
    Parent = self(),
    with_authority(
        fun(Body) ->
            Parent ! {inspection_started, self()},
            receive
                ledger_changed -> response(Body, length)
            after 1000 -> error(ledger_change_not_seen)
            end
        end,
        fun(Settings) ->
            opendsc_config_test_support:with_fixture("/tmp", fun(#{config_state_dir := Directory}) ->
                Ledger = #{
                    format_version => 1,
                    identity => <<"dra.example.net">>,
                    generation => 1,
                    owner => writer(Settings),
                    marks => []
                },
                Path = filename:join(Directory, "doic-sequence.etf"),
                {ok, Bytes} = opendsc_doic_sequence_store:encode_ledger(Ledger),
                ok = file:write_file(Path, Bytes),
                ok = file:change_mode(Path, 8#600),
                {ok, Changed} = opendsc_doic_sequence_store:encode_ledger(
                    Ledger#{generation => 2}
                ),
                Caller = self(),
                {Worker, Monitor} = spawn_monitor(fun() ->
                    Caller !
                        {comparison,
                            opendsc_doic_startup:compare_live_ledger(
                                Directory, code:lib_dir(opendsc), Settings, <<"dra.example.net">>
                            )}
                end),
                receive
                    {inspection_started, Server} ->
                        ok = file:write_file(Path, Changed),
                        Server ! ledger_changed
                after 3000 -> error(inspection_not_started)
                end,
                receive
                    {comparison, Result} -> ?assertEqual({error, ledger_mismatch}, Result)
                after 3000 -> error(comparison_not_finished)
                end,
                receive
                    {'DOWN', Monitor, process, Worker, normal} -> ok
                after 3000 -> error(comparison_worker_not_finished)
                end
            end)
        end
    ).

startup_ledger_comparison_rejects_identity_and_writer_before_inspection_test() ->
    Parent = self(),
    with_authority(
        fun(Body) ->
            Parent ! unexpected_inspection,
            response(Body, length)
        end,
        fun(Settings) ->
            opendsc_config_test_support:with_fixture("/tmp", fun(#{config_state_dir := Directory}) ->
                Ledger = #{
                    format_version => 1,
                    identity => <<"dra.example.net">>,
                    generation => 1,
                    owner => binary:copy(<<"0">>, 64),
                    marks => []
                },
                {ok, Bytes} = opendsc_doic_sequence_store:encode_ledger(Ledger),
                Path = filename:join(Directory, "doic-sequence.etf"),
                ok = file:write_file(Path, Bytes),
                ok = file:change_mode(Path, 8#600),
                Release = code:lib_dir(opendsc),
                ?assertEqual(
                    {error, ledger_mismatch},
                    opendsc_doic_startup:compare_live_ledger(
                        Directory, Release, Settings, <<"other.example.net">>
                    )
                ),
                ?assertEqual(
                    {error, writer_mismatch},
                    opendsc_doic_startup:compare_live_ledger(
                        Directory, Release, Settings, <<"dra.example.net">>
                    )
                )
            end)
        end
    ),
    receive
        unexpected_inspection -> error(inspected_mismatched_ledger)
    after 100 -> ok
    end.

startup_ledger_comparison_never_initializes_missing_file_test() ->
    Parent = self(),
    with_authority(
        fun(Body) ->
            Parent ! unexpected_inspection,
            response(Body, length)
        end,
        fun(Settings) ->
            opendsc_config_test_support:with_fixture("/tmp", fun(#{config_state_dir := Directory}) ->
                ?assertMatch(
                    {error, #{reason := doic_sequence_missing}},
                    opendsc_doic_startup:compare_live_ledger(
                        Directory, code:lib_dir(opendsc), Settings, <<"dra.example.net">>
                    )
                ),
                ?assertEqual(
                    {error, enoent},
                    file:read_file_info(filename:join(Directory, "doic-sequence.etf"))
                )
            end)
        end
    ),
    receive
        unexpected_inspection -> error(inspected_missing_ledger)
    after 100 -> ok
    end.

reservation_commits_after_authority_response_test() ->
    Parent = self(),
    with_authority(
        fun(Body, Request) ->
            Parent ! {reserve_received, self(), Request},
            receive
                allow_reservation -> reservation_response(Body)
            after 1000 -> error(reservation_not_released)
            end
        end,
        fun(Settings) ->
            with_sequence_ledger(Settings, fun(Directory, Ledger, Store, Bytes) ->
                Caller = self(),
                OperationId = <<"abcdef0123456789abcdef0123456789">>,
                {Worker, Monitor} = spawn_monitor(fun() ->
                    Caller !
                        {reservation,
                            opendsc_doic_reservation:reserve(
                                Settings, Store, 16777251, OperationId
                            )}
                end),
                receive
                    {reserve_received, Server, Request} ->
                        [_, RequestBody] = binary:split(Request, <<"\r\n\r\n">>),
                        ?assertEqual(
                            OperationId, maps:get(<<"operation_id">>, json:decode(RequestBody))
                        ),
                        ?assertEqual(
                            {ok, Bytes},
                            file:read_file(
                                filename:join(Directory, "doic-sequence.etf")
                            )
                        ),
                        Server ! allow_reservation
                after 3000 -> error(reservation_not_seen)
                end,
                receive
                    {reservation, Result} ->
                        ?assertMatch({ok, 0, #{doic_ledger := #{generation := 2}}}, Result)
                after 3000 -> error(reservation_not_finished)
                end,
                receive
                    {'DOWN', Monitor, process, Worker, normal} -> ok
                after 3000 -> error(reservation_worker_not_finished)
                end,
                Owner = maps:get(owner, Ledger),
                ?assertMatch(
                    {ok, #{generation := 2, owner := Owner, marks := [_]}, _},
                    opendsc_config_store:open_doic_sequence(Directory, code:lib_dir(opendsc))
                )
            end)
        end
    ).

serialized_owner_reserves_distinct_sequences_test() ->
    ReserveResponse = fun(Body, Request) ->
        [_, RequestBody] = binary:split(Request, <<"\r\n\r\n">>),
        RequestDoc = json:decode(RequestBody),
        Generation = binary_to_integer(maps:get(<<"expected_generation">>, RequestDoc)) + 1,
        Sequence = maps:get(<<"sequence">>, RequestDoc),
        Document = json:decode(Body),
        Updated = Document#{
            <<"generation">> => integer_to_binary(Generation),
            <<"marks">> => [
                #{
                    <<"application_id">> => 16777251,
                    <<"report_type">> => <<"peer">>,
                    <<"sequence">> => Sequence
                }
            ]
        },
        response(iolist_to_binary(json:encode(Updated)), length)
    end,
    with_authority_responses(
        [
            fun(Body) -> response(Body, length) end,
            ReserveResponse,
            ReserveResponse
        ],
        fun(Settings) ->
            with_sequence_ledger(Settings, fun(Directory, _Ledger, _Store, _Bytes) ->
                {ok, Owner} = opendsc_doic_sequence_owner:start_link(
                    Directory, code:lib_dir(opendsc), Settings, <<"dra.example.net">>
                ),
                try
                    Status = iolist_to_binary(io_lib:format("~tp", [sys:get_status(Owner)])),
                    ?assertEqual(nomatch, binary:match(Status, <<"dra.example.net">>)),
                    ?assertEqual(nomatch, binary:match(Status, list_to_binary(Directory))),
                    Parent = self(),
                    lists:foreach(
                        fun(OperationId) ->
                            spawn(fun() ->
                                Parent !
                                    {sequence_result,
                                        opendsc_doic_sequence_owner:reserve(
                                            Owner, 16777251, OperationId
                                        )}
                            end)
                        end,
                        [
                            <<"abcdef0123456789abcdef0123456789">>,
                            <<"0123456789abcdef0123456789abcdef">>
                        ]
                    ),
                    Results = [
                        receive
                            {sequence_result, Result} -> Result
                        after 6000 -> error(sequence_result_timeout)
                        end
                     || _ <- [1, 2]
                    ],
                    ?assertEqual([{ok, 0}, {ok, 1}], lists:sort(Results)),
                    ?assertMatch(
                        {ok, #{generation := 3, marks := [#{sequence := 1}]}, _},
                        opendsc_config_store:open_doic_sequence(Directory, code:lib_dir(opendsc))
                    )
                after
                    ok = gen_server:stop(Owner)
                end
            end)
        end
    ).

serialized_owner_blocks_other_reservations_after_timeout_test() ->
    Slow = fun(Body) ->
        timer:sleep(800),
        reservation_response(Body)
    end,
    with_authority_responses(
        [
            fun(Body) -> response(Body, length) end,
            Slow,
            fun reservation_response/1
        ],
        fun(Settings0) ->
            Settings = Settings0#{
                doic_authority_connect_timeout_ms => 300,
                doic_authority_request_timeout_ms => 300
            },
            with_sequence_ledger(Settings, fun(Directory, _Ledger, _Store, _Bytes) ->
                {ok, Owner} = opendsc_doic_sequence_owner:start_link(
                    Directory, code:lib_dir(opendsc), Settings, <<"dra.example.net">>
                ),
                OperationId = <<"abcdef0123456789abcdef0123456789">>,
                try
                    ?assertEqual(
                        {error, {reservation_uncertain, authority_timeout}},
                        opendsc_doic_sequence_owner:reserve(Owner, 16777251, OperationId)
                    ),
                    ?assertEqual(
                        {error, reconciliation_required},
                        opendsc_doic_sequence_owner:reserve(
                            Owner, 16777251, <<"0123456789abcdef0123456789abcdef">>
                        )
                    ),
                    timer:sleep(550),
                    ?assertEqual(
                        {ok, 0},
                        opendsc_doic_sequence_owner:reserve(Owner, 16777251, OperationId)
                    )
                after
                    ok = gen_server:stop(Owner)
                end
            end)
        end
    ).

serialized_owner_stops_if_lock_stops_test() ->
    Previous = process_flag(trap_exit, true),
    try
        with_authority(fun(Body) -> response(Body, length) end, fun(Settings) ->
            with_sequence_ledger(Settings, fun(Directory, _Ledger, _Store, _Bytes) ->
                {ok, Owner} = opendsc_doic_sequence_owner:start_link(
                    Directory, code:lib_dir(opendsc), Settings, <<"dra.example.net">>
                ),
                Monitor = monitor(process, Owner),
                #{lock := Lock} = sys:get_state(Owner),
                ok = gen_server:stop(Lock),
                receive
                    {'DOWN', Monitor, process, Owner, {lock_lost, normal}} -> ok
                after 2000 -> error(sequence_owner_survived_lock_loss)
                end
            end)
        end)
    after
        process_flag(trap_exit, Previous)
    end.

serialized_owner_stops_if_lock_is_lost_during_reservation_test() ->
    Previous = process_flag(trap_exit, true),
    Parent = self(),
    ReserveResponse = fun(Body) ->
        Parent ! {reservation_started, self()},
        receive
            continue -> reservation_response(Body)
        after 3000 -> error(not_released)
        end
    end,
    try
        with_authority_responses([fun(Body) -> response(Body, length) end, ReserveResponse], fun(
            Settings
        ) ->
            with_sequence_ledger(Settings, fun(Directory, _Ledger, _Store, Bytes) ->
                {ok, Owner} = opendsc_doic_sequence_owner:start_link(
                    Directory, code:lib_dir(opendsc), Settings, <<"dra.example.net">>
                ),
                OwnerMonitor = monitor(process, Owner),
                #{lock := Lock} = sys:get_state(Owner),
                {Caller, CallerMonitor} = spawn_monitor(fun() ->
                    Parent !
                        {reservation_result,
                            opendsc_doic_sequence_owner:reserve(
                                Owner, 16777251, <<"abcdef0123456789abcdef0123456789">>
                            )}
                end),
                Server =
                    receive
                        {reservation_started, Server0} -> Server0
                    after 3000 -> error(reservation_not_started)
                    end,
                try
                    ok = gen_server:stop(Lock),
                    receive
                        {'DOWN', OwnerMonitor, process, Owner, {lock_lost, normal}} -> ok
                    after 2000 -> error(sequence_owner_survived_lock_loss)
                    end,
                    receive
                        {reservation_result, {error, {uncertain, _}}} -> ok
                    after 2000 -> error(caller_not_fenced)
                    end,
                    receive
                        {'DOWN', CallerMonitor, process, Caller, normal} -> ok
                    end,
                    ?assertEqual(
                        {ok, Bytes}, file:read_file(filename:join(Directory, "doic-sequence.etf"))
                    )
                after
                    Server ! continue,
                    case is_process_alive(Owner) of
                        true -> exit(Owner, kill);
                        false -> ok
                    end
                end
            end)
        end)
    after
        process_flag(trap_exit, Previous)
    end.

serialized_owner_fences_directory_replacement_during_reservation_test() ->
    Parent = self(),
    ReserveResponse = fun(Body) ->
        Parent ! {reservation_started, self()},
        receive
            continue -> reservation_response(Body)
        after 3000 -> error(not_released)
        end
    end,
    with_authority_responses([fun(Body) -> response(Body, length) end, ReserveResponse], fun(
        Settings
    ) ->
        with_sequence_ledger(Settings, fun(Directory, _Ledger, _Store, Bytes) ->
            {ok, Owner} = opendsc_doic_sequence_owner:start_link(
                Directory, code:lib_dir(opendsc), Settings, <<"dra.example.net">>
            ),
            Moved = Directory ++ "-moved",
            Path = filename:join(Directory, "doic-sequence.etf"),
            MovedPath = filename:join(Moved, "doic-sequence.etf"),
            try
                {Caller, Monitor} = spawn_monitor(fun() ->
                    Parent !
                        {reservation_result,
                            opendsc_doic_sequence_owner:reserve(
                                Owner, 16777251, <<"abcdef0123456789abcdef0123456789">>
                            )}
                end),
                Server =
                    receive
                        {reservation_started, Server0} -> Server0
                    after 3000 -> error(reservation_not_started)
                    end,
                ok = file:rename(Directory, Moved),
                try
                    ok = file:make_dir(Directory),
                    ok = file:change_mode(Directory, 8#700),
                    ok = file:write_file(Path, Bytes),
                    ok = file:change_mode(Path, 8#600),
                    Server ! continue,
                    receive
                        {reservation_result, {error, {uncertain, reservation_outcome}}} -> ok
                    after 3000 -> error(reservation_not_fenced)
                    end,
                    receive
                        {'DOWN', Monitor, process, Caller, normal} -> ok
                    end,
                    ?assertEqual({ok, Bytes}, file:read_file(Path)),
                    ?assertEqual({ok, Bytes}, file:read_file(MovedPath)),
                    ?assertEqual(
                        {error, reconciliation_required},
                        opendsc_doic_sequence_owner:reserve(
                            Owner, 16777251, <<"0123456789abcdef0123456789abcdef">>
                        )
                    )
                after
                    Server ! continue,
                    case file:delete(Path) of
                        ok -> ok;
                        {error, enoent} -> ok
                    end,
                    case file:del_dir(Directory) of
                        ok -> ok;
                        {error, enoent} -> ok
                    end,
                    ok = file:rename(Moved, Directory)
                end
            after
                ok = gen_server:stop(Owner)
            end
        end)
    end).

serialized_owner_blocks_if_reservation_caller_dies_test() ->
    Parent = self(),
    ReserveResponse = fun(Body) ->
        Parent ! {reservation_started, self()},
        receive
            continue -> reservation_response(Body)
        after 3000 -> error(not_released)
        end
    end,
    with_authority_responses([fun(Body) -> response(Body, length) end, ReserveResponse], fun(
        Settings
    ) ->
        with_sequence_ledger(Settings, fun(Directory, _Ledger, _Store, _Bytes) ->
            {ok, Owner} = opendsc_doic_sequence_owner:start_link(
                Directory, code:lib_dir(opendsc), Settings, <<"dra.example.net">>
            ),
            try
                {Caller, Monitor} = spawn_monitor(fun() ->
                    opendsc_doic_sequence_owner:reserve(
                        Owner, 16777251, <<"abcdef0123456789abcdef0123456789">>
                    )
                end),
                Server =
                    receive
                        {reservation_started, Server0} -> Server0
                    after 3000 -> error(reservation_not_started)
                    end,
                exit(Caller, kill),
                receive
                    {'DOWN', Monitor, process, Caller, killed} -> ok
                end,
                Server ! continue,
                ?assertEqual(
                    {error, reconciliation_required},
                    opendsc_doic_sequence_owner:reserve(
                        Owner, 16777251, <<"0123456789abcdef0123456789abcdef">>
                    )
                )
            after
                ok = gen_server:stop(Owner)
            end
        end)
    end).

serialized_owner_blocks_after_uncertain_local_commit_test() ->
    with_authority_responses(
        [
            fun(Body) -> response(Body, length) end,
            fun reservation_response/1
        ],
        fun(Settings) ->
            with_sequence_ledger(Settings, fun(Directory, _Ledger, _Store, _Bytes) ->
                {ok, Owner} = opendsc_doic_sequence_owner:start_link(
                    Directory, code:lib_dir(opendsc), Settings, <<"dra.example.net">>
                ),
                try
                    Hook = fun
                        ({doic_sequence, directory_sync}, 2) -> {return, {error, eio}};
                        (_, _) -> continue
                    end,
                    OperationId = <<"abcdef0123456789abcdef0123456789">>,
                    Result = opendsc_config_store:with_io_test_hook(Hook, fun() ->
                        opendsc_doic_sequence_owner:reserve(Owner, 16777251, OperationId)
                    end),
                    ?assertMatch({error, {local_commit_uncertain, _}}, Result),
                    ?assertEqual(
                        {error, reconciliation_required},
                        opendsc_doic_sequence_owner:reserve(Owner, 16777251, OperationId)
                    ),
                    ?assertMatch(
                        {ok, #{generation := 2}, _},
                        opendsc_config_store:open_doic_sequence(Directory, code:lib_dir(opendsc))
                    )
                after
                    ok = gen_server:stop(Owner)
                end
            end)
        end
    ).

reservation_rejects_bad_evidence_without_local_commit_test() ->
    with_authority(
        fun(Body) ->
            Document = json:decode(Body),
            Invalid = Document#{<<"generation">> => <<"3">>},
            response(iolist_to_binary(json:encode(Invalid)), length)
        end,
        fun(Settings) ->
            with_sequence_ledger(Settings, fun(Directory, _Ledger, Store, Bytes) ->
                ?assertMatch(
                    {error, {reservation_uncertain, _}},
                    opendsc_doic_reservation:reserve(
                        Settings, Store, 16777251, <<"abcdef0123456789abcdef0123456789">>
                    )
                ),
                ?assertEqual(
                    {ok, Bytes}, file:read_file(filename:join(Directory, "doic-sequence.etf"))
                )
            end)
        end
    ).

reservation_retries_uncertain_operation_without_changing_id_test() ->
    Parent = self(),
    Reply = fun(Delay) ->
        fun(Body, Request) ->
            [_, RequestBody] = binary:split(Request, <<"\r\n\r\n">>),
            Parent ! {reservation_request, json:decode(RequestBody)},
            timer:sleep(Delay),
            reservation_response(Body)
        end
    end,
    with_authority_responses([Reply(800), Reply(0)], fun(Settings) ->
        with_sequence_ledger(Settings, fun(Directory, _Ledger, Store, Bytes) ->
            OperationId = <<"abcdef0123456789abcdef0123456789">>,
            ?assertEqual(
                {error, {reservation_uncertain, authority_timeout}},
                opendsc_doic_reservation:reserve(
                    Settings#{
                        doic_authority_connect_timeout_ms => 300,
                        doic_authority_request_timeout_ms => 300
                    },
                    Store,
                    16777251,
                    OperationId
                )
            ),
            ?assertEqual(
                {ok, Bytes}, file:read_file(filename:join(Directory, "doic-sequence.etf"))
            ),
            ?assertMatch(
                {ok, 0, #{doic_ledger := #{generation := 2}}},
                opendsc_doic_reservation:reserve(Settings, Store, 16777251, OperationId)
            )
        end)
    end),
    First =
        receive
            {reservation_request, FirstRequest} -> FirstRequest
        after 1000 -> error(first_reservation_not_seen)
        end,
    Second =
        receive
            {reservation_request, SecondRequest} -> SecondRequest
        after 1000 -> error(second_reservation_not_seen)
        end,
    ?assertEqual(maps:remove(<<"nonce">>, First), maps:remove(<<"nonce">>, Second)),
    ?assertNotEqual(maps:get(<<"nonce">>, First), maps:get(<<"nonce">>, Second)).

reservation_marks_failed_local_commit_as_uncertain_test() ->
    with_authority(fun reservation_response/1, fun(Settings) ->
        with_sequence_ledger(Settings, fun(Directory, _Ledger, Store, _Bytes) ->
            Hook = fun
                ({doic_sequence, directory_sync}, 2) -> {return, {error, eio}};
                (_, _) -> continue
            end,
            Result = opendsc_config_store:with_io_test_hook(Hook, fun() ->
                opendsc_doic_reservation:reserve(
                    Settings, Store, 16777251, <<"abcdef0123456789abcdef0123456789">>
                )
            end),
            ?assertMatch({error, {local_commit_uncertain, _}}, Result),
            ?assertMatch(
                {ok, #{generation := 2, marks := [_]}, _},
                opendsc_config_store:open_doic_sequence(Directory, code:lib_dir(opendsc))
            )
        end)
    end).

reservation_rejects_exhaustion_and_invalid_operation_before_network_test() ->
    Ledger = #{
        format_version => 1,
        identity => <<"dra.example.net">>,
        generation => 1,
        owner => binary:copy(<<"0">>, 64),
        marks => []
    },
    Store = #{
        doic_ledger => Ledger,
        doic_sequence => unused,
        doic_sequence_identity => unused,
        state_identity => unused,
        release_root => unused
    },
    OperationId = <<"abcdef0123456789abcdef0123456789">>,
    ?assertEqual(
        {error, invalid_request},
        opendsc_doic_reservation:reserve(#{}, Store, 16777251, <<"bad">>)
    ),
    ?assertEqual(
        {error, generation_exhausted},
        opendsc_doic_reservation:reserve(
            #{},
            Store#{doic_ledger := Ledger#{generation := 16#FFFFFFFFFFFFFFFF}},
            16777251,
            OperationId
        )
    ),
    Exhausted = Ledger#{
        marks := [
            #{application_id => 16777251, report_type => peer, sequence => 16#FFFFFFFFFFFFFFFF}
        ]
    },
    ?assertEqual(
        {error, sequence_exhausted},
        opendsc_doic_reservation:reserve(
            #{}, Store#{doic_ledger := Exhausted}, 16777251, OperationId
        )
    ).

with_sequence_ledger(Settings, Fun) ->
    opendsc_config_test_support:with_fixture("/tmp", fun(#{config_state_dir := Directory}) ->
        Ledger = #{
            format_version => 1,
            identity => <<"dra.example.net">>,
            generation => 1,
            owner => writer(Settings),
            marks => []
        },
        {ok, Bytes} = opendsc_doic_sequence_store:encode_ledger(Ledger),
        Path = filename:join(Directory, "doic-sequence.etf"),
        ok = file:write_file(Path, Bytes),
        ok = file:change_mode(Path, 8#600),
        {ok, Ledger, Store} = opendsc_config_store:open_doic_sequence(
            Directory, code:lib_dir(opendsc)
        ),
        Fun(Directory, Ledger, Store, Bytes)
    end).

reservation_response(Body) ->
    Document = json:decode(Body),
    Updated = Document#{
        <<"generation">> => <<"2">>,
        <<"marks">> => [
            #{
                <<"application_id">> => 16777251,
                <<"report_type">> => <<"peer">>,
                <<"sequence">> => <<"0">>
            }
        ]
    },
    response(iolist_to_binary(json:encode(Updated)), length).

chunked_response_test() ->
    with_authority(fun(Body) -> response(Body, chunked) end, fun(Settings) ->
        ?assertEqual(
            {ok, #{generation => 1, owner => writer(Settings), marks => []}},
            inspect(Settings)
        )
    end).

multiple_chunks_with_trailer_test() ->
    with_authority(
        fun(Body) ->
            Half = byte_size(Body) div 2,
            <<First:Half/binary, Second/binary>> = Body,
            [
                <<"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n",
                    "Transfer-Encoding: chunked\r\n\r\n">>,
                integer_to_binary(byte_size(First), 16),
                <<"\r\n">>,
                First,
                <<"\r\n">>,
                integer_to_binary(byte_size(Second), 16),
                <<"\r\n">>,
                Second,
                <<"\r\n0\r\nX-Trace: ok\r\n\r\n">>
            ]
        end,
        fun(Settings) -> ?assertMatch({ok, #{generation := 1}}, inspect(Settings)) end
    ).

invalid_chunk_extensions_are_rejected_test() ->
    lists:foreach(
        fun(Extension) ->
            with_authority(
                fun(Body) ->
                    [
                        <<"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n",
                            "Transfer-Encoding: chunked\r\n\r\n">>,
                        integer_to_binary(byte_size(Body), 16),
                        Extension,
                        <<"\r\n">>,
                        Body,
                        <<"\r\n0\r\n\r\n">>
                    ]
                end,
                fun(Settings) ->
                    ?assertEqual({error, invalid_http_response}, inspect(Settings))
                end
            )
        end,
        [<<";">>, <<";=value">>, <<";name=">>, <<";name=\"unterminated">>]
    ).

valid_chunk_extensions_are_accepted_test() ->
    with_authority(
        fun(Body) ->
            [
                <<"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n",
                    "Transfer-Encoding: chunked\r\n\r\n">>,
                integer_to_binary(byte_size(Body), 16),
                <<" ; first = token ; second=\"escaped\\\"value\"\r\n">>,
                Body,
                <<"\r\n0\r\n\r\n">>
            ]
        end,
        fun(Settings) -> ?assertMatch({ok, #{generation := 1}}, inspect(Settings)) end
    ).

close_delimited_response_test() ->
    with_authority(fun(Body) -> response(Body, close) end, fun(Settings) ->
        ?assertEqual(
            {ok, #{generation => 1, owner => writer(Settings), marks => []}},
            inspect(Settings)
        )
    end).

wrong_nonce_is_rejected_test() ->
    with_authority(
        fun(Body) ->
            Document = json:decode(Body),
            <<First, Rest/binary>> = maps:get(<<"nonce">>, Document),
            Different =
                case First of
                    $0 -> $1;
                    _ -> $0
                end,
            Invalid = json:encode(Document#{<<"nonce">> => <<Different, Rest/binary>>}),
            response(iolist_to_binary(Invalid), length)
        end,
        fun(Settings) -> ?assertEqual({error, invalid_response}, inspect(Settings)) end
    ).

wrong_owner_is_rejected_test() ->
    with_authority(
        fun(Body) ->
            Document = json:decode(Body),
            Invalid = json:encode(Document#{<<"owner">> => <<"other-writer">>}),
            response(iolist_to_binary(Invalid), length)
        end,
        fun(Settings) -> ?assertEqual({error, invalid_response}, inspect(Settings)) end
    ).

wrong_expected_credential_is_rejected_test() ->
    Parent = self(),
    with_authority(
        fun(Body) ->
            Parent ! unexpected_authority_request,
            response(Body, length)
        end,
        fun(Settings) ->
            ?assertEqual(
                {error, writer_mismatch},
                opendsc_doic_authority:request(
                    Settings, <<"dra.example.net">>, inspect, #{}, binary:copy(<<"0">>, 64)
                )
            )
        end
    ),
    receive
        unexpected_authority_request -> error(request_sent_with_wrong_credential)
    after 100 -> ok
    end.

malformed_expected_credential_is_rejected_test() ->
    Parent = self(),
    with_authority(
        fun(Body) -> response(Body, length) end,
        fun(Settings) ->
            opendsc_doic_tls:with_material_test_hook(
                fun(before_load, _) -> Parent ! unexpected_material_load end,
                fun() ->
                    ?assertEqual(
                        {error, invalid_settings},
                        opendsc_doic_authority:request(
                            Settings, <<"dra.example.net">>, inspect, #{}, <<"not-a-fingerprint">>
                        )
                    )
                end
            )
        end
    ),
    receive
        unexpected_material_load -> error(loaded_material_for_invalid_writer)
    after 100 -> ok
    end.

wrong_content_type_is_rejected_test() ->
    with_authority(
        fun(Body) ->
            [
                <<"HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: ">>,
                integer_to_binary(byte_size(Body)),
                <<"\r\n\r\n">>,
                Body
            ]
        end,
        fun(Settings) -> ?assertEqual({error, invalid_http_response}, inspect(Settings)) end
    ).

invalid_header_octets_are_rejected_without_crashing_test() ->
    lists:foreach(
        fun(Header) ->
            with_authority(
                fun(_) ->
                    [
                        <<"HTTP/1.1 200 OK\r\n">>,
                        Header,
                        <<"\r\n\r\n">>
                    ]
                end,
                fun(Settings) ->
                    ?assertEqual({error, invalid_http_response}, inspect(Settings))
                end
            )
        end,
        [
            <<"Content-Type: ", 255, "\r\nContent-Length: 0">>,
            <<"Content-Type: application/json\r\nContent-Length: ", 255>>
        ]
    ).

unknown_header_obs_text_is_ignored_test() ->
    with_authority(
        fun(Body) ->
            [
                <<"HTTP/1.1 200 OK\r\nX-Trace: ", 255, "\r\n",
                    "Content-Type: application/json\r\nContent-Length: ">>,
                integer_to_binary(byte_size(Body)),
                <<"\r\n\r\n">>,
                Body
            ]
        end,
        fun(Settings) -> ?assertMatch({ok, #{generation := 1}}, inspect(Settings)) end
    ).

json_media_type_parameters_are_accepted_test() ->
    with_authority(
        fun(Body) ->
            [
                <<"HTTP/1.1 200 OK\r\n",
                    "Content-Type: application/json; charset = \"utf-8\"; profile=doic\r\n",
                    "Content-Length: ">>,
                integer_to_binary(byte_size(Body)),
                <<"\r\n\r\n">>,
                Body
            ]
        end,
        fun(Settings) -> ?assertMatch({ok, #{generation := 1}}, inspect(Settings)) end
    ).

non_utf8_response_is_rejected_test() ->
    with_authority(
        fun(Body) ->
            Owner = maps:get(<<"owner">>, json:decode(Body)),
            response(binary:replace(Body, Owner, <<255>>), length)
        end,
        fun(Settings) -> ?assertEqual({error, invalid_response}, inspect(Settings)) end
    ).

oversized_response_is_rejected_test() ->
    with_authority(
        fun(_) ->
            <<"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n",
                "Content-Length: 65537\r\n\r\n">>
        end,
        fun(Settings) -> ?assertEqual({error, invalid_http_response}, inspect(Settings)) end
    ).

maximum_response_size_is_accepted_test() ->
    with_authority(
        fun(Body) ->
            Padding = binary:copy(<<" ">>, 65536 - byte_size(Body)),
            response(<<Body/binary, Padding/binary>>, length)
        end,
        fun(Settings) -> ?assertMatch({ok, #{generation := 1}}, inspect(Settings)) end
    ).

oversized_close_delimited_response_is_rejected_test() ->
    with_authority(
        fun(Body) ->
            Padding = binary:copy(<<" ">>, 65537 - byte_size(Body)),
            response(<<Body/binary, Padding/binary>>, close)
        end,
        fun(Settings) -> ?assertEqual({error, invalid_http_response}, inspect(Settings)) end
    ).

oversized_chunk_is_rejected_test() ->
    with_authority(
        fun(_) ->
            <<"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n",
                "Transfer-Encoding: chunked\r\n\r\n10001\r\n">>
        end,
        fun(Settings) -> ?assertEqual({error, invalid_http_response}, inspect(Settings)) end
    ).

ambiguous_framing_is_rejected_test() ->
    with_authority(
        fun(_) ->
            <<"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n",
                "Content-Length: 1\r\nTransfer-Encoding: chunked\r\n\r\n">>
        end,
        fun(Settings) -> ?assertEqual({error, invalid_http_response}, inspect(Settings)) end
    ).

duplicate_length_is_rejected_test() ->
    with_authority(
        fun(_) ->
            <<"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n",
                "Content-Length: 1\r\nContent-Length: 1\r\n\r\nx">>
        end,
        fun(Settings) -> ?assertEqual({error, invalid_http_response}, inspect(Settings)) end
    ).

leading_zero_content_length_is_accepted_test() ->
    with_authority(
        fun(Body) ->
            [
                <<"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 000000">>,
                integer_to_binary(byte_size(Body)),
                <<"\r\n\r\n">>,
                Body
            ]
        end,
        fun(Settings) -> ?assertMatch({ok, #{generation := 1}}, inspect(Settings)) end
    ).

request_timeout_is_bounded_test() ->
    with_authority(
        fun(Body) ->
            timer:sleep(300),
            response(Body, length)
        end,
        fun(Settings) ->
            Short = Settings#{
                doic_authority_connect_timeout_ms => 100,
                doic_authority_request_timeout_ms => 100
            },
            ?assertEqual({error, authority_timeout}, inspect(Short))
        end
    ).

handshake_timeout_is_bounded_test() ->
    {ok, Started} = application:ensure_all_started(ssl),
    try
        opendsc_tls_test_support:with_fixture("/tmp", fun(Fixture) ->
            {ok, Listener} = gen_tcp:listen(0, [binary, {active, false}, {ip, {127, 0, 0, 1}}]),
            {ok, {_, Port}} = inet:sockname(Listener),
            {Server, Monitor} = spawn_monitor(fun() ->
                {ok, Socket} = gen_tcp:accept(Listener, 5000),
                timer:sleep(300),
                gen_tcp:close(Socket)
            end),
            #{cacertfile := Ca, certfile := Cert, keyfile := Key} =
                opendsc_tls_test_support:write_files(Fixture, client),
            Settings = #{
                doic_authority_endpoint => iolist_to_binary(
                    io_lib:format("https://127.0.0.1:~B/authority", [Port])
                ),
                doic_authority_server_identity => <<"node.example.net">>,
                doic_authority_connect_timeout_ms => 100,
                doic_authority_request_timeout_ms => 100,
                doic_authority_ca_file => Ca,
                doic_authority_client_cert_file => Cert,
                doic_authority_client_key_file => Key
            },
            try
                Before = erlang:monotonic_time(millisecond),
                ?assertEqual({error, authority_timeout}, inspect(Settings)),
                ?assert(erlang:monotonic_time(millisecond) - Before < 1000)
            after
                ok = gen_tcp:close(Listener),
                receive
                    {'DOWN', Monitor, process, Server, _} -> ok
                after 2000 ->
                    exit(Server, kill),
                    receive
                        {'DOWN', Monitor, process, Server, _} -> ok
                    end
                end
            end
        end)
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

material_loading_obeys_request_deadline_test() ->
    with_authority(
        fun(Body) -> response(Body, length) end,
        fun(Settings) ->
            Owner = writer(Settings),
            Short = Settings#{
                doic_authority_connect_timeout_ms => 100,
                doic_authority_request_timeout_ms => 100
            },
            Parent = self(),
            Hook = fun(before_load, _) ->
                Parent ! {material_loading, self()},
                receive
                    release_material -> continue
                end
            end,
            opendsc_doic_tls:with_material_test_hook(Hook, fun() ->
                {Caller, Monitor} = spawn_monitor(fun() ->
                    Parent !
                        {authority_result, self(),
                            opendsc_doic_authority:request(
                                Short, <<"dra.example.net">>, inspect, #{}, Owner
                            )}
                end),
                Loader =
                    receive
                        {material_loading, Pid} -> Pid
                    after 1000 -> error(material_load_not_started)
                    end,
                try
                    receive
                        {authority_result, Caller, Result} ->
                            ?assertEqual({error, authority_timeout}, Result)
                    after 1000 -> error(material_load_exceeded_deadline)
                    end
                after
                    Loader ! release_material,
                    exit(Caller, kill),
                    receive
                        {'DOWN', Monitor, process, Caller, _} -> ok
                    end
                end
            end)
        end
    ).

caller_exit_stops_pending_authority_request_test() ->
    with_authority(
        fun(Body) -> response(Body, length) end,
        fun(Settings) ->
            Owner = writer(Settings),
            Parent = self(),
            Hook = fun(before_load, _) ->
                Parent ! {material_loading, self()},
                receive
                    release_material -> continue
                end
            end,
            opendsc_doic_tls:with_material_test_hook(Hook, fun() ->
                {Caller, CallerMonitor} = spawn_monitor(fun() ->
                    opendsc_doic_authority:request(
                        Settings, <<"dra.example.net">>, inspect, #{}, Owner
                    )
                end),
                Loader =
                    receive
                        {material_loading, Pid} -> Pid
                    after 1000 -> error(material_load_not_started)
                    end,
                LoaderMonitor = monitor(process, Loader),
                try
                    exit(Caller, kill),
                    receive
                        {'DOWN', CallerMonitor, process, Caller, killed} -> ok
                    after 1000 -> error(caller_not_stopped)
                    end,
                    receive
                        {'DOWN', LoaderMonitor, process, Loader, killed} -> ok
                    after 1000 -> error(authority_worker_not_stopped)
                    end
                after
                    Loader ! release_material,
                    exit(Caller, kill),
                    demonitor(CallerMonitor, [flush]),
                    demonitor(LoaderMonitor, [flush])
                end
            end)
        end
    ).

unexpected_worker_failure_is_explicit_test() ->
    with_authority(
        fun(Body) -> response(Body, length) end,
        fun(Settings) ->
            Owner = writer(Settings),
            Secret = <<"synthetic-authority-private-data">>,
            Previous = logger:get_primary_config(),
            ok = logger:set_primary_config(level, all),
            ok = logger:add_handler(opendsc_doic_authority_capture, opendsc_capture_handler, #{
                level => all, config => #{owner => self(), tag => authority_log}
            }),
            try
                opendsc_doic_tls:with_material_test_hook(
                    fun(before_load, _) -> error({synthetic_failure, Secret}) end,
                    fun() ->
                        ?assertEqual(
                            {error, authority_client_failed},
                            opendsc_doic_authority:request(
                                Settings, <<"dra.example.net">>, inspect, #{}, Owner
                            )
                        ),
                        receive
                            {authority_log, Bytes} ->
                                Event = json:decode(Bytes),
                                ?assertEqual(
                                    <<"diameter.integration.error">>, maps:get(<<"event">>, Event)
                                ),
                                ?assertEqual(nomatch, binary:match(Bytes, Secret))
                        after 1000 -> error(authority_failure_not_logged)
                        end
                    end
                )
            after
                ok = logger:remove_handler(opendsc_doic_authority_capture),
                ok = logger:set_primary_config(level, maps:get(level, Previous))
            end
        end
    ).

reservation_retry_keeps_operation_id_and_uses_fresh_nonce_test() ->
    Parent = self(),
    Params = #{
        expected_generation => 0,
        application_id => 16777251,
        sequence => 0,
        operation_id => <<"abcdef0123456789abcdef0123456789">>
    },
    Reserve = fun(Settings) ->
        opendsc_doic_authority:request(
            Settings, <<"dra.example.net">>, reserve, Params, writer(Settings)
        )
    end,
    Reply = fun(Delay) ->
        fun(Body, Request) ->
            [_, RequestBody] = binary:split(Request, <<"\r\n\r\n">>),
            RequestDoc = json:decode(RequestBody),
            Parent ! {reserve_request, RequestDoc},
            timer:sleep(Delay),
            Document = json:decode(Body),
            Encoded = json:encode(Document#{
                <<"marks">> => [
                    #{
                        <<"application_id">> => 16777251,
                        <<"report_type">> => <<"peer">>,
                        <<"sequence">> => <<"0">>
                    }
                ]
            }),
            response(iolist_to_binary(Encoded), length)
        end
    end,
    with_authority_responses([Reply(300), Reply(0)], fun(Settings) ->
        ?assertEqual(
            {error, authority_timeout},
            Reserve(Settings#{
                doic_authority_connect_timeout_ms => 100,
                doic_authority_request_timeout_ms => 100
            })
        ),
        ?assertMatch({ok, #{generation := 1, marks := [_]}}, Reserve(Settings))
    end),
    First =
        receive
            {reserve_request, FirstRequest} -> FirstRequest
        after 1000 -> error(first_reserve_not_seen)
        end,
    Second =
        receive
            {reserve_request, SecondRequest} -> SecondRequest
        after 1000 -> error(second_reserve_not_seen)
        end,
    ?assertEqual(maps:remove(<<"nonce">>, First), maps:remove(<<"nonce">>, Second)),
    ?assertNotEqual(maps:get(<<"nonce">>, First), maps:get(<<"nonce">>, Second)).

endpoint_query_is_sent_unchanged_test() ->
    Parent = self(),
    with_authority(
        fun(Body, Request) ->
            Parent ! {request_line, hd(binary:split(Request, <<"\r\n">>))},
            response(Body, length)
        end,
        fun(Settings) ->
            Endpoint = maps:get(doic_authority_endpoint, Settings),
            ?assertMatch(
                {ok, #{generation := 1}},
                inspect(Settings#{
                    doic_authority_endpoint => <<Endpoint/binary, "?v=1">>
                })
            ),
            receive
                {request_line, Line} ->
                    ?assertEqual(<<"POST /authority?v=1 HTTP/1.1">>, Line)
            after 1000 -> error(request_not_seen)
            end
        end
    ).

inspect(Settings) ->
    opendsc_doic_authority:request(Settings, <<"dra.example.net">>, inspect, #{}, writer(Settings)).

writer(Settings) ->
    {ok, Writer} = opendsc_doic_tls:writer_identity(Settings),
    Writer.

response(Body, length) ->
    [
        <<"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: ">>,
        integer_to_binary(byte_size(Body)),
        <<"\r\n\r\n">>,
        Body
    ];
response(Body, chunked) ->
    [
        <<"HTTP/1.1 200 OK\r\nContent-Type: application/json; charset=utf-8\r\n",
            "Transfer-Encoding: chunked\r\n\r\n">>,
        integer_to_binary(byte_size(Body), 16),
        <<";test=1\r\n">>,
        Body,
        <<"\r\n0\r\n\r\n">>
    ];
response(Body, close) ->
    [<<"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nConnection: close\r\n\r\n">>, Body].

with_authority(Response, Fun) ->
    with_authority_responses([Response], Fun).

with_authority_responses(Responses, Fun) ->
    {ok, Started} = application:ensure_all_started(ssl),
    try
        opendsc_tls_test_support:with_fixture("/tmp", fun(Fixture) ->
            {ok, Listener} = ssl:listen(0, [
                binary,
                {active, false},
                {ip, {127, 0, 0, 1}},
                {fail_if_no_peer_cert, true}
                | opendsc_tls_test_support:options(Fixture, server)
            ]),
            {ok, {_, Port}} = ssl:sockname(Listener),
            {Server, Monitor} = spawn_monitor(fun() ->
                lists:foreach(fun(Response) -> serve_once(Listener, Response) end, Responses)
            end),
            #{cacertfile := Ca, certfile := Cert, keyfile := Key} =
                opendsc_tls_test_support:write_files(Fixture, client),
            Settings = #{
                doic_authority_endpoint => iolist_to_binary(
                    io_lib:format("https://127.0.0.1:~B/authority", [Port])
                ),
                doic_authority_server_identity => <<"node.example.net">>,
                doic_authority_connect_timeout_ms => 3000,
                doic_authority_request_timeout_ms => 5000,
                doic_authority_ca_file => Ca,
                doic_authority_client_cert_file => Cert,
                doic_authority_client_key_file => Key
            },
            try
                Fun(Settings)
            after
                ok = ssl:close(Listener),
                receive
                    {'DOWN', Monitor, process, Server, _} -> ok
                after 6000 ->
                    exit(Server, kill),
                    receive
                        {'DOWN', Monitor, process, Server, _} -> ok
                    end
                end
            end
        end)
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

serve_once(Listener, Response) ->
    case ssl:transport_accept(Listener, 5000) of
        {ok, Transport} ->
            case ssl:handshake(Transport, 5000) of
                {ok, Socket} ->
                    serve_request(Socket, Response),
                    ssl:close(Socket);
                {error, _} ->
                    ok
            end;
        {error, _} ->
            ok
    end.

serve_request(Socket, Response) ->
    case ssl:recv(Socket, 0, 5000) of
        {ok, Request} ->
            [_, RequestBody] = binary:split(Request, <<"\r\n\r\n">>),
            Document = json:decode(RequestBody),
            {ok, Certificate} = ssl:peercert(Socket),
            Owner = binary:encode_hex(crypto:hash(sha256, Certificate), lowercase),
            Reply = json:encode(
                (maps:with(
                    [<<"version">>, <<"operation">>, <<"identity">>, <<"nonce">>], Document
                ))#{
                    <<"result">> => <<"ok">>,
                    <<"generation">> => <<"1">>,
                    <<"owner">> => Owner,
                    <<"marks">> => []
                }
            ),
            Data = iolist_to_binary(Reply),
            ReplyBytes =
                case erlang:fun_info(Response, arity) of
                    {arity, 1} -> Response(Data);
                    {arity, 2} -> Response(Data, Request)
                end,
            ssl:send(Socket, ReplyBytes);
        {error, _} ->
            ok
    end.
