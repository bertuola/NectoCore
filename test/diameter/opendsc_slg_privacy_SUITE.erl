-module(opendsc_slg_privacy_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").
-include_lib("opentelemetry/include/otel_span.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([
    persisted_captures_mask_location_in_all_modes/1,
    unknown_and_malformed_captures_fail_closed/1,
    diagnostic_exports_exclude_sl_g_markers/1
]).

all() ->
    [
        persisted_captures_mask_location_in_all_modes,
        unknown_and_malformed_captures_fail_closed,
        diagnostic_exports_exclude_sl_g_markers
    ].

init_per_suite(Config) ->
    {ok, Started} = application:ensure_all_started(diameter),
    [{diameter_started, Started} | Config].

end_per_suite(Config) ->
    lists:foreach(fun application:stop/1, lists:reverse(?config(diameter_started, Config))),
    Config.

init_per_testcase(_TestCase, Config) ->
    Directory =
        "/tmp/opendsc-slg-privacy-" ++
            binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(12))),
    ok = file:make_dir(Directory),
    ok = file:change_mode(Directory, 8#700),
    {ok, Pid} = opendsc_capture:test_start_link(#{
        directory => Directory,
        quota => 100_000,
        retention_ms => 10_000,
        peers => [#{id => <<"slg-peer">>, enabled => true, transport => tcp}]
    }),
    unlink(Pid),
    [{capture_directory, Directory} | Config].

end_per_testcase(_TestCase, Config) ->
    case whereis(opendsc_capture) of
        undefined -> ok;
        Pid -> ok = gen_server:stop(Pid)
    end,
    ok = file:del_dir_r(?config(capture_directory, Config)),
    Config.

persisted_captures_mask_location_in_all_modes(Config) ->
    Directory = ?config(capture_directory, Config),
    PeerId = <<"slg-peer">>,
    UserName = <<"slg-subscriber-marker">>,
    Msisdn = <<"slg-msisdn-marker">>,
    Location = <<"slg-location-estimate-marker">>,
    Wire = plr_wire(UserName, Msisdn, Location),
    lists:foreach(
        fun(Mode) ->
            {ok, Started} = opendsc_capture:start_capture(PeerId, <<"operator-a">>, Mode, 10000),
            ok = opendsc_capture:record(PeerId, opendsc_slg_r19, Wire, ingress),
            CaptureId = maps:get(capture_id, Started),
            ?assertMatch(
                {ok, #{state := stopped}},
                opendsc_capture:stop_capture(CaptureId, <<"operator-a">>, false)
            ),
            {ok, Capture} = file:read_file(capture_file(Directory, CaptureId)),
            ?assertEqual(nomatch, binary:match(Capture, Location)),
            case Mode of
                masked ->
                    ?assertEqual(nomatch, binary:match(Capture, UserName)),
                    ?assertEqual(nomatch, binary:match(Capture, Msisdn));
                unmasked_subscriber_ids ->
                    ?assertNotEqual(nomatch, binary:match(Capture, UserName)),
                    ?assertNotEqual(nomatch, binary:match(Capture, Msisdn))
            end
        end,
        [masked, unmasked_subscriber_ids]
    ).

unknown_and_malformed_captures_fail_closed(Config) ->
    Directory = ?config(capture_directory, Config),
    PeerId = <<"slg-peer">>,
    UserName = <<"slg-unknown-imsi-marker">>,
    Location = <<"slg-unknown-location-marker">>,
    Valid = plr_wire(UserName, <<"slg-msisdn">>, Location),
    #diameter_packet{header = Header, avps = Avps} = diameter_codec:decode(
        opendsc_slg_r19, Valid
    ),
    Unknown = #diameter_avp{code = 99999, vendor_id = 10415, data = <<"unclassified">>},
    #diameter_packet{bin = UnknownWire} =
        diameter_codec:encode(opendsc_slg_r19, [Header | Avps ++ [Unknown]]),
    <<Version:8, _Length:24, Rest/binary>> = Valid,
    Malformed = <<Version:8, (byte_size(Valid) + 1):24, Rest/binary>>,
    lists:foreach(
        fun(Wire) ->
            {ok, Started} = opendsc_capture:start_capture(
                PeerId, <<"operator-a">>, unmasked_subscriber_ids, 10000
            ),
            ok = opendsc_capture:record(PeerId, opendsc_slg_r19, Wire, ingress),
            ok = await_capture(fun() -> opendsc_capture:status() =:= {ok, none} end, 100),
            {ok, Capture} = file:read_file(
                capture_file(Directory, maps:get(capture_id, Started))
            ),
            ?assertEqual(nomatch, binary:match(Capture, UserName)),
            ?assertEqual(nomatch, binary:match(Capture, Location))
        end,
        [UnknownWire, Malformed]
    ).

diagnostic_exports_exclude_sl_g_markers(_Config) ->
    ok = opendsc_trace:test_start_provider(),
    with_exporter(fun() ->
        with_log_capture(fun() ->
            discard_exported_spans(),
            Markers = [
                <<"slg-imsi-marker">>,
                <<"slg-msisdn-marker">>,
                <<"slg-location-marker">>,
                <<"slg-session-marker">>,
                <<"slg-payload-marker">>
            ],
            SessionHash = binary:copy(<<"c">>, 64),
            opendsc_trace:with_span(
                <<"opendsc.request">>,
                #{
                    <<"peer.id">> => <<"configured-gmlc">>,
                    <<"application">> => slg,
                    <<"command">> => plr,
                    <<"stage">> => request,
                    <<"session.id_hash">> => SessionHash,
                    <<"subscriber.id">> => lists:nth(1, Markers),
                    <<"msisdn">> => lists:nth(2, Markers),
                    <<"location.estimate">> => lists:nth(3, Markers),
                    <<"session.id">> => lists:nth(4, Markers),
                    <<"payload">> => lists:nth(5, Markers)
                },
                fun(_Span) ->
                    opendsc_log:emit(<<"diameter.validation.failed">>, #{
                        application_id => 16777255,
                        command_code => 8388620,
                        result_code => 5005,
                        subscriber_identifier => lists:nth(1, Markers),
                        msisdn => lists:nth(2, Markers),
                        location_estimate => lists:nth(3, Markers),
                        session_id => lists:nth(4, Markers),
                        payload => lists:nth(5, Markers)
                    })
                end
            ),
            ok = otel_tracer_provider:force_flush(opendsc_trace_provider),
            Span = receive_exported_span(SessionHash),
            SpanBytes = term_to_binary(Span#span.attributes),
            assert_markers_absent(SpanBytes, Markers),
            ?assertNotEqual(nomatch, binary:match(SpanBytes, SessionHash)),
            Log = receive_privacy_log(),
            assert_markers_absent(Log, Markers),
            Dimensions = opendsc_metrics:normalize_dimensions(
                #{
                    peer_id => <<"configured-gmlc">>,
                    application => <<"slg">>,
                    command => <<"plr">>,
                    subscriber_id => lists:nth(1, Markers),
                    msisdn => lists:nth(2, Markers),
                    location_estimate => lists:nth(3, Markers),
                    session_id => lists:nth(4, Markers),
                    payload => lists:nth(5, Markers)
                },
                #{
                    peer_ids => [<<"configured-gmlc">>],
                    applications => [<<"slg">>],
                    commands => [<<"plr">>]
                }
            ),
            assert_markers_absent(term_to_binary(Dimensions), Markers)
        end)
    end).

plr_wire(UserName, Msisdn, Location) ->
    #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_slg_r19, [
        #diameter_header{
            version = 1,
            application_id = 16777255,
            cmd_code = 8388620,
            is_request = true,
            is_proxiable = true,
            hop_by_hop_id = 1,
            end_to_end_id = 2
        },
        #diameter_avp{code = 263, data = <<"slg-privacy-session">>},
        #diameter_avp{code = 277, data = <<1:32>>},
        #diameter_avp{code = 264, data = <<"gmlc.example.net">>},
        #diameter_avp{code = 296, data = <<"example.net">>},
        #diameter_avp{code = 293, data = <<"mme.example.net">>},
        #diameter_avp{code = 283, data = <<"example.net">>},
        #diameter_avp{code = 2500, vendor_id = 10415, data = <<0:32>>},
        #diameter_avp{
            code = 2501,
            vendor_id = 10415,
            type = 'Grouped',
            data = [#diameter_avp{code = 1238, vendor_id = 10415, data = <<"test-gmlc">>}]
        },
        #diameter_avp{code = 1241, vendor_id = 10415, data = <<0:32>>},
        #diameter_avp{code = 1, data = UserName},
        #diameter_avp{code = 701, vendor_id = 10415, data = Msisdn},
        #diameter_avp{code = 1242, vendor_id = 10415, data = Location}
    ]),
    Wire.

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
    ok = logger:add_handler(opendsc_slg_privacy_capture, opendsc_capture_handler, #{
        level => all, config => #{owner => self()}
    }),
    try
        Fun()
    after
        ok = logger:remove_handler(opendsc_slg_privacy_capture),
        ok = logger:set_primary_config(level, maps:get(level, OldPrimary))
    end.

assert_markers_absent(Bytes, Markers) ->
    lists:foreach(fun(Marker) -> ?assertEqual(nomatch, binary:match(Bytes, Marker)) end, Markers).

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
        true ->
            ok;
        false ->
            timer:sleep(10),
            await_capture(Condition, Attempts - 1)
    end.

capture_file(Directory, CaptureId) ->
    filename:join(Directory, binary_to_list(<<"capture-", CaptureId/binary, ".pcapng">>)).
