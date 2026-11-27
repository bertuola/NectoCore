-module(opendsc_metrics_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

unknown_dimensions_are_collapsed_test() ->
    Allowlist = #{
        peer_ids => [<<"peer-a">>],
        applications => [<<"s6a">>],
        commands => [<<"ulr">>]
    },
    Dimensions = opendsc_metrics:normalize_dimensions(
        #{peer_id => <<"network-peer">>, application => 16777251, command => 316},
        Allowlist
    ),
    ?assertEqual(
        #{
            peer_id => <<"unknown">>,
            application => <<"unknown">>,
            command => <<"unknown">>
        },
        Dimensions
    ).

configured_dimensions_are_allowlisted_test() ->
    Allowlist = #{
        peer_ids => [<<"peer-a">>],
        applications => [<<"s6a">>],
        commands => [<<"ulr">>]
    },
    ?assertEqual(
        #{
            peer_id => <<"peer-a">>,
            application => <<"s6a">>,
            command => <<"ulr">>
        },
        opendsc_metrics:normalize_dimensions(
            #{peer_id => <<"peer-a">>, application => <<"s6a">>, command => <<"ulr">>},
            Allowlist
        )
    ).

result_code_classes_are_fixed_test() ->
    ?assertEqual(
        [<<"2xxx">>, <<"3xxx">>, <<"4xxx">>, <<"5xxx">>, <<"unknown">>, <<"unknown">>],
        [
            opendsc_metrics:result_code_class(Code)
         || Code <- [2001, 3002, 4001, 5001, 1999, <<"5001">>]
        ]
    ).

retired_dimensions_do_not_survive_configuration_projection_test() ->
    OldAllowlist = #{
        peer_ids => [<<"peer-old">>],
        applications => [<<"s6a">>],
        commands => [<<"ulr">>]
    },
    CurrentAllowlist = OldAllowlist#{peer_ids := [<<"peer-new">>]},
    Fields = #{peer_id => <<"peer-old">>, application => <<"s6a">>, command => <<"ulr">>},
    ?assertEqual(
        <<"peer-old">>,
        maps:get(peer_id, opendsc_metrics:normalize_dimensions(Fields, OldAllowlist))
    ),
    ?assertEqual(
        <<"unknown">>,
        maps:get(peer_id, opendsc_metrics:normalize_dimensions(Fields, CurrentAllowlist))
    ).

command_names_come_from_active_dictionary_requests_test() ->
    Modules = #{16777251 => #{alias => s6a, dictionary => opendsc_s6a}},
    ?assertEqual({ok, [<<"air">>, <<"ulr">>]}, opendsc_metrics:command_names(Modules)),
    ?assertEqual({ok, []}, opendsc_metrics:command_names(#{})),
    ?assertEqual(
        {error, invalid_dictionary},
        opendsc_metrics:command_names(#{1 => #{alias => broken, dictionary => opendsc_metrics}})
    ).

dimensions_never_retain_request_payload_fields_test() ->
    Dimensions = opendsc_metrics:normalize_dimensions(
        #{
            peer_id => <<"peer-a">>,
            application => <<"s6a">>,
            command => <<"ulr">>,
            subscriber_id => <<"001010123456789">>,
            session_id => <<"private-session">>,
            host => <<"untrusted.example">>,
            payload => <<"private-payload">>
        },
        #{
            peer_ids => [<<"peer-a">>],
            applications => [<<"s6a">>],
            commands => [<<"ulr">>]
        }
    ),
    ?assertEqual([application, command, peer_id], lists:sort(maps:keys(Dimensions))),
    ?assertNot(lists:member(<<"001010123456789">>, maps:values(Dimensions))),
    ?assertNot(lists:member(<<"private-session">>, maps:values(Dimensions))),
    ?assertNot(lists:member(<<"private-payload">>, maps:values(Dimensions))).

backend_dispatch_emits_only_normalized_answer_metrics_test() ->
    {ok, DiameterStarted} = application:ensure_all_started(diameter),
    {ok, _Started} = application:ensure_all_started(telemetry),
    Handler = {?MODULE, make_ref()},
    Parent = self(),
    Events = [
        [opendsc, diameter, answer],
        [opendsc, diameter, answer_latency]
    ],
    ok = telemetry:attach_many(
        Handler,
        Events,
        fun(Event, Measurements, Metadata, Pid) ->
            Pid ! {metric, Event, Measurements, Metadata}
        end,
        Parent
    ),
    Dimensions = #{
        peer_id => <<"peer-a">>,
        application => <<"s6a">>,
        command => <<"ulr">>
    },
    Request = ['TST-Request' | #{'Session-Id' => <<"private-session">>}],
    Context = #{
        application_id => 424242,
        dictionary => opendsc_backend_test,
        local_identity => <<"hss.example.net">>,
        local_realm => <<"example.net">>
    },
    try
        {ok, {answer, _Answer}} = opendsc_backend_dispatch:invoke(
            opendsc_backend_generic_fixture,
            'TST-Request',
            Request,
            Context,
            1000,
            #{dimensions => Dimensions, started_at => erlang:monotonic_time(microsecond)}
        ),
        AnswerTags = Dimensions#{result_code_class => <<"2xxx">>},
        {metric, [opendsc, diameter, answer], #{count := 1}, AnswerTags} =
            receive_metric(answer),
        {metric, [opendsc, diameter, answer_latency], #{duration := Duration}, AnswerTags} =
            receive_metric(answer_latency),
        ?assert(is_number(Duration) andalso Duration >= 0),
        ?assertEqual(
            [application, command, peer_id, result_code_class],
            lists:sort(maps:keys(AnswerTags))
        ),
        ?assertNot(lists:member(<<"private-session">>, maps:values(AnswerTags)))
    after
        ok = telemetry:detach(Handler),
        lists:foreach(fun application:stop/1, lists:reverse(DiameterStarted))
    end.

unrouted_rejections_emit_one_bounded_metric_per_stage_test() ->
    {ok, _Started} = application:ensure_all_started(telemetry),
    {ok, Registry} = opendsc_registry:start_link([]),
    Handler = {?MODULE, make_ref()},
    ok = telemetry:attach_many(
        Handler,
        [
            [opendsc, diameter, request],
            [opendsc, diameter, answer],
            [opendsc, diameter, answer_latency]
        ],
        fun(Event, Measurements, Metadata, Pid) ->
            Pid ! {metric, Event, Measurements, Metadata}
        end,
        self()
    ),
    Header = #diameter_header{application_id = 123456, cmd_code = 123, is_error = false},
    Caps = #diameter_caps{
        origin_host = {<<"local.example">>, <<"peer.example">>},
        origin_realm = {<<"example">>, <<"example">>}
    },
    Unknown = #{peer_id => <<"unknown">>, application => <<"unknown">>, command => <<"unknown">>},
    try
        lists:foreach(
            fun({Errors, Avps, Code}) ->
                Packet = #diameter_packet{header = Header, errors = Errors, avps = Avps},
                Response = opendsc_diameter_cb:handle_request(Packet, unused, {self(), Caps}),
                case Avps of
                    [] ->
                        ?assertEqual({answer_message, Code}, Response);
                    _ ->
                        ?assertEqual(discard, Response)
                end,
                ?assertMatch(
                    {metric, [opendsc, diameter, request], #{count := 1}, Unknown},
                    receive_metric(request)
                ),
                case Response of
                    discard ->
                        receive
                            {metric, [opendsc, diameter, answer], _, _} ->
                                error(metric_for_discarded_answer);
                            {metric, [opendsc, diameter, answer_latency], _, _} ->
                                error(latency_for_discarded_answer)
                        after 0 ->
                            ok
                        end;
                    _ ->
                        Class = opendsc_metrics:result_code_class(Code),
                        Tags = Unknown#{result_code_class => Class},
                        ?assertMatch(
                            {metric, [opendsc, diameter, answer], #{count := 1}, Tags},
                            receive_metric(answer)
                        ),
                        {metric, [opendsc, diameter, answer_latency], #{duration := Duration}, Tags} =
                            receive_metric(answer_latency),
                        ?assert(is_number(Duration) andalso Duration >= 0)
                end,
                receive
                    {metric, _, _, _} -> error(duplicate_metric)
                after 0 -> ok
                end
            end,
            [
                {[], [], 3002},
                {[5005], [], 5005},
                {[], [#diameter_avp{code = 284}], 3002},
                {[5005], [#diameter_avp{code = 284}], 5005}
            ]
        )
    after
        ok = telemetry:detach(Handler),
        ok = gen_server:stop(Registry)
    end.

receive_metric(Stage) ->
    Event = [opendsc, diameter, Stage],
    receive
        {metric, Event, _Measurements, _Metadata} = Metric -> Metric
    after 1000 ->
        error({missing_metric, Stage})
    end.
