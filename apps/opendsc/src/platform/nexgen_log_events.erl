-module(nexgen_log_events).
-moduledoc """
Contract for application-owned structured log-event definitions.
""".

-type event() :: #{
    name := binary(),
    description := binary(),
    trigger := binary(),
    level := error | warning | info | debug | conditional,
    fields := [{atom(), binary()}]
}.
-type field() :: {atom(), binary(), binary(), atom()}.
-type level() :: error | warning | info | debug.
-type level_policy() :: #{
    default := level(),
    rules := [{atom(), atom(), level()}]
}.

-doc """
Return this provider's event definitions, field metadata, ordered common fields,
and their meanings. Event order preserves the legacy catalogue view, while
level policies describe conditional runtime levels as data. Common-field
meanings are separate from field metadata.
""".
-callback definitions() ->
    #{
        events := [event()],
        fields := [field()],
        common_fields := [atom()],
        common_field_meanings := [{atom(), binary()}],
        allowed_fields := [atom()],
        event_order := #{binary() => pos_integer()},
        level_policies := #{binary() => level_policy()}
    }.
