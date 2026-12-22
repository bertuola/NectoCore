-module(opendsc_test_hss_SUITE).
-moduledoc "Common Test coverage for the isolated synthetic HSS test application.".

-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1]).
-export([
    known_ulr/1,
    known_air/1,
    unknown_subscriber/1,
    unsupported_command/1,
    invocation_counter/1,
    backend_behavior/1
]).

all() ->
    [
        known_ulr,
        known_air,
        unknown_subscriber,
        unsupported_command,
        invocation_counter,
        backend_behavior
    ].

init_per_suite(Config) ->
    BuildBaseDir =
        filename:dirname(
            filename:dirname(filename:dirname(filename:absname(code:lib_dir(opendsc))))
        ),
    Ebin = filename:join([
        BuildBaseDir, "test_hss", "default", "lib", "opendsc_test_hss", "ebin"
    ]),
    true = code:add_patha(Ebin),
    {ok, DiameterStarted} = application:ensure_all_started(diameter),
    {ok, HssStarted} = application:ensure_all_started(opendsc_test_hss),
    [{hss_ebin, Ebin}, {started_apps, DiameterStarted ++ HssStarted} | Config].

end_per_suite(Config) ->
    lists:foreach(fun application:stop/1, lists:reverse(?config(started_apps, Config))),
    true = code:del_path(?config(hss_ebin, Config)),
    Config.

known_ulr(_Config) ->
    Context = #{local_identity => <<"hss.example.net">>},
    {answer, ['ULA' | Answer]} = opendsc_test_hss:handle_request(
        'ULR',
        ['ULR' | #{
            'Session-Id' => <<"mme.example.net;1234;1">>,
            'User-Name' => <<"001010000000001">>
        }],
        Context
    ),
    2001 = maps:get('Result-Code', Answer),
    <<"hss.example.net">> = maps:get('Origin-Host', Answer),
    ok.

known_air(_Config) ->
    Context = #{local_identity => <<"hss.example.net">>},
    {answer, ['AIA' | Answer]} = opendsc_test_hss:handle_request(
        'AIR',
        ['AIR' | #{
            'Session-Id' => <<"mme.example.net;1234;1">>,
            'User-Name' => <<"001010000000001">>
        }],
        Context
    ),
    [#{'E-UTRAN-Vector' := [Vector]}] = maps:get('Authentication-Info', Answer),
    16 = byte_size(maps:get('RAND', Vector)),
    8 = byte_size(maps:get('XRES', Vector)),
    16 = byte_size(maps:get('AUTN', Vector)),
    32 = byte_size(maps:get('KASME', Vector)),
    ok.

unknown_subscriber(_Config) ->
    Request = ['ULR' | #{
        'Session-Id' => <<"mme.example.net;1234;2">>,
        'User-Name' => <<"001010000000999">>
    }],
    ?assertEqual(
        {experimental_result, 10415, 5001},
        opendsc_test_hss:handle_request('ULR', Request, #{})
    ).

unsupported_command(_Config) ->
    ?assertEqual(
        {result, 3001},
        opendsc_test_hss:handle_request('DWR', ['DWR' | #{}], #{})
    ).

invocation_counter(_Config) ->
    ok = opendsc_test_hss_counter:reset(),
    _ = opendsc_test_hss:handle_request('DWR', ['DWR' | #{}], #{}),
    ?assertEqual(1, opendsc_test_hss_counter:count()).

backend_behavior(_Config) ->
    ?assertEqual(ok, necto_diameter_backend:validate(opendsc_test_hss)).
