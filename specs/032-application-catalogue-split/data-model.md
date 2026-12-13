# Data Model: Application Catalogue Split

The registration data is static application-owned metadata assembled during
startup. It is not operator configuration, durable history, peer state, or
protocol transaction state. The runtime tables contain plain data only; no
provider callbacks are retained.

## Provider behavior and module list

| Field | Type/constraint | Meaning |
|---|---|---|
| `behavior` | `nexgen_log_events` or `nexgen_alarm_defs` | Contract implemented by a provider |
| `definitions/0` | Callback returning a data-only provider contribution | Called by its owner's startup loader or by the offline generator |
| `event_providers` | Non-empty list of modules in that app's environment | Modules implementing `nexgen_log_events` |
| `alarm_providers` | Non-empty list of modules in that app's environment | Modules implementing `nexgen_alarm_defs` |
| `owner` | `platform` or `diameter` | Application that loads and registers the contribution |

The platform environment lists `opendsc_log_events` and
`opendsc_alarm_defs`. The Diameter environment lists
`opendsc_diameter_events` and `opendsc_diameter_alarms`. Each owner resolves
only its own list, verifies the behavior/callback, and submits the returned
data to platform table builders. Missing lists, modules, callbacks, or valid
results are startup errors.

## Event provider contribution

The `definitions/0` callback declared by `nexgen_log_events` returns a map
with event definitions and the owner-local field metadata needed to compile
them.

| Field | Type/constraint | Meaning |
|---|---|---|
| `events` | List of existing event definitions | Only events owned by the provider |
| `fields` | List of unique field identifiers, paths, meanings, and sensitivity | Metadata for fields used by these events |
| `common_fields` | Ordered list of field identifiers | Existing shared event context fields |
| `common_field_meanings` | Ordered `{identifier, meaning}` pairs | Existing common-context descriptions, which can differ from scalar field meanings |
| `allowed_fields` | Ordered list of input field identifiers | Preserves the existing event input allowlist |
| `event_order` | Map from event name to unique positive integer | Preserves the legacy merged catalogue order |
| `level_policies` | Map from event name to a default level and ordered `{field, value, level}` rules | Preserves the actual level selected for each event, including conditional overrides |

Each event definition preserves its non-empty stable `name`, description,
trigger, level policy, ordered event-specific fields, and their meanings.
Conditional level behavior is data and is evaluated by shared platform
logic. Across the merged table, event names are unique and each field resolves
to its existing JSON path and sensitivity class. Providers may share a field
identifier only when its path, meaning and sensitivity are identical; an
incompatible repeat is rejected before publication. Their ordered
`common_fields` lists and corresponding meanings must agree exactly.
Identical shared metadata is accepted; event names remain unique.

## Alarm provider contribution

The `definitions/0` callback declared by `nexgen_alarm_defs` returns a list
of alarm definitions. Each preserves:

| Field | Type/constraint | Meaning |
|---|---|---|
| `type` | Existing atom/type identifier | Unique alarm type across owners |
| `severity` | `critical`, `major`, `minor`, or `warning` | Existing perceived severity |
| `event_type` | Existing X.733 event category | Existing alarm classification |
| `probable_cause` | Existing bounded identifier | Existing probable cause |
| `specific_problem` | Existing bounded text | Existing operator-facing problem |
| `object_rule` | Data-only object kind, size bounds, and local-node rule | Existing managed-object validation |
| `raise_condition` | Existing bounded text/rule | Existing alarm activation condition |
| `clear_condition` | Existing bounded text/rule | Existing alarm clear condition |
| `operator_action` | Existing bounded text | Existing operator guidance |
| `detail_rule` | Map of allowed reason categories | Empty details or one allowed reason category |
| `legacy_order` | Unique positive integer | Preserves the legacy merged alarm catalogue order |

The merged table retains exactly the 14 alarm entries enumerated in `spec.md`.

## Built lookup tables

| Table | Owner | Contents | Publication |
|---|---|---|---|
| Event table | `opendsc_log` | Events keyed by name, field metadata, common fields, level policy | Atomic versioned in-memory snapshot; complete before platform bootstrap emits events |
| Alarm table | `opendsc_alarm_store` | Alarm definitions keyed by type, validation metadata | On Linux, versioned gen_server state initialized with platform data and completed before readiness; on the non-Linux compatibility path definitions are validated as data without starting a store |

The platform-owned staging snapshot contains a positive schema `version`,
owner-keyed registration map, `sealed` status and plain event and alarm
contributions. Both owners submit before bootstrap; the event table is built
before the first bootstrap event and the alarm store builds its table from
sealed data when it starts. Restart of an owner replaces that owner's prior
contribution through a serialized lifecycle, then revalidates the combined
data before dependent children restart. The alarm-store state adds a
versioned definition-table field; `code_change/3` converts the previous state
shape. Staging and both tables contain only plain data and no secrets, application
payloads, subscriber values, or functions.

## Compatibility views

`opendsc_catalogue_compat` is an immutable generated source snapshot of all
owner contributions. `opendsc_log_events:events/0`, `lookup/1`,
field/sensitivity accessors and `level/2`, plus
`opendsc_alarm_defs:catalogue/0`, `lookup/1`, `valid/3`, and
`valid_details/1`, use that snapshot so they work before application startup
and never invoke another owner's provider. The generator derives the snapshot
from provider callbacks; freshness is verified manually against the saved
pre-regeneration bytes in the Build phase. Runtime logging and alarm
validation use the registered tables only. These legacy functions do not
identify their module's owner contribution; providers use `definitions/0`
for that purpose.

## Validation and startup failures

Every event `name` and alarm `type` must occur exactly once across all owners.
A duplicate is an error even when definitions are identical. Its reason
identifies duplicate kind, identifier, and both owners, without including
definition payload. Missing required provider lists, modules, callbacks, or
results fail startup visibly. No default, empty success, first-wins, or
partial-ready fallback is allowed.
