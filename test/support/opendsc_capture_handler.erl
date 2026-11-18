-module(opendsc_capture_handler).
-export([adding_handler/1, changing_config/3, removing_handler/1, log/2]).

adding_handler(Config) -> {ok, Config}.
changing_config(_Mode, _Old, New) -> {ok, New}.
removing_handler(_) -> ok.
log(Event, #{config := #{owner := Owner} = Config}) ->
    Tag = maps:get(tag, Config, json_log),
    Owner ! {Tag, iolist_to_binary(opendsc_json_formatter:format(Event, #{}))},
    ok.
