-module(opendsc_json_formatter).
-moduledoc <<
    "Privacy-aware nested JSON formatter for OpenDSC and OTP runtime reports.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-export([format/2]).

-doc "Format an OTP log event as one nested JSON line with an RFC 3339 UTC microsecond timestamp and only registered, sensitivity-processed fields. Returns an iolist. Introduced in 0.1.0.".
-spec format(#{level := atom(), msg := term(), meta := map()}, map()) -> iolist().
format(#{level := Level, msg := Msg, meta := Meta}, _) ->
    Event = normalized_event(Msg, Meta),
    Timestamp = timestamp(maps:get(time, Meta, undefined)),
    Output = Event#{ts => Timestamp, level => Level},
    [json:encode(safe(Output)), $\n].

normalized_event({report, #{'$opendsc_normalized' := _} = Event}, Meta) when
    is_map(Event)
->
    case opendsc_log:is_normalized(Event) of
        true -> maps:remove('$opendsc_normalized', Event);
        false -> runtime_event(Meta)
    end;
normalized_event({report, #{event := Name} = Fields}, _) when is_binary(Name) ->
    registered_event(Name, Fields);
normalized_event(_, Meta) ->
    runtime_event(Meta).

runtime_event(Meta) ->
    Domain = maps:get(domain, Meta, []),
    Name =
        case lists:member(sasl, Domain) of
            true ->
                <<"runtime.sasl">>;
            false ->
                case lists:member(os_mon, Domain) of
                    true -> <<"runtime.os_mon">>;
                    false -> <<"runtime.report">>
                end
        end,
    registered_event(Name, #{}).

registered_event(Name, Fields) ->
    try opendsc_log:event(Name, Fields) of
        Event -> Event
    catch
        error:catalogue_not_registered ->
            #{
                event => <<"runtime.report">>,
                node => node(),
                service => opendsc,
                reason => #{
                    category => catalogue_unavailable,
                    detail => null,
                    deadline_ms => null,
                    disconnect_cause => null
                }
            }
    end.

timestamp(Time) when is_integer(Time), Time >= 0, Time =< 253402300799999999 ->
    rfc3339(Time);
timestamp(_) ->
    rfc3339(erlang:system_time(microsecond)).

rfc3339(Time) ->
    list_to_binary(
        calendar:system_time_to_rfc3339(
            Time,
            [{unit, microsecond}, {offset, "Z"}]
        )
    ).

safe(Map) when is_map(Map) ->
    maps:from_list([{key_binary(Key), safe(Value)} || {Key, Value} <- maps:to_list(Map)]);
safe(null) ->
    null;
safe(true) ->
    true;
safe(false) ->
    false;
safe(Atom) when is_atom(Atom) ->
    atom_to_binary(Atom, utf8);
safe(Binary) when is_binary(Binary) ->
    Binary;
safe(Number) when is_number(Number) ->
    Number;
safe(List) when is_list(List) ->
    [safe(Value) || Value <- List];
safe(_) ->
    null.

key_binary(Key) when is_atom(Key) -> atom_to_binary(Key, utf8);
key_binary(Key) when is_binary(Key) -> Key;
key_binary(_) -> <<"unknown">>.
