-module(opendsc_log).
-moduledoc <<
    "Allowlisted structured events shared by all OpenDSC components.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-export([event/2, emit/2]).

-doc "Build an event map with stable common context and only allowlisted fields; unknown fields are discarded. Returns the normalized event. Introduced in 0.1.0.".
-spec event(binary(), map()) -> map().
event(Name, Fields) ->
    Context = opendsc_log_events:common_fields(),
    Base = maps:from_list([{K, null} || K <- Context]),
    maps:merge(
        Base#{
            event => Name,
            transport => tcp,
            node => node(),
            service => opendsc
        },
        maps:with(opendsc_log_events:allowed_fields(), Fields)
    ).

-doc "Emit the normalized event at its event-specific level and return ok. Unknown event names use info level. Introduced in 0.1.0.".
-spec emit(binary(), map()) -> ok.
emit(Name, Fields) ->
    logger:log(opendsc_log_events:level(Name, Fields), event(Name, Fields)).
