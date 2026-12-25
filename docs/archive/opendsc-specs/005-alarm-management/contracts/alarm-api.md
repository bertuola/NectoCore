# Alarm API and transition contract

The following in-node contract is an approved engineering refinement of the
behavior; it is not an external management API.

- Identity is `{AlarmType, ManagedObject}`. Peer objects use a configured peer
  ID, realms use their configured canonical realm, memory uses the local node,
  and disk uses its os_mon mount identity. Do not construct peer objects from
  untrusted inbound claims.
- SASL identities `{opendsc_alarm, Type, Object}` are reserved exclusively
  for F5. Other producers must not set or clear them. Collision or namespace
  violation must be detected and diagnosed, not silently adopted. Reservation
  does not prevent arbitrary BEAM processes from violating the boundary:
  a concurrent same-identity entry is not guaranteed preservation through
  OTP's non-atomic clear. Unrelated identities must remain intact.
- `AlarmType` is one of `peer_down`, `realm_unreachable`,
  `capabilities_exchange_failed`, `duplicate_peer_connection`,
  `memory_high`, or `disk_almost_full`. Managed objects are `{peer, Id}`,
  `{realm, Realm}`, `{node, Node}`, and `{disk, Mount}` respectively. Peer
  and realm identifiers are nonempty configured binaries; `Node` is the
  local Erlang node atom; `Mount` is a nonempty UTF-8 binary of at most 4096
  bytes from local os_mon. Severity is `critical`, `major`, `minor` or
  `warning`; allowed severities are checked against the type definition.
- `raise(Type, Object, Severity, Details)` validates the type, object,
  severity and allowlisted details. It returns `ok` or an explicit error and
  sends one standard SASL marker set for a new occurrence. Later changes are
  conveyed via an OpenDSC-specific `gen_event` notification; identical repeated
  state is not a transition. The supervised store, not the marker or
  `alarm_handler:get_alarms/0`, owns current severity and details.
- `clear(Type, Object)` returns `ok` or an explicit error and sends a SASL clear
  notification. An alarm's occurrence ends on a real clear. An active memory
  or disk alarm cannot be cleared through this API without verified recovery
  evidence: the request returns `{error, measurement_required}` and the
  condition remains active. Environmental recovery is performed by the
  supervised sampler after valid lower-threshold evidence.
- `active()` returns the active alarm records; `history(N)` returns at most N
  newest transitions in chronological order, where `N` is an integer from
  zero to the configured history limit inclusive. Reject other values with
  `{error, invalid_limit}`. This remains the in-memory window (default 1,000);
  the independently configured persistent history limit defaults to 100,000
  and cannot be smaller than the in-memory limit. Startup loads only the
  newest in-memory window. History survives node/system restart; active
  records and acknowledgements are not restored from it. Its file path must be
  explicitly configured, absolute and outside the release, in a private
  writable directory. The operator must ensure no other same-UID process mutates
  that directory and privileged mount topology stays fixed while running;
  these are not guarantees OTP can enforce. Linux mountinfo validation rejects
  release bind aliases and ambiguous topology. Durable records retain acknowledgement transition
  events and managed-object identity, but omit `operator` and `acknowledged`.
  Persisted-query records and records reloaded into `history(N)` omit these
  fields rather than inventing values. In-memory records created in the
  running node retain their existing fields. Historical records never restore
  live active or acknowledgement state. Persistent history is supported on
  Linux only. Windows application startup explicitly disables all F5
  functionality with a diagnostic; no F5 handlers, timers or environmental
  policy are installed, and there is no volatile-only fallback.
- Live node objects use `{node, NodeAtom}`; persistent query records and
  reloaded records use `{node, NodeNameBinary}` and preserve the original
  historical name. History filters accept either form and compare the node
  name. Never create atoms from stored node names or substitute the current
  node for a historical name.
- If persistent writes fail after startup, live alarm transitions and
  structured logging continue. Diagnose that history is not durable, use
  a pending queue bounded by the in-memory history limit, retry and diagnose
  oldest-first evictions as history gaps. Persist a gap marker upon recovery
  before subsequent transitions; pending records and gap markers can be lost
  on a crash during the outage. On the healthy path synchronize the transition
  to the history file before emitting the corresponding structured log.
- On recovery, replay retained transition events with stable IDs, bounded
  streaming and an explicit replay indication. Delivery is at least once, so
  consumers may see duplicates with the same ID. New transitions receive
  their ID before a possible non-durable log and retain it across persistence
  and replay. Legacy records without IDs derive one from their storage
  incarnation and sequence; historical events logged before IDs existed
  cannot be deduplicated against their replay. A replay has no operator and
  represents omitted acknowledgement state as unavailable, not guessed.
  Records not persisted or evicted before replay are not recoverable.
  Replay uses the F4 normalization, safety filter and JSON formatter and
  synchronously writes to its standard-output device, retrying failures.
  A successful write acknowledges OTP standard output, not journald receipt
  or durable journal retention. A writer restart or retention compaction can
  replay records again; an evicted snapshot is closed before replacement.
- `history_query(Options)` queries retained **persistent** transitions. It
  returns `{ok, #{items := Records, next_cursor := CursorOrUndefined,
  history_incomplete := Boolean, gaps := Gaps, gaps_truncated := Boolean}}`
  or an explicit error. `Options` is a map with required `from`, `until` and `limit`,
  optional `filters` and optional `cursor`. Times are nonnegative Unix
  microseconds UTC, with `from` inclusive and `until` exclusive; `from` must
  be less than `until`. The transition time is the resulting record's
  `last_changed`. `limit` is an integer from 1 through 1,000. Unknown options
  or invalid values return `{error, invalid_query}`.
- `filters` is a map containing any of `type`, `object`, `severity`,
  `event_type` or `transition`; all supplied fields are exact matches and
  combined with AND. Types, severities, event types and transition kinds must
  be known F5 values. Objects use the alarm object shapes above; historic
  identities need not be present in current configuration. Reject unknown
  filters or malformed values with `{error, invalid_query}`.
- Results are ordered by monotonically assigned transition sequence, not
  wall-clock time, so clock corrections and equal timestamps cannot reorder
  pages. A cursor is opaque, bound to the query's filters and time range, and
  resumes strictly after the last emitted sequence. `undefined` means there is
  no further matching retained record. Changing filters or the range while
  using a cursor returns `{error, invalid_query}`. If retention evicts past
  the cursor, return `{error, history_evicted}` rather than silently presenting
  a complete page. Invalid or foreign cursors return `{error, invalid_query}`.
- Queries use bounded memory independently of the disk history capacity.
  While history storage is inaccessible, damaged or degraded by an unresolved
  write failure, `history_query/1` returns `{error, history_unavailable}`;
  it does not silently combine partial disk and volatile results. `history(N)`
  continues to return the current in-memory window. Normal oldest-first
  retention is not a storage failure; a new query without a cursor starts at
  the oldest currently retained matching transition.
- After recovery from an outage, each page reports `history_incomplete = true`
  while any retained gap exists, even if a time or field filter matches no
  records: missing transitions have unknown timestamps and fields. `gaps`
  contains up to 1,000 retained inclusive `{FromSequence, UntilSequence}`
  ranges in ascending sequence order, and `gaps_truncated` is true if further
  retained ranges exist. These metadata describe the retained history as a
  whole, not only the page or filter. They are read from current retained
  storage on each page; neither flag implies an outage gap survived a crash
  before it was persisted. Coalesce adjacent gaps, discard gaps before the
  oldest retained transition on compaction, and clear the incomplete flag
  only once no retained gaps remain. If compaction retains no transitions,
  discard gap metadata while preserving the sequence checkpoint.
- History queries are in-node only and may expose configured identities and
  raw disk mounts to callers. Protect the file and query access using
  repository security conventions; do not emit raw disk mounts
  in diagnostics or relax journald masking. The existing bounded `reason`
  detail is the only optional detail stored; arbitrary free text, subscriber
  data, raw Session-Id, secrets and payloads are prohibited.
- `ack(Key, Operator)` acknowledges only an active key and returns `ok` or an
  explicit error. Operator is a nonempty UTF-8 binary of at most 128 bytes,
  without control characters. Repeat acknowledgement preserves the first
  operator and creates no transition. A cleared or unknown key is an error.
- Invalid alarm/type/object/severity/details returns `{error, invalid_alarm}`;
  unavailable manager or handler returns an explicit availability error.
  Invalid operator returns `{error, invalid_operator}`; unknown or cleared
  acknowledgement key returns `{error, not_found}`. A successful raise/clear
  means accepted for processing, not that an asynchronous transition is
  already visible to an immediate query.
- A new occurrence starts unacknowledged. Escalation resets acknowledgement;
  other changes retain it. Every real raise, change, clear or acknowledgement
  adds one bounded history record and one matching structured log event.

The proposed events are `alarm.raised`, `alarm.changed`, `alarm.cleared` and
`alarm.acknowledged`. Each carries the registered alarm type, managed object,
severity, event type, probable cause and acknowledgement state. The operator is retained
in the live in-node alarm record and its current-process history but omitted from durable
history and logs because arbitrary
operator identifiers can contain sensitive data. Values are bounded and allowlisted; no raw
Diameter payload, subscriber data, secrets or Session-Id enters these events.
Preserve the F4 nested envelope, UTC RFC3339 microsecond timestamp and field
sensitivity metadata. The registered `details` fields are `alarm_type`,
`alarm_object_kind`, `alarm_object_id`, `alarm_severity`, `alarm_event_type`,
`alarm_probable_cause` and `alarm_acknowledged`. Object IDs are configured peer
IDs or canonical configured realms, local node identity, or a SHA-256 hash of
the disk mount identifier. Operator IDs and unvalidated descriptions are never
logged. All fields must be registered with a documented sensitivity class.
