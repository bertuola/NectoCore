-module(opendsc_doic_validation_properties_SUITE).

-include_lib("stdlib/include/assert.hrl").

-export([all/0, suite/0, sequence_boundaries/1, received_validity/1, rejected_reports/1]).

-define(MAX_SEQUENCE, 16#FFFFFFFFFFFFFFFF).

suite() -> [{timetrap, {seconds, 120}}].
all() -> [sequence_boundaries, received_validity, rejected_reports].

sequence_boundaries(_) ->
    Window = ?MAX_SEQUENCE div 100,
    Generator = proper_types:tuple([
        proper_types:integer(0, Window),
        proper_types:integer(0, Window)
    ]),
    Property = proper:forall(Generator, fun({Low, Distance}) ->
        High = ?MAX_SEQUENCE - Distance,
        necto_diameter_doic:sequence_newer(Low, High) andalso
            not necto_diameter_doic:sequence_newer(High, High) andalso
            necto_diameter_doic:sequence_newer(High, Low)
    end),
    ?assertEqual(true, proper:quickcheck(Property, [{numtests, 5000}])),
    ?assertNot(necto_diameter_doic:sequence_newer(Window + 1, ?MAX_SEQUENCE)),
    ?assertNot(necto_diameter_doic:sequence_newer(0, ?MAX_SEQUENCE - Window - 1)).

received_validity(_) ->
    Property = proper:forall(proper_types:integer(0, 16#FFFFFFFF), fun(Seconds) ->
        Expected =
            if
                Seconds =< 86400 -> Seconds;
                true -> 30
            end,
        necto_diameter_doic:received_validity(Seconds) =:= Expected
    end),
    ?assertEqual(true, proper:quickcheck(Property, [{numtests, 5000}])),
    ?assertEqual(30, necto_diameter_doic:received_validity(undefined)),
    ?assertEqual(0, necto_diameter_doic:received_validity(0)),
    ?assertEqual(86400, necto_diameter_doic:received_validity(86400)),
    ?assertEqual(30, necto_diameter_doic:received_validity(86401)).

rejected_reports(_) ->
    Peer = #{
        id => <<"peer">>,
        origin_host => <<"peer.example.net">>,
        origin_realm => <<"example.net">>,
        direction => inbound,
        transport => tcp,
        address => {127, 0, 0, 1},
        addresses => [{127, 0, 0, 1}],
        local_address => {127, 0, 0, 1},
        local_addresses => [{127, 0, 0, 1}],
        local_port => 3868
    },
    opendsc_doic_registry_tests:with_publication_registry([Peer], fun(Config) ->
        Owner = spawn(fun() ->
            receive
                stop -> ok
            end
        end),
        Transport = spawn(fun() ->
            receive
                stop -> ok
            end
        end),
        try
            {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
            ok = opendsc_registry:begin_owner(Owner, make_ref(), accept, Metadata),
            ok = opendsc_registry:attach(Owner, Transport),
            ok = opendsc_registry:endpoints(
                Transport, socket, {127, 0, 0, 1}, 3868, {127, 0, 0, 1}, 40000
            ),
            ok = opendsc_registry:admit(Owner, <<"peer.example.net">>, <<"example.net">>),
            ok = opendsc_registry:peer_up(Owner),
            Policy = opendsc_screening:compile(#{
                id => <<"partner">>,
                on_reject => #{action => discard},
                inbound_origin_realms => [<<"example.net">>],
                outbound_destination_realms => [<<"example.net">>]
            }),
            Snapshot = #{
                version => 1,
                peer_revisions => #{<<"peer">> => 1},
                partner_policies => #{<<"peer">> => Policy},
                operational => #{}
            },
            Token = make_ref(),
            ok = opendsc_doic_registry_tests:config_call(Config, {begin_publication, Token, 1}),
            ok = opendsc_doic_registry_tests:config_call(Config, {publish_snapshot, Snapshot}),
            ok = opendsc_doic_registry_tests:config_call(Config, {end_publication, Token, 1}),
            Context = #{
                selected => {Owner, <<"peer">>},
                ingress => undefined,
                doic_capabilities => #{loss => true, peer_report => true},
                revisions => #{<<"peer">> => 1},
                fields => #{
                    destination_realm => <<"example.net">>,
                    application_id => 16777251,
                    command_code => 316
                }
            },
            Report = #{
                application_id => 16777251,
                scope => peer,
                target => <<"peer.example.net">>,
                sequence => 100,
                reduction => 25,
                validity => 86400,
                algorithm => loss
            },
            {ok, applied} = opendsc_registry:doic_apply(Owner, <<"peer">>, Context, Report),
            {ok, Original} = opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>),
            Generator = proper_types:tuple([
                proper_types:elements([
                    stale, target, application, algorithm, reduction, capability, association
                ]),
                proper_types:integer(0, 100)
            ]),
            Property = proper:forall(Generator, fun({Kind, Value}) ->
                {NextContext, NextReport} = invalid_report(Kind, Value, Context, Report),
                Secret = <<"synthetic-private-payload">>,
                Result = opendsc_registry:doic_apply(
                    Owner, <<"peer">>, NextContext, NextReport#{payload => Secret}
                ),
                Retained = opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>),
                Result =/= {ok, applied} andalso
                    Retained =:= {ok, Original} andalso
                    binary:match(term_to_binary({Result, Retained}), Secret) =:= nomatch
            end),
            ?assertEqual(true, proper:quickcheck(Property, [{numtests, 2000}])),
            ok = gen_server:stop(opendsc_registry),
            {ok, _} = opendsc_registry:start_link([Peer]),
            ok = opendsc_doic_registry_tests:config_call(Config, {adopt_publication, 1}),
            ?assertEqual(
                {ok, not_found},
                opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>)
            )
        after
            Owner ! stop,
            Transport ! stop
        end
    end).

invalid_report(stale, Value, Context, Report) ->
    {Context, Report#{sequence => Value}};
invalid_report(target, _, Context, Report) ->
    {Context, Report#{sequence => 101, target => <<"other.example.net">>}};
invalid_report(application, _, Context, Report) ->
    {Context, Report#{sequence => 101, application_id => 1}};
invalid_report(algorithm, _, Context, Report) ->
    {Context, Report#{sequence => 101, algorithm => unsupported}};
invalid_report(reduction, Value, Context, Report) ->
    {Context, Report#{sequence => 101, reduction => 101 + Value}};
invalid_report(capability, _, Context, Report) ->
    {Context#{doic_capabilities => #{loss => true, peer_report => false}}, Report#{sequence => 101}};
invalid_report(association, _, Context, Report) ->
    {Context#{selected => {self(), <<"peer">>}}, Report#{sequence => 101}}.
