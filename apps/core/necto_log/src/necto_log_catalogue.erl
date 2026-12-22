-module(necto_log_catalogue).
-moduledoc """
Compile explicitly supplied owner event contributions into a plain-data table.
Owner names and provider data come from trusted composition. The staged
variant invokes a caller-supplied validator; it does not publish the table.
Neither variant retains callbacks in the resulting table.
""".
-export([build/2, build_staged/3, validate_event_data/1]).

-doc "Validate and compile all required owner contributions without publishing partial results. Introduced in 1.0.0.".
-spec build([atom()], map()) -> {ok, map()} | {error, term()}.
build(Owners, Contributions) when is_list(Owners), is_map(Contributions), Owners =/= [] ->
    case lists:all(fun is_atom/1, Owners) andalso unique(Owners) of
        true ->
            case maps:keys(maps:without(Owners, Contributions)) of
                [] -> build_owners(Owners, Contributions, empty_table(), direct);
                [Owner | _] -> {error, {unexpected_owner, Owner}}
            end;
        false ->
            {error, invalid_owners}
    end;
build(_, _) ->
    {error, invalid_owners}.

-doc "Compile staged owner maps using a trusted module/function validator; missing owners and invalid or conflicting providers are reported explicitly. Introduced in 1.0.0.".
-spec build_staged([atom()], map(), {module(), atom()}) -> {ok, map()} | {error, term()}.
build_staged(Owners, Contributions, {Module, Function}) when
    is_list(Owners), Owners =/= [], is_map(Contributions), is_atom(Module), is_atom(Function)
->
    case lists:all(fun is_atom/1, Owners) andalso unique(Owners) of
        true -> build_owners(Owners, Contributions, empty_table(), {staged, Module, Function});
        false -> {error, invalid_owners}
    end;
build_staged(_, _, _) ->
    {error, invalid_owners}.

empty_table() ->
    #{
        version => 1,
        sealed => true,
        owners => #{},
        events => #{},
        event_owners => #{},
        fields => #{},
        field_owners => #{},
        level_policies => #{}
    }.

build_owners([], _, Table, _) ->
    {ok, Table};
build_owners([Owner | Rest], Contributions, Table, Mode) ->
    case owner_providers(Owner, Contributions, Mode) of
        error ->
            {error, {missing_owner, Owner}};
        {ok, Providers} when is_list(Providers), Providers =/= []; Mode =/= direct ->
            case build_providers(Owner, Providers, Table, Mode) of
                {ok, Next} ->
                    Registered = maps:get(owners, Next),
                    build_owners(
                        Rest,
                        Contributions,
                        Next#{
                            owners := Registered#{Owner => Providers}
                        },
                        Mode
                    );
                {error, _} = Error ->
                    Error
            end;
        {ok, _} ->
            {error, {invalid_event_contribution, Owner}}
    end.

owner_providers(Owner, Contributions, direct) ->
    maps:find(Owner, Contributions);
owner_providers(Owner, Contributions, {staged, _, _}) ->
    case maps:find(Owner, Contributions) of
        {ok, #{events := Providers}} -> {ok, Providers};
        error -> error
    end.

build_providers(_, [], Table, _) ->
    {ok, Table};
build_providers(Owner, [Provider | Rest], Table, Mode) ->
    case validate_provider(Provider, Mode) of
        ok ->
            case add_shared(Owner, Provider, Table) of
                {ok, Shared} ->
                    case add_fields(Owner, maps:get(fields, Provider), Shared) of
                        {ok, Fields} ->
                            case add_events(Owner, maps:get(events, Provider), Provider, Fields) of
                                {ok, Next} -> build_providers(Owner, Rest, Next, Mode);
                                {error, _} = Error -> Error
                            end;
                        {error, _} = Error ->
                            Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, _} ->
            {error, {invalid_event_contribution, Owner}}
    end.

validate_provider(Provider, direct) ->
    validate_event_data(Provider);
validate_provider(Provider, {staged, Module, Function}) ->
    Module:Function(Provider).

add_shared(Owner, Provider, Table) ->
    Keys = [common_fields, common_field_meanings],
    Shared = maps:with(Keys, Provider),
    case maps:find(shared_owner, Table) of
        error ->
            {ok,
                maps:merge(
                    Table#{
                        shared_owner => Owner, allowed_fields => maps:get(allowed_fields, Provider)
                    },
                    Shared
                )};
        {ok, Previous} ->
            case [Key || Key <- Keys, maps:get(Key, Table) =/= maps:get(Key, Shared)] of
                [] ->
                    Allowed = maps:get(allowed_fields, Table),
                    New = [
                        Field
                     || Field <- maps:get(allowed_fields, Provider),
                        not lists:member(Field, Allowed)
                    ],
                    {ok, Table#{allowed_fields := Allowed ++ New}};
                [Key | _] ->
                    {error, {conflicting_metadata, Key, common, {Previous, Owner}}}
            end
    end.

add_fields(_, [], Table) ->
    {ok, Table};
add_fields(Owner, [{Name, Path, Meaning, Sensitivity} | Rest], Table) ->
    Fields = maps:get(fields, Table),
    Owners = maps:get(field_owners, Table),
    Metadata = {Path, Meaning, Sensitivity},
    case maps:find(Name, Fields) of
        error ->
            add_fields(Owner, Rest, Table#{
                fields := Fields#{Name => Metadata}, field_owners := Owners#{Name => Owner}
            });
        {ok, Metadata} ->
            add_fields(Owner, Rest, Table);
        {ok, _} ->
            {error, {conflicting_metadata, field, Name, {maps:get(Name, Owners), Owner}}}
    end.

add_events(_, [], _, Table) ->
    {ok, Table};
add_events(Owner, [#{name := Name} = Event | Rest], Provider, Table) ->
    Events = maps:get(events, Table),
    Owners = maps:get(event_owners, Table),
    case maps:find(Name, Owners) of
        {ok, Previous} ->
            {error, {duplicate_event, Name, Previous, Owner}};
        error ->
            Policies = maps:get(level_policies, Table),
            Policy = maps:get(Name, maps:get(level_policies, Provider)),
            add_events(Owner, Rest, Provider, Table#{
                events := Events#{Name => Event},
                event_owners := Owners#{Name => Owner},
                level_policies := Policies#{Name => Policy}
            })
    end.

-doc "Check an event contribution's structure and plain-data contents. Introduced in 1.0.0.".
-spec validate_event_data(term()) -> ok | {error, invalid_event_data}.
validate_event_data(Data) ->
    case valid_provider(Data) andalso plain_data(Data) of
        true -> ok;
        false -> {error, invalid_event_data}
    end.

valid_provider(#{
    events := Events,
    fields := Fields,
    common_fields := Common,
    common_field_meanings := Meanings,
    allowed_fields := Allowed,
    event_order := Order,
    level_policies := Policies
}) when
    is_list(Events),
    Events =/= [],
    is_list(Fields),
    is_list(Common),
    is_list(Meanings),
    is_list(Allowed),
    is_map(Order),
    is_map(Policies)
->
    lists:all(fun valid_event/1, Events) andalso
        lists:all(fun valid_field/1, Fields) andalso
        unique([Name || {Name, _, _, _} <- Fields]) andalso
        lists:all(fun is_atom/1, Common) andalso unique(Common) andalso
        lists:all(fun valid_named_text/1, Meanings) andalso
        lists:sort(Common) =:= lists:sort([Name || {Name, _} <- Meanings]) andalso
        lists:all(fun is_atom/1, Allowed) andalso unique(Allowed) andalso
        lists:all(
            fun(Field) -> lists:keymember(Field, 1, Fields) end,
            Allowed ++ [Field || Event <- Events, {Field, _} <- maps:get(fields, Event)]
        ) andalso valid_metadata(Events, Order, Policies);
valid_provider(_) ->
    false.

valid_event(#{
    name := Name, description := Description, trigger := Trigger, level := Level, fields := Fields
}) when is_list(Fields) ->
    is_binary(Name) andalso byte_size(Name) > 0 andalso is_binary(Description) andalso
        is_binary(Trigger) andalso lists:member(Level, [error, warning, info, debug, conditional]) andalso
        lists:all(fun valid_named_text/1, Fields);
valid_event(_) ->
    false.

valid_field({Name, Path, Meaning, Sensitivity}) ->
    is_atom(Name) andalso is_binary(Path) andalso is_binary(Meaning) andalso is_atom(Sensitivity);
valid_field(_) ->
    false.

valid_named_text({Name, Text}) -> is_atom(Name) andalso is_binary(Text);
valid_named_text(_) -> false.

valid_metadata(Events, Order, Policies) ->
    Names = [maps:get(name, Event) || Event <- Events],
    lists:all(fun(Name) -> maps:is_key(Name, Order) andalso maps:is_key(Name, Policies) end, Names) andalso
        lists:all(fun(N) -> is_integer(N) andalso N > 0 end, maps:values(Order)) andalso
        unique(maps:values(Order)) andalso lists:all(fun valid_policy/1, maps:values(Policies)).

valid_policy(#{default := Level, rules := Rules}) when is_list(Rules) ->
    valid_level(Level) andalso
        lists:all(
            fun
                ({Field, Value, RuleLevel}) ->
                    is_atom(Field) andalso is_atom(Value) andalso valid_level(RuleLevel);
                (_) ->
                    false
            end,
            Rules
        );
valid_policy(_) ->
    false.

valid_level(Level) -> lists:member(Level, [error, warning, info, debug]).
unique(Values) -> length(Values) =:= length(lists:usort(Values)).

plain_data(Value) when is_atom(Value); is_number(Value); is_binary(Value) -> true;
plain_data(Value) when is_list(Value) -> lists:all(fun plain_data/1, Value);
plain_data(Value) when is_tuple(Value) -> plain_data(tuple_to_list(Value));
plain_data(Value) when is_map(Value) ->
    lists:all(
        fun({Key, Item}) -> plain_data(Key) andalso plain_data(Item) end, maps:to_list(Value)
    );
plain_data(_) ->
    false.
