-module(necto_diameter_identity).
-moduledoc """
Diameter identity validation and case-insensitive comparison helpers,
following the existing identity policy for RFC 6733, Section 4.3.

## Configuration

This module reads no configuration.
""".
-export([valid/1, key/1]).

-doc "Check a Diameter identity using the existing syntax and size policy.".
-spec valid(term()) -> boolean().
valid(Value) ->
    try
        _ = diameter_identity(Value, identity),
        true
    catch
        throw:{invalid, _, _} -> false
    end.

-doc "Normalize ASCII Diameter identity bytes for case-insensitive exact matching.".
-spec key(binary()) -> binary().
key(Identity) when is_binary(Identity) ->
    ascii_lower(Identity).

nonempty(B, _K) when is_binary(B), byte_size(B) > 0 -> B;
nonempty(_, K) -> invalid(K, invalid_string).

diameter_identity(B, K) ->
    _ = nonempty(B, K),
    ensure(byte_size(B) =< 255, K, invalid_identity),
    case
        re:run(
            B,
            <<"\\A(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)(?:\\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*\\.?\\z">>,
            [{capture, none}]
        )
    of
        match -> B;
        nomatch -> invalid(K, invalid_identity)
    end.

ensure(true, _, _) -> ok;
ensure(false, K, R) -> invalid(K, R).

invalid(K, R) -> throw({invalid, K, R}).

ascii_lower(Binary) ->
    <<
        <<
            (case C of
                Upper when Upper >= $A, Upper =< $Z -> Upper + 32;
                _ -> C
            end)
        >>
     || <<C>> <= Binary
    >>.
