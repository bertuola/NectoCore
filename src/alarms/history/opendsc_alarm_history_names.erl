-module(opendsc_alarm_history_names).
-moduledoc <<
    "Derive reserved same-directory names for history transaction artifacts.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. The history file path is supplied by the caller.\n"
>>.
-export([artifact/2]).

-doc "Derive a deterministic artifact path for a history file and fixed suffix. Introduced in F5 (unreleased).".
-spec artifact(file:filename_all(), string()) -> file:filename_all().
artifact(Path, Suffix) ->
    Name = unicode:characters_to_binary(filename:basename(Path)),
    Hash = binary_to_list(binary:encode_hex(crypto:hash(sha256, Name))),
    filename:join(filename:dirname(Path), ".opendsc-history-" ++ Hash ++ Suffix).
