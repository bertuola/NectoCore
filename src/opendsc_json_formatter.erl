-module(opendsc_json_formatter).
-moduledoc <<
    "Payload-free JSON formatter for OpenDSC and OTP runtime reports.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-export([format/2]).

-doc "Format an OTP log event as one JSON line, retaining only normalized allowlisted event fields and safe scalar values. Returns an iolist. Introduced in 0.1.0.".
-spec format(logger:log_event(), map()) -> iolist().
format(#{level := Level, msg := Msg, meta := Meta}, _) ->
    Event =
        case Msg of
            {report, #{event := Name} = Fields} when is_binary(Name) ->
                opendsc_log:event(Name, Fields);
            _ ->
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
                opendsc_log:event(Name, #{})
        end,
    [json:encode(safe(Event#{level => Level, timestamp => maps:get(time, Meta, 0)})), $\n].

safe(M) when is_map(M) -> maps:map(fun(_, V) -> safe(V) end, M);
safe(null) ->
    null;
safe(true) ->
    true;
safe(false) ->
    false;
safe(A) when is_atom(A) -> atom_to_binary(A);
safe(B) when is_binary(B) -> B;
safe(N) when is_number(N) -> N;
safe(L) when is_list(L) -> [safe(V) || V <- L];
safe(T) when is_tuple(T), (tuple_size(T) =:= 4 orelse tuple_size(T) =:= 8) ->
    case inet:ntoa(T) of
        {error, _} -> null;
        Address -> list_to_binary(Address)
    end;
safe(_) ->
    null.
