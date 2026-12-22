-module(necto_json_formatter).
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
    necto_log_json_formatter:encode(Event, Level, maps:get(time, Meta, undefined)).

normalized_event({report, #{'$opendsc_normalized' := _} = Event}, Meta) when
    is_map(Event)
->
    case necto_core_log:is_normalized(Event) of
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
    try necto_core_log:event(Name, Fields) of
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
