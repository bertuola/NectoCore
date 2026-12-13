-module(opendsc_alarm_environment).
-moduledoc <<
    "Classify native os_mon alarm notifications without inferring recovery.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-export([classify/1]).

-doc "Translate native os_mon events to a raise or a request for fresh recovery evidence. Introduced in F5 (unreleased).".
-spec classify(term()) ->
    {raise | sample, memory_high | disk_almost_full, term()}
    | {error, invalid_identity}
    | ignore.
classify({set_alarm, {system_memory_high_watermark, []}}) ->
    {raise, memory_high, {node, node()}};
classify({clear_alarm, system_memory_high_watermark}) ->
    {sample, memory_high, {node, node()}};
classify({set_alarm, {{disk_almost_full, Mount}, []}}) ->
    disk_event(raise, Mount);
classify({clear_alarm, {disk_almost_full, Mount}}) ->
    disk_event(sample, Mount);
classify(_) ->
    ignore.

disk_event(Action, Mount) when is_list(Mount) ->
    try unicode:characters_to_binary(Mount) of
        Binary when is_binary(Binary) ->
            Object = {disk, Binary},
            case nexgen_alarm_catalogue:valid(disk_almost_full, Object, major) of
                true -> {Action, disk_almost_full, Object};
                false -> {error, invalid_identity}
            end;
        _ ->
            {error, invalid_identity}
    catch
        error:badarg -> {error, invalid_identity}
    end;
disk_event(_, _) ->
    {error, invalid_identity}.
