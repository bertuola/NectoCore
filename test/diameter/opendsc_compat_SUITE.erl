-module(opendsc_compat_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").
-export([
    all/0,
    init_per_suite/1,
    end_per_suite/1,
    init_per_testcase/2,
    end_per_testcase/2,
    inbound_ipv4/1,
    inbound_ipv6/1,
    rejects_unknown/1,
    delegation_surface/1,
    outbound_ipv4/1,
    outbound_ipv6/1,
    failed_exchange_ipv4/1,
    failed_exchange_ipv6/1,
    reserve_then_reject/2,
    lifecycle_ipv4/1,
    lifecycle_ipv6/1,
    concurrency_ipv4/1,
    concurrency_ipv6/1,
    disconnect_ipv4/1,
    disconnect_ipv6/1,
    restart_ipv4/1,
    restart_ipv6/1,
    restart_shutdown_frames/1,
    inbound_timeout_ipv4/1,
    inbound_timeout_ipv6/1,
    incoming_disconnect_ipv4/1,
    incoming_disconnect_ipv6/1,
    silent_watchdog_ipv4/1,
    silent_watchdog_ipv6/1,
    service_state_code_change/1
]).

all() ->
    [
        inbound_ipv4,
        inbound_ipv6,
        rejects_unknown,
        delegation_surface,
        outbound_ipv4,
        outbound_ipv6,
        failed_exchange_ipv4,
        failed_exchange_ipv6,
        lifecycle_ipv4,
        lifecycle_ipv6,
        concurrency_ipv4,
        concurrency_ipv6,
        disconnect_ipv4,
        disconnect_ipv6,
        restart_ipv4,
        restart_ipv6,
        restart_shutdown_frames,
        inbound_timeout_ipv4,
        inbound_timeout_ipv6,
        incoming_disconnect_ipv4,
        incoming_disconnect_ipv6,
        silent_watchdog_ipv4,
        silent_watchdog_ipv6,
        service_state_code_change
    ].
init_per_suite(Config) ->
    {ok, _} = application:ensure_all_started(diameter),
    Config.
end_per_suite(_) -> ok.
init_per_testcase(TestCase, Config) ->
    Context =
        case {os:type(), TestCase} of
            {{unix, linux}, restart_ipv4} ->
                opendsc_alarm_disk_test_support:start_ct_service();
            {{unix, linux}, restart_ipv6} ->
                opendsc_alarm_disk_test_support:start_ct_service();
            _ ->
                undefined
        end,
    [{f5_ct_service, Context} | Config].
end_per_testcase(_, Config) ->
    opendsc:stop(),
    case proplists:get_value(f5_ct_service, Config) of
        undefined -> ok;
        Context -> opendsc_alarm_disk_test_support:stop_ct_service(Context)
    end.
inbound_ipv4(_) -> inbound({127, 0, 0, 1}, inet).
inbound_ipv6(_) -> inbound({0, 0, 0, 0, 0, 0, 0, 1}, inet6).
rejects_unknown(_) -> inbound({127, 0, 0, 1}, inet, reject).
outbound_ipv4(_) -> outbound({127, 0, 0, 1}, inet).
outbound_ipv6(_) -> outbound({0, 0, 0, 0, 0, 0, 0, 1}, inet6).
failed_exchange_ipv4(_) -> failed_exchange({127, 0, 0, 1}, inet).
failed_exchange_ipv6(_) -> failed_exchange({0, 0, 0, 0, 0, 0, 0, 1}, inet6).
lifecycle_ipv4(_) -> lifecycle({127, 0, 0, 1}, inet).
lifecycle_ipv6(_) -> lifecycle({0, 0, 0, 0, 0, 0, 0, 1}, inet6).
concurrency_ipv4(_) -> concurrency({127, 0, 0, 1}, inet).
concurrency_ipv6(_) -> concurrency({0, 0, 0, 0, 0, 0, 0, 1}, inet6).
disconnect_ipv4(_) -> disconnect_ordering({127, 0, 0, 1}, inet).
disconnect_ipv6(_) -> disconnect_ordering({0, 0, 0, 0, 0, 0, 0, 1}, inet6).
restart_ipv4(C) -> restart(C, {127, 0, 0, 1}, inet).
restart_ipv6(C) -> restart(C, {0, 0, 0, 0, 0, 0, 0, 1}, inet6).
restart_shutdown_frames(_) ->
    Dpr = opendsc_test_peer:packet([
        'DPR',
        {'Origin-Host', <<"opendsc.example.net">>},
        {'Origin-Realm', <<"example.net">>},
        {'Disconnect-Cause', 2}
    ]),
    assert_shutdown_frame(<<>>, ok),
    assert_shutdown_frame(Dpr, ok),
    assert_shutdown_frame(
        opendsc_test_peer:cer(<<"in.example.net">>, <<"example.net">>, {127, 0, 0, 1}),
        invalid
    ).
inbound_timeout_ipv4(_) -> inbound_timeout({127, 0, 0, 1}, inet).
inbound_timeout_ipv6(_) -> inbound_timeout({0, 0, 0, 0, 0, 0, 0, 1}, inet6).
incoming_disconnect_ipv4(_) -> incoming_disconnect({127, 0, 0, 1}, inet).
incoming_disconnect_ipv6(_) -> incoming_disconnect({0, 0, 0, 0, 0, 0, 0, 1}, inet6).
silent_watchdog_ipv4(_) -> silent_watchdog({127, 0, 0, 1}, inet).
silent_watchdog_ipv6(_) -> silent_watchdog({0, 0, 0, 0, 0, 0, 0, 1}, inet6).
service_state_code_change(_) ->
    LegacyState = #{
        config => #{},
        backends => [],
        services => #{},
        stopping => false,
        stopped => false,
        waiters => [],
        transport_refs => #{},
        listener_refs => #{}
    },
    {ok, Upgraded} = opendsc_service:code_change(old, LegacyState, []),
    ?assertEqual(1, maps:get(state_version, Upgraded)),
    ?assertEqual(LegacyState, maps:remove(state_version, Upgraded)),
    ?assertEqual(
        {error, {unsupported_state_version, 2}},
        opendsc_service:code_change(old, #{state_version => 2}, [])
    ).
reserve_then_reject(Ref, Caps) ->
    ok = opendsc_diameter_cb:capabilities(Ref, Caps),
    5010.

failed_exchange(Address, Family) ->
    Service = {?MODULE, Family, failed_exchange},
    Peer = #{
        id => <<"in">>,
        origin_host => <<"in.example.net">>,
        origin_realm => <<"example.net">>,
        direction => inbound,
        address => Address
    },
    {ok, R} = opendsc_registry:start_link([Peer]),
    Port = free_port(Address, Family),
    true = diameter:subscribe(Service),
    ok = diameter:start_service(
        Service,
        [
            {'Origin-Host', <<"opendsc.example.net">>},
            {'Origin-Realm', <<"example.net">>},
            {'Vendor-Id', 10415},
            {'Product-Name', <<"OpenDSC">>},
            {'Auth-Application-Id', [16#FFFFFFFF]},
            {restrict_connections, false},
            {application, [
                {alias, relay}, {dictionary, diameter_gen_relay}, {module, opendsc_test_peer}
            ]}
        ]
    ),
    try
        ok = opendsc_registry:prepare_listener(),
        {ok, Ref} = diameter:add_transport(
            Service,
            {listen, [
                {transport_module, opendsc_transport},
                {transport_config, [{ip, Address}, {port, Port}, Family]},
                {capabilities_cb, {?MODULE, reserve_then_reject, []}},
                {capx_timeout, 1000}
            ]}
        ),
        ok = opendsc_registry:await_listener(),
        lists:foreach(
            fun(_) ->
                {ok, S} = gen_tcp:connect(Address, Port, [Family, binary, {active, false}], 1000),
                try
                    CER = [
                        'CER',
                        {'Origin-Host', <<"in.example.net">>},
                        {'Origin-Realm', <<"example.net">>},
                        {'Host-IP-Address', [Address]},
                        {'Vendor-Id', 10415},
                        {'Product-Name', <<"test">>},
                        {'Auth-Application-Id', [16#FFFFFFFF]}
                    ],
                    ok = gen_tcp:send(S, opendsc_test_peer:packet(CER)),
                    {ok, #diameter_packet{msg = CEA}} = opendsc_test_peer:recv(S, 2000),
                    ?assertEqual(5010, diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA)),
                    ?assertEqual({error, closed}, gen_tcp:recv(S, 0, 1000))
                after
                    gen_tcp:close(S)
                end,
                _ = event(
                    Service,
                    fun
                        ({closed, _, _, _}) -> true;
                        (_) -> false
                    end,
                    1000
                )
            end,
            lists:seq(1, 4)
        ),
        timer:sleep(1100),
        ?assertEqual(1, owner_count()),
        ok = diameter:remove_transport(Service, Ref),
        ok = opendsc_registry:prepare_listener(),
        {ok, _} = diameter:add_transport(
            Service,
            {listen, [
                {transport_module, opendsc_transport},
                {transport_config, [{ip, Address}, {port, Port}, Family]},
                {capabilities_cb, {opendsc_diameter_cb, capabilities, []}},
                {capx_timeout, 1000}
            ]}
        ),
        ok = opendsc_registry:await_listener(),
        {ok, Good} = gen_tcp:connect(Address, Port, [Family, binary, {active, false}], 1000),
        try
            ok = gen_tcp:send(
                Good,
                opendsc_test_peer:cer(
                    <<"in.example.net">>, <<"example.net">>, Address
                )
            ),
            {ok, #diameter_packet{msg = Accepted}} = opendsc_test_peer:recv(Good, 2000),
            ?assertEqual(2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', Accepted))
        after
            gen_tcp:close(Good)
        end
    after
        diameter:stop_service(Service),
        diameter:remove_transport(Service, true),
        diameter:unsubscribe(Service),
        gen_server:stop(R)
    end.

delegation_surface(_) ->
    {ok, R} = opendsc_registry:start_link([]),
    try
        {ok, L} = opendsc_socket:listen(0, [binary, {active, false}, {ip, {127, 0, 0, 1}}]),
        try
            {ok, {_, Port}} = opendsc_socket:sockname(L),
            {ok, C} = opendsc_socket:connect({127, 0, 0, 1}, Port, [binary, {active, false}]),
            {ok, S} = opendsc_socket:accept(L),
            try
                ok = opendsc_socket:setopts(S, [{active, false}]),
                ?assertMatch({ok, _}, opendsc_socket:peername(C)),
                ?assertMatch({ok, _}, opendsc_socket:getstat(C)),
                ok = opendsc_socket:send(C, <<"unchanged">>),
                ?assertEqual({ok, <<"unchanged">>}, gen_tcp:recv(S, 9, 1000))
            after
                opendsc_socket:close(C),
                opendsc_socket:close(S)
            end
        after
            opendsc_socket:close(L)
        end
    after
        gen_server:stop(R)
    end.

outbound(Address, Family) ->
    Service = {?MODULE, Family, outbound},
    Peer = #{
        id => <<"out">>,
        origin_host => <<"out.example.net">>,
        origin_realm => <<"example.net">>,
        direction => outbound,
        address => Address
    },
    {ok, R} = opendsc_registry:start_link([Peer]),
    {ok, L} = gen_tcp:listen(0, [Family, binary, {ip, Address}, {active, false}]),
    {ok, {_, Port}} = inet:sockname(L),
    true = diameter:subscribe(Service),
    ok = diameter:start_service(
        Service,
        [
            {'Origin-Host', <<"opendsc.example.net">>},
            {'Origin-Realm', <<"example.net">>},
            {'Vendor-Id', 10415},
            {'Product-Name', <<"OpenDSC">>},
            {'Auth-Application-Id', [16#FFFFFFFF]},
            {application, [
                {alias, relay}, {dictionary, diameter_gen_relay}, {module, opendsc_test_peer}
            ]}
        ]
    ),
    try
        {ok, _} = diameter:add_transport(
            Service,
            {connect, [
                {transport_module, opendsc_transport},
                {transport_config, [
                    {opendsc_peer, Peer}, {ip, Address}, {raddr, Address}, {rport, Port}, Family
                ]},
                {capabilities_cb, {opendsc_diameter_cb, capabilities, []}},
                {capx_timeout, 1000}
            ]}
        ),
        {ok, S} = gen_tcp:accept(L, 1000),
        try
            {ok, #diameter_packet{header = H, msg = CER}} = opendsc_test_peer:recv(S, 2000),
            ?assertEqual([Address], diameter_gen_base_rfc6733:'#get-'('Host-IP-Address', CER)),
            Reply = #diameter_packet{
                header = H#diameter_header{is_request = false},
                msg = [
                    'CEA',
                    {'Result-Code', 2001},
                    {'Origin-Host', <<"out.example.net">>},
                    {'Origin-Realm', <<"example.net">>},
                    {'Host-IP-Address', [Address]},
                    {'Vendor-Id', 10415},
                    {'Product-Name', <<"test">>},
                    {'Auth-Application-Id', [16#FFFFFFFF]}
                ]
            },
            ok = gen_tcp:send(S, opendsc_test_peer:packet(Reply)),
            receive
                #diameter_event{service = Service, info = {up, _, _, _, _}} -> ok
            after 2000 -> ct:fail(outbound_not_admitted)
            end
        after
            gen_tcp:close(S)
        end
    after
        diameter:stop_service(Service),
        diameter:remove_transport(Service, true),
        diameter:unsubscribe(Service),
        gen_tcp:close(L),
        gen_server:stop(R)
    end.

inbound(Address, Family) -> inbound(Address, Family, admit).
inbound(Address, Family, Mode) ->
    Service = {?MODULE, Family},
    Peer = #{
        id => <<"in">>,
        origin_host => <<"in.example.net">>,
        origin_realm => <<"example.net">>,
        direction => inbound,
        address => Address
    },
    Peers =
        case Mode of
            admit -> [Peer];
            reject -> []
        end,
    {ok, Registry} = opendsc_registry:start_link(Peers),
    Port = free_port(Address, Family),
    Options = [
        {'Origin-Host', <<"opendsc.example.net">>},
        {'Origin-Realm', <<"example.net">>},
        {'Vendor-Id', 10415},
        {'Product-Name', <<"OpenDSC">>},
        {'Auth-Application-Id', [16#FFFFFFFF]},
        {restrict_connections, false},
        {application, [
            {alias, relay},
            {dictionary, diameter_gen_relay},
            {module, opendsc_test_peer}
        ]}
    ],
    ok = diameter:start_service(Service, Options),
    try
        ok = opendsc_registry:prepare_listener(),
        {ok, _} = diameter:add_transport(
            Service,
            {listen, [
                {transport_module, opendsc_transport},
                {transport_config, [{ip, Address}, {port, Port}, Family]},
                {capabilities_cb, {opendsc_diameter_cb, capabilities, []}},
                {capx_timeout, 1000}
            ]}
        ),
        ok = opendsc_registry:await_listener(),
        {ok, S} = gen_tcp:connect(Address, Port, [Family, binary, {active, false}], 1000),
        try
            ok = gen_tcp:send(
                S,
                opendsc_test_peer:packet(
                    [
                        'CER',
                        {'Origin-Host', <<"in.example.net">>},
                        {'Origin-Realm', <<"example.net">>},
                        {'Host-IP-Address', [Address]},
                        {'Vendor-Id', 10415},
                        {'Product-Name', <<"test">>},
                        {'Auth-Application-Id', [16#FFFFFFFF]}
                    ]
                )
            ),
            {ok, #diameter_packet{msg = CEA}} = opendsc_test_peer:recv(S, 2000),
            case Mode of
                admit ->
                    ?assertEqual(2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA)),
                    ?assertEqual(
                        [Address], diameter_gen_base_rfc6733:'#get-'('Host-IP-Address', CEA)
                    ),
                    {ok, S2} = gen_tcp:connect(
                        Address, Port, [Family, binary, {active, false}], 1000
                    ),
                    try
                        ok = gen_tcp:send(
                            S2,
                            opendsc_test_peer:packet(
                                [
                                    'CER',
                                    {'Origin-Host', <<"in.example.net">>},
                                    {'Origin-Realm', <<"example.net">>},
                                    {'Host-IP-Address', [Address]},
                                    {'Vendor-Id', 10415},
                                    {'Product-Name', <<"test">>},
                                    {'Auth-Application-Id', [16#FFFFFFFF]}
                                ]
                            )
                        ),
                        ?assertEqual({error, closed}, gen_tcp:recv(S2, 0, 2000))
                    after
                        gen_tcp:close(S2)
                    end;
                reject ->
                    ?assertEqual(3010, diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA)),
                    ?assertEqual({error, closed}, gen_tcp:recv(S, 0, 2000))
            end
        after
            gen_tcp:close(S)
        end
    after
        diameter:stop_service(Service),
        diameter:remove_transport(Service, true),
        gen_server:stop(Registry)
    end.

free_port(Address, Family) ->
    {ok, S} = gen_tcp:listen(0, [Family, {ip, Address}, {active, false}]),
    {ok, {_, Port}} = inet:sockname(S),
    ok = gen_tcp:close(S),
    Port.

with_service(Address, Family, Peers, Fun) ->
    Name = {?MODULE, make_ref()},
    {ok, R} = opendsc_registry:start_link(
        {#{tc_ms => 1000, tw_ms => 6000, capx_timeout_ms => 1000, dpa_timeout_ms => 200}, Peers}
    ),
    true = diameter:subscribe(Name),
    ok = diameter:start_service(Name, [
        {'Origin-Host', <<"opendsc.example.net">>},
        {'Origin-Realm', <<"example.net">>},
        {'Vendor-Id', 10415},
        {'Product-Name', <<"OpenDSC">>},
        {'Auth-Application-Id', [16#FFFFFFFF]},
        {restrict_connections, false},
        {application, [
            {alias, relay},
            {dictionary, diameter_gen_relay},
            {module, opendsc_diameter_cb}
        ]}
    ]),
    try
        Fun(Name, Address, Family)
    after
        diameter:stop_service(Name),
        diameter:remove_transport(Name, true),
        drain_events(Name),
        diameter:unsubscribe(Name),
        gen_server:stop(R)
    end.

options(Config) ->
    [
        {transport_module, opendsc_transport},
        {transport_config, Config},
        {capabilities_cb, {opendsc_diameter_cb, capabilities, []}},
        {disconnect_cb, {opendsc_diameter_cb, disconnect, [200]}},
        {connect_timer, 1000},
        {watchdog_timer, 6000},
        {capx_timeout, 1000},
        {dpa_timeout, 200}
    ].

concurrency(Address, Family) ->
    P = #{
        id => <<"in">>,
        origin_host => <<"in.example.net">>,
        origin_realm => <<"example.net">>,
        direction => inbound,
        address => Address
    },
    with_service(Address, Family, [P], fun(Name, _, _) ->
        Port = free_port(Address, Family),
        ok = opendsc_registry:prepare_listener(),
        ListenOptions = [
            {capx_timeout, 5000}
            | proplists:delete(capx_timeout, options([{ip, Address}, {port, Port}, Family]))
        ],
        {ok, Ref} = diameter:add_transport(Name, {listen, ListenOptions}),
        ok = opendsc_registry:await_listener(),
        Sockets = [
            begin
                {ok, S} = gen_tcp:connect(Address, Port, [Family, binary, {active, false}], 1000),
                S
            end
         || _ <- lists:seq(1, 16)
        ],
        try
            lists:foreach(
                fun(S) ->
                    ok = gen_tcp:send(
                        S,
                        opendsc_test_peer:cer(
                            <<"in.example.net">>, <<"example.net">>, Address
                        )
                    )
                end,
                Sockets
            ),
            Results = [{S, opendsc_test_peer:recv(S, 2000)} || S <- Sockets],
            [Winner] = [
                S
             || {S, {ok, #diameter_packet{msg = CEA}}} <- Results,
                diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA) =:= 2001
            ],
            ?assertEqual(15, length([S || {S, {error, closed}} <- Results])),
            _ = event(
                Name,
                fun
                    ({up, _, _, _, _}) -> true;
                    (_) -> false
                end,
                2000
            ),
            ?assertEqual(
                1,
                length([
                    W
                 || #{peer := Peer} = W <- diameter:which_watchdogs(Name),
                    is_pid(Peer)
                ])
            ),
            gen_tcp:close(Winner),
            _ = event(
                Name,
                fun
                    ({down, _, _, _}) -> true;
                    (_) -> false
                end,
                2000
            ),
            lists:foreach(
                fun(_) ->
                    {ok, S} = gen_tcp:connect(
                        Address, Port, [Family, binary, {active, false}], 1000
                    ),
                    try
                        ok = gen_tcp:send(
                            S,
                            opendsc_test_peer:cer(
                                <<"in.example.net">>, <<"example.net">>, Address
                            )
                        ),
                        {ok, #diameter_packet{msg = CEA}} = opendsc_test_peer:recv(S, 2000),
                        ?assertEqual(2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA)),
                        _ = event(
                            Name,
                            fun
                                ({watchdog, _, _, {initial, okay}, _}) -> true;
                                (_) -> false
                            end,
                            2000
                        )
                    after
                        gen_tcp:close(S)
                    end,
                    _ = event(
                        Name,
                        fun
                            ({down, _, _, _}) -> true;
                            (_) -> false
                        end,
                        2000
                    )
                end,
                lists:seq(1, 3)
            ),
            ok = diameter:remove_transport(Name, Ref),
            ok = diameter:stop_service(Name),
            drain_events(Name),
            ok = diameter:remove_transport(Name, true),
            ?assertEqual(undefined, diameter:service_info(Name, transport))
        after
            lists:foreach(fun gen_tcp:close/1, Sockets)
        end
    end).

lifecycle(Address, Family) ->
    {ok, L} = gen_tcp:listen(0, [Family, binary, {ip, Address}, {active, false}]),
    {ok, {_, Port}} = inet:sockname(L),
    P = #{
        id => <<"out">>,
        origin_host => <<"out.example.net">>,
        origin_realm => <<"example.net">>,
        direction => outbound,
        address => Address,
        port => Port
    },
    try
        with_service(Address, Family, [P], fun(Name, _, _) ->
            {ok, _} = diameter:add_transport(
                Name,
                {connect,
                    options([
                        {opendsc_peer, P}, {raddr, Address}, {rport, Port}, Family
                    ])}
            ),
            {ok, First} = gen_tcp:accept(L, 2000),
            Start = erlang:monotonic_time(millisecond),
            try
                {ok, _} = opendsc_test_peer:recv(First, 1000),
                ?assertEqual({error, closed}, gen_tcp:recv(First, 0, 2500)),
                ?assert(erlang:monotonic_time(millisecond) - Start >= 900)
            after
                gen_tcp:close(First)
            end,
            {ok, Open} = gen_tcp:accept(L, 3000),
            try
                cea(Open, Address),
                _ = event(
                    Name,
                    fun
                        ({up, _, _, _, _}) -> true;
                        (_) -> false
                    end,
                    2000
                ),
                ClosedAt = erlang:monotonic_time(millisecond),
                gen_tcp:close(Open),
                {ok, Recovered} = gen_tcp:accept(L, 10000),
                Delay = erlang:monotonic_time(millisecond) - ClosedAt,
                ?assert(Delay >= 3800 andalso Delay < 9000),
                try
                    cea(Recovered, Address),
                    _ = event(
                        Name,
                        fun
                            ({watchdog, _, _, {down, reopen}, _}) -> true;
                            (_) -> false
                        end,
                        2000
                    ),
                    lists:foreach(
                        fun(_) ->
                            dwa(Recovered),
                            ?assertEqual(reopen, connection_state(Name))
                        end,
                        [1, 2]
                    ),
                    dwa(Recovered),
                    _ = event(
                        Name,
                        fun
                            ({watchdog, _, _, {reopen, okay}, _}) -> true;
                            (_) -> false
                        end,
                        2000
                    ),
                    ?assertEqual(okay, connection_state(Name)),
                    ok = gen_tcp:send(
                        Recovered,
                        opendsc_test_peer:packet(
                            [
                                'DPR',
                                {'Origin-Host', <<"out.example.net">>},
                                {'Origin-Realm', <<"example.net">>},
                                {'Disconnect-Cause', 2}
                            ]
                        )
                    ),
                    {ok, #diameter_packet{msg = DPA}} = opendsc_test_peer:recv(Recovered, 2000),
                    ?assertEqual(2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', DPA)),
                    gen_tcp:close(Recovered),
                    _ = event(
                        Name,
                        fun
                            ({down, _, _, _}) -> true;
                            (_) -> false
                        end,
                        2000
                    ),
                    RetryAt = erlang:monotonic_time(millisecond),
                    {ok, Again} = gen_tcp:accept(L, 3000),
                    ?assert(erlang:monotonic_time(millisecond) - RetryAt >= 800),
                    try
                        cea(Again, Address),
                        _ = event(
                            Name,
                            fun
                                ({watchdog, _, _, {initial, okay}, _}) -> true;
                                (_) -> false
                            end,
                            2000
                        )
                    after
                        gen_tcp:close(Again)
                    end
                after
                    gen_tcp:close(Recovered)
                end
            after
                gen_tcp:close(Open)
            end
        end)
    after
        gen_tcp:close(L)
    end.

connection_state(Name) ->
    [#{state := State}] = diameter:which_watchdogs(Name),
    State.
silent_watchdog(Address, Family) ->
    {ok, L} = gen_tcp:listen(0, [Family, binary, {ip, Address}, {active, false}]),
    {ok, {_, Port}} = inet:sockname(L),
    P = #{
        id => <<"out">>,
        origin_host => <<"out.example.net">>,
        origin_realm => <<"example.net">>,
        direction => outbound,
        address => Address,
        port => Port
    },
    try
        with_service(Address, Family, [P], fun(Name, _, _) ->
            {ok, _} = diameter:add_transport(
                Name,
                {connect,
                    options([
                        {opendsc_peer, P}, {raddr, Address}, {rport, Port}, Family
                    ])}
            ),
            {ok, S} = gen_tcp:accept(L, 2000),
            try
                cea(S, Address),
                _ = event(
                    Name,
                    fun
                        ({up, _, _, _, _}) -> true;
                        (_) -> false
                    end,
                    1000
                ),
                Start = erlang:monotonic_time(millisecond),
                {ok, #diameter_packet{header = H}} = opendsc_test_peer:recv(S, 10000),
                ?assertEqual(280, H#diameter_header.cmd_code),
                DwrAt = erlang:monotonic_time(millisecond),
                ?assert(DwrAt - Start >= 3800 andalso DwrAt - Start < 9000),
                _ = event(
                    Name,
                    fun
                        ({watchdog, _, _, {okay, suspect}, _}) -> true;
                        (_) -> false
                    end,
                    10000
                ),
                SuspectAt = erlang:monotonic_time(millisecond),
                ?assert(SuspectAt - DwrAt >= 3800 andalso SuspectAt - DwrAt < 9000),
                _ = event(
                    Name,
                    fun
                        ({watchdog, _, _, {suspect, down}, _}) -> true;
                        (_) -> false
                    end,
                    10000
                ),
                DownAt = erlang:monotonic_time(millisecond),
                ?assert(DownAt - SuspectAt >= 3800 andalso DownAt - SuspectAt < 9000),
                ?assertEqual({error, closed}, gen_tcp:recv(S, 0, 1000)),
                ?assert(erlang:monotonic_time(millisecond) - DownAt < 1000),
                {ok, Again} = gen_tcp:accept(L, 10000),
                RetryAt = erlang:monotonic_time(millisecond),
                ?assert(RetryAt - DownAt >= 3800 andalso RetryAt - DownAt < 9000),
                try
                    cea(Again, Address),
                    _ = event(
                        Name,
                        fun
                            ({watchdog, _, _, {down, reopen}, _}) -> true;
                            (_) -> false
                        end,
                        1000
                    ),
                    lists:foreach(
                        fun(_) ->
                            dwa(Again),
                            ?assertEqual(reopen, connection_state(Name))
                        end,
                        [1, 2]
                    ),
                    dwa(Again),
                    _ = event(
                        Name,
                        fun
                            ({watchdog, _, _, {reopen, okay}, _}) -> true;
                            (_) -> false
                        end,
                        1000
                    ),
                    ?assertEqual(okay, connection_state(Name))
                after
                    gen_tcp:close(Again)
                end
            after
                gen_tcp:close(S)
            end
        end)
    after
        gen_tcp:close(L)
    end.
cea(S, Address) ->
    {ok, #diameter_packet{header = H}} = opendsc_test_peer:recv(S, 2000),
    gen_tcp:send(
        S,
        opendsc_test_peer:answer(H, 'CEA', [
            {'Result-Code', 2001},
            {'Origin-Host', <<"out.example.net">>},
            {'Origin-Realm', <<"example.net">>},
            {'Host-IP-Address', [Address]},
            {'Vendor-Id', 10415},
            {'Product-Name', <<"test">>},
            {'Auth-Application-Id', [16#FFFFFFFF]}
        ])
    ).
dwa(S) ->
    {ok, #diameter_packet{header = H}} = opendsc_test_peer:recv(S, 10000),
    ?assertEqual(280, H#diameter_header.cmd_code),
    gen_tcp:send(
        S,
        opendsc_test_peer:answer(H, 'DWA', [
            {'Result-Code', 2001},
            {'Origin-Host', <<"out.example.net">>},
            {'Origin-Realm', <<"example.net">>}
        ])
    ).
event(Name, Match, Timeout) ->
    event_until(Name, Match, erlang:monotonic_time(millisecond) + Timeout).
event_until(Name, Match, Deadline) ->
    receive
        #diameter_event{service = Name, info = Info} ->
            ok = opendsc_registry:service_event(Info),
            case Match(Info) of
                true -> Info;
                false -> event_until(Name, Match, Deadline)
            end
    after max(0, Deadline - erlang:monotonic_time(millisecond)) -> ct:fail(event_timeout)
    end.
drain_events(Name) ->
    receive
        #diameter_event{service = Name, info = Info} ->
            ok = opendsc_registry:service_event(Info),
            drain_events(Name)
    after 0 -> ok
    end.

disconnect_ordering(Address, Family) ->
    Peers = [
        #{
            id => H,
            origin_host => H,
            origin_realm => <<"example.net">>,
            direction => inbound,
            address => Address
        }
     || H <- [<<"a.net">>, <<"b.net">>, <<"c.net">>]
    ],
    Old = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    ok = logger:add_handler(
        opendsc_compat_capture,
        opendsc_capture_handler,
        #{level => all, config => #{owner => self()}}
    ),
    try
        with_service(Address, Family, Peers, fun(Name, _, _) ->
            Port = free_port(Address, Family),
            ok = opendsc_registry:prepare_listener(),
            {ok, _} = diameter:add_transport(
                Name, {listen, options([{ip, Address}, {port, Port}, Family])}
            ),
            ok = opendsc_registry:await_listener(),
            Sockets = [
                begin
                    {ok, S} = gen_tcp:connect(
                        Address, Port, [Family, binary, {active, false}], 1000
                    ),
                    ok = gen_tcp:send(S, opendsc_test_peer:cer(H, <<"example.net">>, Address)),
                    {ok, _} = opendsc_test_peer:recv(S, 1000),
                    _ = event(
                        Name,
                        fun
                            ({up, _, _, _, _}) -> true;
                            (_) -> false
                        end,
                        1000
                    ),
                    S
                end
             || #{origin_host := H} <- Peers
            ],
            {ok, Pending} = gen_tcp:connect(Address, Port, [Family, binary, {active, false}], 1000),
            try
                Dpr = opendsc_test_peer:packet([
                    'DPR',
                    {'Origin-Host', <<"a.net">>},
                    {'Origin-Realm', <<"example.net">>},
                    {'Disconnect-Cause', 2}
                ]),
                ?assertEqual([Dpr], opendsc_transport:message(send, Dpr)),
                ?assertEqual([], opendsc_transport:message(ack, false)),
                Before = capture([]),
                ?assertEqual([], [E || #{<<"event">> := <<"diameter.peer.dpr_sent">>} = E <- Before]),
                Parent = self(),
                Start = erlang:monotonic_time(millisecond),
                spawn(fun() -> Parent ! {compat_stopped, diameter:stop_service(Name)} end),
                [Responding | Silent] = Sockets,
                {ok, #diameter_packet{header = H, msg = Request}} = opendsc_test_peer:recv(
                    Responding, 1000
                ),
                ?assertEqual(2, diameter_gen_base_rfc6733:'#get-'('Disconnect-Cause', Request)),
                ok = gen_tcp:send(
                    Responding,
                    opendsc_test_peer:answer(H, 'DPA', [
                        {'Result-Code', 2001},
                        {'Origin-Host', <<"a.net">>},
                        {'Origin-Realm', <<"example.net">>}
                    ])
                ),
                lists:foreach(
                    fun(S) ->
                        {ok, #diameter_packet{header = SilentH, msg = DPR}} = opendsc_test_peer:recv(
                            S, 1000
                        ),
                        ?assertEqual(2, diameter_gen_base_rfc6733:'#get-'('Disconnect-Cause', DPR)),
                        Wrong = SilentH#diameter_header{
                            hop_by_hop_id =
                                (SilentH#diameter_header.hop_by_hop_id + 1) band 16#FFFFFFFF
                        },
                        ok = gen_tcp:send(
                            S,
                            opendsc_test_peer:answer(Wrong, 'DPA', [
                                {'Result-Code', 2001},
                                {'Origin-Host', <<"b.net">>},
                                {'Origin-Realm', <<"example.net">>}
                            ])
                        )
                    end,
                    Silent
                ),
                receive
                    {compat_stopped, Result} -> ?assertEqual(ok, Result)
                after 1500 -> ct:fail(stop_timeout)
                end,
                ?assert(erlang:monotonic_time(millisecond) - Start < 1200),
                ?assertEqual({error, closed}, gen_tcp:recv(Pending, 0, 1000)),
                drain_events(Name),
                Events = capture([]),
                Sent = [E || #{<<"event">> := <<"diameter.peer.dpr_sent">>} = E <- Events],
                Timeouts = [E || #{<<"event">> := <<"diameter.peer.dpa_timeout">>} = E <- Events],
                ?assertEqual(3, length(Sent)),
                ?assertEqual(2, length(Timeouts)),
                ?assertEqual([], [
                    E
                 || #{<<"event">> := <<"diameter.peer.reconnect_scheduled">>} = E <- Events
                ]),
                lists:foreach(
                    fun(Timeout) ->
                        Id = opendsc_log_test_helpers:field(Timeout, <<"peer_id">>),
                        [Send] = [
                            E
                         || #{<<"peer">> := #{<<"id">> := PeerId}} = E <- Sent,
                            PeerId =:= Id
                        ],
                        Elapsed =
                            (opendsc_log_test_helpers:timestamp_us(Timeout) -
                                opendsc_log_test_helpers:timestamp_us(Send)) div
                                1000,
                        ?assert(Elapsed >= 190 andalso Elapsed < 1200)
                    end,
                    Timeouts
                )
            after
                gen_tcp:close(Pending),
                lists:foreach(fun gen_tcp:close/1, Sockets)
            end
        end)
    after
        logger:remove_handler(opendsc_compat_capture),
        logger:set_primary_config(level, maps:get(level, Old)),
        capture([])
    end.
capture(Acc) ->
    receive
        {json_log, Bin} -> capture([json:decode(Bin) | Acc])
    after 20 -> lists:reverse(Acc)
    end.

inbound_timeout(Address, Family) ->
    with_service(Address, Family, [], fun(Name, _, _) ->
        Port = free_port(Address, Family),
        ok = opendsc_registry:prepare_listener(),
        {ok, _} = diameter:add_transport(
            Name, {listen, options([{ip, Address}, {port, Port}, Family])}
        ),
        ok = opendsc_registry:await_listener(),
        {ok, S} = gen_tcp:connect(Address, Port, [Family, binary, {active, false}], 1000),
        Start = erlang:monotonic_time(millisecond),
        try
            ?assertEqual({error, closed}, gen_tcp:recv(S, 0, 2500)),
            Elapsed = erlang:monotonic_time(millisecond) - Start,
            ?assert(Elapsed >= 900 andalso Elapsed < 2500),
            _ = event(
                Name,
                fun
                    ({closed, _, {'CER', timeout}, _}) -> true;
                    (_) -> false
                end,
                1000
            )
        after
            gen_tcp:close(S)
        end
    end).

incoming_disconnect(Address, Family) ->
    Peer = #{
        id => <<"in">>,
        origin_host => <<"in.example.net">>,
        origin_realm => <<"example.net">>,
        direction => inbound,
        address => Address
    },
    Old = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    ok = logger:add_handler(
        opendsc_incoming_capture,
        opendsc_capture_handler,
        #{level => all, config => #{owner => self()}}
    ),
    try
        with_service(Address, Family, [Peer], fun(Name, _, _) ->
            Port = free_port(Address, Family),
            ok = opendsc_registry:prepare_listener(),
            {ok, _} = diameter:add_transport(
                Name, {listen, options([{ip, Address}, {port, Port}, Family])}
            ),
            ok = opendsc_registry:await_listener(),
            S = admitted(Address, Family, Port),
            _ = event(
                Name,
                fun
                    ({up, _, _, _, _}) -> true;
                    (_) -> false
                end,
                1000
            ),
            try
                ok = gen_tcp:send(
                    S,
                    opendsc_test_peer:packet([
                        'DPR',
                        {'Origin-Host', <<"in.example.net">>},
                        {'Origin-Realm', <<"example.net">>},
                        {'Disconnect-Cause', 1}
                    ])
                ),
                {ok, #diameter_packet{msg = DPA}} = opendsc_test_peer:recv(S, 1000),
                ?assertEqual(2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', DPA)),
                Start = erlang:monotonic_time(millisecond),
                ?assertEqual({error, closed}, gen_tcp:recv(S, 0, 6500)),
                ?assert(erlang:monotonic_time(millisecond) - Start >= 4800),
                _ = event(
                    Name,
                    fun
                        ({watchdog, _, _, {okay, down}, _}) -> true;
                        (_) -> false
                    end,
                    1000
                ),
                Logs = capture([]),
                [Received] = [L || #{<<"event">> := <<"diameter.peer.dpr_received">>} = L <- Logs],
                ?assertEqual(1, opendsc_log_test_helpers:field(Received, <<"disconnect_cause">>)),
                ?assertEqual([], [
                    L
                 || #{<<"event">> := <<"diameter.peer.dpa_timeout">>} = L <- Logs
                ]),
                ?assertEqual([], [L || #{<<"event">> := <<"diameter.peer.dpr_sent">>} = L <- Logs]),
                timer:sleep(1100),
                ?assertEqual(1, owner_count())
            after
                gen_tcp:close(S)
            end
        end)
    after
        logger:remove_handler(opendsc_incoming_capture),
        logger:set_primary_config(level, maps:get(level, Old)),
        capture([])
    end.

owner_count() ->
    Parent = self(),
    _ = sys:replace_state(opendsc_registry, fun(#{table := T} = State) ->
        Parent ! {owners, [O || {{owner, O}, _} <- ets:tab2list(T)]},
        State
    end),
    receive
        {owners, Owners} -> length(Owners)
    after 1000 -> ct:fail(no_cleanup_observation)
    end.

restart(_C, Address, Family) ->
    %% F10 needs a private state directory, a protected primary and an
    %% explicit dedicated endpoint for the inbound peer.
    Root =
        "/tmp/opendsc-compat-state-" ++
            binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(8))),
    ok = file:make_dir(Root),
    ok = file:change_mode(Root, 8#700),
    StateDir = filename:join(Root, "state"),
    ok = file:make_dir(StateDir),
    ok = file:change_mode(StateDir, 8#700),
    CaptureDir = filename:join(Root, "captures"),
    ok = file:make_dir(CaptureDir),
    ok = file:change_mode(CaptureDir, 8#700),
    File = filename:join(Root, "restart-diameter.json"),
    Port = free_port(Address, Family),
    Peer = #{
        <<"id">> => <<"in">>,
        <<"diameter_host">> => <<"in.example.net">>,
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"address">> => list_to_binary(inet:ntoa(Address)),
        <<"local_address">> => list_to_binary(inet:ntoa(Address)),
        <<"local_port">> => Port
    },
    case application:load(opendsc) of
        ok -> ok;
        {error, {already_loaded, opendsc}} -> ok
    end,
    Old = application:get_all_env(opendsc),
    ok = file:write_file(
        File, json:encode(#{<<"schema_version">> => 1, <<"peers">> => [Peer]})
    ),
    ok = file:change_mode(File, 8#600),
    opendsc_config_test_support:install_environment([
        {config_state_dir, StateDir},
        {capture_directory, CaptureDir},
        {capture_storage_quota_bytes, 1048576},
        {origin_host, <<"opendsc.example.net">>},
        {origin_realm, <<"example.net">>},
        {listen_address, list_to_binary(inet:ntoa(Address))},
        {listen_port, Port},
        {diameter_file, File},
        {tc_ms, 1000},
        {tw_ms, 6000},
        {capx_timeout_ms, 1000},
        {dpa_timeout_ms, 200}
    ]),
    try
        ok = opendsc:start(),
        lists:foreach(
            fun(Component) ->
                S = admitted(Address, Family, Port),
                try
                    Service = whereis(opendsc_service),
                    Registry = whereis(opendsc_registry),
                    exit(whereis(Component), kill),
                    await_restarted(Service, erlang:monotonic_time(millisecond) + 4000),
                    assert_restart_closed(S),
                    case Component of
                        opendsc_registry -> ?assertNotEqual(Registry, whereis(opendsc_registry));
                        opendsc_service -> ?assertEqual(Registry, whereis(opendsc_registry))
                    end,
                    Ts = diameter:service_info(opendsc, transport),
                    ?assertEqual(
                        1, length([T || T <- Ts, proplists:get_value(type, T) =:= listen])
                    ),
                    New = admitted(Address, Family, Port),
                    ok = await_admission(true, erlang:monotonic_time(millisecond) + 4000),
                    ok = gen_tcp:close(New),
                    ok = await_admission(false, erlang:monotonic_time(millisecond) + 4000)
                after
                    gen_tcp:close(S)
                end
            end,
            [opendsc_registry, opendsc_service]
        )
    after
        opendsc:stop(),
        lists:foreach(
            fun({K, _}) -> application:unset_env(opendsc, K) end,
            application:get_all_env(opendsc)
        ),
        lists:foreach(fun({K, V}) -> application:set_env(opendsc, K, V) end, Old),
        _ = file:del_dir_r(Root)
    end.
admitted(Address, Family, Port) ->
    {ok, S} = gen_tcp:connect(Address, Port, [Family, binary, {active, false}], 1000),
    ok = gen_tcp:send(S, opendsc_test_peer:cer(<<"in.example.net">>, <<"example.net">>, Address)),
    {ok, #diameter_packet{msg = CEA}} = opendsc_test_peer:recv(S, 2000),
    ?assertEqual(2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA)),
    S.
await_admission(Expected, Deadline) ->
    Present = opendsc_registry:routing_owners(<<"in">>) =/= [],
    case {Present =:= Expected, erlang:monotonic_time(millisecond) < Deadline} of
        {true, _} ->
            ok;
        {false, true} ->
            timer:sleep(20),
            await_admission(Expected, Deadline);
        {false, false} ->
            ct:fail({admission_timeout, Expected})
    end.
await_restarted(Old, Deadline) ->
    case whereis(opendsc_service) of
        Pid when is_pid(Pid), Pid =/= Old ->
            _ = sys:get_status(Pid, max(1, Deadline - erlang:monotonic_time(millisecond))),
            case diameter:service_info(opendsc, transport) of
                Ts when is_list(Ts), Ts =/= [] -> ok;
                _ -> restart_wait(Old, Deadline)
            end;
        _ ->
            restart_wait(Old, Deadline)
    end.
restart_wait(Old, Deadline) ->
    case erlang:monotonic_time(millisecond) < Deadline of
        true ->
            timer:sleep(20),
            await_restarted(Old, Deadline);
        false ->
            ct:fail(restart_timeout)
    end.

assert_restart_closed(Socket) ->
    collect_restart_shutdown(Socket, <<>>, erlang:monotonic_time(millisecond) + 1000).

collect_restart_shutdown(Socket, Acc, Deadline) ->
    Timeout = max(0, Deadline - erlang:monotonic_time(millisecond)),
    case gen_tcp:recv(Socket, 0, Timeout) of
        {ok, Data} when byte_size(Acc) + byte_size(Data) =< 65535 ->
            collect_restart_shutdown(Socket, <<Acc/binary, Data/binary>>, Deadline);
        {ok, _} ->
            ct:fail(unexpected_shutdown_data);
        {error, closed} ->
            assert_restart_shutdown_data(Acc);
        {error, Reason} ->
            ct:fail({shutdown_socket, Reason})
    end.

%% RFC 6733 section 5.4.3 permits a DPR before transport closure.
assert_restart_shutdown_data(<<>>) ->
    ok;
assert_restart_shutdown_data(Data) ->
    Packet = diameter_codec:decode(diameter_gen_base_rfc6733, Data),
    ?assertMatch(
        #diameter_packet{
            header = #diameter_header{cmd_code = 282, is_request = true},
            errors = []
        },
        Packet
    ),
    #diameter_packet{header = #diameter_header{length = Length}, msg = Dpr} = Packet,
    ?assertEqual(byte_size(Data), Length),
    ?assertEqual(2, diameter_gen_base_rfc6733:'#get-'('Disconnect-Cause', Dpr)).

assert_shutdown_frame(Data, Expected) ->
    {ok, Listener} = gen_tcp:listen(0, [inet, binary, {active, false}, {ip, {127, 0, 0, 1}}]),
    try
        {ok, {_, Port}} = inet:sockname(Listener),
        {ok, Client} = gen_tcp:connect({127, 0, 0, 1}, Port, [binary, {active, false}], 1000),
        {ok, Server} = gen_tcp:accept(Listener, 1000),
        try
            ok = gen_tcp:send(Client, Data),
            ok = gen_tcp:close(Client),
            case Expected of
                ok -> assert_restart_closed(Server);
                invalid -> ?assertException(error, {assertMatch, _}, assert_restart_closed(Server))
            end
        after
            gen_tcp:close(Client),
            gen_tcp:close(Server)
        end
    after
        gen_tcp:close(Listener)
    end.
