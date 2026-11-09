# F3 design research

**Status:** Historical initial design research, 2026-11-06. The approved
public-call adapter amendment and implementation evidence are recorded in
[plan.md](plan.md) and [quickstart.md](quickstart.md).

## 1. Reuse OTP relay handling

**Decision:** `handle_request` returns `{relay, Opts}` only on the relay
application. Supply a request-local context through `extra`, without
`detach`. `pick_peer` selects a configured eligible local candidate;
`prepare_request` returns `{send, Packet}`; `handle_answer` returns its
first packet argument unchanged. Errors are handed back to OTP, whose
relay path creates 3002 and restores the incoming hop identifier.

**Evidence:** The [callback documentation](https://www.erlang.org/doc/apps/diameter/diameter_app.html#c:handle_request/3)
and [pinned OTP 29.1.2 source](https://github.com/erlang/otp/blob/OTP-29.1.2/lib/diameter/src/base/diameter_traffic.erl),
functions `request_cb`, `resend`, `send_A` and `is_loop`, were inspected.
`resend` appends the immediate sender's Origin-Host, allocates a hop id and
preserves the incoming header's other fields. `send_A` restores the
incoming hop id in the answer binary. `options.timeout` defaults to 5000 ms;
set that value explicitly for a reproducible F3 bound.

**Alternatives rejected:** Manually calling `diameter:call` and rebuilding
packets would duplicate correlation, timers and relay mutation already
owned by OTP. A second transaction table violates the intended state model.

The public documentation URL is rolling; pinned source is the version
authority. Read-only inspection is not an executable proof: callback
arity/extra propagation and actual wire behavior require targeted tests.

## 2. Loop checks and minimum relay validation

**Decision:** A small routing-envelope helper reads only required base AVPs
and uses existing case-insensitive identity comparison. Run protocol error
validation before loop detection; own loop before realm lookup; predictive
candidate exclusion before transmission. Never normalize payload bytes.

**Rationale:** [RFC 6733](https://www.rfc-editor.org/rfc/rfc6733.html)
sections 6.1.3 and 6.1.7 distinguish own-loop 3005 from exclusion of a
previously visited candidate (3002 when no alternate exists). Section
6.1.9 requires at least header/routing-AVP validation. OTP's pinned
`is_loop` compares raw identity bytes, so it alone is insufficient for
case-insensitive DiameterIdentity comparison. Keep OTP's own handling too;
the helper is an adapter, not a replacement FSM or codec.
RFC 6733 section 3 forbids relaying a request with P cleared; preserve
base-protocol handling and F1's local unsupported-request rejection.

**Alternatives rejected:** Checking a target's Route-Record presence as an
own loop would return the wrong result. Deferring minimum validation to
F12 would confuse relay-envelope integrity with application screening.
No application-specific mandatory AVP validation belongs in production.

## 3. Startup data and ownership

**Decision:** Decode the operational file once into peers, routes and safe
diagnostics. Retain `decode/1` and `read_peers/1` peer-only shapes by
delegating to an extended reader. Thread immutable routes through
application/supervisor/service startup into initial callback state.

**Rationale:** Current production startup is
`opendsc_app -> opendsc_config:read_peers -> opendsc_sup -> opendsc_service`.
`opendsc_registry` owns a private ETS table and existing associations.
Pass selected route/ingress context through request-local extras so
`pick_peer` needs no mutable callback state or new shared cache.
Use OTP's candidate lists as authoritative current usability, intersected
with configured/admitted peer association from a narrow registry API.

**Alternatives rejected:** Reading the file for every request, reading it
twice at startup, exposing private ETS, and adding persistent_term before
F10 all undermine the existing ownership model.

## 4. Application boundary

**Decision:** Preserve pure relay advertisement and generic opaque realm
routes. Use the actual request Application-Id for target eligibility.
S6a/S6d test coverage is not a new command/application authorization layer.

**Rationale:** The roadmap maps only `{realm, peer_id}`; F6 adds
application-keyed routes and F12 adds authorization/screening.
Destination-Host remains on the wire, but cannot select a direct peer in
F3. Locally addressed requests get 3002 because no local backend exists.

## 5. Standards and dictionary baseline

**Decision:** Propose TS 29.272 V19.6.0 (Release 19, 2026-10), using a
minimal test-only dictionary and a definition-by-definition provenance
matrix for every used command, AVP, grouped grammar, flags and enum.

**Verified source:** [ETSI directory](https://www.etsi.org/deliver/etsi_ts/129200_129299/129272/19.06.00_60/)
and [official PDF](https://www.etsi.org/deliver/etsi_ts/129200_129299/129272/19.06.00_60/ts_129272v190600p.pdf).
The downloaded PDF SHA-256 is
`f3b460c096ed2c7c91f4e878a4ce4c10163073532e208f48264d5b15b6667de2`.
Read clauses 7.1.8 (16777251, vendor 10415), 7.2.3/7.2.4 (ULR/ULA,
316), and 7.2.5/7.2.6 (AIR/AIA, 318) from its extracted text.
S6d fixtures use SGSN-appropriate RAT and requested authentication types.
Full dictionary verification remains implementation work.

**Existing artifact:** `dia/ts29272_s6.dia` is a broad, unversioned draft
with several inheritance dependencies. The current build does not wire it
into production. Do not silently assume it is verified Release 19, compile
all inherited dictionaries, or alter unrelated application drafts.
Generate a minimal test-only `opendsc_s6a` dictionary under the test profile,
matching the existing generated-module coverage exclusion.

## 6. Diagnostics and telemetry

**Decision:** User selected SHA-256 Session-Id hashing; raw values are not
passed to the logger. Network host/realm context is validated and bounded;
invalid/unavailable values are null. Events extend the existing registry,
allowlist, formatter and generated catalogue rather than bypassing them.

**Decision:** Add exactly pinned `telemetry` 1.4.2 during implementation,
not during this draft. [Hex release metadata](https://hex.pm/api/packages/telemetry/releases/1.4.2)
reports no runtime dependencies and outer checksum
`928f6495066506077862c0d1646609eed891a4326bee3126ba54b60af61febb1`.
Use `telemetry:execute/3` for the event in the relay contract.

**Rationale:** The roadmap explicitly requires telemetry from F3 for later
F17 consumers. OTP logger events alone are not telemetry. Extend the
actual manifest/lock/inventory chain and application startup dependency;
do not use an absent-module no-op fallback. Re-check advisory/inventory
status during implementation; package metadata is not an all-group audit.
Declare OTP `crypto` as an application dependency for SHA-256 rather than
relying on a previously started dependency or reimplementing the hash.

**Alternatives rejected:** Logging raw Session-Id conflicts with the user's
privacy decision; adding exporters or a general masking framework expands
into F4/F17. A payload-bearing telemetry event breaks future label privacy.

## 7. Governance and readiness

**Decision:** This package ends at Phase 1 design. No tasks, implementation,
dependency restore, commit or PR. F2's recorded sequencing exception is
retained; acceptance/main-integration gates remain open.

**Rationale:** The user explicitly requested approval first. No constitutional
amendment is proposed: the roadmap already schedules full F6 precedence
later; this draft documents that intentional staged limitation.
`pix` is unavailable on PATH and no pix tool is exposed here. No cache
update or external authoritative custom context is claimed.
