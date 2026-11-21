-module(opendsc_sh_middleware_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([
    middleware_requests/1, middleware_notification/1, middleware_failure/1,
    middleware_timeout/1, middleware_backend_owned_data/1
]).

all() ->
    [
        middleware_requests, middleware_notification, middleware_failure,
        middleware_timeout, middleware_backend_owned_data
    ].

init_per_suite(Config) -> opendsc_sh_requests_SUITE:init_per_suite(Config).
end_per_suite(Config) -> opendsc_sh_requests_SUITE:end_per_suite(Config).
init_per_testcase(Case, Config) -> opendsc_sh_requests_SUITE:init_per_testcase(Case, Config).
end_per_testcase(Case, Config) -> opendsc_sh_requests_SUITE:end_per_testcase(Case, Config).

middleware_requests(Config) ->
    Peers = ?config(peers, Config),
    As = maps:get(as, Peers),
    lists:foreach(
        fun({Command, ExpectedAnswer}) ->
            #diameter_packet{errors = [], msg = [ExpectedAnswer | Answer]} =
                opendsc_sh_peer:call(As, Command, <<"hss.example.net">>),
            ?assertEqual([2001], maps:get('Result-Code', Answer)),
            ?assertEqual(maps:get(session_id, As), maps:get('Session-Id', Answer)),
            ?assertEqual(<<"hss.example.net">>, maps:get('Origin-Host', Answer))
        end,
        [{'UDR', 'UDA'}, {'PUR', 'PUA'}, {'SNR', 'SNA'}]
    ),
    ?assertEqual(0, opendsc_sh_peer:request_count(maps:get(hss, Peers))).

middleware_notification(Config) ->
    Peers = ?config(peers, Config),
    Hss = maps:get(hss, Peers),
    As = maps:get(as, Peers),
    Destination = maps:get(identity, As),
    Request = opendsc_sh_peer:request_message(Hss, 'PNR', Destination),
    {ok, ['PNA' | Answer]} =
        opendsc_sh_backend_fixture:originate_pnr(<<"hss.example.net">>, Request, [{timeout, 5000}]),
    ?assertEqual([2001], maps:get('Result-Code', Answer)),
    ?assertEqual(maps:get(session_id, Hss), maps:get('Session-Id', Answer)),
    receive
        {sh_peer_request, application_server, #diameter_packet{msg = ['PNR' | Fields]}} ->
            ?assertEqual(Destination, maps:get('Destination-Host', Fields))
    after 1000 ->
        ct:fail(missing_backend_notification)
    end,
    ?assertEqual(1, opendsc_sh_peer:request_count(As)).

middleware_failure(Config) ->
    As = maps:get(as, ?config(peers, Config)),
    try
        lists:foreach(
            fun(Outcome) ->
                ok = application:set_env(opendsc_sh_backend_fixture, outcome, Outcome),
                #diameter_packet{errors = [], msg = ['UDA' | Answer]} =
                    opendsc_sh_peer:call(As, 'UDR', <<"hss.example.net">>),
                ?assertEqual([5012], maps:get('Result-Code', Answer))
            end,
            [failure, invalid_answer, uncorrelated_answer]
        )
    after
        application:unset_env(opendsc_sh_backend_fixture, outcome)
    end.

middleware_timeout(Config) ->
    As = maps:get(as, ?config(peers, Config)),
    try
        ok = application:set_env(opendsc_sh_backend_fixture, outcome, timeout),
        #diameter_packet{errors = [], msg = ['answer-message' | Answer]} =
            opendsc_sh_peer:call(As, 'UDR', <<"hss.example.net">>),
        ?assertEqual(3004, maps:get('Result-Code', Answer))
    after
        application:unset_env(opendsc_sh_backend_fixture, outcome)
    end.

middleware_backend_owned_data(Config) ->
    As = maps:get(as, ?config(peers, Config)),
    Table = ets:new(sh_backend_test_state, [set, public]),
    try
        ok = application:set_env(opendsc_sh_backend_fixture, state_table, Table),
        Profile = maps:get(profile, As),
        #diameter_packet{errors = [], msg = ['PUA' | Update]} =
            opendsc_sh_peer:call(As, 'PUR', <<"hss.example.net">>),
        ?assertEqual([2001], maps:get('Result-Code', Update)),
        #diameter_packet{errors = [], msg = ['SNA' | Subscribe]} =
            opendsc_sh_peer:call(As, 'SNR', <<"hss.example.net">>),
        ?assertEqual([2001], maps:get('Result-Code', Subscribe)),
        #diameter_packet{errors = [], msg = ['UDA' | Read]} =
            opendsc_sh_peer:call(As, 'UDR', <<"hss.example.net">>),
        ?assertEqual([Profile], maps:get('User-Data', Read)),
        ?assertEqual([{profile, 1, Profile}], ets:lookup(Table, profile)),
        ?assertEqual([{subscription, 1, maps:get(session_id, As)}], ets:lookup(Table, subscription)),
        ?assertEqual(self(), ets:info(Table, owner))
    after
        application:unset_env(opendsc_sh_backend_fixture, state_table),
        ets:delete(Table)
    end.
