-module(opendsc_capture_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").
-include_lib("kernel/include/file.hrl").

-export([
    suite/0,
    all/0,
    init_per_testcase/2,
    end_per_testcase/2,
    callback_handoff_preserves_live_packet/1,
    callback_uses_configured_dictionary/1,
    cx_capture_preserves_wire_and_protects_data/1,
    cx_unclassifiable_capture_fails_closed/1,
    cx_malformed_capture_fails_closed/1,
    sh_capture_protects_profile_and_identifiers/1,
    sh_unclassifiable_capture_fails_closed/1,
    sh_malformed_capture_fails_closed/1,
    concurrent_start_has_one_winner/1,
    expiry_and_quota_are_bounded/1,
    restart_and_deletion_failures_are_visible/1,
    storage_failure_does_not_change_live_packet/1,
    native_tcp_and_sctp_decode/1,
    native_tcp_multiple_messages_decode/1
]).

suite() -> [{timetrap, {seconds, 60}}].

all() ->
    [
        callback_handoff_preserves_live_packet,
        callback_uses_configured_dictionary,
        cx_capture_preserves_wire_and_protects_data,
        cx_unclassifiable_capture_fails_closed,
        cx_malformed_capture_fails_closed,
        sh_capture_protects_profile_and_identifiers,
        sh_unclassifiable_capture_fails_closed,
        sh_malformed_capture_fails_closed,
        concurrent_start_has_one_winner,
        expiry_and_quota_are_bounded,
        restart_and_deletion_failures_are_visible,
        storage_failure_does_not_change_live_packet,
        native_tcp_and_sctp_decode,
        native_tcp_multiple_messages_decode
    ].

init_per_testcase(_TestCase, Config) ->
    {ok, Started} = application:ensure_all_started(diameter),
    Directory = new_directory(),
    Options = options(Directory, #{}),
    {ok, Pid} = opendsc_capture:test_start_link(Options),
    unlink(Pid),
    [{directory, Directory}, {capture_options, Options}, {started_apps, Started} | Config].

end_per_testcase(_TestCase, Config) ->
    case whereis(opendsc_capture) of
        undefined ->
            ok;
        Pid ->
            unlink(Pid),
            exit(Pid, shutdown),
            await(fun() -> whereis(opendsc_capture) =:= undefined end, 1000)
    end,
    remove_directory(?config(directory, Config)),
    lists:foreach(fun application:stop/1, lists:reverse(?config(started_apps, Config))),
    ok.

callback_handoff_preserves_live_packet(Config) ->
    Directory = ?config(directory, Config),
    PeerId = <<"peer-tcp">>,
    proc_lib:set_label({opendsc_peer, PeerId}),
    {ok, Started} = opendsc_capture:start_capture(PeerId, <<"operator-a">>, masked, 10000),
    Packet = synthetic_ulr(),
    ?assertMatch(
        {ok, _}, opendsc_capture_redactor:redact(opendsc_s6a, Packet#diameter_packet.bin, masked)
    ),
    Caps = #diameter_caps{},
    Result =
        opendsc_diameter_cb:handle_answer(
            Packet, opendsc, Packet, {self(), Caps}, #{application_dictionary => opendsc_s6a}
        ),
    ?assertEqual(Packet, Result),
    ?assertMatch({ok, #{capture_id := _}}, opendsc_capture:status()),
    ?assertMatch(
        {ok, #{state := stopped}},
        opendsc_capture:stop_capture(maps:get(capture_id, Started), <<"operator-a">>, false)
    ),
    File = capture_file(Directory, maps:get(capture_id, Started)),
    {ok, Capture} = file:read_file(File),
    ?assert(byte_size(Capture) > byte_size(opendsc_capture_pcapng:header())),
    ?assertEqual(nomatch, binary:match(Capture, <<"001010123456789">>)),
    ?assertNotEqual(nomatch, binary:match(Capture, <<"capture-test-session">>)).

callback_uses_configured_dictionary(Config) ->
    Key = {opendsc, config},
    Previous = persistent_term:get(Key, undefined),
    persistent_term:put(Key, #{
        routing => #{application_modules => #{16777251 => #{dictionary => opendsc_s6a}}}
    }),
    try
        Directory = ?config(directory, Config),
        PeerId = <<"peer-tcp">>,
        proc_lib:set_label({opendsc_peer, PeerId}),
        {ok, Started} = opendsc_capture:start_capture(PeerId, <<"operator-a">>, masked, 10000),
        Packet = synthetic_ulr(),
        ?assertEqual(
            Packet,
            opendsc_diameter_cb:handle_answer(
                Packet, opendsc, Packet, {self(), #diameter_caps{}}, #{}
            )
        ),
        CaptureId = maps:get(capture_id, Started),
        ?assertMatch(
            {ok, #{state := stopped}},
            opendsc_capture:stop_capture(CaptureId, <<"operator-a">>, false)
        ),
        {ok, Capture} = file:read_file(capture_file(Directory, CaptureId)),
        ?assert(byte_size(Capture) > byte_size(opendsc_capture_pcapng:header())),
        ?assertEqual(nomatch, binary:match(Capture, <<"001010123456789">>))
    after
        case Previous of
            undefined -> persistent_term:erase(Key);
            _ -> persistent_term:put(Key, Previous)
        end
    end.

cx_capture_preserves_wire_and_protects_data(Config) ->
    Directory = ?config(directory, Config),
    PeerId = <<"peer-tcp">>,
    proc_lib:set_label({opendsc_peer, PeerId}),
    Packet = synthetic_cx_answer(),
    lists:foreach(
        fun(Mode) ->
            {ok, Started} = opendsc_capture:start_capture(PeerId, <<"operator-a">>, Mode, 10000),
            ?assertEqual(
                Packet,
                opendsc_diameter_cb:handle_answer(
                    Packet,
                    opendsc,
                    Packet,
                    {self(), #diameter_caps{}},
                    #{application_dictionary => ts29229_cx}
                )
            ),
            CaptureId = maps:get(capture_id, Started),
            ?assertMatch(
                {ok, #{state := stopped}},
                opendsc_capture:stop_capture(CaptureId, <<"operator-a">>, false)
            ),
            {ok, Capture} = file:read_file(capture_file(Directory, CaptureId)),
            ?assert(byte_size(Capture) > byte_size(opendsc_capture_pcapng:header())),
            lists:foreach(
                fun(Marker) -> ?assertEqual(nomatch, binary:match(Capture, Marker)) end,
                [<<"cx-session-marker">>, <<"cx-auth-secret">>, <<"cx-proxy-state">>]
            ),
            case Mode of
                masked ->
                    ?assertEqual(nomatch, binary:match(Capture, <<"cx-user-identity">>));
                unmasked_subscriber_ids ->
                    ?assertNotEqual(nomatch, binary:match(Capture, <<"cx-user-identity">>))
            end
        end,
        [masked, unmasked_subscriber_ids]
    ).

cx_unclassifiable_capture_fails_closed(Config) ->
    Directory = ?config(directory, Config),
    PeerId = <<"peer-tcp">>,
    proc_lib:set_label({opendsc_peer, PeerId}),
    {ok, Started} =
        opendsc_capture:start_capture(PeerId, <<"operator-a">>, unmasked_subscriber_ids, 10000),
    Packet = synthetic_cx_answer([cx_avp(99999, 10415, <<"unknown-sensitive-marker">>)]),
    ?assertEqual(
        Packet,
        opendsc_diameter_cb:handle_answer(
            Packet,
            opendsc,
            Packet,
            {self(), #diameter_caps{}},
            #{application_dictionary => ts29229_cx}
        )
    ),
    await(fun() -> opendsc_capture:status() =:= {ok, none} end, 1000),
    CaptureId = maps:get(capture_id, Started),
    ?assertMatch({ok, #{state := failed}}, safe_metadata_file(sidecar_file(Directory, CaptureId))),
    {ok, Capture} = file:read_file(capture_file(Directory, CaptureId)),
    ?assertEqual(nomatch, binary:match(Capture, <<"unknown-sensitive-marker">>)),
    ?assertEqual(nomatch, binary:match(Capture, <<"cx-auth-secret">>)).

cx_malformed_capture_fails_closed(Config) ->
    Directory = ?config(directory, Config),
    PeerId = <<"peer-tcp">>,
    proc_lib:set_label({opendsc_peer, PeerId}),
    {ok, Started} =
        opendsc_capture:start_capture(PeerId, <<"operator-a">>, unmasked_subscriber_ids, 10000),
    #diameter_packet{bin = Wire} = Packet = synthetic_cx_answer(),
    <<Version:8, _Length:24, Rest/binary>> = Wire,
    Malformed = <<Version:8, (byte_size(Wire) + 1):24, Rest/binary>>,
    MalformedPacket = Packet#diameter_packet{bin = Malformed},
    ?assertEqual(
        MalformedPacket,
        opendsc_diameter_cb:handle_answer(
            MalformedPacket,
            opendsc,
            MalformedPacket,
            {self(), #diameter_caps{}},
            #{application_dictionary => ts29229_cx}
        )
    ),
    await(fun() -> opendsc_capture:status() =:= {ok, none} end, 1000),
    CaptureId = maps:get(capture_id, Started),
    ?assertMatch({ok, #{state := failed}}, safe_metadata_file(sidecar_file(Directory, CaptureId))),
    {ok, Capture} = file:read_file(capture_file(Directory, CaptureId)),
    lists:foreach(
        fun(Marker) -> ?assertEqual(nomatch, binary:match(Capture, Marker)) end,
        [<<"cx-session-marker">>, <<"cx-user-identity">>, <<"cx-auth-secret">>]
    ).

sh_capture_protects_profile_and_identifiers(Config) ->
    Directory = ?config(directory, Config),
    PeerId = <<"peer-tcp">>,
    Identifiers = [
        {'Public-Identity', <<"sip:sh-capture-user@example.net">>},
        {'MSISDN', <<"sh-capture-msisdn">>},
        {'External-Identifier', <<"sh-capture-external@example.net">>}
    ],
    lists:foreach(
        fun(Mode) ->
            {ok, Started} = opendsc_capture:start_capture(PeerId, <<"operator-a">>, Mode, 10000),
            lists:foreach(
                fun({Name, Identifier}) ->
                    Wire = sh_notification(Name, Identifier, []),
                    ok = opendsc_capture:record(PeerId, opendsc_sh_r19, Wire, ingress)
                end,
                Identifiers
            ),
            CaptureId = maps:get(capture_id, Started),
            ?assertMatch(
                {ok, #{state := stopped}},
                opendsc_capture:stop_capture(CaptureId, <<"operator-a">>, false)
            ),
            {ok, Capture} = file:read_file(capture_file(Directory, CaptureId)),
            ?assert(byte_size(Capture) > byte_size(opendsc_capture_pcapng:header())),
            ?assertEqual(nomatch, binary:match(Capture, <<"sh-capture-profile">>)),
            lists:foreach(
                fun({_Name, Identifier}) ->
                    case Mode of
                        masked -> ?assertEqual(nomatch, binary:match(Capture, Identifier));
                        unmasked_subscriber_ids ->
                            ?assertNotEqual(nomatch, binary:match(Capture, Identifier))
                    end
                end,
                Identifiers
            )
        end,
        [masked, unmasked_subscriber_ids]
    ).

sh_unclassifiable_capture_fails_closed(Config) ->
    Directory = ?config(directory, Config),
    PeerId = <<"peer-tcp">>,
    {ok, Started} =
        opendsc_capture:start_capture(PeerId, <<"operator-a">>, unmasked_subscriber_ids, 10000),
    Unknown = #diameter_avp{code = 99999, vendor_id = 10415, data = <<"sh-unknown-secret">>},
    Wire = sh_notification('Public-Identity', <<"sip:sh-user@example.net">>, [Unknown]),
    ok = opendsc_capture:record(PeerId, opendsc_sh_r19, Wire, ingress),
    await(fun() -> opendsc_capture:status() =:= {ok, none} end, 1000),
    CaptureId = maps:get(capture_id, Started),
    ?assertMatch({ok, #{state := failed}}, safe_metadata_file(sidecar_file(Directory, CaptureId))),
    {ok, Capture} = file:read_file(capture_file(Directory, CaptureId)),
    ?assertEqual(nomatch, binary:match(Capture, <<"sh-unknown-secret">>)),
    ?assertEqual(nomatch, binary:match(Capture, <<"sh-capture-profile">>)).

sh_malformed_capture_fails_closed(Config) ->
    Directory = ?config(directory, Config),
    PeerId = <<"peer-tcp">>,
    lists:foreach(
        fun(Mode) ->
            {ok, Started} = opendsc_capture:start_capture(PeerId, <<"operator-a">>, Mode, 10000),
            Wire = sh_notification('Public-Identity', <<"sip:sh-user@example.net">>, []),
            <<Version:8, _Length:24, Rest/binary>> = Wire,
            Malformed = <<Version:8, (byte_size(Wire) + 1):24, Rest/binary>>,
            ok = opendsc_capture:record(PeerId, opendsc_sh_r19, Malformed, ingress),
            await(fun() -> opendsc_capture:status() =:= {ok, none} end, 1000),
            CaptureId = maps:get(capture_id, Started),
            ?assertMatch(
                {ok, #{state := failed}}, safe_metadata_file(sidecar_file(Directory, CaptureId))
            ),
            {ok, Capture} = file:read_file(capture_file(Directory, CaptureId)),
            ?assertEqual(nomatch, binary:match(Capture, <<"sh-capture-profile">>)),
            ?assertEqual(nomatch, binary:match(Capture, <<"sip:sh-user@example.net">>))
        end,
        [masked, unmasked_subscriber_ids]
    ).

sh_notification(Name, Identifier, Extra) ->
    Peer = #{
        identity => <<"hss.example.net">>,
        session_id => <<"sh-capture-session">>,
        public_identity => <<"sip:unused@example.net">>,
        profile => <<"sh-capture-profile">>
    },
    ['PNR' | Fields] = opendsc_sh_peer:request_message(Peer, 'PNR', <<"as.example.net">>),
    Message = ['PNR' | Fields#{'User-Identity' => #{Name => [Identifier]}}],
    #diameter_packet{bin = Bin} = diameter_codec:encode(opendsc_sh_r19, Message),
    case Extra of
        [] ->
            Bin;
        _ ->
            #diameter_packet{header = Header, avps = Avps} = diameter_codec:decode(
                opendsc_sh_r19, Bin
            ),
            #diameter_packet{bin = Extended} = diameter_codec:encode(
                opendsc_sh_r19, [Header | Avps ++ Extra]
            ),
            Extended
    end.

concurrent_start_has_one_winner(_Config) ->
    Parent = self(),
    Starts = [
        spawn(fun() ->
            Parent !
                {started,
                    opendsc_capture:start_capture(
                        <<"peer-tcp">>, Owner, masked, 10000
                    )}
        end)
     || Owner <- [<<"operator-a">>, <<"operator-b">>]
    ],
    Results = [
        receive
            {started, Result} -> Result
        after 1000 -> ct:fail(start_timeout)
        end
     || _ <- Starts
    ],
    ?assertEqual(1, length([ok || {ok, _} <- Results])),
    ?assertEqual(1, length([conflict || {error, conflict} <- Results])).

expiry_and_quota_are_bounded(Config) ->
    Directory = ?config(directory, Config),
    {ok, Started} = opendsc_capture:start_capture(<<"peer-tcp">>, <<"operator-a">>, masked, 20),
    await(fun() -> opendsc_capture:status() =:= {ok, none} end, 1000),
    CaptureId = maps:get(capture_id, Started),
    ?assert(filelib:is_file(capture_file(Directory, CaptureId))),
    {ok, Sidecar} = file:read_file(sidecar_file(Directory, CaptureId)),
    ?assertMatch({ok, #{state := stopped, retention_until_ms := _}}, safe_metadata(Sidecar)),
    ?assertEqual({error, not_found}, opendsc_capture:capture_info(CaptureId)),
    stop_capture_service(),
    Quota = byte_size(opendsc_capture_pcapng:header()) + 1024,
    {ok, Pid} = opendsc_capture:test_start_link(options(Directory, #{quota => Quota})),
    unlink(Pid),
    {ok, QuotaStarted} =
        opendsc_capture:start_capture(<<"peer-tcp">>, <<"operator-a">>, masked, 10000),
    proc_lib:set_label({opendsc_peer, <<"peer-tcp">>}),
    LargePacket = large_ulr(),
    Result =
        opendsc_diameter_cb:handle_answer(
            LargePacket,
            opendsc,
            LargePacket,
            {self(), #diameter_caps{}},
            #{application_dictionary => opendsc_s6a}
        ),
    ?assertEqual(LargePacket, Result),
    await(fun() -> opendsc_capture:status() =:= {ok, none} end, 1000),
    QuotaCaptureId = maps:get(capture_id, QuotaStarted),
    ?assertMatch(
        {ok, #{state := failed}},
        safe_metadata_file(sidecar_file(Directory, QuotaCaptureId))
    ),
    {ok, #file_info{size = Size}} = file:read_file_info(capture_file(Directory, QuotaCaptureId)),
    ?assert(Size =< Quota),
    ?assertEqual(
        {error, not_found},
        opendsc_capture:stop_capture(CaptureId, <<"operator-a">>, true)
    ).

restart_and_deletion_failures_are_visible(Config) ->
    Directory = ?config(directory, Config),
    Options = ?config(capture_options, Config),
    {ok, _Started} =
        opendsc_capture:start_capture(<<"peer-tcp">>, <<"operator-a">>, masked, 10000),
    stop_capture_service(),
    {ok, Restarted} = opendsc_capture:test_start_link(Options),
    unlink(Restarted),
    ?assertEqual([], directory_entries(Directory)),
    {ok, SecondStarted} =
        opendsc_capture:start_capture(<<"peer-tcp">>, <<"operator-a">>, masked, 10000),
    SecondCaptureId = maps:get(capture_id, SecondStarted),
    stop_capture_service(),
    {ok, FailedRestart} =
        opendsc_capture:test_start_link(
            options(Directory, #{test_failures => #{delete => true}})
        ),
    unlink(FailedRestart),
    ?assertEqual({error, unavailable}, opendsc_capture:status()),
    ?assert(filelib:is_file(capture_file(Directory, SecondCaptureId))).

storage_failure_does_not_change_live_packet(Config) ->
    Directory = ?config(directory, Config),
    stop_capture_service(),
    {ok, Pid} =
        opendsc_capture:test_start_link(
            options(Directory, #{test_failures => #{write => true}})
        ),
    unlink(Pid),
    {ok, Started} = opendsc_capture:start_capture(<<"peer-tcp">>, <<"operator-a">>, masked, 10000),
    PeerId = <<"peer-tcp">>,
    proc_lib:set_label({opendsc_peer, PeerId}),
    Packet = synthetic_ulr(),
    Result =
        opendsc_diameter_cb:handle_answer(
            Packet,
            opendsc,
            Packet,
            {self(), #diameter_caps{}},
            #{application_dictionary => opendsc_s6a}
        ),
    ?assertEqual(Packet, Result),
    await(fun() -> opendsc_capture:status() =:= {ok, none} end, 1000),
    ?assertMatch(
        {ok, #{state := failed}},
        safe_metadata_file(sidecar_file(Directory, maps:get(capture_id, Started)))
    ).

native_tcp_and_sctp_decode(Config) ->
    Directory = ?config(directory, Config),
    Tshark = os:find_executable("tshark"),
    case Tshark of
        false ->
            ct:fail(tshark_required_for_pcapng_acceptance);
        _ ->
            Packet = synthetic_ulr(),
            lists:foreach(
                fun({PeerId, Expected}) ->
                    {ok, Started} =
                        opendsc_capture:start_capture(
                            PeerId, <<"administrator">>, unmasked_subscriber_ids, 10000
                        ),
                    proc_lib:set_label({opendsc_peer, PeerId}),
                    Result =
                        opendsc_diameter_cb:handle_answer(
                            Packet,
                            opendsc,
                            Packet,
                            {self(), #diameter_caps{}},
                            #{application_dictionary => opendsc_s6a}
                        ),
                    ?assertEqual(Packet, Result),
                    CaptureId = maps:get(capture_id, Started),
                    ?assertMatch(
                        {ok, #{state := stopped}},
                        opendsc_capture:stop_capture(CaptureId, <<"administrator">>, true)
                    ),
                    File = capture_file(Directory, CaptureId),
                    {0, Output} = tshark(Tshark, File),
                    ?assertNotEqual(nomatch, binary:match(Output, Expected)),
                    ?assertNotEqual(nomatch, binary:match(Output, <<"diameter">>))
                end,
                [
                    {<<"peer-tcp">>, <<"tcp">>},
                    {<<"peer-sctp">>, <<"sctp">>}
                ]
            )
    end.

native_tcp_multiple_messages_decode(Config) ->
    Tshark =
        case os:find_executable("tshark") of
            false -> ct:fail(tshark_required_for_pcapng_acceptance);
            Executable -> Executable
        end,
    {ok, Started} =
        opendsc_capture:start_capture(<<"peer-tcp">>, <<"operator-a">>, masked, 10000),
    #diameter_packet{bin = Request} = synthetic_ulr(),
    Answer = synthetic_ula(),
    lists:foreach(
        fun({Direction, Wire}) ->
            ok = opendsc_capture:record(<<"peer-tcp">>, opendsc_s6a, Wire, Direction)
        end,
        [{ingress, Request}, {ingress, Request}, {egress, Answer}, {egress, Answer}]
    ),
    CaptureId = maps:get(capture_id, Started),
    ?assertMatch(
        {ok, #{state := stopped}},
        opendsc_capture:stop_capture(CaptureId, <<"operator-a">>, false)
    ),
    {0, Output} = tshark(Tshark, capture_file(?config(directory, Config), CaptureId)),
    ?assertEqual(4, length(binary:matches(Output, <<"diameter">>))).

synthetic_ulr() ->
    synthetic_ulr(<<"001010123456789">>).

synthetic_ula() ->
    #diameter_packet{bin = Wire, errors = []} =
        diameter_codec:encode(opendsc_s6a, [
            #diameter_header{
                version = 1,
                cmd_code = 316,
                application_id = 16777251,
                hop_by_hop_id = 1,
                end_to_end_id = 2,
                is_request = false,
                is_proxiable = true
            },
            avp(263, <<"capture-test-session">>),
            avp(277, <<1:32>>),
            avp(264, <<"hss.example.net">>),
            avp(296, <<"example.net">>),
            #diameter_avp{code = 268, data = <<2001:32>>, is_mandatory = false}
        ]),
    Wire.

large_ulr() ->
    synthetic_ulr(binary:copy(<<"x">>, 2048)).

synthetic_cx_answer() ->
    synthetic_cx_answer([]).

synthetic_cx_answer(Extra) ->
    Header = #diameter_header{
        version = 1,
        cmd_code = 303,
        application_id = 16777216,
        hop_by_hop_id = 1,
        end_to_end_id = 2,
        is_request = false,
        is_proxiable = true
    },
    Avps =
        [
            cx_avp(263, undefined, <<"cx-session-marker">>),
            cx_group(260, undefined, [
                cx_avp(266, undefined, <<10415:32>>),
                cx_avp(258, undefined, <<16777216:32>>)
            ]),
            cx_avp(277, undefined, <<1:32>>),
            cx_avp(264, undefined, <<"hss.example.net">>),
            cx_avp(296, undefined, <<"example.net">>),
            cx_avp(268, undefined, <<2001:32>>),
            cx_avp(1, undefined, <<"cx-user-identity">>),
            cx_group(612, 10415, [cx_avp(609, 10415, <<"cx-auth-secret">>)]),
            cx_group(284, undefined, [
                cx_avp(280, undefined, <<"proxy.example.net">>),
                cx_avp(33, undefined, <<"cx-proxy-state">>)
            ])
        ] ++ Extra,
    #diameter_packet{bin = Wire} = diameter_codec:encode(ts29229_cx, [Header | Avps]),
    #diameter_packet{errors = []} = Packet = diameter_codec:decode(ts29229_cx, Wire),
    Packet#diameter_packet{bin = Wire}.

cx_avp(Code, Vendor, Data) ->
    #diameter_avp{code = Code, vendor_id = Vendor, data = Data, is_mandatory = false}.

cx_group(Code, Vendor, Children) ->
    #diameter_avp{code = Code, vendor_id = Vendor, type = 'Grouped', data = Children}.

synthetic_ulr(UserName) ->
    #diameter_packet{bin = Wire, errors = []} =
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
            avp(263, <<"capture-test-session">>),
            avp(277, <<1:32>>),
            avp(264, <<"mme.example.net">>),
            avp(296, <<"example.net">>),
            avp(283, <<"example.net">>),
            avp(1, UserName),
            avp(1032, <<1004:32>>),
            avp(1405, <<1:32>>),
            avp(1407, <<1, 2, 3>>)
        ]),
    #diameter_packet{} = Decoded = diameter_codec:decode(opendsc_s6a, Wire),
    Decoded#diameter_packet{bin = Wire}.

avp(Code, Data) ->
    #diameter_avp{
        code = Code,
        vendor_id =
            case Code of
                1 -> undefined;
                263 -> undefined;
                264 -> undefined;
                277 -> undefined;
                283 -> undefined;
                296 -> undefined;
                _ -> 10415
            end,
        data = Data,
        is_mandatory = false
    }.

options(Directory, Overrides) ->
    maps:merge(
        #{
            directory => Directory,
            quota => 100_000,
            retention_ms => 10_000,
            peers => [
                #{id => <<"peer-tcp">>, enabled => true, transport => tcp},
                #{id => <<"peer-sctp">>, enabled => true, transport => sctp}
            ]
        },
        Overrides
    ).

capture_file(Directory, CaptureId) ->
    filename:join(Directory, binary_to_list(<<"capture-", CaptureId/binary, ".pcapng">>)).

sidecar_file(Directory, CaptureId) ->
    filename:join(Directory, binary_to_list(<<"capture-", CaptureId/binary, ".meta">>)).

safe_metadata_file(Path) ->
    {ok, Data} = file:read_file(Path),
    safe_metadata(Data).

safe_metadata(Data) ->
    try
        {ok, binary_to_term(Data, [safe])}
    catch
        error:_ -> error
    end.

tshark(Executable, File) ->
    Port = open_port(
        {spawn_executable, Executable},
        [
            binary,
            exit_status,
            use_stdio,
            stderr_to_stdout,
            {args, ["-r", File, "-T", "fields", "-e", "frame.protocols"]}
        ]
    ),
    tshark_result(Port, <<>>, erlang:monotonic_time(millisecond) + 5000).

tshark_result(Port, Accumulated, Deadline) ->
    Remaining = max(0, Deadline - erlang:monotonic_time(millisecond)),
    receive
        {Port, {data, Output}} ->
            tshark_result(Port, <<Accumulated/binary, Output/binary>>, Deadline);
        {Port, {exit_status, Status}} ->
            {Status, Accumulated}
    after Remaining ->
        port_close(Port),
        {timeout, Accumulated}
    end.

stop_capture_service() ->
    case whereis(opendsc_capture) of
        undefined ->
            ok;
        Pid ->
            unlink(Pid),
            exit(Pid, shutdown),
            await(fun() -> whereis(opendsc_capture) =:= undefined end, 1000)
    end.

await(Predicate, Timeout) ->
    Deadline = erlang:monotonic_time(millisecond) + Timeout,
    await_until(Predicate, Deadline).

await_until(Predicate, Deadline) ->
    case Predicate() of
        true ->
            ok;
        false ->
            case erlang:monotonic_time(millisecond) < Deadline of
                true ->
                    timer:sleep(5),
                    await_until(Predicate, Deadline);
                false ->
                    ct:fail(await_timeout)
            end
    end.

new_directory() ->
    Directory = filename:join(
        "/tmp",
        "opendsc-capture-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16)))
    ),
    ok = file:make_dir(Directory),
    ok = file:change_mode(Directory, 8#700),
    Directory.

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
