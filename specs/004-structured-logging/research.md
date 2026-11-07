# F4 Design Research

**Status:** Approved design basis, 2026-11-06. Research is limited to the
current repository and pinned OTP contracts; no runtime changes implied.

## 1. Event pipeline and atomic schema migration

**Decision:** Keep the existing `opendsc_log_events` registry as the sole
event/field authority. `opendsc_log` continues accepting internal atom-keyed
flat context from the registry and callbacks, then the formatter emits only
the nested JSON contract. Update every test, operator doc, generated catalogue
and consumer in the same change; emit no legacy numeric `timestamp` and no
dual-format compatibility schema.

**Evidence:** Current flow is `opendsc_registry`/callbacks ->
`opendsc_log:emit/2` -> allowlisted `event/2` -> OTP Logger's configured
default handler -> `opendsc_json_formatter:format/2`. The current formatter
classifies OTP domains but emits flat fields and copies logger `meta.time` to
numeric `timestamp`. Existing log assertions in `opendsc_log_tests`,
`opendsc_registry_tests`, `opendsc_peer_SUITE`, `opendsc_routing_SUITE`,
`opendsc_compat_SUITE`, and documentation contracts are consumers to migrate.

**Alternative rejected:** Keeping aliases or both schemas would violate the
approved atomic migration and create ambiguous retention/consumer semantics.

## 2. Route availability event ownership

**Decision:** Track route usability transitions within the existing serialized
registry. Use the already-decoded `routes` from config and admitted peer
association facts from the same private ETS records. Emit one event when a
previously usable configured route becomes unavailable; reset the outage
dedupe state only when that configured next hop is usable again.

**Evidence:** `opendsc_registry:init/1` stores validated config; peer
associations carry configured peer ID, `admitted`, watchdog state, and
terminal-log status. `complete_terminal/2` emits peer-down once after terminal
joining; watchdog callbacks also update serialized state. F3 currently has
one configured peer per realm, so the first implementation tracks the
configured route peer, not F6's candidate table.

**Alternatives rejected:** Deriving reachability in the formatter or from
duplicate log observations would make event emission non-atomic and
non-deterministic. A second ETS table/cache would duplicate registry ownership.

## 3. Sensitivity and safe formatting

**Decision:** Classify every emitted/nested field in the registry. Common
identity/transport fields retain existing non-subscriber semantics; message
Session-Id is represented only by F3's lowercase SHA-256 hash. Apply
field-directed masking to subscriber identifiers and UE addresses, and
fail-closed suppression for authentication/profile data. Add a logger filter
as defense in depth; the formatter continues to serialize only the explicit
safe event schema, never an arbitrary OTP report term.

**Mask rules:** IMSI retains MCC+MNC and masks the subscriber portion; MSISDN
retains country code and masks the remainder; IPv4 retains two octets; IPv6
retains the first 48 bits and zeros/masks the remainder. For IMSI/MSISDN,
internal sensitivity metadata must provide the MNC/country-code prefix length
when the field is constructed; that metadata is never emitted. If required
metadata or a valid value is absent, suppress the field rather than guessing
and risk exposing subscriber digits.

**Evidence:** Project-plan section 9.10 specifies these exact partial masks.
Current production event allowlists do not include subscriber AVPs, and F3
does not decode message payloads. Tests therefore use synthetic tagged
sensitivity fixtures; no real user data is captured.

**Alternative rejected:** Generic substring redaction cannot reliably locate
subscriber or auth values in arbitrary terms. Serializing arbitrary logger
reports is rejected. No raw-data fallback is permitted.

## 4. Timestamp and OTP runtime reports

**Decision:** Convert OTP Logger `meta.time` (Unix system time, microseconds)
to six-digit UTC RFC 3339 `ts`. If missing or invalid, use the actual current
system time, never an invalid constant. OTP `sasl`/`os_mon`/generic reports
remain mapped to stable `runtime.*` event names and only approved safe
classification/context is serialized.

**Evidence:** Current formatter already identifies `[otp,sasl]` as
`runtime.sasl` and `[os_mon]` as `runtime.os_mon`; it discards all report
payload fields and serializes the classification rather than arbitrary terms.
OTP `calendar:system_time_to_rfc3339/2` accepts microsecond units, UTC offset
and six fractional digits.

**Alternative rejected:** Emitting numeric logger time is incompatible with
the project-plan event schema; including raw crash reports risks serializing
process state and secrets.

## 5. Retention and outputs

**Decision:** Keep the existing OTP Logger output and document that the host's
journald configuration owns retention/deletion. No local rotating file,
retention-duration setting, or application cleanup timer.

**Evidence:** The user explicitly selected journald-only retention. Project
plan section 9.10 says journald retention is documented; the older F4 prompt
mentions an optional rotating sink, which is superseded by this decision.

## 6. Governance and local tools

F3 is accepted locally at 20/20 tasks with compile/xref/Dialyzer passing,
EUnit 118/118, CT 119/119 and fresh combined coverage 89.52% (829/926).
F1 remains 57/58 with T051 explicitly waived; F2 remains 58/76, 18 open.
The user explicitly authorizes isolated F4 work while F2 remains open; no F2
requirement or gate is altered and no merge/release/hosted/Linux closure is
claimed.

`pix cache update` could not run because `pix` is unavailable in this
environment. No local `org/elixir/app-nf/openapi` convention files were found.
