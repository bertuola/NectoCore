# Feature Specification: F5 Alarm Management

**Branch**: `main` | **Created**: 2026-11-07 | **Status**: Approved proposal; local Linux acceptance complete (T025 passed); production-deployment, hosted and release acceptance remain open

**Input**: Approved F5 alarm-management proposal and user clarification.

## Clarifications

### Session 2026-11-12

- Linux is the only supported deployment target. Windows deployment and
  acceptance are no longer required. Earlier secondary-platform decisions
  below are historical; existing Windows F5 disablement and diagnostics are
  retained without changing runtime behavior. Linux persistence, privacy,
  service/reboot, fault and release acceptance remain required. See the
  [platform policy](../../docs/installation.md#supported-platform-policy).

### Session 2026-11-07

- Duplicate connection severity is minor; clear after a configurable quiet
  interval restarted by each rejection, default five minutes.
- Attribute capabilities failures only to an unambiguously identified
  configured peer; include timeout, rejected exchange and no common application.
- Startup grace is 60 seconds by default for all peer and realm alarms;
  continuous downtime counts during grace. Raise and stable-up clear debounce
  both default to 30 seconds.
- In-memory history defaults to 1,000 transitions; separately configurable
  persistent history defaults to 100,000 transitions. Both evict oldest first,
  and the persistent limit must not be smaller than the in-memory limit.
  Repeat acknowledgement is idempotent and escalation resets acknowledgement.
- Persist transition history across node, server and system restarts, but not
  active alarms or acknowledgements. Rebuild active conditions from live peer,
  realm and os_mon checks after restart using startup grace and debounce.
  Retain acknowledgement and history across a manager restart while the node
  remains running. Track disk alarms per mount.
- Require the operator to configure an absolute history-file path outside the
  release and provision a private writable parent directory. No implicit
  release-local or volatile-only fallback is permitted.
- If storage becomes unwritable after startup, continue live alarm transitions
  and structured logs while explicitly diagnosing non-durable history. Bound
  pending writes, retry recovery and report gaps; transitions during an
  outage are not guaranteed to survive restart.
- After a crash, replay recovered transition logs using stable transition IDs.
  Delivery is at least once: duplicates can occur and consumers can deduplicate
  by ID. This does not recover transitions that never reached persistent
  history, and replay must not restore acknowledgement state or reveal
  operator identities.
- Provide filtered, time-range queries over persistent history in the in-node
  API, with bounded pagination; retain the existing `history(N)` memory-window
  API. No new remote management interface is included.
- Omit operator identity and acknowledgement state from durable history and
  persistent query results; retain acknowledgement transition events and
  identifiable managed objects. Never invent omitted values after reload,
  restore live acknowledgement state from history, or expose the operator or
  raw mount path in transition logs.
- Support durable, private history on Linux, including WSL, only. Reject
  unsupported Windows persistence explicitly; Windows isolated tests do not
  establish equivalent durability or private file access.
- Historical proposal wording (2026-11-07; superseded by the 2026-11-12
  Linux-only deployment policy): Linux was the primary application target and
  Windows a supported secondary target. Current policy disables all F5 alarm
  management on Windows and emits a clear diagnostic while allowing normal
  application startup. Do not install F5 handlers, timers or environmental
  policy, or silently substitute volatile history.
- Preserve historical node names as binaries in persistent query and
  reloaded records; retain atom node names for live alarms. History filters
  accept both without creating atoms from stored names.
- Keep OTP's configurable raise thresholds and use lower configurable clear
  thresholds, default 60% memory and 70% disk. Never infer clear from missing
  or invalid measurements.
- Keep the OTP default SASL handler and use one standard set and clear marker
  per OpenDSC alarm occurrence. Later severity or details updates use an
  OpenDSC-specific `gen_event` notification and authoritative supervised state,
  not repeated standard sets or updates to the SASL marker.
- Reserve `{opendsc_alarm, Type, Object}` exclusively for F5; other
  application producers must not set or clear identities in this namespace.
  Namespace violations must be detected and diagnosed. A concurrently injected
  same-identity alarm violates the contract and cannot be guaranteed
  preservation across OTP's non-atomic clear; unrelated identities remain
  protected.
- Check that the default SASL handler is present every 1,000 ms while the
  adapter is responsive. If it is missing, emit an explicit diagnostic that
  unrelated SASL state discarded by its removal cannot be recovered, reinstall
  it without replacing other handlers, and serialize reconciliation of F5's
  own markers. A removal and external reinstallation entirely between checks
  cannot be detected by this polling mechanism.

## User Scenarios & Testing

### User Story 1 - Observe sustained outages (Priority: P1)

Operators identify sustained configured peer and realm outages and distinguish
them from short flaps. Given a configured peer and route, stopping the peer
beyond debounce creates one major peer alarm and one critical realm alarm;
stable recovery clears both. No peer or realm alarm appears during startup
grace, and elapsed continuous downtime counts towards debounce during grace.

### User Story 2 - Manage alarm conditions (Priority: P1)

Operators inspect active conditions, acknowledge them without clearing, and
review bounded history. Repeated raises update the same identity; repeated
acknowledgement is idempotent; severity escalation resets acknowledgement.
Manager restart retains acknowledgements and history while the node stays up.
History also survives node and system restart; active alarms are rebuilt from
current conditions and begin unacknowledged, rather than being restored.

### User Story 3 - Diagnose admission and resource issues (Priority: P1)

A duplicate inbound connection produces a minor alarm without changing F1
rejection behavior; it clears after a quiet interval restarted by each
rejection. Capabilities failures create major alarms only for unambiguously
identified configured peers; success clears them. os_mon memory and per-disk
conditions produce and clear major alarms.

### Edge Cases

Flaps, duplicate observations, startup outages, unknown peer identities,
repeated acknowledgements, clear/re-raise, manager and handler restart, timer
races, multiple disk alarms and bounded history require explicit tests.

### Acceptance Scenarios

| ID | Scenario | Requirements |
| --- | --- | --- |
| AS-01 | Stop an established test HSS for longer than debounce: one peer-down and one realm-unreachable alarm become active. Reconnect and verify both clear only after stable-up debounce. | FR-001, FR-002, FR-006 |
| AS-02 | Flap faster than raise debounce: no outage alarm. During grace no peer/realm alarm is active; a continuing outage becomes active at grace expiry if debounce has already elapsed. | FR-006 |
| AS-03 | Repeat a raise; escalate severity; acknowledge twice; clear and raise again. Verify one active key, reset acknowledgement on escalation, idempotent acknowledgement and a new occurrence after clear. | FR-002-FR-005 |
| AS-04 | Reject repeated duplicate inbound connections while preserving the original; quiet-time expiry clears the minor alarm and each new rejection restarts that timer. | FR-007, FR-011 |
| AS-05 | Feed memory and two disk set/clear events through SASL; check major environmental severity, distinct disk identities and approved clearing semantics. | FR-001, FR-009 |
| AS-06 | Cause an identifiable capabilities timeout or rejection, then a successful exchange; verify raise and clear. Unattributable failures do not create peer alarms. | FR-008 |
| AS-07 | Restart the manager and verify active conditions, acknowledgement, history and live updates survive. Restart the node or system and verify bounded transition history survives, active alarms and acknowledgements are not restored, and live conditions are rebuilt under grace/debounce. | FR-001-FR-003 |
| AS-08 | Verify emitted transitions, generated catalogue, bounded oldest-first history eviction, schema, timestamp and privacy, plus unchanged F1/F3/F4 behavior. | FR-010-FR-012 |

## Requirements

### Functional Requirements

- **FR-001**: Route node and os_mon alarm notifications through SASL
  `alarm_handler` to a supervised manager. Keep unrelated SASL alarm state
  intact during F5 operations; OTP discards the default handler's unrelated
  entries when an external actor removes it, and F5 cannot reconstruct them.
  Emit one standard OpenDSC marker set and clear per occurrence;
  subsequent updates are OpenDSC-specific events. SASL's marker is not the
  authoritative severity or details.
- **FR-002**: Identify each alarm by type and managed object; retain event
  type, perceived severity, probable cause, specific problem, first-raised,
  last-changed, cleared timestamps, acknowledgement and operator.
- **FR-003**: Keep live active conditions and live acknowledgements in memory only.
  Persist transition history across node, server and system restarts in an
  OTP-only versioned store, excluding operator identity and acknowledgement
  state but retaining acknowledgement events. Independently bound in-memory and persistent
  history, defaulting to 1,000 and 100,000 entries respectively; reject a
  persistent limit below the in-memory limit and evict oldest entries first.
  Load at most the newest in-memory limit without unbounded memory use.
  Preserve active state, acknowledgements and history across manager restarts
  while the state owner lives; after state-owner restart reload durable history
  and reconcile current conditions. Detect corrupt, truncated or unreadable
  history, emit a safe diagnostic and continue startup without treating it as
  valid or overwriting it silently. Require an explicitly configured absolute
  path outside the release in an operator-provisioned private writable
  directory; do not silently fall back to volatile history. Durability ordering,
  failure recovery, schema and permissions must be specified and tested
  before implementation. Durable persistence is supported only on Linux;
  unsupported platforms must report the limitation explicitly. The operator
  must ensure that no other process with OpenDSC's OS identity mutates the
  private history directory and that privileged mount topology stays fixed
  while OpenDSC runs. These are operator-enforced preconditions, not
  guarantees established by OTP. Detect release bind aliases using Linux
  mountinfo and fail closed on ambiguous or unavailable topology.
- **FR-004**: A repeated raise updates an active alarm instead of duplicating
  it; escalation resets acknowledgement; acknowledgement never clears.
  Repeated acknowledgement is an idempotent success, preserving its operator.
- **FR-005**: Provide in-node Erlang API for raise, clear, active, history and
  acknowledgement with explicit validation and errors. Provide a bounded,
  paginated persistent-history query with exact field filters and a UTC time
  range, including explicit errors for invalid input, unavailable storage and
  cursors invalidated by retention. After outage recovery, every page must
  report retained gaps and an incompleteness indicator regardless of filters;
  cap gap metadata and explicitly flag truncation without hiding incomplete
  history. Expire gaps with oldest-first retention. Keep `history(N)`
  compatible.
- **FR-006**: Raise major peer-down and critical realm-unreachable alarms
  after a configurable continuous-down debounce; clear after configurable
  stable-up debounce. Suppress every peer-scoped and realm alarm during
  startup grace; reconcile continuing conditions at expiry.
- **FR-007**: Raise a minor duplicate-connection alarm for the configured
  inbound peer when F1 rejects a second connection. Clear after a configurable
  quiet interval restarted by every rejection; preserve the first connection.
- **FR-008**: Raise major capabilities failure for a configured peer only when
  attribution is unambiguous, for rejected exchange, no common application
  or timeout. Clear on successful exchange; otherwise log unattributed events.
- **FR-009**: Map os_mon memory and separate disk conditions to major
  environmental alarms; retain pinned OTP raise defaults with
  release-configuration overrides. Require a valid measurement at or below
  configurable clear thresholds (default 0.60 memory, 0.70 disk), strictly
  below the respective effective raise threshold. Native clear alone is not
  evidence of recovery. Linux disk sampling requires GNU coreutils `timeout`
  and `head`, `/bin/sh`, util-linux `flock`, and a usable systemd user manager
  with cgroup v2; retain one permanent private sampler lock file in the
  history directory. Operators must preserve its inode and the directory
  across restarts and verify that no prior sampler remains before moving the
  directory or replacing the lock file. This is an operator-enforced
  precondition, not an OTP guarantee. Use an independently supervised systemd
  user service with cgroup v2, `KillMode=control-group`,
  `Restart=on-failure` and `TimeoutStopSec=250ms`; reject other unit settings.
  The authenticated local request carries its issue time and deadline; reject
  expired or future-dated requests before running a disk command. Never
  overlap owned disk commands, and do not promise bounded termination for an
  uninterruptible kernel wait.
- **FR-010**: Emit structured raised, changed, cleared and acknowledged events
  for actual transitions, and replay recovered retained transitions after an
  owner or node restart with stable IDs. Duplicate events may occur after a
  crash. Replay is bounded and does not invent omitted acknowledgement state.
  Generate an alarm catalogue from code definitions,
  with conditions, severity, meaning and operator action.
- **FR-011**: Preserve F1/F3 behavior and F4 nested schema, UTC microsecond
  timestamps, journald-only destination and SHA-256 Session-Id handling. Do
  not log secrets, raw Session-Id or application payloads.
- **FR-012**: Configure startup grace (default 60000 ms), raise debounce
  (30000 ms), clear debounce (30000 ms), duplicate quiet interval (300000 ms),
  in-memory history capacity (1000), persistent history capacity (100000) and
  persistent history location; reject invalid bootstrap values, including a
  persistent capacity smaller than the in-memory capacity. Document types,
  ranges, owner and cold change class in the configuration reference.
- **FR-013**: If a measurement is unavailable, invalid or lacks the affected
  disk, retain the environmental alarm and emit a safe operational diagnostic;
  retry rather than infer recovery. Keep the state owner alive during a manager
  restart; detect and report handler loss, reinstall it and reconcile current
  peer, realm and measurable environmental conditions.
- **FR-014**: Cancel or invalidate stale timers after every condition change,
  and evaluate elapsed durations with monotonic time. A handler/event-manager
  outage may lose transient conditions that cannot be reconstructed; surface
  the outage and do not claim lossless replay.
- **FR-015**: Linux is the only supported deployment target and retains the
  required persistent-history contract. Existing Windows compatibility
  behavior disables F5 with a diagnostic, without handlers, timers,
  environmental policy or claims of durable history. Preserve that behavior;
  Windows deployment acceptance is not required.

### Key Entities

An alarm is an active condition keyed by type and managed object; a transition
records a change to that condition. Managed peer and realm identities come
from configuration; disk identity comes from local os_mon state.

## Success Criteria

- **SC-001**: All eight acceptance scenarios above pass,
  including outage/recovery, flapping, grace, acknowledgement and os_mon.
- **SC-002**: Duplicate observations create at most one active alarm per key;
  history retains no more than its configured number of transitions.
- **SC-003**: Every actual alarm transition has a corresponding structured
  event and an up-to-date code-generated catalogue definition.
- **SC-004**: Existing peer, routing and structured logging tests remain green;
  combined handwritten core coverage meets the 80% floor.

## Assumptions

The in-node API is not a remote management interface. F1 T051, F2, Linux,
hosted and release gates are not closed by this feature. Exact OTP notification,
threshold and restart behaviors require verification before implementation.
