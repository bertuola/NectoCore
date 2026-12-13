-module(opendsc_metrics).
-moduledoc """
Normalize telemetry dimensions against one committed configuration snapshot.

The resulting map contains only the three configured request dimensions;
packet values and arbitrary metadata are never copied. Introduced in 0.1.0.

## Configuration

This module reads no configuration.
""".
-export([normalize_dimensions/2, result_code_class/1, command_names/1]).
-export_type([allowlist/0, dimensions/0]).

-doc "Configured bounded label values. Introduced in 0.1.0.".
-type allowlist() :: #{
    peer_ids := [binary()],
    applications := [atom() | binary()],
    commands := [atom() | binary()]
}.
-doc "Normalized peer, application and command labels. Introduced in 0.1.0.".
-type dimensions() :: #{peer_id := binary(), application := binary(), command := binary()}.

-doc """
Keep only configured peer, application and command values, replacing every
unknown, missing or malformed value with the single `unknown` label.
Introduced in 0.1.0.
""".
-spec normalize_dimensions(map(), allowlist()) -> dimensions().
normalize_dimensions(Fields, Allowlist) when is_map(Fields), is_map(Allowlist) ->
    #{
        peer_id => configured(
            maps:get(peer_id, Fields, undefined),
            maps:get(peer_ids, Allowlist, []),
            fun label_value/1
        ),
        application =>
            configured(
                maps:get(application, Fields, undefined),
                maps:get(applications, Allowlist, []),
                fun name_value/1
            ),
        command => configured(
            maps:get(command, Fields, undefined),
            maps:get(commands, Allowlist, []),
            fun name_value/1
        )
    };
normalize_dimensions(_, _) ->
    #{peer_id => <<"unknown">>, application => <<"unknown">>, command => <<"unknown">>}.

-doc "Map a Diameter result code to one fixed Prometheus class. Introduced in 0.1.0.".
-spec result_code_class(term()) -> binary().
result_code_class(Code) when is_integer(Code), Code >= 2000, Code =< 5999 ->
    <<(integer_to_binary(Code div 1000))/binary, "xxx">>;
result_code_class(_) ->
    <<"unknown">>.

-doc """
Return the bounded request command names in the configured Diameter
dictionaries, or an explicit error if their metadata is unavailable.
Introduced in 0.1.0.
""".
-spec command_names(map()) -> {ok, [binary()]} | {error, invalid_dictionary}.
command_names(Modules) when is_map(Modules) ->
    try
        Names = lists:flatmap(
            fun(#{dictionary := Dictionary}) ->
                Messages = proplists:get_value(messages, Dictionary:dict()),
                true = is_list(Messages),
                [
                    command_name(Dictionary:msg_name(Code, true))
                 || {_Name, Code, Flags, _Application, _Avps} <- Messages,
                    lists:member('REQ', Flags)
                ]
            end,
            maps:values(Modules)
        ),
        {ok, lists:usort(Names)}
    catch
        error:_ -> {error, invalid_dictionary}
    end.

command_name(Name) ->
    {ok, Label} = name_value(Name),
    Label.

configured(Value, Allowed, Normalize) ->
    case Normalize(Value) of
        {ok, Label} ->
            case lists:any(fun(Item) -> Normalize(Item) =:= {ok, Label} end, Allowed) of
                true -> Label;
                false -> <<"unknown">>
            end;
        error ->
            <<"unknown">>
    end.

label_value(Value) when is_binary(Value), byte_size(Value) > 0, byte_size(Value) =< 128 ->
    {ok, Value};
label_value(Value) when is_atom(Value), Value =/= undefined, Value =/= '' ->
    {ok, atom_to_binary(Value)};
label_value(_) ->
    error.

name_value(Value) when is_atom(Value), Value =/= undefined, Value =/= '' ->
    {ok, list_to_binary(string:lowercase(atom_to_list(Value)))};
name_value(Value) when is_binary(Value), byte_size(Value) > 0, byte_size(Value) =< 128 ->
    {ok, list_to_binary(string:lowercase(binary_to_list(Value)))};
name_value(_) ->
    error.
