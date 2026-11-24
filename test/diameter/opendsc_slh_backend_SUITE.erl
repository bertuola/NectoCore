-module(opendsc_slh_backend_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1, backend_valid_ria/1, backend_failure_modes/1]).

all() ->
    [backend_valid_ria, backend_failure_modes].

init_per_suite(Config) ->
    {ok, Started} = application:ensure_all_started(diameter),
    [{diameter_started, Started} | Config].

end_per_suite(Config) ->
    lists:foreach(fun application:stop/1, lists:reverse(?config(diameter_started, Config))),
    Config.

backend_valid_ria(_Config) ->
    Context = #{
        application_id => 16777291,
        dictionary => opendsc_slh_r19,
        local_identity => <<"opendsc.example.net">>,
        local_realm => <<"example.net">>,
        outcome => valid
    },
    Request = ['RIR' | #{
        'Session-Id' => <<"gmlc.example.net;slh;suite">>,
        'Auth-Session-State' => 1,
        'Origin-Host' => <<"gmlc.example.net">>,
        'Origin-Realm' => <<"example.net">>
    }],
    ?assertMatch(
        {ok, {answer, ['RIA' | _]}},
        opendsc_backend_dispatch:invoke(
            opendsc_slh_backend_fixture, 'RIR', Request, Context, 1000
        )
    ).

backend_failure_modes(_Config) ->
    lists:foreach(
        fun(Outcome) ->
            Context = #{
                application_id => 16777291,
                dictionary => opendsc_slh_r19,
                local_identity => <<"opendsc.example.net">>,
                local_realm => <<"example.net">>,
                outcome => Outcome
            },
            Request = ['RIR' | #{
                'Session-Id' => <<"gmlc.example.net;slh;suite">>,
                'Auth-Session-State' => 1,
                'Origin-Host' => <<"gmlc.example.net">>,
                'Origin-Realm' => <<"example.net">>
            }],
            ?assertMatch(
                {error, _},
                opendsc_backend_dispatch:invoke(
                    opendsc_slh_backend_fixture, 'RIR', Request, Context, 100
                )
            )
        end,
        [crash, late, invalid_ria, missing_mme, wrong_session]
    ).
