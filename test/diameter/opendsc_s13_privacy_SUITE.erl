-module(opendsc_s13_privacy_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").
-include_lib("opentelemetry/include/otel_span.hrl").

-export([
    all/0,
    init_per_suite/1,
    end_per_suite/1,
    init_per_testcase/2,
    end_per_testcase/2,
    s13_capture_masks_both_modes/1,
    malformed_meid_is_not_persisted/1,
    s13_diagnostic_artifacts_exclude_markers/1
]).

all() ->
    [
        s13_capture_masks_both_modes,
        malformed_meid_is_not_persisted,
        s13_diagnostic_artifacts_exclude_markers
    ].

init_per_suite(Config) ->
    opendsc_s13_SUITE:init_per_suite(Config).

end_per_suite(Config) ->
    opendsc_s13_SUITE:end_per_suite(Config).

init_per_testcase(s13_capture_masks_both_modes, Config) ->
    RuntimeConfig = opendsc_s13_SUITE:init_per_testcase(mme_relay, Config),
    {ok, Directory} = application:get_env(opendsc, capture_directory),
    [{runtime_testcase, mme_relay}, {directory, Directory} | RuntimeConfig];
init_per_testcase(_TestCase, Config) ->
    {ok, Started} = application:ensure_all_started(diameter),
    Directory = new_directory(),
    {ok, Pid} = opendsc_capture:test_start_link(#{
        directory => Directory,
        quota => 100_000,
        retention_ms => 10_000,
        peers => [#{id => <<"peer-tcp">>, enabled => true, transport => tcp}]
    }),
    unlink(Pid),
    [{directory, Directory}, {started_apps, Started} | Config].

end_per_testcase(_TestCase, Config) ->
    case proplists:get_value(runtime_testcase, Config) of
        mme_relay ->
            opendsc_s13_SUITE:end_per_testcase(mme_relay, Config);
        undefined ->
            case whereis(opendsc_capture) of
                undefined ->
                    ok;
                Pid ->
                    unlink(Pid),
                    exit(Pid, shutdown),
                    await(fun() -> whereis(opendsc_capture) =:= undefined end, 1000)
            end,
            remove_directory(?config(directory, Config)),
            lists:foreach(
                fun application:stop/1, lists:reverse(?config(started_apps, Config))
            ),
            Config
    end.

s13_capture_masks_both_modes(Config) ->
    PeerId = <<"mme">>,
    OwnerPid = callback_owner(PeerId),
    Markers = [
        <<"f18-capture-imei-marker">>,
        <<"f18-capture-svn-marker">>,
        <<"f18-capture-user-marker">>
    ],
    Packet = ecr_packet(Markers),
    lists:foreach(
        fun({Mode, Owner, IsAdministrator}) ->
            {ok, Started} = opendsc_capture:start_capture(PeerId, Owner, Mode, 10_000),
            Result = opendsc_diameter_cb:handle_answer(
                Packet,
                opendsc,
                Packet,
                {OwnerPid, #diameter_caps{}},
                #{application_dictionary => opendsc_s13_r19}
            ),
            ?assertEqual(Packet, Result),
            CaptureId = maps:get(capture_id, Started),
            ?assertMatch(
                {ok, #{state := stopped}},
                opendsc_capture:stop_capture(CaptureId, Owner, IsAdministrator)
            ),
            {ok, Capture} = file:read_file(capture_file(?config(directory, Config), CaptureId)),
            ?assert(byte_size(Capture) > byte_size(necto_diameter_capture_pcapng:header())),
            lists:foreach(
                fun(Marker) -> ?assertEqual(nomatch, binary:match(Capture, Marker)) end,
                Markers
            )
        end,
        [
            {masked, <<"operator-a">>, false},
            {unmasked_subscriber_ids, <<"administrator">>, true}
        ]
    ).

malformed_meid_is_not_persisted(Config) ->
    PeerId = <<"peer-tcp">>,
    Marker = <<"f18-capture-malformed-meid-marker">>,
    Wire = ecr_with_meid(Marker),
    lists:foreach(
        fun({Mode, Owner, IsAdministrator}) ->
            {ok, Started} = opendsc_capture:start_capture(PeerId, Owner, Mode, 10_000),
            ok = opendsc_capture:record(PeerId, opendsc_s13_r19, Wire, ingress),
            timer:sleep(100),
            CaptureId = maps:get(capture_id, Started),
            case opendsc_capture:status() of
                {ok, none} ->
                    ok;
                {ok, _Active} ->
                    ?assertMatch(
                        {ok, #{state := stopped}},
                        opendsc_capture:stop_capture(CaptureId, Owner, IsAdministrator)
                    )
            end,
            {ok, Capture} = file:read_file(capture_file(?config(directory, Config), CaptureId)),
            ?assertEqual(nomatch, binary:match(Capture, Marker))
        end,
        [
            {masked, <<"operator-a">>, false},
            {unmasked_subscriber_ids, <<"administrator">>, true}
        ]
    ).

s13_diagnostic_artifacts_exclude_markers(_Config) ->
    ok = necto_trace:test_start_provider(),
    with_exporter(fun() ->
        with_log_capture(fun() ->
            Marker = <<"f18-diagnostic-artifact-marker">>,
            lists:foreach(
                fun(_Mode) ->
                    discard_exported_spans(),
                    necto_trace:with_span(
                        <<"opendsc.request">>,
                        #{
                            <<"application">> => s13,
                            <<"command">> => ecr,
                            <<"imei">> => Marker
                        },
                        fun(_Span) ->
                            necto_core_log:emit(<<"diameter.request.invalid">>, #{
                                application_id => 16777252,
                                command_code => 324,
                                result_code => 5005,
                                imei => Marker,
                                payload => Marker
                            })
                        end
                    ),
                    ok = otel_tracer_provider:force_flush(opendsc_trace_provider),
                    Span = receive_exported_span(),
                    ?assertEqual(
                        nomatch, binary:match(term_to_binary(Span#span.attributes), Marker)
                    ),
                    Log = receive_privacy_log(),
                    ?assertEqual(nomatch, binary:match(Log, Marker)),
                    Dimensions = necto_metrics:normalize_dimensions(
                        #{
                            peer_id => <<"mme">>,
                            application => <<"s13">>,
                            command => <<"ecr">>,
                            imei => Marker
                        },
                        #{
                            peer_ids => [<<"mme">>],
                            applications => [<<"s13">>],
                            commands => [<<"ecr">>]
                        }
                    ),
                    ?assertEqual(
                        nomatch,
                        binary:match(term_to_binary(Dimensions), Marker)
                    )
                end,
                [masked, unmasked_subscriber_ids]
            )
        end)
    end).

ecr_packet([Imei, SoftwareVersion, UserName]) ->
    Request = [
        'ECR'
        | #{
            'Session-Id' => <<"mme.example.net;s13;capture">>,
            'Auth-Session-State' => 1,
            'Origin-Host' => <<"mme.example.net">>,
            'Origin-Realm' => <<"example.net">>,
            'Destination-Realm' => <<"eir.example.net">>,
            'User-Name' => UserName,
            'Terminal-Information' => #{
                'IMEI' => Imei,
                'Software-Version' => SoftwareVersion
            }
        }
    ],
    #diameter_packet{bin = Wire, errors = []} = diameter_codec:encode(opendsc_s13_r19, Request),
    Packet = diameter_codec:decode(opendsc_s13_r19, Wire),
    Packet#diameter_packet{bin = Wire}.

ecr_with_meid(Meid) ->
    Header = #diameter_header{
        version = 1,
        cmd_code = 324,
        application_id = 16777252,
        hop_by_hop_id = 1,
        end_to_end_id = 2,
        is_request = true,
        is_proxiable = true
    },
    Avps = [
        #diameter_avp{code = 263, data = <<"mme.example.net;s13;malformed">>},
        #diameter_avp{code = 277, data = <<1:32>>},
        #diameter_avp{code = 264, data = <<"mme.example.net">>},
        #diameter_avp{code = 296, data = <<"example.net">>},
        #diameter_avp{code = 283, data = <<"eir.example.net">>},
        #diameter_avp{
            code = 1401,
            vendor_id = 10415,
            type = 'Grouped',
            data = [
                #diameter_avp{code = 1402, vendor_id = 10415, data = <<"49000000000001">>},
                #diameter_avp{code = 1471, vendor_id = 10415, data = Meid}
            ]
        }
    ],
    #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_s13_r19, [Header | Avps]),
    Wire.

new_directory() ->
    Directory = filename:join(
        "/tmp",
        "opendsc-s13-privacy-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16)))
    ),
    ok = file:make_dir(Directory),
    ok = file:change_mode(Directory, 8#700),
    Directory.

capture_file(Directory, CaptureId) ->
    filename:join(Directory, binary_to_list(<<"capture-", CaptureId/binary, ".pcapng">>)).

callback_owner(PeerId) ->
    case opendsc_registry:routing_owners(PeerId) of
        [Owner] -> Owner;
        Owners -> ct:fail({unexpected_callback_owners, PeerId, length(Owners)})
    end.

remove_directory(Directory) ->
    {ok, Entries} = file:list_dir(Directory),
    lists:foreach(fun(Name) -> _ = file:delete(filename:join(Directory, Name)) end, Entries),
    ok = file:del_dir(Directory).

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

with_exporter(Fun) ->
    ok = otel_batch_processor:set_exporter(
        opendsc_trace_provider, opendsc_trace_test_exporter, {capture, self()}
    ),
    try
        Fun()
    after
        ok = otel_batch_processor:set_exporter(
            opendsc_trace_provider, opendsc_trace_test_exporter, disabled
        )
    end.

with_log_capture(Fun) ->
    OldPrimary = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    ok = logger:add_handler(opendsc_s13_privacy_capture, opendsc_capture_handler, #{
        level => all, config => #{owner => self()}
    }),
    try
        Fun()
    after
        ok = logger:remove_handler(opendsc_s13_privacy_capture),
        ok = logger:set_primary_config(level, maps:get(level, OldPrimary))
    end.

discard_exported_spans() ->
    ok = otel_tracer_provider:force_flush(opendsc_trace_provider),
    receive
        {exported_span, _Span} -> discard_exported_spans()
    after 0 ->
        ok
    end.

receive_exported_span() ->
    receive
        {exported_span, Span} -> Span
    after 2000 ->
        ct:fail(exported_span_missing)
    end.

receive_privacy_log() ->
    receive
        {json_log, Bytes} ->
            Event = json:decode(Bytes),
            case maps:get(<<"event">>, Event) of
                <<"diameter.request.invalid">> -> Bytes;
                _ -> receive_privacy_log()
            end
    after 2000 ->
        ct:fail(privacy_log_missing)
    end.
