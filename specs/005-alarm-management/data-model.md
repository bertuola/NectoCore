# Alarm data model

An active alarm has type, managed object, event type, severity, probable cause,
specific problem, UTC first-raised and last-changed times, optional cleared
time, acknowledgement flag and optional operator. The key is type and managed
object; a clear ends the occurrence and the next raise begins a new one.
Transitions record the resulting state in a bounded oldest-first-evicted
history, with ordering serialized by the state owner.

Transition history is durable across node and system restarts, with separate
in-memory and on-disk oldest-first capacities (defaults 1,000 and 100,000).
The disk capacity is at least the memory capacity. On load, retain at most
the newest memory-capacity records without reading unbounded data into memory.
The versioned persistent representation must not restore active alarms or
acknowledgements; after node or state-owner restart, reconstruct live
conditions according to the grace and debounce policy. History uses a required
operator-configured absolute file path outside the release and a private
writable parent directory. A versioned, integrity-checked, length-bounded
stream contains records and explicit gaps, not executable untrusted Erlang
terms. Corrupt, truncated or unreadable input is
diagnosed without crashing startup or silently overwriting the damaged data.
The operator must prevent other same-UID processes from mutating the history
directory and keep privileged mount topology fixed while OpenDSC runs; OTP
does not enforce these conditions. Validate Linux mountinfo to reject bind
aliases into the release and fail closed on ambiguous topology.
Durable private storage is supported on Linux only; on Windows the application
starts with all F5 functionality explicitly disabled and emits a diagnostic.
No F5 handlers, timers or environmental policy are installed, and volatile
state is not presented as durable.
Each retained transition also needs a stable monotonic sequence for
deterministic, bounded-memory filtered pagination even when wall-clock time
changes. Query ranges use the record's UTC `last_changed` time with an
inclusive start and exclusive end. Durable records retain acknowledgement
transition events and identifiable managed objects, but omit operator identity
and acknowledgement state. Reloaded records and persistent query results omit
those fields rather than inventing values. Live acknowledgement state is
separate and is never restored from history.
Persisted and reloaded node objects contain the original node name as a
binary, not a newly created atom; live node objects continue using atoms.
History filtering accepts either representation.
Use a private same-directory temporary file, file sync, atomic rename and
directory sync for compaction. Before logging a healthy transition, persist
and sync it; if that fails, continue live transitions and logging with a
diagnostic and bounded pending state. Record an explicit gap on recovery if
pending entries were evicted, and do not claim a pending gap survives a crash.
Give every new transition an opaque random 128-bit identifier before it can
be logged or queued, persist that identifier with the privacy-projected
record, and include it in both original and replayed structured events.
Records written before identifiers existed remain readable; derive a stable
legacy identifier from their file incarnation and sequence. New records use a
versioned record schema, while the existing file framing remains supported.
Replay retained records after owner or node restart with bounded streaming
and explicit diagnostics on failure. Replay can produce duplicate events;
records lost before persistence or evicted before replay cannot be recovered.
Replayed events must not invent the omitted acknowledgement state or disclose
operator identities.
An output acknowledgement means the replay line was synchronously written to
OTP's standard-output device, not that journald durably retained it. Output
failures retain the current record for retry; replay uses the same F4
normalization, safety filter and JSON formatter and requires the F4
standard-output destination.
Each persistent-query page reports whether any gap remains in retained history
independently of filters, along with up to 1,000 ascending inclusive missing
sequence ranges and an explicit truncation flag. Coalesce adjacent gaps;
compaction removes gaps preceding the oldest retained transition, or all gaps
when no transitions remain, while preserving the sequence checkpoint.

Peer/realm availability and pending debounce deadlines use monotonic elapsed
time; wall-clock UTC is only for records and logs. A configured peer or realm
starts unavailable and enters the normal grace/debounce state machine.
Duplicate quiet intervals restart on each rejection. Timers must reject stale
generation messages when state changes.

Environmental clear decisions require an actual valid measurement, not an
os_mon clear event or its dummy data. Do not claim a cached sample is fresh
without an explicit freshness strategy. Retain the active alarm and report a
safe operational diagnostic if a measurement is unavailable.

The default SASL handler retains one OpenDSC marker per occurrence; subsequent
updates use OpenDSC-specific `gen_event` notifications. The marker is not the
authoritative current severity or details. The forwarding handler sends events to a separately supervised state owner,
which remains alive during an ordinary manager restart. That owner retains
active records, acknowledgement, transition history, timers and ordering.
An independent monitor detects a missing/replaced handler or SASL event
manager and surfaces an integration error before reinstalling the handler and
reconciling configured peer/realm and measurable environmental conditions.
Unobservable transient conditions during a SASL event-manager outage cannot
be reconstructed; report this limitation rather than claiming lossless replay.
