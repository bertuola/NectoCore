-module(opendsc_role_tests).
-include_lib("eunit/include/eunit.hrl").

exact_mapping_and_default_test() ->
    {ok, Roles} = opendsc_roles:compile([
        #{realm => <<"Home.Example">>, application_id => 16777251, role => proxy},
        #{realm => <<"relay.example">>, application_id => 16777251, role => relay}
    ]),
    ?assertEqual(proxy, opendsc_roles:select(<<"HOME.EXAMPLE">>, 16777251, Roles)),
    ?assertEqual(relay, opendsc_roles:select(<<"home.example">>, 16777252, Roles)),
    ?assertEqual(relay, opendsc_roles:select(<<"child.home.example">>, 16777251, Roles)),
    ?assertEqual(relay, opendsc_roles:select(<<"relay.example">>, 16777251, Roles)).

duplicate_normalized_mapping_test() ->
    ?assertEqual(
        {error, duplicate_mapping},
        opendsc_roles:compile([
            #{realm => <<"home.example">>, application_id => 16777251, role => proxy},
            #{realm => <<"HOME.EXAMPLE">>, application_id => 16777251, role => relay}
        ])
    ).

proxy_only_supports_s6a_test() ->
    ?assertEqual(
        {error, unsupported_proxy_application},
        opendsc_roles:compile([
            #{realm => <<"home.example">>, application_id => 1, role => proxy}
        ])
    ),
    {ok, Roles} = opendsc_roles:compile([
        #{realm => <<"home.example">>, application_id => 1, role => relay}
    ]),
    ?assertEqual(relay, opendsc_roles:select(<<"home.example">>, 1, Roles)).

sh_proxy_mapping_test() ->
    {ok, Roles} = opendsc_roles:compile([
        #{realm => <<"ims.example">>, application_id => 16777217, role => proxy}
    ]),
    ?assertEqual(proxy, opendsc_roles:select(<<"IMS.EXAMPLE">>, 16777217, Roles)).

slg_proxy_mapping_test() ->
    {ok, Roles} = opendsc_roles:compile([
        #{realm => <<"lcs.example">>, application_id => 16777255, role => proxy}
    ]),
    ?assertEqual(proxy, opendsc_roles:select(<<"LCS.EXAMPLE">>, 16777255, Roles)).

role_invalid_application_test() ->
    ?assertError(function_clause, opendsc_roles:select(<<"home.example">>, -1, #{})),
    ?assertError(function_clause, opendsc_roles:select(<<"home.example">>, 16#100000000, #{})).
