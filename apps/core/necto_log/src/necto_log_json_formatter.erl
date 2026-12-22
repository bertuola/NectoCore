-module(necto_log_json_formatter).
-moduledoc """
Encode structured events with UTC microsecond timestamps as JSON lines.
The caller supplies an already sanitized event and decides how runtime
reports and unavailable catalogues are handled.
""".
-export([encode/3]).

-doc "Encode an event and level as a JSON line using an RFC 3339 UTC microsecond timestamp. Introduced in 1.0.0.".
-spec encode(map(), atom(), term()) -> iolist().
encode(Event, Level, Time) when is_map(Event), is_atom(Level) ->
    Output = Event#{ts => timestamp(Time), level => Level},
    [json:encode(safe(Output)), $\n].

timestamp(Time) when is_integer(Time), Time >= 0, Time =< 253402300799999999 ->
    rfc3339(Time);
timestamp(_) ->
    rfc3339(erlang:system_time(microsecond)).

rfc3339(Time) ->
    list_to_binary(calendar:system_time_to_rfc3339(Time, [{unit, microsecond}, {offset, "Z"}])).

safe(Map) when is_map(Map) ->
    maps:from_list([{key_binary(Key), safe(Value)} || {Key, Value} <- maps:to_list(Map)]);
safe(null) ->
    null;
safe(true) ->
    true;
safe(false) ->
    false;
safe(Atom) when is_atom(Atom) -> atom_to_binary(Atom, utf8);
safe(Binary) when is_binary(Binary) -> Binary;
safe(Number) when is_number(Number) -> Number;
safe(List) when is_list(List) -> [safe(Value) || Value <- List];
safe(_) ->
    null.

key_binary(Key) when is_atom(Key) -> atom_to_binary(Key, utf8);
key_binary(Key) when is_binary(Key) -> Key;
key_binary(_) -> <<"unknown">>.
