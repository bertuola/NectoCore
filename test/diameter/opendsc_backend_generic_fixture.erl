-module(opendsc_backend_generic_fixture).
-behaviour(necto_diameter_backend).
-moduledoc "Synthetic non-S6a backend fixture for generic dictionary tests.".

-export([handle_request/3]).

-spec handle_request(atom(), necto_diameter_backend:message(), map()) -> necto_diameter_backend:result().
handle_request(
    'TST-Request',
    ['TST-Request' | RequestAvps],
    #{local_identity := Identity, local_realm := Realm}
) ->
    {answer, ['TST-Answer' | #{
        'Session-Id' => maps:get('Session-Id', RequestAvps),
        'Origin-Host' => Identity,
        'Origin-Realm' => Realm,
        'Result-Code' => 2001
    }]}.
