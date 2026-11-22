# ADR 0022: F26 DOIC state and dictionary boundary

Status: Proposed for F26 implementation.

## Context

F26 implements RFC 7683 loss abatement and the RFC 8581 Peer-Report
extension. OTP 29.1.2 provides the RFC 7683 dictionary but does not define
the two RFC 8581 AVPs `OC-Peer-Algo` and `SourceID`. Overload state must
affect live route selection, while RFC 7683 requires reporting sequence
numbers to remain greater than prior active reports across a reporter
restart. Active overload conditions must not be restored after restart.

## Decision

- Configure the OTP Diameter service with the bundled
  `diameter_gen_doic_rfc7683` and a generated supplemental dictionary
  containing only the missing RFC 8581 AVPs. Do not duplicate the bundled
  definitions or add a custom codec.
- Keep received and local active OCS and transient 100%-expiry recovery
  state in versioned private ETS owned by `opendsc_registry`. Recovery ramps
  matching traffic from 1% to 100% over 30 seconds without keeping the
  expired report active (RFC 7683 §5.2.2). Use the existing synchronous
  registry boundary; do not add a supervised state owner or expose ETS.
- Keep the local reporting OCS common per Application-ID, report type and
  algorithm. Keep recipient capability transaction-local and include a
  report only in eligible answers. An unchanged-sequence retransmission does
  not extend validity; a refresh uses a higher durably committed sequence
  (RFC 7683 sections 5.2.1.3, 5.2.1.4 and 7.5). Retain zero-validity OCS
  long enough for all earlier advertised reports to expire, and send
  withdrawals in every eligible answer during that period.
- Persist only the local reporting sequence high-water marks in a
  versioned, atomically replaced file under the protected configuration
  state directory. Serialize allocation through the registry and commit a
  changed sequence before emitting its OLR. A persistence error is visible
  and prevents emission; it never resets the sequence. Missing ledger state
  requires explicit authorized, audited provisioning backed by verified
  fresh-install or trustworthy non-regressing recovery evidence; absence
  alone is not proof.
- Discard active OCS on restart. Retain received inactive sequence
  tombstones only for the lifetime of the reporting peer association, so
  stale messages cannot reactivate an ended condition while connected.
  Reconstruct only inactive local withdrawals from ledger keys for 86,400
  seconds from restart, committing a higher sequence before emission.
- Read local capacity thresholds as validated cold bootstrap settings.
  An unset capacity reference disables new active reports, not retained or
  reconstructed withdrawals to supporting peers, and never caps or rejects
  requests.
- Detect missing, invalid and valid-but-stale ledgers using independent
  non-regression evidence from a separately operated online authority at
  startup and restore. Reserve at that authority before publishing the local
  ledger and emitting a report. A required sequence increment at
  the Unsigned64 maximum fails visibly without wrap or reuse and stops
  Diameter application admission until safe resolution and revalidation,
  while preserving bounded DPR/DPA shutdown for connected peers.

The feature's upgrade class is a rolling restart because it adds a durable
format and versioned registry state. The implementation must provide
`code_change/3` conversion for registry state and ETS records, validate the
ledger before the Diameter service starts, and test restart and rollback
behavior. Audited provisioning requires a not-ready startup path that keeps
management and audit available without admitting Diameter traffic. The
current service-before-audit order does not provide that path. The selected
authority and gate are design decisions, not existing implementations; a
compliant authority, verified fencing and startup integration remain blockers. The
planned operator entry point is the authenticated, authorized, audited
`POST /v1/doic/sequence-ledger/provision` management operation. The core
obtains evidence from the configured authority, not the caller.

## Consequences

This design reuses OTP Diameter, the existing registry, lifecycle count,
configuration authority and event/alarm owners. It adds one production
dictionary source and a small durable sequence artifact, but no custom codec
or newly selected package dependency. It also requires a separately operated
rollback-resistant authority with exclusive identity history and verified
writer fencing. Startup/management integration must be changed. Planning and implementation
details are in
[F26 plan](../../specs/026-doic-overload-control/plan.md),
[research](../../specs/026-doic-overload-control/research.md), and
[data model](../../specs/026-doic-overload-control/data-model.md).

## Alternatives considered

- **Redefine RFC 7683 AVPs or handle raw AVPs manually:** rejected because
  this duplicates OTP definitions or creates a custom codec boundary.
- **Persist active OCS:** rejected because stale routing exclusions must not
  survive node restart.
- **Keep all DOIC state transient:** rejected because sequence reuse after a
  reporter reboot can cause peers to ignore a new overload condition.
- **Add a new DOIC process and ETS owner:** rejected because the registry
  already owns peer-related transient state and serializes access.
