-module(opendsc_capture_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").
-include_lib("kernel/include/file.hrl").

owner_and_administrator_can_stop_the_single_active_capture_test() ->
    with_capture(
        #{quota => 100000},
        fun(Directory) ->
            {ok, Started} =
                opendsc_capture:start_capture(<<"peer-a">>, <<"operator-a">>, masked, 10000),
            CaptureId = maps:get(capture_id, Started),
            ?assertMatch(
                {error, conflict},
                opendsc_capture:start_capture(<<"peer-a">>, <<"operator-b">>, masked, 10000)
            ),
            ?assertEqual(
                {ok, #{
                    capture_id => CaptureId,
                    owner_id => <<"operator-a">>,
                    peer_id => <<"peer-a">>,
                    masking_mode => masked
                }},
                opendsc_capture:capture_info(CaptureId)
            ),
            CapturePath = filename:join(
                Directory, binary_to_list(<<"capture-", CaptureId/binary, ".pcapng">>)
            ),
            SidecarPath = filename:join(
                Directory, binary_to_list(<<"capture-", CaptureId/binary, ".meta">>)
            ),
            {ok, #file_info{mode = CaptureMode}} = file:read_file_info(CapturePath),
            {ok, #file_info{mode = SidecarMode}} = file:read_file_info(SidecarPath),
            ?assertEqual(8#600, CaptureMode band 8#777),
            ?assertEqual(8#600, SidecarMode band 8#777),
            ?assertMatch(
                {error, not_found}, opendsc_capture:stop_capture(CaptureId, <<"operator-b">>, false)
            ),
            ?assertMatch(
                {ok, #{state := stopped}},
                opendsc_capture:stop_capture(CaptureId, <<"administrator">>, true)
            ),
            {ok, Sidecar} = file:read_file(SidecarPath),
            ?assertMatch({ok, #{state := stopped}}, safe_metadata(Sidecar))
        end
    ).

expiry_stops_capture_and_applies_retention_deadline_test() ->
    with_capture(
        #{quota => 100000, retention_ms => 10000},
        fun(Directory) ->
            {ok, Started} =
                opendsc_capture:start_capture(<<"peer-a">>, <<"operator-a">>, masked, 20),
            CaptureId = maps:get(capture_id, Started),
            wait_until(fun() -> opendsc_capture:status() =:= {ok, none} end, 1000),
            SidecarPath = filename:join(
                Directory, binary_to_list(<<"capture-", CaptureId/binary, ".meta">>)
            ),
            {ok, Sidecar} = file:read_file(SidecarPath),
            {ok, #{state := stopped, retention_until_ms := Retention}} = safe_metadata(Sidecar),
            ?assert(is_integer(Retention)),
            ?assertMatch({error, not_found}, opendsc_capture:capture_info(CaptureId))
        end
    ).

retention_deletes_without_waiting_for_periodic_cleanup_test() ->
    with_capture(
        #{quota => 100000, retention_ms => 50},
        fun(Directory) ->
            {ok, Started} =
                opendsc_capture:start_capture(<<"peer-a">>, <<"operator-a">>, masked, 10000),
            CaptureId = maps:get(capture_id, Started),
            {ok, _} = opendsc_capture:stop_capture(CaptureId, <<"operator-a">>, false),
            wait_until(fun() -> directory_entries(Directory) =:= [] end, 2000)
        end
    ).

retention_deadline_is_restored_on_restart_test() ->
    Directory = new_directory(),
    Options = options(Directory, #{retention_ms => 300}),
    {ok, First} = opendsc_capture:test_start_link(Options),
    unlink(First),
    try
        {ok, Started} =
            opendsc_capture:start_capture(<<"peer-a">>, <<"operator-a">>, masked, 10000),
        {ok, _} = opendsc_capture:stop_capture(
            maps:get(capture_id, Started), <<"operator-a">>, false
        ),
        stop_server(First),
        wait_until(fun() -> whereis(opendsc_capture) =:= undefined end, 1000),
        {ok, Second} = opendsc_capture:test_start_link(Options),
        unlink(Second),
        try
            wait_until(fun() -> directory_entries(Directory) =:= [] end, 2000)
        after
            stop_server(Second),
            wait_until(fun() -> whereis(opendsc_capture) =:= undefined end, 1000)
        end
    after
        stop_server(First),
        remove_directory(Directory)
    end.

failed_file_deletion_keeps_metadata_for_retry_test() ->
    with_capture(
        #{quota => 100000, retention_ms => 50, test_failures => #{delete_file => true}},
        fun(Directory) ->
            {ok, Started} =
                opendsc_capture:start_capture(<<"peer-a">>, <<"operator-a">>, masked, 10000),
            CaptureId = maps:get(capture_id, Started),
            {ok, _} = opendsc_capture:stop_capture(CaptureId, <<"operator-a">>, false),
            wait_until(fun() -> opendsc_capture:status() =:= {error, unavailable} end, 2000),
            ?assertEqual(2, length(directory_entries(Directory))),
            sys:replace_state(opendsc_capture, fun(State) ->
                State#{test_failures := #{}}
            end),
            wait_until(fun() -> directory_entries(Directory) =:= [] end, 3000),
            ?assertEqual({ok, none}, opendsc_capture:status())
        end
    ).

periodic_cleanup_does_not_remove_active_capture_test() ->
    with_capture(
        #{quota => 100000},
        fun(Directory) ->
            {ok, Started} =
                opendsc_capture:start_capture(<<"peer-a">>, <<"operator-a">>, masked, 10000),
            whereis(opendsc_capture) ! cleanup,
            ?assertMatch({ok, #{capture_id := _}}, opendsc_capture:status()),
            ?assertEqual(2, length(directory_entries(Directory))),
            ?assertMatch(
                {ok, _},
                opendsc_capture:stop_capture(
                    maps:get(capture_id, Started), <<"operator-a">>, false
                )
            )
        end
    ).

quota_exhaustion_stops_without_writing_the_over_limit_record_test() ->
    with_diameter(fun() ->
        with_capture(
            #{quota => byte_size(necto_diameter_capture_pcapng:header()) + 1024},
            fun(Directory) ->
                {ok, Started} =
                    opendsc_capture:start_capture(<<"peer-a">>, <<"operator-a">>, masked, 10000),
                CaptureId = maps:get(capture_id, Started),
                ok = opendsc_capture:record(<<"peer-a">>, opendsc_s6a, large_ulr(), ingress),
                wait_until(fun() -> opendsc_capture:status() =:= {ok, none} end, 1000),
                CapturePath = filename:join(
                    Directory, binary_to_list(<<"capture-", CaptureId/binary, ".pcapng">>)
                ),
                {ok, #file_info{size = Size}} = file:read_file_info(CapturePath),
                ?assert(Size =< byte_size(necto_diameter_capture_pcapng:header()) + 1024),
                {ok, Sidecar} = file:read_file(
                    filename:join(
                        Directory, binary_to_list(<<"capture-", CaptureId/binary, ".meta">>)
                    )
                ),
                ?assertMatch({ok, #{state := failed}}, safe_metadata(Sidecar))
            end
        )
    end).

restart_removes_incomplete_capture_and_keeps_deletion_failure_visible_test() ->
    Directory = new_directory(),
    Options = options(Directory, #{quota => 100000}),
    {ok, First} = opendsc_capture:test_start_link(Options),
    unlink(First),
    {ok, Started} = opendsc_capture:start_capture(<<"peer-a">>, <<"operator-a">>, masked, 10000),
    CaptureId = maps:get(capture_id, Started),
    ?assert(
        filelib:is_file(
            filename:join(Directory, binary_to_list(<<"capture-", CaptureId/binary, ".pcapng">>))
        )
    ),
    stop_server(First),
    wait_until(fun() -> whereis(opendsc_capture) =:= undefined end, 1000),
    {ok, Second} = opendsc_capture:test_start_link(Options),
    unlink(Second),
    ?assertEqual([], directory_entries(Directory)),
    {ok, _} = opendsc_capture:start_capture(<<"peer-a">>, <<"operator-a">>, masked, 10000),
    stop_server(Second),
    wait_until(fun() -> whereis(opendsc_capture) =:= undefined end, 1000),
    {ok, Third} =
        opendsc_capture:test_start_link(
            options(Directory, #{quota => 100000, test_failures => #{delete => true}})
        ),
    unlink(Third),
    ?assertEqual({error, unavailable}, opendsc_capture:status()),
    ?assertEqual(2, length(directory_entries(Directory))),
    stop_server(Third),
    remove_directory(Directory).

service_owned_directory_does_not_depend_on_working_directory_owner_test() ->
    {ok, #file_info{uid = ServiceUid}} = file:read_file_info("/proc/self"),
    {ok, #file_info{uid = RootUid}} = file:read_file_info("/"),
    case ServiceUid =/= RootUid of
        true ->
            Directory = new_directory(),
            {ok, OriginalCwd} = file:get_cwd(),
            try
                ok = file:set_cwd("/"),
                {ok, Pid} = opendsc_capture:test_start_link(options(Directory, #{})),
                unlink(Pid),
                try
                    ?assertEqual({ok, none}, opendsc_capture:status()),
                    ?assertMatch(
                        {ok, _},
                        opendsc_capture:start_capture(
                            <<"peer-a">>, <<"operator-a">>, masked, 10000
                        )
                    )
                after
                    stop_server(Pid),
                    wait_until(fun() -> whereis(opendsc_capture) =:= undefined end, 1000)
                end
            after
                ok = file:set_cwd(OriginalCwd),
                remove_directory(Directory)
            end;
        false ->
            ok
    end.

foreign_owned_directory_is_rejected_test() ->
    {ok, #file_info{uid = ServiceUid}} = file:read_file_info("/proc/self"),
    {ok, #file_info{uid = TempUid}} = file:read_file_info("/tmp"),
    case ServiceUid =/= TempUid of
        true ->
            {ok, Pid} = opendsc_capture:test_start_link(options("/tmp", #{})),
            unlink(Pid),
            try
                ?assertEqual({error, unavailable}, opendsc_capture:status())
            after
                stop_server(Pid),
                wait_until(fun() -> whereis(opendsc_capture) =:= undefined end, 1000)
            end;
        false ->
            ok
    end.

large_ulr() ->
    #diameter_packet{bin = Packet, errors = []} =
        diameter_codec:encode(opendsc_s6a, [
            #diameter_header{
                version = 1,
                cmd_code = 316,
                application_id = 16777251,
                hop_by_hop_id = 1,
                end_to_end_id = 2,
                is_request = true,
                is_proxiable = true
            },
            #diameter_avp{
                code = 263,
                data = <<"capture-test">>,
                is_mandatory = true
            },
            #diameter_avp{
                code = 1,
                data = binary:copy(<<"x">>, 2048),
                is_mandatory = false
            }
        ]),
    Packet.

safe_metadata(Data) ->
    try
        {ok, binary_to_term(Data, [safe])}
    catch
        error:_ -> error
    end.

with_capture(Overrides, Fun) ->
    Directory = new_directory(),
    {ok, Pid} = opendsc_capture:test_start_link(options(Directory, Overrides)),
    unlink(Pid),
    try
        Fun(Directory)
    after
        stop_server(Pid),
        wait_until(fun() -> whereis(opendsc_capture) =:= undefined end, 1000),
        remove_directory(Directory)
    end.

options(Directory, Overrides) ->
    maps:merge(
        #{
            directory => Directory,
            quota => 100000,
            retention_ms => 10000,
            peers => [#{id => <<"peer-a">>, enabled => true, transport => tcp}]
        },
        Overrides
    ).

new_directory() ->
    Base =
        case os:getenv("TMPDIR") of
            false -> "/tmp";
            Path -> Path
        end,
    Directory = filename:join(
        Base, "opendsc-capture-" ++ binary_to_list(hex(crypto:strong_rand_bytes(8)))
    ),
    ok = file:make_dir(Directory),
    ok = file:change_mode(Directory, 8#700),
    Directory.

hex(Binary) ->
    <<<<(hex_digit(Byte bsr 4)), (hex_digit(Byte band 15))>> || <<Byte>> <= Binary>>.

hex_digit(N) when N < 10 -> $0 + N;
hex_digit(N) -> $a + N - 10.

directory_entries(Directory) ->
    {ok, Entries} = file:list_dir(Directory),
    Entries.

remove_directory(Directory) ->
    lists:foreach(
        fun(Name) -> _ = file:delete(filename:join(Directory, Name)) end,
        directory_entries(Directory)
    ),
    _ = file:del_dir(Directory),
    ok.

stop_server(Pid) ->
    case is_process_alive(Pid) of
        true -> exit(Pid, shutdown);
        false -> ok
    end.

wait_until(Predicate, Timeout) ->
    Deadline = erlang:monotonic_time(millisecond) + Timeout,
    wait_until_loop(Predicate, Deadline).

wait_until_loop(Predicate, Deadline) ->
    case Predicate() of
        true ->
            ok;
        false ->
            case erlang:monotonic_time(millisecond) < Deadline of
                true ->
                    timer:sleep(5),
                    wait_until_loop(Predicate, Deadline);
                false ->
                    ?assert(false)
            end
    end.

with_diameter(Fun) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Fun()
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.
