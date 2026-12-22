-module(opendsc_test_cx_hss).
-behaviour(necto_diameter_backend).
-moduledoc """
Synthetic test-only Cx HSS backend. It uses no real subscriber information,
and its deterministic authentication values exist only for protocol tests.
""".

-export([handle_request/3, request/4, push_rtr/3, push_ppr/3]).

-spec handle_request(atom(), necto_diameter_backend:message(), map()) -> necto_diameter_backend:result().
handle_request(Command, Message, Context) ->
    ok = opendsc_test_cx_hss_counter:increment(),
    maybe_crash(),
    maybe_delay(),
    answer(Command, Message, Context).

-spec request(binary(), atom(), map(), list()) ->
    {ok, necto_diameter_backend:message()} | {error, term()}.
request(LocalIdentity, Command, Avps, Options) when is_map(Avps) ->
    opendsc:request(LocalIdentity, cx, Command, [Command | Avps], Options).

-spec push_rtr(binary(), map(), list()) -> {ok, necto_diameter_backend:message()} | {error, term()}.
push_rtr(LocalIdentity, Avps, Options) ->
    request(LocalIdentity, 'RTR', Avps, Options).

-spec push_ppr(binary(), map(), list()) -> {ok, necto_diameter_backend:message()} | {error, term()}.
push_ppr(LocalIdentity, Avps, Options) ->
    request(LocalIdentity, 'PPR', Avps, Options).

answer(_Command, _Message, _Context) ->
    case application:get_env(opendsc_test_cx_hss, outcome, normal) of
        invalid -> {answer, ['UAA' | #{'Result-Code' => 2001}]};
        _ -> answer_1(_Command, _Message, _Context)
    end.

answer_1(Command, [Command | Request], Context) ->
    Common = #{
        'Session-Id' => maps:get('Session-Id', Request),
        'Vendor-Specific-Application-Id' => #{
            'Vendor-Id' => 10415,
            'Auth-Application-Id' => [16777216]
        },
        'Auth-Session-State' => 1,
        'Origin-Host' => maps:get(local_identity, Context),
        'Origin-Realm' => maps:get(local_realm, Context),
        'Result-Code' => 2001
    },
    case Command of
        'UAR' ->
            {answer, ['UAA' | Common#{'Server-Name' => [<<"sip:scscf.example.net">>]}]};
        'SAR' ->
            {answer, ['SAA' | Common#{
                'User-Name' => maps:get('User-Name', Request, []),
                'User-Data' => [<<"synthetic-profile">>],
                'Charging-Information' => [
                    #{
                        'Primary-Event-Charging-Function-Name' => [
                            <<"aaa://charge.example.net">>
                        ]
                    }
                ]
            }]};
        'LIR' ->
            {answer, ['LIA' | Common#{'Server-Name' => [<<"sip:scscf.example.net">>]}]};
        'MAR' ->
            {answer, ['MAA' | Common#{
                'User-Name' => [maps:get('User-Name', Request)],
                'Public-Identity' => [maps:get('Public-Identity', Request)],
                'SIP-Number-Auth-Items' => [1],
                'SIP-Auth-Data-Item' => [#{
                    'SIP-Authentication-Scheme' => [<<"SIP Digest">>],
                    'SIP-Digest-Authenticate' => [#{
                        'Digest-Realm' => <<"example.net">>,
                        'Digest-QoP' => <<"auth">>,
                        'Digest-HA1' => <<"synthetic-ha1">>
                    }]
                }]
            }]};
        _ ->
            {result, 3001}
    end;
answer_1(_Command, _Message, _Context) ->
    {result, 3001}.

maybe_crash() ->
    case application:get_env(opendsc_test_cx_hss, crash, false) of
        true -> error(synthetic_backend_failure);
        false -> ok
    end.

maybe_delay() ->
    case application:get_env(opendsc_test_cx_hss, delay_ms, 0) of
        Delay when is_integer(Delay), Delay > 0 -> timer:sleep(Delay);
        _ -> ok
    end.
