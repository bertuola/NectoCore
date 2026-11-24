-module(opendsc_cx_routing_tests).
-include_lib("eunit/include/eunit.hrl").

cx_proxy_role_is_supported_test() ->
    {ok, Roles} = opendsc_roles:compile([
        #{realm => <<"home.example">>, application_id => 16777216, role => proxy}
    ]),
    ?assertEqual(proxy, opendsc_roles:select(<<"HOME.EXAMPLE">>, 16777216, Roles)),
    ?assertEqual(relay, opendsc_roles:select(<<"home.example">>, 16777251, Roles)).

cx_capability_requires_explicit_dictionary_binding_test() ->
    Config = #{origin_host => <<"opendsc.example.net">>, application_modules => #{}},
    [Default] = opendsc_service:test_hosted_service_specs(Config, []),
    ?assertNot(lists:member(16777216, maps:get(applications, Default))),
    Enabled = Config#{
        application_modules => #{16777216 => #{alias => cx, dictionary => opendsc_cx_r19}}
    },
    [Spec] = opendsc_service:test_hosted_service_specs(Enabled, []),
    %% The binding installs Cx; the primary still advertises only Relay.
    ?assertEqual([16#FFFFFFFF], maps:get(applications, Spec)),
    Applications = opendsc_service:test_service_applications(Spec, Enabled),
    Cx = [
        Options
     || {application, Options} <- Applications,
        proplists:get_value(alias, Options) =:= cx
    ],
    ?assertMatch([[{alias, cx}, {dictionary, opendsc_cx_r19} | _]], Cx),
    ?assertNot(
        lists:any(
            fun({application, Options}) -> proplists:get_value(alias, Options) =:= dx end,
            Applications
        )
    ).

slg_application_callback_is_registered_test() ->
    Config = #{
        origin_host => <<"opendsc.example.net">>,
        application_modules => #{
            16777255 => #{alias => slg, dictionary => opendsc_slg_r19}
        }
    },
    [Spec] = opendsc_service:test_hosted_service_specs(Config, []),
    Applications = opendsc_service:test_service_applications(Spec, Config),
    [Slg] = [
        Options
     || {application, Options} <- Applications,
        proplists:get_value(alias, Options) =:= slg
    ],
    ?assertEqual(opendsc_slg_r19, proplists:get_value(dictionary, Slg)),
    ?assertMatch(
        [opendsc_diameter_cb, #{application_modules := #{16777255 := _}}],
        proplists:get_value(module, Slg)
    ).

cx_f6_precedence_and_eligibility_test() ->
    Peers = [
        #{id => <<"hss-a">>, origin_host => <<"hss-a.example.net">>},
        #{id => <<"hss-b">>, origin_host => <<"hss-b.example.net">>},
        #{id => <<"fallback">>, origin_host => <<"fallback.example.net">>}
    ],
    Routes = [
        #{
            realm => <<"home.example">>,
            application_id => 16777216,
            peers => [
                #{peer_id => <<"hss-a">>, priority => 10, weight => 1},
                #{peer_id => <<"hss-b">>, priority => 10, weight => 1}
            ]
        },
        #{realm => <<"home.example">>, peers => [#{peer_id => <<"fallback">>}]}
    ],
    Compiled = opendsc_routing:compile(Routes, Peers, undefined),
    Envelope = #{realm => <<"home.example">>, host => undefined, records => [], avps => []},
    {ok, Tiers} = opendsc_routing:candidates(
        Envelope, 16777216, Compiled, <<"opendsc.example.net">>
    ),
    ?assertEqual(
        {ok, #{peer_id => <<"hss-b">>, priority => 10, weight => 1}},
        opendsc_routing:select(Tiers, [<<"hss-b">>], 1)
    ),
    ?assertEqual(false, opendsc_routing:select(Tiers, [], 1)),
    {ok, DirectTiers} = opendsc_routing:candidates(
        Envelope#{host => <<"hss-b.example.net">>},
        16777216,
        Compiled,
        <<"opendsc.example.net">>
    ),
    ?assertEqual(<<"hss-b">>, maps:get(peer_id, hd(hd(DirectTiers)))).
