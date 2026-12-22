-module(plat_log_synthetic).
-behaviour(necto_log_event).
-export([run/0, process_field/2]).

run() ->
    Provider = provider(<<"orchard.harvest">>),
    {ok, Table} = necto_log_catalogue:build([orchard], #{orchard => [Provider]}),
    #{<<"orchard.harvest">> := _} = maps:get(events, Table),
    Invalid = necto_log_catalogue:build([orchard], #{orchard => [Provider#{fields := invalid}]}),
    Other = provider(<<"garden.harvest">>),
    Conflicting = Other#{
        fields := [
            {visible, <<"other">>, <<"Visible">>, operational},
            {secret, <<"secret">>, <<"Masked">>, sensitive}
        ]
    },
    Conflict = necto_log_catalogue:build(
        [orchard, garden], #{orchard => [Provider], garden => [Conflicting]}
    ),
    Fields = necto_log_event:filter(
        #{visible => <<"synthetic">>, secret => <<"987654321">>, payload => <<"discarded">>},
        [visible, secret],
        ?MODULE
    ),
    Event = Fields#{event => <<"orchard.harvest">>},
    Encoded = necto_log_json_formatter:encode(Event, info, 123456),
    Isolated =
        lists:all(
            fun(Module) -> code:which(Module) =:= non_existing end,
            [necto_core_log, necto_alarm, diameter]
        ) andalso
            lists:all(
                fun(App) -> not lists:keymember(App, 1, application:which_applications()) end,
                [opendsc, opendsc_diameter, diameter]
            ) andalso
            code:lib_dir(diameter) =:= {error, bad_name},
    Result = #{
        owner => orchard,
        event => json:decode(iolist_to_binary(Encoded)),
        invalid => Invalid =:= {error, {invalid_event_contribution, orchard}},
        conflict => Conflict =:= {error, {conflicting_metadata, field, visible, {orchard, garden}}},
        isolated => Isolated
    },
    io:format("~ts~n", [json:encode(Result)]).

process_field(visible, Value) when is_binary(Value) -> {ok, Value};
process_field(secret, Value) -> {ok, necto_log_event:mask_digits(Value, 2)};
process_field(_, _) -> drop.

provider(Name) ->
    #{
        events => [#{
            name => Name,
            description => <<"Synthetic event">>,
            trigger => <<"Synthetic trigger">>,
            level => info,
            fields => [{visible, <<"Visible">>}, {secret, <<"Masked">>}]
        }],
        fields => [
            {visible, <<"visible">>, <<"Visible">>, operational},
            {secret, <<"secret">>, <<"Masked">>, sensitive}
        ],
        common_fields => [],
        common_field_meanings => [],
        allowed_fields => [visible, secret],
        event_order => #{Name => 1},
        level_policies => #{Name => #{default => info, rules => []}}
    }.
