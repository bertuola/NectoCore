-module(opendsc_slh_privacy_SUITE).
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
    slh_artifacts_exclude_markers/1,
    slh_persisted_capture_protects_topology/1,
    slh_unclassifiable_capture_fails_closed/1,
    slh_malformed_capture_fails_closed/1,
    slh_diagnostic_artifacts_exclude_markers/1
]).

all() ->
    [
        slh_artifacts_exclude_markers,
        slh_persisted_capture_protects_topology,
        slh_unclassifiable_capture_fails_closed,
        slh_malformed_capture_fails_closed,
        slh_diagnostic_artifacts_exclude_markers
    ].

init_per_suite(Config) ->
    {ok, Started} = application:ensure_all_started(diameter),
    [{diameter_started, Started} | Config].

end_per_suite(Config) ->
    lists:foreach(fun application:stop/1, lists:reverse(?config(diameter_started, Config))),
    Config.

init_per_testcase(_TestCase, Config) ->
    Directory =
        "/tmp/opendsc-slh-privacy-" ++
            binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(12))),
    ok = file:make_dir(Directory),
    ok = file:change_mode(Directory, 8#700),
    {ok, Pid} = opendsc_capture:test_start_link(#{
        directory => Directory,
        quota => 100_000,
        retention_ms => 10_000,
        peers => [#{id => <<"slh-peer">>, enabled => true, transport => tcp}]
    }),
    unlink(Pid),
    [{capture_directory, Directory} | Config].

end_per_testcase(_TestCase, Config) ->
    case whereis(opendsc_capture) of
        undefined -> ok;
        Pid -> exit(Pid, shutdown)
    end,
    ok = file:del_dir_r(?config(capture_directory, Config)),
    Config.

slh_artifacts_exclude_markers(_Config) ->
    Subscriber = <<"001010123456789">>,
    Topology = <<"mme-secret.example.net">>,
    Header = #diameter_header{
        version = 1,
        application_id = 16777291,
        cmd_code = 8388622,
        is_request = false,
        is_proxiable = true,
        hop_by_hop_id = 1,
        end_to_end_id = 2
    },
    Serving = #diameter_avp{
        code = 2401,
        vendor_id = 10415,
        data = [#diameter_avp{
            code = 2402,
            vendor_id = 10415,
            data = Topology
        }]
    },
    #diameter_packet{bin = Wire} =
        diameter_codec:encode(opendsc_slh_r19, [
            Header
            | [
                #diameter_avp{code = 263, data = <<"gmlc;slh">>},
                #diameter_avp{code = 277, data = <<1:32>>},
                #diameter_avp{code = 264, data = <<"hss.example.net">>},
                #diameter_avp{code = 296, data = <<"example.net">>},
                #diameter_avp{code = 268, data = <<2001:32>>},
                Serving,
                #diameter_avp{code = 1, data = Subscriber}
            ]
        ]),
    lists:foreach(
        fun(Mode) ->
            {ok, Output} = necto_diameter_capture_redactor:redact(opendsc_slh_r19, Wire, Mode),
            ?assertEqual(nomatch, binary:match(Output, Topology)),
            case Mode of
                masked ->
                    ?assertEqual(nomatch, binary:match(Output, Subscriber));
                unmasked_subscriber_ids ->
                    ok
            end
        end,
        [masked, unmasked_subscriber_ids]
    ).

slh_persisted_capture_protects_topology(Config) ->
    Directory = ?config(capture_directory, Config),
    PeerId = <<"slh-peer">>,
    Subscriber = <<"slh-subscriber-marker">>,
    Msisdn = <<"slh-msisdn-marker">>,
    MMEName = <<"slh-mme-marker.example.net">>,
    MMERealm = <<"slh-mme-realm-marker.example.net">>,
    Wire = slh_ria_wire(Subscriber, Msisdn, MMEName, MMERealm),
    lists:foreach(
        fun(Mode) ->
            {ok, Started} = opendsc_capture:start_capture(PeerId, <<"operator-a">>, Mode, 10000),
            ok = opendsc_capture:record(PeerId, opendsc_slh_r19, Wire, ingress),
            CaptureId = maps:get(capture_id, Started),
            ?assertMatch(
                {ok, #{state := stopped}},
                opendsc_capture:stop_capture(CaptureId, <<"operator-a">>, false)
            ),
            {ok, Capture} = file:read_file(capture_file(Directory, CaptureId)),
            lists:foreach(
                fun(Marker) -> ?assertEqual(nomatch, binary:match(Capture, Marker)) end,
                [MMEName, MMERealm]
            ),
            case Mode of
                masked ->
                    ?assertEqual(nomatch, binary:match(Capture, Subscriber)),
                    ?assertEqual(nomatch, binary:match(Capture, Msisdn));
                unmasked_subscriber_ids ->
                    ?assertNotEqual(nomatch, binary:match(Capture, Subscriber)),
                    ?assertNotEqual(nomatch, binary:match(Capture, Msisdn))
            end
        end,
        [masked, unmasked_subscriber_ids]
    ).

slh_unclassifiable_capture_fails_closed(Config) ->
    Directory = ?config(capture_directory, Config),
    PeerId = <<"slh-peer">>,
    Marker = <<"slh-unknown-topology-marker">>,
    Wire = slh_ria_wire(
        <<"slh-subscriber-marker">>,
        <<"slh-msisdn-marker">>,
        <<"slh-mme-marker.example.net">>,
        <<"slh-mme-realm-marker.example.net">>
    ),
    #diameter_packet{header = Header, avps = Avps} = diameter_codec:decode(
        opendsc_slh_r19, Wire
    ),
    Unknown = #diameter_avp{code = 99999, vendor_id = 10415, data = Marker},
    #diameter_packet{bin = Unclassifiable} = diameter_codec:encode(
        opendsc_slh_r19, [Header | Avps ++ [Unknown]]
    ),
    {ok, Started} = opendsc_capture:start_capture(
        PeerId, <<"operator-a">>, unmasked_subscriber_ids, 10000
    ),
    ok = opendsc_capture:record(PeerId, opendsc_slh_r19, Unclassifiable, ingress),
    ok = await_capture(fun() -> opendsc_capture:status() =:= {ok, none} end, 100),
    {ok, Capture} = file:read_file(capture_file(Directory, maps:get(capture_id, Started))),
    ?assertEqual(nomatch, binary:match(Capture, Marker)).

slh_malformed_capture_fails_closed(Config) ->
    Directory = ?config(capture_directory, Config),
    PeerId = <<"slh-peer">>,
    Wire = slh_ria_wire(
        <<"slh-subscriber-marker">>,
        <<"slh-msisdn-marker">>,
        <<"slh-mme-marker.example.net">>,
        <<"slh-mme-realm-marker.example.net">>
    ),
    <<Version:8, _Length:24, Rest/binary>> = Wire,
    Malformed = <<Version:8, (byte_size(Wire) + 1):24, Rest/binary>>,
    {ok, Started} = opendsc_capture:start_capture(
        PeerId, <<"operator-a">>, unmasked_subscriber_ids, 10000
    ),
    ok = opendsc_capture:record(PeerId, opendsc_slh_r19, Malformed, ingress),
    ok = await_capture(fun() -> opendsc_capture:status() =:= {ok, none} end, 100),
    {ok, Capture} = file:read_file(capture_file(Directory, maps:get(capture_id, Started))),
    ?assertEqual(nomatch, binary:match(Capture, <<"slh-subscriber-marker">>)),
    ?assertEqual(nomatch, binary:match(Capture, <<"slh-mme-marker.example.net">>)).

slh_ria_wire(Subscriber, Msisdn, MMEName, MMERealm) ->
    #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_slh_r19, [
        #diameter_header{
            version = 1,
            application_id = 16777291,
            cmd_code = 8388622,
            is_request = false,
            is_proxiable = true,
            hop_by_hop_id = 1,
            end_to_end_id = 2
        },
        #diameter_avp{code = 263, data = <<"slh-capture-session">>},
        #diameter_avp{code = 277, data = <<1:32>>},
        #diameter_avp{code = 264, data = <<"hss.example.net">>},
        #diameter_avp{code = 296, data = <<"example.net">>},
        #diameter_avp{code = 268, data = <<2001:32>>},
        #diameter_avp{
            code = 2401,
            vendor_id = 10415,
            type = 'Grouped',
            data = [
                #diameter_avp{code = 2402, vendor_id = 10415, data = MMEName},
                #diameter_avp{code = 2408, vendor_id = 10415, data = MMERealm}
            ]
        },
        #diameter_avp{code = 1, data = Subscriber},
        #diameter_avp{code = 701, vendor_id = 10415, data = Msisdn}
    ]),
    Wire.

slh_diagnostic_artifacts_exclude_markers(_Config) ->
    ok = necto_trace:test_start_provider(),
    with_exporter(fun() ->
        with_log_capture(fun() ->
            discard_exported_spans(),
            Markers = [
                <<"slh-imsi-marker">>,
                <<"slh-msisdn-marker">>,
                <<"slh-mme-marker">>,
                <<"slh-mme-realm-marker">>,
                <<"slh-session-marker">>,
                <<"slh-payload-marker">>
            ],
            SessionHash = binary:copy(<<"b">>, 64),
            necto_trace:with_span(
                <<"opendsc.request">>,
                #{
                    <<"peer.id">> => <<"configured-gmlc">>,
                    <<"application">> => slh,
                    <<"command">> => rir,
                    <<"stage">> => request,
                    <<"session.id_hash">> => SessionHash,
                    <<"subscriber.id">> => lists:nth(1, Markers),
                    <<"msisdn">> => lists:nth(2, Markers),
                    <<"mme.name">> => lists:nth(3, Markers),
                    <<"mme.realm">> => lists:nth(4, Markers),
                    <<"session.id">> => lists:nth(5, Markers),
                    <<"payload">> => lists:nth(6, Markers)
                },
                fun(_Span) ->
                    necto_core_log:emit(<<"diameter.validation.failed">>, #{
                        application_id => 16777291,
                        command_code => 8388622,
                        result_code => 5005,
                        subscriber_identifier => lists:nth(1, Markers),
                        msisdn => lists:nth(2, Markers),
                        mme_name => lists:nth(3, Markers),
                        mme_realm => lists:nth(4, Markers),
                        session_id => lists:nth(5, Markers),
                        payload => lists:nth(6, Markers)
                    })
                end
            ),
            ok = otel_tracer_provider:force_flush(opendsc_trace_provider),
            Span = receive_exported_span(SessionHash),
            SpanBytes = term_to_binary(Span#span.attributes),
            lists:foreach(
                fun(Marker) -> ?assertEqual(nomatch, binary:match(SpanBytes, Marker)) end,
                Markers
            ),
            ?assertNotEqual(nomatch, binary:match(SpanBytes, SessionHash)),
            Log = receive_privacy_log(),
            lists:foreach(
                fun(Marker) -> ?assertEqual(nomatch, binary:match(Log, Marker)) end,
                Markers
            ),
            Dimensions = necto_metrics:normalize_dimensions(
                #{
                    peer_id => <<"configured-gmlc">>,
                    application => <<"slh">>,
                    command => <<"rir">>,
                    subscriber_id => lists:nth(1, Markers),
                    msisdn => lists:nth(2, Markers),
                    mme_name => lists:nth(3, Markers),
                    mme_realm => lists:nth(4, Markers),
                    session_id => lists:nth(5, Markers),
                    payload => lists:nth(6, Markers)
                },
                #{
                    peer_ids => [<<"configured-gmlc">>],
                    applications => [<<"slh">>],
                    commands => [<<"rir">>]
                }
            ),
            DimensionBytes = term_to_binary(Dimensions),
            lists:foreach(
                fun(Marker) ->
                    ?assertEqual(nomatch, binary:match(DimensionBytes, Marker))
                end,
                Markers
            )
        end)
    end).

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
    ok = logger:add_handler(opendsc_slh_privacy_capture, opendsc_capture_handler, #{
        level => all, config => #{owner => self()}
    }),
    try
        Fun()
    after
        ok = logger:remove_handler(opendsc_slh_privacy_capture),
        ok = logger:set_primary_config(level, maps:get(level, OldPrimary))
    end.

discard_exported_spans() ->
    ok = otel_tracer_provider:force_flush(opendsc_trace_provider),
    receive
        {exported_span, _Span} -> discard_exported_spans()
    after 0 ->
        ok
    end.

receive_exported_span(SessionHash) ->
    receive_exported_span(SessionHash, erlang:monotonic_time(millisecond) + 2000).

receive_exported_span(SessionHash, Deadline) ->
    Remaining = max(0, Deadline - erlang:monotonic_time(millisecond)),
    receive
        {exported_span, #span{attributes = Attributes} = Span} ->
            case binary:match(term_to_binary(Attributes), SessionHash) of
                nomatch -> receive_exported_span(SessionHash, Deadline);
                _ -> Span
            end
    after Remaining ->
        ct:fail(expected_exported_span_missing)
    end.

receive_privacy_log() ->
    receive
        {json_log, Bytes} ->
            Event = json:decode(Bytes),
            case maps:get(<<"event">>, Event) of
                <<"diameter.validation.failed">> -> Bytes;
                _ -> receive_privacy_log()
            end
    after 2000 ->
        ct:fail(privacy_log_missing)
    end.

await_capture(_Condition, 0) ->
    {error, capture_did_not_stop};
await_capture(Condition, Attempts) ->
    case Condition() of
        true -> ok;
        false ->
            timer:sleep(10),
            await_capture(Condition, Attempts - 1)
    end.

capture_file(Directory, CaptureId) ->
    filename:join(Directory, binary_to_list(<<"capture-", CaptureId/binary, ".pcapng">>)).
