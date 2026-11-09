-module(opendsc_config_tests).
-include_lib("eunit/include/eunit.hrl").

bootstrap_test() ->
    {ok, C} = opendsc_config:bootstrap(base()),
    ?assertEqual(3868, maps:get(listen_port, C)),
    ?assertEqual(30000, maps:get(tc_ms, C)),
    ?assertEqual(10415, maps:get(vendor_id, C)),
    ?assertEqual({127, 0, 0, 1}, maps:get(listen_address, C)),
    lists:foreach(
        fun({K, V}) ->
            ?assertMatch(
                {error, #{event := <<"config.bootstrap_invalid">>}},
                opendsc_config:bootstrap((base())#{K => V})
            )
        end,
        [
            {listen_port, 0},
            {vendor_id, -1},
            {tc_ms, 0},
            {tw_ms, 5999},
            {capx_timeout_ms, false},
            {dpa_timeout_ms, 0},
            {listen_address, <<"localhost">>},
            {origin_host, <<>>},
            {origin_realm, 123},
            {origin_host, <<"node.example.net\n">>},
            {peers_file, <<>>}
        ]
    ).

alarm_bootstrap_test() ->
    {ok, C} = opendsc_config:bootstrap(base()),
    ?assertEqual(60000, maps:get(alarm_startup_grace_ms, C)),
    ?assertEqual(30000, maps:get(alarm_raise_debounce_ms, C)),
    ?assertEqual(30000, maps:get(alarm_clear_debounce_ms, C)),
    ?assertEqual(300000, maps:get(alarm_duplicate_quiet_ms, C)),
    ?assertEqual(1000, maps:get(alarm_history_limit, C)),
    ?assertEqual(100000, maps:get(alarm_history_disk_limit, C)),
    ?assertEqual(0.60, maps:get(alarm_memory_clear_threshold, C)),
    ?assertEqual(0.70, maps:get(alarm_disk_clear_threshold, C)),
    lists:foreach(
        fun({Key, Invalid}) ->
            ?assertMatch(
                {error, #{event := <<"config.bootstrap_invalid">>}},
                opendsc_config:bootstrap((base())#{Key => Invalid})
            )
        end,
        [
            {alarm_startup_grace_ms, -1},
            {alarm_raise_debounce_ms, 86400001},
            {alarm_clear_debounce_ms, false},
            {alarm_duplicate_quiet_ms, 0},
            {alarm_history_limit, 100001},
            {alarm_history_disk_limit, 0},
            {alarm_history_disk_limit, 1000001},
            {alarm_history_disk_limit, false},
            {alarm_history_disk_limit, 999},
            {alarm_memory_clear_threshold, 0.80},
            {alarm_disk_clear_threshold, -0.01}
        ]
    ).

alarm_history_path_preserved_test() ->
    Path = <<"/var/lib/opendsc/alarm-history.bin">>,
    ?assertMatch(
        {ok, #{alarm_history_path := Path}},
        opendsc_config:bootstrap((base())#{alarm_history_path => Path})
    ).

alarm_history_disk_limit_test() ->
    ?assertMatch(
        {ok, #{alarm_history_limit := 1, alarm_history_disk_limit := 1}},
        opendsc_config:bootstrap((base())#{alarm_history_limit => 1, alarm_history_disk_limit => 1})
    ),
    ?assertMatch(
        {ok, #{alarm_history_disk_limit := 1000000}},
        opendsc_config:bootstrap((base())#{alarm_history_disk_limit => 1000000})
    ),
    ?assertMatch(
        {error, #{event := <<"config.bootstrap_invalid">>, setting := alarm_history_disk_limit}},
        opendsc_config:bootstrap(
            (base())#{alarm_history_limit => 10000, alarm_history_disk_limit => 9999}
        )
    ).

alarm_threshold_override_test() ->
    Previous = application:get_env(os_mon, system_memory_high_watermark),
    try
        ok = application:set_env(os_mon, system_memory_high_watermark, 0.55),
        ?assertMatch(
            {error, #{
                event := <<"config.bootstrap_invalid">>, setting := alarm_memory_clear_threshold
            }},
            opendsc_config:bootstrap(base())
        ),
        ?assertMatch(
            {ok, _},
            opendsc_config:bootstrap((base())#{alarm_memory_clear_threshold => 0.50})
        )
    after
        case Previous of
            {ok, Value} -> application:set_env(os_mon, system_memory_high_watermark, Value);
            undefined -> application:unset_env(os_mon, system_memory_high_watermark)
        end
    end.

disk_threshold_rounding_test() ->
    Previous = application:get_env(os_mon, disk_almost_full_threshold),
    try
        ok = application:set_env(os_mon, disk_almost_full_threshold, 0.804),
        ?assertMatch(
            {error, #{
                event := <<"config.bootstrap_invalid">>, setting := alarm_disk_clear_threshold
            }},
            opendsc_config:bootstrap((base())#{alarm_disk_clear_threshold => 0.803})
        )
    after
        case Previous of
            {ok, Value} -> application:set_env(os_mon, disk_almost_full_threshold, Value);
            undefined -> application:unset_env(os_mon, disk_almost_full_threshold)
        end
    end.

peer_validation_test() ->
    Good = peer(),
    Invalid = [
        maps:remove(<<"id">>, Good),
        Good#{<<"extra">> => true},
        Good#{<<"direction">> => <<"both">>},
        Good#{<<"port">> => 3868},
        Good#{<<"local_address">> => <<"127.0.0.1">>},
        Good#{<<"address">> => <<"hostname">>},
        Good#{<<"id">> => 1}
    ],
    {ok, [P], Ds} = opendsc_config:decode(json:encode(#{<<"peers">> => Invalid ++ [Good]})),
    ?assertEqual(<<"in">>, maps:get(id, P)),
    ?assertEqual(length(Invalid), length(Ds)),
    ?assert(lists:any(fun(#{reason := R}) -> R =:= unknown_field end, Ds)).

duplicates_test() ->
    P = peer(),
    Entries = [
        P#{<<"direction">> => <<"bad">>},
        P,
        P#{<<"origin_host">> => <<"other.example.net">>},
        P#{<<"id">> => <<"other">>, <<"origin_host">> => <<"IN.EXAMPLE.NET">>},
        P#{<<"id">> => <<"shared">>, <<"origin_host">> => <<"shared.example.net">>}
    ],
    {ok, Ps, Ds} = opendsc_config:decode(json:encode(#{<<"peers">> => Entries})),
    ?assertEqual([<<"in">>, <<"shared">>], [maps:get(id, X) || X <- Ps]),
    ?assertEqual(
        [invalid_direction, duplicate_id, duplicate_origin_host],
        [maps:get(reason, X) || X <- Ds]
    ).

outbound_test() ->
    P = (peer())#{
        <<"direction">> => <<"outbound">>,
        <<"port">> => 3869,
        <<"address">> => <<"::1">>,
        <<"local_address">> => <<"0:0:0:0:0:0:0:1">>
    },
    {ok, [C], []} = opendsc_config:decode(json:encode(#{<<"peers">> => [P]})),
    ?assertEqual(maps:get(address, C), maps:get(local_address, C)),
    lists:foreach(
        fun(Bad) ->
            {ok, [], [_]} = opendsc_config:decode(json:encode(#{<<"peers">> => [Bad]}))
        end,
        [
            maps:remove(<<"port">>, P),
            P#{<<"port">> => 65536},
            P#{<<"local_address">> => <<"127.0.0.1">>}
        ]
    ).

file_policy_test() ->
    lists:foreach(
        fun(Bin) ->
            ?assertMatch(
                {error, #{event := <<"config.peers_file_invalid">>}},
                opendsc_config:decode(Bin)
            )
        end,
        [<<"{">>, <<"[]">>, <<"{}">>, <<"{\"peers\":false}">>]
    ),
    ?assertEqual({ok, [], []}, opendsc_config:decode(<<"{\"peers\":[],\"extra\":true}">>)),
    Missing = filename:join([test_dir(), "missing.json"]),
    ?assertMatch(
        {ok, [], [#{event := <<"config.peers_file_missing">>}]},
        opendsc_config:read_peers(Missing)
    ),
    ?assertMatch(
        {error, #{event := <<"config.peers_file_read_failed">>}},
        opendsc_config:read_peers(test_dir())
    ).

operational_route_contract_test() ->
    Peer = peer(),
    PeerOnly = #{<<"peers">> => [Peer]},
    {ok, #{peers := [_], routes := []}, []} =
        opendsc_config:decode_operational(json:encode(PeerOnly)),
    {ok, #{peers := [_], routes := []}, []} =
        opendsc_config:decode_operational(json:encode(PeerOnly#{<<"routes">> => []})),
    Routes = [
        #{<<"realm">> => <<"home.example.net">>, <<"peer_id">> => <<"in">>},
        #{<<"realm">> => <<"HOME.EXAMPLE.NET">>, <<"peer_id">> => <<"in">>},
        #{<<"realm">> => <<"other.example.net">>, <<"peer_id">> => <<"missing">>},
        #{<<"realm">> => <<"invalid realm">>, <<"peer_id">> => <<"in">>},
        #{<<"realm">> => <<"empty.example.net">>, <<"peer_id">> => <<>>},
        #{<<"realm">> => <<"missing-peer.example.net">>},
        #{
            <<"realm">> => <<"extra.example.net">>,
            <<"peer_id">> => <<"in">>,
            <<"secret-route-field">> => <<"synthetic-route-secret">>
        }
    ],
    {ok,
        #{
            peers := [_],
            routes := [
                #{
                    realm := <<"home.example.net">>,
                    peer_id := <<"in">>
                }
            ]
        },
        Diagnostics} =
        opendsc_config:decode_operational(json:encode(PeerOnly#{<<"routes">> => Routes})),
    ?assertEqual(
        [
            duplicate_realm,
            unknown_peer,
            invalid_identity,
            invalid_peer_id,
            missing_field,
            unknown_field
        ],
        [maps:get(reason, D) || D <- Diagnostics]
    ),
    ?assertEqual([2, 3, 4, 5, 6, 7], [maps:get(index, D) || D <- Diagnostics]),
    Formatted = iolist_to_binary(
        opendsc_json_formatter:format(
            #{level => warning, msg => {report, lists:last(Diagnostics)}, meta => #{}}, #{}
        )
    ),
    ?assertEqual(nomatch, binary:match(Formatted, <<"synthetic-route-secret">>)),
    ?assertMatch(
        {error, #{event := <<"config.peers_file_invalid">>}},
        opendsc_config:decode_operational(json:encode(PeerOnly#{<<"routes">> => null}))
    ),
    Missing = filename:join(
        test_dir(),
        "missing-operational-" ++
            integer_to_list(erlang:unique_integer([positive])) ++ ".json"
    ),
    ?assertMatch(
        {ok, #{peers := [], routes := []}, [#{event := <<"config.peers_file_missing">>}]},
        opendsc_config:read_operational(Missing)
    ).

identity_test() ->
    ?assertEqual(
        opendsc_config:identity(<<"IN.Example.Net">>),
        opendsc_config:identity(<<"in.example.net">>)
    ).

invalid_context_test() ->
    P = (peer())#{<<"extra">> => <<"synthetic-config-secret">>},
    {ok, [], [D]} = opendsc_config:decode(json:encode(#{<<"peers">> => [P]})),
    ?assertEqual(<<"in">>, maps:get(peer_id, D)),
    ?assertEqual(<<"in.example.net">>, maps:get(configured_origin_host, D)),
    ?assertEqual({127, 0, 0, 1}, maps:get(remote_address, D)),
    ?assertEqual(configuration, maps:get(identity_source, D)),
    ?assertEqual(inbound, maps:get(direction, D)),
    ?assertEqual(
        nomatch,
        binary:match(
            iolist_to_binary(
                opendsc_json_formatter:format(
                    #{level => warning, msg => {report, D}, meta => #{}}, #{}
                )
            ),
            <<"synthetic-config-secret">>
        )
    ).

bootstrap_contract_test() ->
    {ok, C} = opendsc_config:bootstrap(base()),
    ?assertEqual(
        #{
            listen_port => 3868,
            vendor_id => 10415,
            tc_ms => 30000,
            tw_ms => 30000,
            capx_timeout_ms => 5000,
            dpa_timeout_ms => 2000
        },
        maps:with(
            [
                listen_port,
                vendor_id,
                tc_ms,
                tw_ms,
                capx_timeout_ms,
                dpa_timeout_ms
            ],
            C
        )
    ),
    lists:foreach(
        fun(K) ->
            ?assertMatch(
                {error, #{setting := K, reason := missing_field}},
                opendsc_config:bootstrap(maps:remove(K, base()))
            )
        end,
        [origin_host, origin_realm, listen_address, peers_file]
    ),
    lists:foreach(
        fun(K) ->
            lists:foreach(
                fun(V) ->
                    ?assertMatch(
                        {error, #{setting := K}},
                        opendsc_config:bootstrap((base())#{K => V})
                    )
                end,
                [null, false, <<"1">>, 1.5, -1]
            )
        end,
        [listen_port, vendor_id, tc_ms, tw_ms, capx_timeout_ms, dpa_timeout_ms]
    ),
    lists:foreach(
        fun({K, V}) ->
            ?assertMatch(
                {error, #{setting := K}},
                opendsc_config:bootstrap((base())#{K => V})
            )
        end,
        [
            {listen_port, 65536},
            {vendor_id, 16#100000000},
            {peers_file, [invalid_atom]},
            {peers_file, <<0>>}
        ]
    ),
    {ok, Max} = opendsc_config:bootstrap((base())#{
        listen_address => <<"::1">>,
        listen_port => 65535,
        vendor_id => 16#FFFFFFFF,
        tw_ms => 6000,
        peers_file => "peers.json"
    }),
    ?assertEqual({0, 0, 0, 0, 0, 0, 0, 1}, maps:get(listen_address, Max)).

peer_field_contract_test() ->
    P = peer(),
    Required = [<<"id">>, <<"origin_host">>, <<"origin_realm">>, <<"direction">>, <<"address">>],
    Missing = [maps:remove(K, P) || K <- Required],
    BadTypes = [P#{K => V} || K <- Required, V <- [null, false, 1, [], #{}]],
    Empty = [P#{K => <<>>} || K <- Required],
    Invalid = Missing ++ BadTypes ++ Empty ++ [null, [], false, 1],
    {ok, [Retained], Ds} = opendsc_config:decode(
        json:encode(
            #{<<"peers">> => Invalid ++ [P]}
        )
    ),
    ?assertEqual(<<"in">>, maps:get(id, Retained)),
    ?assertEqual(lists:seq(1, length(Invalid)), [maps:get(index, D) || D <- Ds]),
    ?assertEqual(length(Invalid), length(Ds)),
    Out = P#{<<"direction">> => <<"outbound">>, <<"port">> => 1},
    InvalidOut =
        [Out#{<<"port">> => V} || V <- [0, 65536, 1.5, <<"3868">>, null]] ++
            [Out#{<<"local_address">> => V} || V <- [false, <<"localhost">>, <<"::1">>]],
    {ok, [], OutDs} = opendsc_config:decode(json:encode(#{<<"peers">> => InvalidOut})),
    ?assertEqual(length(InvalidOut), length(OutDs)),
    {ok, [Last], []} = opendsc_config:decode(
        json:encode(
            #{<<"peers">> => [Out#{<<"port">> => 65535}]}
        )
    ),
    ?assertEqual(65535, maps:get(port, Last)).

identity_boundaries_test() ->
    Valid = [<<"a">>, <<"Ab-C.example.">>, binary:copy(<<"a">>, 63)],
    Invalid = [
        <<"-a.net">>,
        <<"a-.net">>,
        <<"a..net">>,
        <<"a_b.net">>,
        <<"a.net\n">>,
        binary:copy(<<"a">>, 64),
        binary:copy(<<"a.">>, 128)
    ],
    lists:foreach(
        fun(H) ->
            ?assertMatch(
                {ok, [_], []},
                opendsc_config:decode(
                    json:encode(
                        #{<<"peers">> => [(peer())#{<<"origin_host">> => H}]}
                    )
                )
            )
        end,
        Valid
    ),
    lists:foreach(
        fun(H) ->
            ?assertMatch(
                {ok, [], [#{reason := invalid_identity}]},
                opendsc_config:decode(
                    json:encode(
                        #{<<"peers">> => [(peer())#{<<"origin_host">> => H}]}
                    )
                )
            )
        end,
        Invalid
    ),
    P = peer(),
    Out = P#{
        <<"id">> => <<"out">>,
        <<"direction">> => <<"outbound">>,
        <<"origin_host">> => <<"IN.EXAMPLE.NET">>,
        <<"port">> => 3868
    },
    {ok, [First], [#{index := 2, reason := duplicate_origin_host}]} =
        opendsc_config:decode(json:encode(#{<<"peers">> => [P, Out]})),
    ?assertEqual(<<"in.example.net">>, maps:get(origin_host, First)).

read_counts_test() ->
    File = filename:join(
        test_dir(),
        "config-unit-" ++
            integer_to_list(erlang:unique_integer([positive])) ++ ".json"
    ),
    try
        ok = file:write_file(File, json:encode(#{<<"peers">> => [null, peer(), peer()]})),
        {ok, [_], [#{index := 1}, #{index := 3}, Loaded]} = opendsc_config:read_peers(File),
        ?assertEqual(
            #{event => <<"config.peers_loaded">>, path => File, loaded => 1, skipped => 2},
            Loaded
        ),
        lists:foreach(
            fun(B) ->
                ok = file:write_file(File, B),
                ?assertMatch({error, #{path := File}}, opendsc_config:read_peers(File))
            end,
            [<<"{\"peers\":null}">>, <<"{\"peers\":{}}">>, <<"{} trailing">>, <<255>>]
        )
    after
        ok = file:delete(File)
    end.

base() ->
    #{
        origin_host => <<"opendsc.example.net">>,
        origin_realm => <<"example.net">>,
        listen_address => <<"127.0.0.1">>,
        peers_file => <<"peers.json">>
    }.
peer() ->
    #{
        <<"id">> => <<"in">>,
        <<"origin_host">> => <<"in.example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"address">> => <<"127.0.0.1">>
    }.
test_dir() -> filename:dirname(code:which(?MODULE)).
