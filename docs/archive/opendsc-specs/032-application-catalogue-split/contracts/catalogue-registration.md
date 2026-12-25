# Catalogue Registration Contract

The owner applications load their own fixed provider lists, validate
behavior-conforming data, and submit plain definitions to the platform
event/alarm table builders. Provider modules are never called on runtime
event or alarm paths.

## Behaviors and providers

| Behavior | Owner provider module | Callback contribution |
|---|---|---|
| `nexgen_log_events` | `opendsc_log_events` | `definitions/0` returns platform event definitions and associated field metadata |
| `nexgen_log_events` | `opendsc_diameter_events` | `definitions/0` returns Diameter event definitions and associated field metadata |
| `nexgen_alarm_defs` | `opendsc_alarm_defs` | `definitions/0` returns the four platform alarm definitions |
| `nexgen_alarm_defs` | `opendsc_diameter_alarms` | `definitions/0` returns the ten Diameter alarm definitions |

The `definitions/0` callback of a `nexgen_log_events` implementation returns
event definitions, field metadata, ordered common-field identifiers, their
ordered `{identifier, meaning}` pairs, legacy catalogue positions and
conditional level policies as plain data. Common-field meanings are distinct
from scalar field meanings.
The `definitions/0` callback of a `nexgen_alarm_defs` implementation returns
alarm definition maps. No callback or provider function is stored in the
resulting tables.

## Application environment

Each owner application has `event_providers` and `alarm_providers` entries in
its own application environment. The platform entries name
`opendsc_log_events` and `opendsc_alarm_defs`; the Diameter entries name
`opendsc_diameter_events` and `opendsc_diameter_alarms`. These fixed
application wiring lists are not operator-editable product settings.

An application loader reads only its own lists, verifies that each listed
module is loaded and implements the required behavior/callback, invokes the
callback, and validates its data. A missing or empty required list, missing
module/callback, or invalid provider result is an explicit startup error.
Platform code never reads the Diameter application's provider list or calls a
Diameter provider. The Diameter application submits plain data to platform
table-builder APIs.

`opendsc_diameter` is included by the primary `opendsc` application. OTP
loads its application environment but does not invoke its application
callback or start it independently. The composition-only supervisor starts
its Diameter-owned supervisor as a child. Before platform bootstrap, the
assembly invokes each owner's own loader and submits their plain data to
platform staging; it validates and seals the contributions before any
runtime event. The alarm store later builds its own table from the sealed
data. Platform modules never invoke the Diameter supervisor or loader. The
single `rest_for_one` dependency order places the Diameter registration owner
before the original children, preserving their relative order; restarting
that owner replaces its own prior contribution and restarts later children.

## Table building and compatibility

`opendsc_log` builds the event lookup table from registered event
contributions. `opendsc_alarm_store` builds the alarm lookup table in its
versioned state. Platform definitions are available for early platform
startup. On Linux, both tables are complete and sealed before Diameter event
producers, service work, and node readiness are enabled. On the existing
non-Linux compatibility path, both owners' alarm contributions are validated
as plain data but no alarm store or store-backed table is started; alarm
management remains disabled.

The existing merged accessors remain compatible: `opendsc_log_events` keeps
`events/0`, `lookup/1`, field/sensitivity accessors and `level/2`;
`opendsc_alarm_defs` keeps `catalogue/0`, `lookup/1`, `valid/3`, and
`valid_details/1`. They read an immutable, generated compatibility snapshot
so callers and unchanged suites can use them before applications start. The
generator derives this snapshot from all four owner callbacks; Build-phase
freshness is checked manually against the saved pre-regeneration artifact;
accessors never load or invoke provider modules. Runtime logging and alarm
validation use only the registered tables. Owner providers use `definitions/0`
to supply their owner-only contribution.

## Validation and startup failures

Each event name and alarm type is unique across owners. Duplicate registration
fails even if definitions are identical. The error identifies the duplicate
kind, identifier, and both owner names, without definition payload.

Shared event field identifiers may appear in multiple contributions only if
their paths, meanings and sensitivity classifications are identical.
The ordered common-field lists and their meanings must also match exactly.
Incompatible shared metadata is an explicit startup error before publication,
not first-wins or a less restrictive sensitivity selection.

Missing required registration also fails visibly: the application does not
silently treat an absent list as empty, fabricate definitions, or report
ready with partial tables. Provider data is composed and validated before
Diameter service work begins.

## Generated catalogues

The generator loads the four provider modules from their owner-specific
environment lists, validates and sorts the contributions deterministically,
and produces the generated compatibility snapshot and existing operator
catalogue formats with ownership visible. Save the existing snapshot before
regeneration and compare it byte-for-byte with the regenerated file to check
freshness; compare two regenerations to check determinism. The existing
documentation `--check` remains unchanged. Generated output is never an
input source for runtime registration.
