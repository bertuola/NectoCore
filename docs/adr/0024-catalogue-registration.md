# ADR 0024: Application catalogue registration

Status: Accepted

Date: 2026-12-12

## Context

[ADR 0023](0023-platform-boundary.md) prohibits new platform-to-Diameter
dependencies and records existing debt. Event and alarm definitions must be
owned by their respective applications without changing their operational
meaning or allowing missing or conflicting registrations to reach readiness.

## Decision

The platform application owns the `nexgen_log_events` and
`nexgen_alarm_defs` behaviour contracts. Its `opendsc_log_events` and
`opendsc_alarm_defs` providers define platform entries; `opendsc_diameter`
owns `opendsc_diameter_events` and `opendsc_diameter_alarms`. Each owner
loads only its own fixed application-environment provider lists and submits
validated plain data. These lists are application wiring, not operator
settings. No provider functions are retained in the tables.

`apps/opendsc/src/assembly/` is composition-only, not platform code. It
asks each owner to load its own contributions and seals both before platform
bootstrap. Duplicate names or types, incompatible shared metadata, missing
providers and invalid data fail startup before publication and readiness.
The existing platform facade remains platform code, and this decision does
not excuse or reclassify the debt recorded in ADR 0023.

OTP loads `opendsc_diameter` as an included application; it does not start it
as an independent application. The composition supervisor starts its
registration owner before the existing children in one `rest_for_one`
tree. On owner restart its contribution is replaced and validated before
dependent children restart. Normal shutdown retains the platform's bounded
shutdown and logger restoration.

Runtime logging and alarm validation use the registered data, not provider
callbacks or the generated compatibility snapshot. Legacy catalogue accessors
retain their pre-start merged views through a deterministic snapshot generated
from both owners. On the non-Linux compatibility path both alarm contributions
are validated, but alarm management remains disabled.

## Consequences

The changed application and supervision layout requires a **rolling
restart**. The alarm store state is versioned and supports conversion from
the preceding shape. No durable configuration format, protocol behaviour or
operator-editable provider setting is introduced.
