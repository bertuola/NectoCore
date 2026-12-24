# Research: Application Catalogue Split

## Decision: Behavior contracts with owner-specific provider modules

**Decision:** Add `nexgen_log_events` and `nexgen_alarm_defs` as behavior
contracts under the platform app's `src/platform/`. Each declares a
`definitions/0` callback. The platform modules `opendsc_log_events` and
`opendsc_alarm_defs` implement the respective behavior for platform-only
definitions; `opendsc_diameter_events` and `opendsc_diameter_alarms` implement
them for Diameter-only definitions.

**Rationale:** A provider contract makes owner contributions explicit and
validatable at startup. Keeping the historical `events/0`,
`catalogue/0`, lookup, level and validation functions as merged compatibility
views allows the existing logging and alarm suites and callers to remain
unchanged.

**Alternatives considered:** Reusing the legacy `events/0` or `catalogue/0`
functions as provider callbacks was rejected because those functions are
asserted to return the complete merged inventories by existing test suites.
Changing those tests or making the existing APIs owner-only would violate the
requested compatibility.

## Decision: Owner-local application environment lists and data-only handoff

**Decision:** Each OTP application's fixed environment contains
`event_providers` and `alarm_providers`. The platform lists
`opendsc_log_events` and `opendsc_alarm_defs`; the Diameter application lists
`opendsc_diameter_events` and `opendsc_diameter_alarms`. Each owner's loader
reads only its own listed modules, verifies the expected behavior and
callback, and submits returned plain data to platform staging and the
`opendsc_log` or `opendsc_alarm_store` table builder. Missing or empty lists,
missing modules/callbacks, or invalid results fail startup explicitly.

**Rationale:** This satisfies module-list configuration while preserving ADR
0023: platform code never loads or calls Diameter providers. These are fixed
application wiring entries, not operator-editable product settings. Plain
data can be merged and validated without retaining callbacks.

**Alternatives considered:** A shared list read by platform code was rejected
because it would make platform code call Diameter modules, violating ADR
0023. Runtime discovery, hot registration, or operator-editable provider
lists were rejected as unrequested lifecycle and configuration surfaces.

## Decision: Startup tables, duplicate/missing failure, and readiness

**Decision:** The primary `opendsc` application includes the Diameter
application and owns a composition-only callback and supervisor. The
assembly invokes each owner's own loader before bootstrap and passes the
resulting plain data to platform-owned versioned staging. `opendsc_log`
builds the complete event table before bootstrap emits events;
`opendsc_alarm_store` builds its alarm table from staged data in its
versioned state on Linux. The Diameter registration owner is supervised as
an included application's child, before the existing children in one
`rest_for_one` ordering. On the non-Linux compatibility path alarm
definitions are validated without starting an alarm store. Missing required
registration, conflicting shared field metadata, or a duplicate event
name/alarm type fails startup before readiness. Duplicate errors identify
kind, identifier, and both owners, but never include definition payloads.

**Rationale:** Existing bootstrap can emit events before the alarm store
exists, and direct `application:ensure_all_started(opendsc)` and
`application:stop(opendsc)` must retain their existing contract. Included
application data is loaded while the primary application controls the
complete supervised tree; no OTP application startup is invoked recursively
from an application callback. The alarm store owns authoritative alarm
state, so its definition table needs a versioned state and `code_change/3`
conversion. An isolated OTP 29.2 advisory probe confirmed automatic included
application environment loading, direct parent start/stop, `rest_for_one`
restart of a later runtime child, and failure cleanup when the included
owner's child rejects startup. It does not validate OpenDSC's implementation;
the pinned-toolchain integration tests remain required.

**Alternatives considered:** Starting Diameter service before registration
was rejected because it could emit or handle events against an incomplete
table. Defaulting a missing provider list to an empty catalogue or selecting
the first duplicate was rejected because it hides broken startup wiring.
Storing callback functions in tables was rejected by the upgrade-safe state
rules.

## Decision: Preserve legacy lookups through a checked compatibility snapshot

**Decision:** Keep `opendsc_log_events:events/0`, `lookup/1`,
`allowed_fields/0`, `common_fields/0`, `field_definitions/0`, `field_path/1`,
`sensitivity/1`, and `level/2` as views over the merged compatibility
snapshot. Keep `opendsc_alarm_defs:catalogue/0`, `lookup/1`, `valid/3`, and
`valid_details/1` as merged read-only compatibility views backed by a
generated, checked `opendsc_catalogue_compat` snapshot. The new `definitions/0`
callbacks return only each module owner's contribution. Runtime logging and
alarm validation use the registered tables, not this snapshot.

**Rationale:** Existing logging and alarm tests and call sites exercise the
legacy functions, including the complete event inventory and all 14 alarm
types. Merged views preserve unknown-event level `info`, unknown-alarm
lookup `error`, field sensitivity, and alarm validation behavior while
provider ownership remains separate. These tests invoke the legacy accessors
without starting the applications, so those accessors cannot depend on
runtime table initialization. The compatibility snapshot is generated from
all owner callbacks and manually checked against the pre-regeneration file;
accessors read only generated data and never load or invoke Diameter providers.

**Alternatives considered:** Removing or changing the legacy functions was
rejected because the existing suites must pass unchanged. Duplicating the
Diameter definitions by hand or lazily invoking a Diameter provider from
platform code was rejected because either creates a second source of truth
or violates ADR 0023.

## Decision: Keep generated output complete and owner-identifiable

**Decision:** Update `scripts/gen_catalogues.escript` to read owner-specific
provider modules, validate and sort their data deterministically, then
generate the `opendsc_catalogue_compat` source snapshot and the current event
and alarm catalogue documents with ownership visible. Verify snapshot
freshness manually without extending the existing staleness checker. No
definition or operator-facing meaning is added or removed.

**Rationale:** The existing generator reads one event and one alarm module.
Reading all four providers avoids hand-maintained duplicate definitions
while keeping the complete operator inventory and pre-startup legacy API.

**Alternatives considered:** Hand-editing generated Markdown was rejected by
the existing project convention. Publishing only platform definitions was
rejected because Diameter events and alarms would disappear from operations
documentation.

## Evidence reviewed

- `src/opendsc_app.erl`: configures logging, emits `node.starting`, starts the
  supervisor, and confirms readiness asynchronously.
- `src/opendsc_sup.erl`: starts configuration, registry, alarms, runtime
  supervisor, and Diameter service in dependency order.
- `src/opendsc.app.src` and `rebar.config`: current application environment,
  release composition, test directories, and build configuration.
- `src/logging/opendsc_log_events.erl`: full event inventory, field allowlist,
  common fields, sensitivity and level rules.
- `src/logging/opendsc_log.erl`: logger configuration and consumers of event
  field, level and sensitivity metadata.
- `src/alarms/opendsc_alarm_defs.erl`: 14 alarm definitions, lookup,
  severity, identity validation and allowed detail categories.
- `src/alarms/opendsc_alarm_store.erl`: alarm state owner, startup
  initialization, validation calls and existing `code_change/3` callback;
  its current state shape has no version field.
- `test/logging/opendsc_events_tests.erl` and
  `test/logging/opendsc_catalogue_tests.erl`: existing tests require merged
  event definitions and compatibility accessors.
- `test/alarms/core/opendsc_alarm_defs_tests.erl` and alarm store suites:
  existing tests require the full alarm inventory and lookup semantics.
- `scripts/gen_catalogues.escript`: current generated catalogue inputs.
- `docs/adr/0023-platform-boundary.md`: platform-to-Diameter dependencies
  are forbidden; Diameter-to-platform data submission is allowed.
- `docs/increments/P1.md`: accepted owner split, duplicate policy, scope,
  and startup readiness gate.

## Planning decisions resolved

- Use `definitions/0` in the behavior contracts so the existing merged
  `events/0` and `catalogue/0` APIs can remain unchanged.
- Keep provider lists owner-local and fixed in each application's environment.
- Build tables from owner-submitted data; the platform never calls a Diameter
  module.
- Fail startup for missing providers, invalid callbacks/results, or duplicate
  names/types; do not use empty or success-shaped defaults.
- Version the alarm-store state change and provide `code_change/3`; classify
  deployment as a rolling restart.
- Add one startup Common Test suite for duplicate and missing registrations;
  leave existing logging and alarm suites unmodified.
- Add no external dependency and no operator-editable configuration setting.
