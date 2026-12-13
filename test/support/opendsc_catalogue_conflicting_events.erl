-module(opendsc_catalogue_conflicting_events).
-behaviour(nexgen_log_events).
-export([definitions/0]).

definitions() ->
    #{fields := Fields} = Definitions = opendsc_diameter_events:definitions(),
    {Field, Path, Meaning, Sensitivity} = lists:keyfind(node, 1, Fields),
    case application:get_env(opendsc_catalogue_test, metadata_conflict, path) of
        path ->
            change_field(
                Definitions,
                Fields,
                {Field, <<Path/binary, ".conflicting">>, Meaning, Sensitivity}
            );
        meaning ->
            change_field(
                Definitions,
                Fields,
                {Field, Path, <<Meaning/binary, " conflict">>, Sensitivity}
            );
        sensitivity ->
            change_field(Definitions, Fields, {Field, Path, Meaning, never_log});
        common_order ->
            #{common_fields := Common} = Definitions,
            Definitions#{common_fields := lists:reverse(Common)};
        common_meaning ->
            #{common_field_meanings := Common} = Definitions,
            {node, CommonMeaning} = lists:keyfind(node, 1, Common),
            Definitions#{
                common_field_meanings := lists:keyreplace(
                    node, 1, Common, {node, <<CommonMeaning/binary, " conflict">>}
                )
            }
    end.

change_field(Definitions, Fields, Changed) ->
    Definitions#{fields := lists:keyreplace(node, 1, Fields, Changed)}.
