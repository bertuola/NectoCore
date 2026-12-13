-module(nexgen_alarm_defs).
-moduledoc """
Contract for application-owned alarm definitions.
""".

-type alarm() :: #{
    type := atom(),
    severity := critical | major | minor | warning,
    event_type := atom(),
    probable_cause := atom(),
    specific_problem := binary(),
    object := binary(),
    object_rule := map(),
    raise_condition := binary(),
    clear_condition := binary(),
    operator_action := binary(),
    detail_rule := map(),
    legacy_order := pos_integer()
}.

-doc "Return this provider's alarm definitions, validation rules and legacy catalogue positions.".
-callback definitions() -> [alarm()].
