# Implementation Plan: F1 - Peer Connectivity

**Branch**: `master` | **Date**: 2026-11-01 | **Spec**: [spec.md](spec.md)

**Input**: [Refined increment](../../docs/increments/F1.md), clarified specification,
and user-approved socket delegation and bounded retry-log timing.

**Status**: Implementation and local acceptance complete; T051 explicitly skipped by
the user on 2026-11-01, not passed. Measured evidence and the waiver are tracked in
[quickstart](quickstart.md#local-implementation-evidence) and [tasks](tasks.md).
The original planning branch was `master`; the setup resolver's feature identifier is
`001-peer-connectivity`. No branch was created or switched.
Source inspection verifies design feasibility, not implemented behaviour. Compatibility
and acceptance tests below must pass before implementation is considered done.
Current evidence is 41 EUnit tests, 99 CT cases and 91% combined coverage.
Startup completes old owned Diameter service stop/removal after crashes or bounded cleanup;
successful teardown joins physical monitors and the subscribed service-stop boundary.
The 22-case pinned compatibility suite and 77-case production acceptance matrix pass.
Convergence closes observed-endpoint precedence, individual silent-watchdog timing
and mixed-direction public/direct default/6000ms shutdown coverage; the rebuilt
bundled IPv4/IPv6 endpoint/CER/CEA/DPR/DPA smoke also passes.
Accepted/recovering records retain context through required terminal subscription
joins, then bounded eviction; reordered observations are deduplicated per generation.
TCP termination fences late disconnect observations before outgoing timeout classification.
Diameter monitors its owning OpenDSC service process through the documented option.
Shell startup is verified by the user's real-terminal transcript; the
[2026-11-06 supplied capture](quickstart.md#user-supplied-interactive-handshake-2026-11-06)
also verifies Windows interactive inbound loopback CER/CEA with result 2001.
Interactive graceful stop/DPR, socket cleanup/restart, shared dependency retention
and missing/mixed-invalid/malformed peer-file checks remain unverified and waived.
T051 remains skipped, not passed; Linux deployment acceptance is still pending.
The non-console Windows runner limitation persists, and the rebuilt bundled-runtime
matrix passes independently.

## Summary

One Erlang OTP application reuses `diameter` and `diameter_tcp` for sockets, framing,
capabilities exchange, watchdog, retransmission and shutdown. A small transport-start
decorator associates each peer FSM with its TCP process. A user-approved socket adapter
delegates to `gen_tcp`/`inet` and records actual endpoints before returning a connected
socket. An independently supervised registry joins those observations before admission.

Disable OTP duplicate restriction and enforce the feature's atomic reject-new policy
in the capabilities callback. Return 3010 for identity/source rejection and `discard`
for duplicates. Valid application requests return 3002 without forwarding; mandatory
protocol validation errors retain their RFC result. Both relay and RFC 6733 base
applications use documented `{request_errors,callback}`. Explicit reply packets
prevent OTP's relay-only 3001 reset and preserve raw Proxy-Info envelopes where needed.
Public subscription and transport message callbacks plus successful socket-operation
observations provide lifecycle events without packet payload retention.

## Technical Context

**Language/Version**: Erlang/OTP 29.1.2, `diameter-2.7.2`; rebar3; no Elixir in F1.

**Primary Dependencies**: OTP `diameter`, `kernel`, `stdlib`, `sasl`, `os_mon`.
Bundled `diameter_gen_base_rfc6733` and `diameter_gen_relay`; no new runtime dependency.

**Storage**: Startup JSON; immutable validated configuration in the service owner;
registry-owned ETS for connection associations/reservations. No persistent_term,
session, affinity, binding, backend mapping or duplicate-request cache.

**Testing**: EUnit validation/registry/formatter tests; Common Test over real IPv4/IPv6
loopback sockets using OTP peers and raw TCP misbehaving peers. Test-first; combined
core coverage at least 80%; warnings-as-errors, xref and Dialyzer locally.
Fuzzing and independent interoperability start in F2/F7 as specified.

**Target Platform**: Developed and locally validated on Windows; Linux bare metal/VM
is the runtime target. Build Linux release artifacts on Linux for the server's
architecture. No systemd dependency in F1; Linux production-runtime validation remains
pending.

**Project Type**: Single Erlang OTP application and documented lifecycle API.

**Performance Goals**: None.

**Constraints**: One listener; startup-only peers; no forwarding, election, TLS, SCTP,
management, metrics, tracing or alarms. Keep standard Tw minimum/jitter/recovery.
The sole non-public integration dependency is the user-approved, pinned socket
delegation option; no undocumented OTP function calls or process-dictionary reads.

**Scale/Scope**: F1 only; no peer-count/throughput claim. Multiple silent peers required
in shutdown tests.

## Constitution Check

*Pre-research intent passed; post-design review passes with the approved compatibility
dependency explicitly recorded. These are design gates, not completed test results.*

| Principles | Design compliance |
|------------|-------------------|
| I-II | RFC clauses retained; source evidence in research; all protocol/framing/socket operations delegated to OTP |
| III | Erlang core only; no Elixir/backend dependency |
| IV-V | One admission/request boundary; direct 3002, no routing/backend |
| VI | Explicit connection/reservation owners and lifetime; no session state |
| VII | Startup JSON rules only, no F10 infrastructure |
| VIII | Stable JSON events, truthful endpoint provenance and bounded timing |
| IX-X | Event/config/security contracts; no F1 alarm manager |
| XI | Test-first acceptance and combined 80% coverage are implementation gates |
| XII-XIII | Refined F1 aligned; README/config docs required; full documentation starts F2 |
| XIV | Exact OTP 29.1.2 pin; no experimental language features |
| XV-XVI | Actual TCP source match, outbound identity, privacy-safe observations |
| XVII | Own-peer tests in F1; independent re-verification in F7 |
| XVIII | Cause 2 shutdown with independent DPA deadlines and cancelled retries |
| XIX | Local checks now; governance/CI in F2 |

### Resolved Integration Gates

- **G1: endpoint association** — `opendsc_transport:start/3` is invoked synchronously
  inside the peer FSM. It registers `{owner=self(),ref,type}` before calling
  `diameter_tcp:start/3`, then attaches the returned TCP PID before returning to the
  FSM. The socket adapter's `accept/1`/`connect/3` execute inside that TCP PID and
  synchronously record `inet:sockname/1` and `inet:peername/1` before returning
  the socket to OTP. Provisional observations keyed by TCP PID allow either order.
  The FSM cannot invoke its capabilities callback until the decorator has returned;
  therefore both associations exist before successful admission.
- **G2: atomic reservation** — `restrict_connections=false` prevents OTP's earlier
  election/restriction return from preempting the callback. A single registry call
  validates one full inbound match and reserves its peer id for the live connection.
  A different owner loses with `discard`. Reservations survive suspect state and
  are released only when that physical connection/owner terminates. Inbound reaccept
  is a fresh watchdog under this setting; outbound recovery retains OTP REOPEN.
- **G3: lifecycle observation** — decorator/socket operations observe attempts and
  failures; successful send acknowledgement observes sent DPR; message callback
  observes base DPR/DPA receipt; owner monitors retain actual terminal reason.
  Correlate outgoing DPR identifiers with received DPA before classifying the
  `dpa_timeout` terminal reason, which OTP also uses for incoming-DPR close grace.
  Subscription observes capabilities timeouts/up/down/watchdog/reconnect attempts.
  Retry logs describe exact known Tc or Tw bounds, not unobservable sampled jitter.

All three gates now have source-verified designs. Foundation validates G1/G2 and
socket-observation G3 before US1. US3 validates timer/lifecycle G3 before its checkpoint;
US4 validates disconnect/shutdown G3 before its checkpoint. All subsets must pass
before release. A failed subset blocks dependent work, not unrelated earlier stories,
and never justifies dropping admission or events.

## Project Structure

### Documentation (this feature)

```text
specs/001-peer-connectivity/
  spec.md
  plan.md
  research.md
  data-model.md
  quickstart.md
  contracts/
    interfaces.md
  checklists/requirements.md
```

`tasks.md` is produced by `/speckit-tasks`, not by this command.

### Source Code (repository root)

```text
src/
  opendsc.app.src
  opendsc.erl
  opendsc_app.erl
  opendsc_sup.erl
  opendsc_service.erl
  opendsc_config.erl
  opendsc_registry.erl
  opendsc_transport.erl
  opendsc_socket.erl
  opendsc_diameter_cb.erl
  opendsc_log.erl
  opendsc_json_formatter.erl
config/
  sys.config
  vm.args
  peers.json
test/
  opendsc_config_tests.erl
  opendsc_registry_tests.erl
  opendsc_log_tests.erl
  opendsc_compat_SUITE.erl
  opendsc_peer_SUITE.erl
  opendsc_test_peer.erl
  opendsc_capture_handler.erl
docs/
  configuration.md
README.md
rebar.config
```

**Structure Decision**: Root single-app rebar3 layout, not an umbrella. Above source
paths are planned, not created. Existing dictionary inputs and unrelated rebar ExDoc
configuration remain intact. No generated S6a module is needed for F1; do not exclude
handwritten code under the existing generated-dictionary coverage exclusion.

## Design and Implementation Sequence

1. Implement and test the pinned adapter/registry association in the compatibility
   suite, including immediate accept/connect/failure races. This is foundational.
2. Complete bootstrap and peer-file parsing/validation/failure policy in foundation,
   returning diagnostics without a logger dependency. US1 publishes them once through
   the shared logger before transports; US5 adds diagnostic end-to-end validation,
   not the parser needed by earlier stories. Registry starts before service and
   remains alive during teardown; subscribe before creating transports.
3. Connectivity and atomic admission together establish the minimum safe F1 slice.
   Never deliver an unguarded listener as an MVP.
4. Add complete watchdog/retry/DPR observation and concurrent graceful stop.
5. Validate all increment A1-A21 plus compatibility tests, privacy assertions and
   configuration errors; update README/configuration reference and package the release.

Supervision: `rest_for_one`, registry before service so registry failure restarts the
service rather than leaving admitted connections with lost ownership. Service
`terminate/2` performs bounded teardown while registry still exists. Application
`prep_stop/1` invokes the same idempotent stop path before supervisor termination.
All API/call/child teardown timeouts follow the finite shared
[shutdown budget](contracts/interfaces.md#shutdown-budget); none may preempt a
configured DPA wait or final-event join through a shorter default timeout. Repeated
stop reuses its deadline. Test default and 6000ms DPA settings with multiple silent
peers through public stop and supervisor teardown.
Registry never calls service APIs from inside its serialized calls: service callbacks
call registry, preventing circular waits. No new reconnect scheduler replaces OTP.

## Complexity Tracking

One necessary integration boundary: source-visible `{module,opendsc_socket}` must be
the FIRST `diameter_tcp` option. It is not a documented transport-contract option.
The user approved its investigation, and source review confirms the required delegation
path. Document/pin it and run compatibility tests for every OTP patch adoption.
Public `capabilities_cb` alone cannot supply actual pre-admission source IP; weakening
that requirement is rejected. The adapter does not reimplement OTP transport machinery
and does not require a constitutional amendment.
