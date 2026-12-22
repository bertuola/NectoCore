-module(opendsc_test_hss).
-behaviour(necto_diameter_backend).
-moduledoc """
Synthetic test-only S6a backend with no real subscriber information.
""".

-export([handle_request/3, cancel_location/3]).

-define(TEST_IMSI, <<"001010000000001">>).
-define(TEST_REALM, <<"example.net">>).

-doc """
Handle the synthetic ULR and AIR requests used by F13 loopback tests.
Unknown subscribers receive Experimental-Result 5001/Vendor-Id 10415.
""".
-spec handle_request(atom(), necto_diameter_backend:message(), map()) -> necto_diameter_backend:result().
handle_request(Command, Message, Context) ->
    ok = opendsc_test_hss_counter:increment(),
    maybe_crash(),
    maybe_delay(),
    handle_request_1(Command, Message, Context).

handle_request_1(
    'ULR',
    ['ULR' | #{'Session-Id' := SessionId, 'User-Name' := Imsi}],
    Context
) ->
    case known_imsi(Imsi) of
        true ->
            {answer, ['ULA' | maybe_doic(base_answer(Context, SessionId, Imsi))]};
        false ->
            {experimental_result, 10415, 5001}
    end;
handle_request_1(
    'AIR',
    ['AIR' | #{'Session-Id' := SessionId, 'User-Name' := Imsi}],
    Context
) ->
    case known_imsi(Imsi) of
        true ->
            Answer = (base_answer(Context, SessionId, Imsi))#{
                'Authentication-Info' => auth_info()
            },
            {answer, ['AIA' | Answer]};
        false ->
            {experimental_result, 10415, 5001}
    end;
handle_request_1(_Command, _Message, _Context) ->
    {result, 3001}.

-doc """
Originate a synchronous Cancel-Location-Request through the public core API.
""".
-spec cancel_location(binary(), necto_diameter_backend:message(), map()) ->
    {ok, necto_diameter_backend:message()} | {error, term()}.
cancel_location(LocalIdentity, Message, Opts) ->
    opendsc:request(LocalIdentity, s6a, 'CLR', Message, Opts).

known_imsi(?TEST_IMSI) ->
    true;
known_imsi(_) ->
    false.

maybe_delay() ->
    case application:get_env(opendsc_test_hss, delay_ms) of
        {ok, Delay} when is_integer(Delay), Delay > 0 ->
            timer:sleep(Delay);
        _ ->
            ok
    end.

maybe_crash() ->
    case application:get_env(opendsc_test_hss, crash) of
        {ok, true} -> error(test_backend_crash);
        _ -> ok
    end.

maybe_doic(Answer) ->
    case application:get_env(opendsc_test_hss, answer_doic) of
        {ok, true} ->
            Answer#{
                'OC-Supported-Features' => [#{}]
            };
        _ ->
            Answer
    end.

base_answer(Context, SessionId, Imsi) ->
    #{
        'Origin-Host' => maps:get(local_identity, Context),
        'Origin-Realm' => maps:get(local_realm, Context, ?TEST_REALM),
        'Result-Code' => 2001,
        'Auth-Session-State' => 1,
        'Session-Id' => SessionId,
        'User-Name' => Imsi
    }.

auth_info() ->
    [#{
        'E-UTRAN-Vector' => [#{
            'RAND' => <<0:128>>,
            'XRES' => <<0:64>>,
            'AUTN' => <<0:128>>,
            'KASME' => <<0:256>>
        }]
    }].
