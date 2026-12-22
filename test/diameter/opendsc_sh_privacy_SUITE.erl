-module(opendsc_sh_privacy_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([live_sh_privacy/1]).

all() -> [live_sh_privacy].

init_per_suite(Config) -> opendsc_sh_requests_SUITE:init_per_suite(Config).
end_per_suite(Config) -> opendsc_sh_requests_SUITE:end_per_suite(Config).
init_per_testcase(Case, Config) -> opendsc_sh_requests_SUITE:init_per_testcase(Case, Config).
end_per_testcase(Case, Config) -> opendsc_sh_requests_SUITE:end_per_testcase(Case, Config).

live_sh_privacy(Config) ->
    Peers = ?config(peers, Config),
    As = maps:get(as, Peers),
    Hss = maps:get(hss, Peers),
    Directory = filename:join(maps:get(root, ?config(fixture, Config)), "captures"),
    Identities = [
        {'Public-Identity', <<"sip:sh-private-user@example.net">>},
        {'MSISDN', <<"sh-private-msisdn">>},
        {'External-Identifier', <<"sh-private-external@example.net">>}
    ],
    Profile = maps:get(profile, As),
    AuthMarker = <<"sh-private-authentication">>,
    Markers = [Profile, AuthMarker | [Value || {_, Value} <- Identities]],
    Handler = {?MODULE, make_ref()},
    OldPrimary = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    ok = logger:add_handler(opendsc_sh_privacy_capture, opendsc_capture_handler, #{
        level => all, config => #{owner => self()}
    }),
    ok = telemetry:attach_many(
        Handler,
        [[opendsc, diameter, request], [opendsc, diameter, answer], [opendsc, routing, forwarded]],
        fun(Event, Measurements, Metadata, Owner) ->
            Owner ! {sh_metric, Event, Measurements, Metadata}
        end,
        self()
    ),
    ok = otel_batch_processor:set_exporter(
        opendsc_trace_provider, opendsc_trace_test_exporter, {capture, self()}
    ),
    try
        lists:foreach(
            fun(Mode) ->
                {ok, Started} =
                    opendsc_capture:start_capture(<<"as">>, <<"administrator">>, Mode, 10000),
                lists:foreach(
                    fun({Name, Identity}) ->
                        ['PUR' | Fields] =
                            opendsc_sh_peer:request_message(As, 'PUR', maps:get(identity, Hss)),
                        Request = ['PUR' | Fields#{'User-Identity' => #{Name => [Identity]}}],
                        #diameter_packet{errors = [], msg = ['PUA' | Answer]} =
                            opendsc_sh_peer:call(As, Request),
                        ?assertEqual([2001], maps:get('Result-Code', Answer))
                    end,
                    Identities
                ),
                CaptureId = maps:get(capture_id, Started),
                ?assertMatch(
                    {ok, #{state := stopped}},
                    opendsc_capture:stop_capture(CaptureId, <<"administrator">>, true)
                ),
                File = filename:join(
                    Directory, binary_to_list(<<"capture-", CaptureId/binary, ".pcapng">>)
                ),
                {ok, Capture} = file:read_file(File),
                ?assert(byte_size(Capture) > byte_size(necto_diameter_capture_pcapng:header())),
                ?assertEqual(nomatch, binary:match(Capture, Profile)),
                lists:foreach(
                    fun({_, Identity}) ->
                        case Mode of
                            masked ->
                                ?assertEqual(nomatch, binary:match(Capture, Identity));
                            unmasked_subscriber_ids ->
                                ?assertNotEqual(nomatch, binary:match(Capture, Identity))
                        end
                    end,
                    Identities
                )
            end,
            [masked, unmasked_subscriber_ids]
        ),
        lists:foreach(
            fun(Mode) ->
                {ok, UnsafeCapture} = opendsc_capture:start_capture(
                    <<"as">>, <<"administrator">>, Mode, 10000
                ),
                ['PUR' | Fields] =
                    opendsc_sh_peer:request_message(As, 'PUR', maps:get(identity, Hss)),
                Extension = #diameter_avp{code = 999999, vendor_id = 10415, data = AuthMarker},
                #diameter_packet{errors = [], msg = ['PUA' | _]} =
                    opendsc_sh_peer:call(As, ['PUR' | Fields#{'AVP' => [Extension]}]),
                await_capture_stopped(100),
                UnsafeId = maps:get(capture_id, UnsafeCapture),
                UnsafePath = filename:join(
                    Directory, binary_to_list(<<"capture-", UnsafeId/binary, ".pcapng">>)
                ),
                {ok, UnsafeBytes} = file:read_file(UnsafePath),
                assert_absent(UnsafeBytes, [AuthMarker, Profile])
            end,
            [masked, unmasked_subscriber_ids]
        ),
        Logs = collect(json_log, []),
        ?assertNotEqual([], Logs),
        assert_absent(iolist_to_binary(Logs), Markers),
        Metrics = collect(sh_metric, []),
        ?assertNotEqual([], Metrics),
        assert_absent(term_to_binary(Metrics), Markers),
        ok = otel_tracer_provider:force_flush(opendsc_trace_provider),
        Spans = collect(exported_span, []),
        ?assertNotEqual([], Spans),
        assert_absent(term_to_binary(Spans), Markers)
    after
        case opendsc_capture:status() of
            {ok, #{capture_id := Active}} ->
                _ = opendsc_capture:stop_capture(Active, <<"administrator">>, true);
            _ ->
                ok
        end,
        ok = otel_batch_processor:set_exporter(
            opendsc_trace_provider, opendsc_trace_test_exporter, disabled
        ),
        ok = telemetry:detach(Handler),
        ok = logger:remove_handler(opendsc_sh_privacy_capture),
        ok = logger:set_primary_config(level, maps:get(level, OldPrimary))
    end.

collect(Tag, Acc) ->
    receive
        {Tag, Value} ->
            collect(Tag, [Value | Acc]);
        {sh_metric, Event, Measurements, Metadata} when Tag =:= sh_metric ->
            collect(Tag, [{Event, Measurements, Metadata} | Acc])
    after 200 ->
        lists:reverse(Acc)
    end.

assert_absent(Bytes, Markers) ->
    lists:foreach(fun(Marker) -> ?assertEqual(nomatch, binary:match(Bytes, Marker)) end, Markers).

await_capture_stopped(0) ->
    ct:fail(capture_did_not_fail_closed);
await_capture_stopped(Attempts) ->
    case opendsc_capture:status() of
        {ok, none} ->
            ok;
        _ ->
            timer:sleep(10),
            await_capture_stopped(Attempts - 1)
    end.
