-module(nexgen_catalogue_loader).
-moduledoc """
Validate and invoke an owner's explicitly supplied catalogue providers.

The caller reads its own application environment. Errors identify the owner
and provider but never contain provider results or exception payloads.
""".

-export([load/4, validate_event_data/1, validate_alarm_data/1]).

-doc "Load an owner's provider lists as validated plain data. Introduced in 0.1.0. Unreleased P1 addition.".
-spec load(platform | diameter, term(), term(), term()) ->
    {ok, map()} | {error, term()}.
load(Owner, {ok, Owner}, Events, Alarms) when Owner =:= platform; Owner =:= diameter ->
    case load_list(Owner, event_providers, Events, nexgen_log_events) of
        {ok, EventData} ->
            case load_list(Owner, alarm_providers, Alarms, nexgen_alarm_defs) of
                {ok, AlarmData} -> {ok, #{events => EventData, alarms => AlarmData}};
                {error, _} = Error -> Error
            end;
        {error, _} = Error ->
            Error
    end;
load(Owner, _, _, _) ->
    {error, {invalid_owner, Owner}}.

-doc "Validate a plain event-provider contribution before table publication. Introduced in 0.1.0. Unreleased P1 addition.".
-spec validate_event_data(term()) -> ok | {error, invalid_event_data}.
validate_event_data(Data) ->
    case valid_result(event_providers, Data) andalso nexgen_catalogue_staging:is_plain_data(Data) of
        true -> ok;
        false -> {error, invalid_event_data}
    end.

-doc "Validate a plain alarm-provider contribution before table publication. Introduced in 0.1.0. Unreleased P1 addition.".
-spec validate_alarm_data(term()) -> ok | {error, invalid_alarm_data}.
validate_alarm_data(Data) ->
    case valid_result(alarm_providers, Data) andalso nexgen_catalogue_staging:is_plain_data(Data) of
        true -> ok;
        false -> {error, invalid_alarm_data}
    end.

load_list(Owner, Kind, {ok, Modules}, Behavior) when is_list(Modules), Modules =/= [] ->
    case lists:all(fun is_atom/1, Modules) of
        true -> load_modules(Owner, Kind, Modules, Behavior, []);
        false -> {error, {invalid_provider_list, Owner, Kind}}
    end;
load_list(Owner, Kind, _, _) ->
    {error, {invalid_provider_list, Owner, Kind}}.

load_modules(_, _, [], _, Acc) ->
    {ok, lists:reverse(Acc)};
load_modules(Owner, Kind, [Module | Rest], Behavior, Acc) ->
    case code:ensure_loaded(Module) of
        {module, Module} ->
            Attributes = Module:module_info(attributes),
            Behaviors = proplists:get_value(behaviour, Attributes, []),
            case
                lists:member(Behavior, Behaviors) andalso
                    erlang:function_exported(Module, definitions, 0)
            of
                true ->
                    case provider_result(Module, Kind) of
                        {ok, Data} -> load_modules(Owner, Kind, Rest, Behavior, [Data | Acc]);
                        error -> {error, {invalid_provider, Owner, Kind, Module}}
                    end;
                false ->
                    {error, {invalid_provider, Owner, Kind, Module}}
            end;
        {error, _} ->
            {error, {invalid_provider, Owner, Kind, Module}}
    end.

provider_result(Module, Kind) ->
    try Module:definitions() of
        Data ->
            case valid_result(Kind, Data) andalso nexgen_catalogue_staging:is_plain_data(Data) of
                true -> {ok, Data};
                false -> error
            end
    catch
        error:_ -> error;
        exit:_ -> error;
        throw:_ -> error
    end.

valid_result(event_providers, #{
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
        ) andalso
        valid_event_metadata(Events, Order, Policies);
valid_result(alarm_providers, Alarms) when is_list(Alarms), Alarms =/= [] ->
    lists:all(fun valid_alarm/1, Alarms);
valid_result(_, _) ->
    false.

valid_event(#{
    name := Name,
    description := Description,
    trigger := Trigger,
    level := Level,
    fields := Fields
}) when is_list(Fields) ->
    nonempty_binary(Name) andalso is_binary(Description) andalso is_binary(Trigger) andalso
        lists:member(Level, [error, warning, info, debug, conditional]) andalso
        lists:all(fun valid_named_text/1, Fields);
valid_event(_) ->
    false.

valid_field({Name, Path, Meaning, Sensitivity}) ->
    is_atom(Name) andalso is_binary(Path) andalso is_binary(Meaning) andalso
        lists:member(Sensitivity, [
            imsi,
            msisdn,
            subscriber_identifier,
            ue_ipv4,
            ue_ipv6,
            never_log,
            configured_identifier,
            derived_correlation,
            network_identity,
            protocol_metadata,
            operational
        ]);
valid_field(_) ->
    false.

valid_named_text({Name, Text}) -> is_atom(Name) andalso is_binary(Text);
valid_named_text(_) -> false.

valid_event_metadata(Events, Order, Policies) ->
    Names = [maps:get(name, Event) || Event <- Events],
    lists:all(fun(Name) -> maps:is_key(Name, Order) andalso maps:is_key(Name, Policies) end, Names) andalso
        lists:all(fun(N) -> is_integer(N) andalso N > 0 end, maps:values(Order)) andalso
        unique(maps:values(Order)) andalso lists:all(fun valid_policy/1, maps:values(Policies)).

valid_policy(#{default := Level, rules := Rules}) when is_list(Rules) ->
    valid_level(Level) andalso
        lists:all(
            fun
                ({Field, Value, RuleLevel}) ->
                    is_atom(Field) andalso is_atom(Value) andalso
                        valid_level(RuleLevel);
                (_) ->
                    false
            end,
            Rules
        );
valid_policy(_) ->
    false.

valid_level(Level) -> lists:member(Level, [error, warning, info, debug]).

valid_alarm(#{
    type := Type,
    severity := Severity,
    event_type := EventType,
    probable_cause := Cause,
    specific_problem := Problem,
    object := Object,
    object_rule := ObjectRule,
    raise_condition := Raise,
    clear_condition := Clear,
    operator_action := Action,
    detail_rule := Detail,
    legacy_order := Order,
    raised_when := Raised,
    cleared_when := Cleared
}) ->
    is_atom(Type) andalso lists:member(Severity, [critical, major, minor, warning]) andalso
        is_atom(EventType) andalso is_atom(Cause) andalso is_binary(Problem) andalso
        is_binary(Object) andalso valid_object_rule(ObjectRule) andalso
        is_binary(Raise) andalso is_binary(Clear) andalso is_binary(Action) andalso
        valid_detail_rule(Detail) andalso is_integer(Order) andalso Order > 0 andalso
        is_binary(Raised) andalso is_binary(Cleared);
valid_alarm(_) ->
    false.

valid_object_rule(#{kind := node, local_node := true}) ->
    true;
valid_object_rule(#{kind := Kind, min_bytes := Min, max_bytes := Max} = Rule) ->
    is_atom(Kind) andalso is_integer(Min) andalso Min > 0 andalso is_integer(Max) andalso
        Max >= Min andalso is_boolean(maps:get(utf8, Rule, false));
valid_object_rule(_) ->
    false.

valid_detail_rule(Detail) when is_map(Detail), map_size(Detail) =:= 0 -> true;
valid_detail_rule(#{reason := Reasons} = Detail) when map_size(Detail) =:= 1, is_list(Reasons) ->
    lists:all(fun is_atom/1, Reasons);
valid_detail_rule(_) ->
    false.

nonempty_binary(Value) -> is_binary(Value) andalso byte_size(Value) > 0.
unique(Values) -> length(Values) =:= length(lists:usort(Values)).
