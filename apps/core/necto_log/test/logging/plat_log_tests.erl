-module(plat_log_tests).
-include_lib("eunit/include/eunit.hrl").
-export([process_field/2]).

owner_neutral_catalogue_test() ->
    First = provider(<<"synthetic.first">>),
    Second = provider(<<"synthetic.second">>),
    {ok, Table} = necto_log_catalogue:build(
        [alpha, beta], #{alpha => [First], beta => [Second]}
    ),
    ?assertMatch(#{version := 1, sealed := true}, Table),
    ?assertEqual(
        [<<"synthetic.first">>, <<"synthetic.second">>],
        lists:sort(maps:keys(maps:get(events, Table)))
    ),
    ?assertEqual(
        {error, {missing_owner, beta}},
        necto_log_catalogue:build([alpha, beta], #{alpha => [First]})
    ).

invalid_catalogue_never_produces_a_table_test() ->
    First = provider(<<"synthetic.first">>),
    ?assertMatch(
        {error, _},
        necto_log_catalogue:build([alpha], #{alpha => [First#{fields := invalid}]})
    ),
    ?assertMatch(
        {error, {duplicate_event, <<"synthetic.first">>, alpha, beta}},
        necto_log_catalogue:build([alpha, beta], #{alpha => [First], beta => [First]})
    ),
    Other = provider(<<"synthetic.second">>),
    Conflict = Other#{fields := [{visible, <<"other">>, <<"Visible">>, operational}]},
    ?assertMatch(
        {error, {conflicting_metadata, field, visible, {alpha, beta}}},
        necto_log_catalogue:build([alpha, beta], #{alpha => [First], beta => [Conflict]})
    ),
    ?assertMatch(
        {error, _},
        necto_log_catalogue:build([alpha], #{alpha => [First#{callback => fun() -> ok end}]})
    ).

trusted_policy_filters_event_data_test() ->
    Input = #{
        visible => <<"safe">>,
        secret => <<"synthetic-secret">>,
        count => -1,
        policy => forged_policy,
        payload => <<"synthetic-payload">>
    },
    ?assertEqual(
        #{visible => <<"safe">>, secret => <<"***">>},
        necto_log_event:filter(Input, [visible, secret, count], ?MODULE)
    ).

digit_masking_test() ->
    ?assertEqual(<<"123xxx">>, necto_log_event:mask_digits(<<"123456">>, 3)),
    ?assertEqual(<<"+12xxx">>, necto_log_event:mask_digits(<<"+12345">>, 2)),
    ?assertEqual(null, necto_log_event:mask_digits(<<"12abc">>, 2)),
    ?assertEqual(null, necto_log_event:mask_digits(<<"123">>, 3)),
    ?assertEqual(null, necto_log_event:mask_digits(<<"12345">>, -1)).

json_encoding_test() ->
    Bytes = iolist_to_binary(
        necto_log_json_formatter:encode(
            #{event => <<"synthetic.first">>, details => #{visible => <<"a\"b">>}},
            warning,
            123456
        )
    ),
    ?assertEqual($\n, binary:last(Bytes)),
    ?assertMatch(
        #{
            <<"event">> := <<"synthetic.first">>,
            <<"level">> := <<"warning">>,
            <<"ts">> := <<"1970-01-01T00:00:00.123456Z">>,
            <<"details">> := #{<<"visible">> := <<"a\"b">>}
        },
        json:decode(Bytes)
    ).

provider(Name) ->
    #{
        events => [#{
            name => Name,
            description => <<"Synthetic event">>,
            trigger => <<"Synthetic trigger">>,
            level => info,
            fields => [{visible, <<"Visible">>}]
        }],
        fields => [{visible, <<"details.visible">>, <<"Visible">>, operational}],
        common_fields => [],
        common_field_meanings => [],
        allowed_fields => [visible],
        event_order => #{Name => 1},
        level_policies => #{Name => #{default => info, rules => []}}
    }.

process_field(visible, Value) when is_binary(Value) -> {ok, Value};
process_field(secret, _) -> {ok, <<"***">>};
process_field(_, _) -> drop.
