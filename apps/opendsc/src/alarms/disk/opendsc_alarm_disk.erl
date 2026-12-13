-module(opendsc_alarm_disk).
-moduledoc <<
    "Validate fresh os_mon disk information for conservative alarm recovery decisions.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. The validated disk clear threshold is supplied by the caller.\n"
>>.
-export([discover/2, evaluate/3, parse_df/1]).

-doc "Parse bounded Linux df output using the pinned OTP parser. Introduced in F5 (unreleased).".
-spec parse_df(term()) -> {ok, list()} | {error, invalid_sample | too_many_mounts}.
parse_df(<<"Filesystem", HeaderAndData/binary>>) ->
    case binary:split(HeaderAndData, <<"\n">>) of
        [_, Rest] -> parse_df_lines(binary_to_list(Rest), [], 0);
        _ -> {error, invalid_sample}
    end;
parse_df(_) ->
    {error, invalid_sample}.

parse_df_lines([], [], _) ->
    {error, invalid_sample};
parse_df_lines([], Acc, _) ->
    {ok, lists:reverse(Acc)};
parse_df_lines(_, _, 4096) ->
    {error, too_many_mounts};
parse_df_lines(Data, Acc, Count) ->
    case disksup:parse_df(Data, posix) of
        {ok, {Total, Available, Capacity, Mount}, Rest} when Rest =/= Data ->
            parse_df_lines(Rest, [{Mount, Total, Available, Capacity} | Acc], Count + 1);
        _ ->
            {error, invalid_sample}
    end.

-doc "Find high mounts in a complete validated disk sample using the effective integer raise watermark. Introduced in F5 (unreleased).".
-spec discover(term(), term()) ->
    {ok, [binary()]}
    | {error, invalid_sample | invalid_threshold | duplicate_mount | too_many_mounts}.
discover(Data, Threshold) when is_integer(Threshold), Threshold >= 0, Threshold =< 100 ->
    case Data of
        [_ | _] -> discover_entries(Data, Threshold, #{}, [], 0);
        _ -> {error, invalid_sample}
    end;
discover(_, _) ->
    {error, invalid_threshold}.

discover_entries([], _, _, Found, _) ->
    {ok, lists:reverse(Found)};
discover_entries([_ | _], _, _, _, 4096) ->
    {error, too_many_mounts};
discover_entries([{Id, Total, Available, Capacity} | Rest], Threshold, Seen, Found, Count) when
    is_list(Id),
    is_integer(Total),
    Total > 0,
    is_integer(Available),
    Available >= 0,
    Available =< Total,
    is_integer(Capacity),
    Capacity >= 0,
    Capacity =< 100
->
    Mount = mount_binary(Id),
    case nexgen_alarm_catalogue:valid(disk_almost_full, {disk, Mount}, major) of
        false ->
            {error, invalid_sample};
        true ->
            case maps:is_key(Mount, Seen) of
                true ->
                    {error, duplicate_mount};
                false ->
                    Next =
                        case Capacity >= Threshold of
                            true -> [Mount | Found];
                            false -> Found
                        end,
                    discover_entries(Rest, Threshold, Seen#{Mount => true}, Next, Count + 1)
            end
    end;
discover_entries(_, _, _, _, _) ->
    {error, invalid_sample}.

-doc "Evaluate one mount from a fresh disksup:get_disk_info/0 result; reject missing or invalid data. Introduced in F5 (unreleased).".
-spec evaluate(binary(), term(), number()) ->
    clear | retain | {error, invalid_sample | missing_mount | duplicate_mount}.
evaluate(Mount, Data, Threshold) when
    is_binary(Mount),
    byte_size(Mount) > 0,
    is_list(Data),
    is_number(Threshold),
    Threshold >= 0,
    Threshold =< 1
->
    case matching(Mount, Data, []) of
        {error, invalid_sample} ->
            {error, invalid_sample};
        [] ->
            {error, missing_mount};
        [{Total, Available, Capacity}] when
            is_integer(Total),
            Total > 0,
            is_integer(Available),
            Available >= 0,
            Available =< Total,
            is_integer(Capacity),
            Capacity >= 0,
            Capacity =< 100
        ->
            case Capacity =< Threshold * 100 of
                true -> clear;
                false -> retain
            end;
        [_] ->
            {error, invalid_sample};
        _ ->
            {error, duplicate_mount}
    end;
evaluate(_, _, _) ->
    {error, invalid_sample}.

matching(_, [], Acc) ->
    Acc;
matching(Mount, [{Id, Total, Available, Capacity} | Rest], Acc) when is_list(Id) ->
    case mount_binary(Id) of
        Mount -> matching(Mount, Rest, [{Total, Available, Capacity} | Acc]);
        IdBinary when is_binary(IdBinary) -> matching(Mount, Rest, Acc);
        _ -> {error, invalid_sample}
    end;
matching(_, _, _) ->
    {error, invalid_sample}.

mount_binary(Id) ->
    try
        unicode:characters_to_binary(Id)
    catch
        error:badarg -> invalid
    end.
