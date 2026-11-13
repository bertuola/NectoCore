# Implementation Plan: Operational Lifecycle

**Feature branch context**: `011-operational-lifecycle` | **Git checkout**:
`main` | **Date**: 2026-11-12 | **Spec**: [spec.md](spec.md)

**Input**: F11 specification, project-plan §9.11, and the supplied design
direction for systemd notification, `prep_stop/1`, backup/restore, side-by-side
releases, OTP priority messages, and deferred hot code upgrade.

## Summary

F11 adds a Type=notify systemd lifecycle around the existing Erlang/OTP
application, a local liveness/readiness API, a bounded request drain, protected
configuration backup/restore, and operator-driven release upgrade/rollback.
The existing F10 manager remains the only operational-configuration owner;
Diameter remains the only owner of peer FSMs, DPR/DPA, and transaction
correlation.

Shutdown first makes the node unready and refuses new work, then drains
in-flight requests to the configured deadline, returns 3002 for requests still
pending, and only then removes peer transports and waits for cause-2 DPR/DPA
teardown. This order is required because OTP terminates an open transport after
DPA; removing it before drain cannot guarantee that an in-flight answer arrives.
The spec and project-plan §9.11 were aligned with this ordering.

Backup/restore use a release-local Elixir CLI and an authenticated, versioned
archive. The CLI invokes documented Erlang core APIs; archive encryption,
validation, and F10 snapshot ownership remain in Erlang, and the core does not
depend on Elixir. Live backup captures a single F10 durable generation after
pending persistence completes; restore validates and stages the complete set
before publication. Releases are immutable and installed side-by-side; rollback
restores the prior release and its pre-upgrade configuration backup.

## Technical Context

**Language/Version**: Erlang/OTP 29.1.2 and rebar3 3.28.0, exact repository
pins; OTP Diameter 2.7.2. The Elixir CLI uses an exact Elixir 1.20.x patch pin
selected in T002a.

**Primary Dependencies**: OTP `diameter`, `crypto`, `stdlib` `erl_tar`, and the
Erlang Hex `systemd` integration library pinned exactly. The library's pinned
version must compile and pass notify/watchdog and systemd-stop smoke tests on
OTP 29.1.2; its optional logger integration is not enabled. Existing
telemetry, SASL and os_mon remain unchanged. Elixir dependencies are limited to
the CLI project; the Erlang core does not depend on Elixir.

**Storage**: F10-owned durable operational JSON, retained version history,
last-known-good, bootstrap configuration, and configured certificate/key
files. Backup artifacts are encrypted and published from a same-filesystem
temporary file only when complete and only outside release/repository roots.
Restore uses private staging and a durable recovery journal. Bootstrap and
external certificate/key source identity and metadata are checked before and
after capture; any change aborts publication. Runtime peer/session/transaction
state is excluded.

The live-backup persistence wait has a fixed, non-configurable 30-second
ceiling. Before implementation, establish and record finite supported size
bounds for every allowlisted source, including external certificates and keys.
T021a records 1 MiB bootstrap, 4 MiB operational/version/LKG, 1 MiB per
certificate/key, 10 retained versions, 12 external files, 25 source files,
32 archive members, 64 MiB plaintext, 65 MiB encrypted artifact, and 64
chunks. These limits are derived from the supported inventory and the 1 MiB
chunk framing; backup rejects excess sources or sizes before publication.

**Testing**: EUnit for lifecycle state, request accounting, archive framing,
manifest validation, and error paths; loopback Common Test for service
startup, readiness, drain, DPR/DPA and events; an isolated systemd smoke
service for notification and bounded-stop behavior with DPA and no-DPA peers;
F7 independent interoperability lab for shutdown/drain/DPR and
upgrade/rollback. The combined handwritten-core coverage floor remains 80%.

**Target Platform**: Linux systemd-managed releases. Windows remains usable
for development and does not gain systemd integration.

**Project Type**: One Erlang/OTP application with a documented local Erlang
API, a thin Elixir backup CLI project, and a systemd unit.

**Performance Goals**: Functional correctness only; no throughput or latency
target. Shutdown is bounded by drain duration plus the existing DPA and
teardown budgets.

**Constraints**: No Diameter protocol reimplementation; no private registry
ETS reads; no runtime-state backup; no new alarms; no HTTP endpoint before
F15; exact OTP/rebar pins; no hot-code-upgrade requirement. The drain duration
is a cold bootstrap application setting validated at startup, not mutable F10
operational JSON. The service-manager stop timeout must exceed the maximum
configured drain plus peer-disconnect and teardown budgets.

**Scale/Scope**: Single node, existing configured peers and local listener
capacity, F10's bounded retained-version set (default N=10), and the configured
bootstrap/key/certificate files. No new throughput or cluster-scale promise.

## Constitution Check

| Principle | Gate result before research | Post-design result |
|---|---|---|
| I-II: standards traceability; OTP Diameter owns base protocol | Pass | Pass; cause-2 shutdown uses public Diameter APIs and RFC 6733 §5.4.2-5.4.5 |
| III: hybrid architecture | Conflict: Erlang escript proposed for CLI | Corrected: thin Elixir CLI over documented Erlang APIs, with no reverse dependency |
| IV-VI: explicit protocol model, backend integration and OTP ownership | Pass | Pass; lifecycle owns status/drain only, F10 owns config, OTP owns peer FSMs/transactions |
| VII: one configuration authority, durable history and recovery | F10 dependency | F11 uses a manager-owned snapshot boundary; F10 acceptance remains open |
| VIII-IX: stable payload-free events; no alarm expansion | Pass | Pass; events use allowlist/catalogue; no new alarm |
| X-XI: specified behavior, test-first, coverage floor | Pass | Pass; race/error-path tests precede code; EUnit and CT share coverage run |
| XII: docs delivered with code | Pass | Pass when the named operational, configuration, event, release and interop docs land |
| XIII: increment refinement before planning/implementation | Earlier F11 spec preceded increment refinement | F11 has now been re-refined; this spec, plan and task baseline is being reconciled from that increment. The earlier artifacts are superseded; this is not a waiver. |
| XIV: pinned Linux OTP releases under systemd | Pass | Pass; systemd behavior is Linux-only and exact runtime pins remain |
| XV-XVI: protected keys and privacy | Pass | Pass; high-entropy operator credential, authenticated archive, strict path/mode validation, no secret logging |
| XVII: independent interoperability | F7 dependency | Independent peer verification of shutdown/drain/DPR and upgrade/rollback is required; neither lab result is claimed complete |
| XVIII: bounded DPR and request draining | Existing F1 behavior | Pass with drain-before-transport-removal ordering; preserves in-flight answers before DPA can close the connection |
| XIX: pinned dependencies and audits | Pass | Pass only after the systemd dependency is pinned, inventoried, and audited |

**Gate decision**: T020 tests the F10 snapshot contract and T023 adds the
manager-owned snapshot API before T024-T026 implement backup/restore. F10's
broader acceptance remains an external gate for F11 acceptance. F7 lab evidence
also remains an external gate; neither gate is waived. The refined increment
is the baseline for this reconciled spec/plan/task set, replacing the earlier
draft. Implementation must retain both independent-peer gates: shutdown
behavior and upgrade/rollback.

## Phase 0 - Research decisions

[research.md](research.md) records the OTP/systemd integration choice,
priority-message limitations, public Diameter disconnect behavior, encrypted
archive format, the F10 snapshot boundary, and side-by-side release procedure.
Important constraints:

- Send explicit READY/STOPPING notifications; do not use a child that reports
  ready before the application confirms the committed configuration.
- Keep the systemd watchdog healthy only while essential lifecycle processes
  are responsive and shutdown is progressing.
- Use OTP 28+ priority aliases only for low-volume lifecycle control; a
  priority message does not preempt running work and never replaces deadlines.
- Drain before `diameter:remove_transport/2`; a connected peer's DPA is a
  transport terminal boundary in OTP.
- Capture online backup through F10's authority. Reading private ETS or
  copying a moving primary/history set is forbidden.
- Authenticate the entire encrypted archive before extraction. Restore only
  allowlisted regular files and directories, preserve mode bits, and fail
  closed on incomplete recovery journals.

## Phase 1 - Design and contracts

[data-model.md](data-model.md) defines lifecycle, drain, backup, restore and
release entities. [contracts/operations.md](contracts/operations.md) defines
the core API, systemd notifications, shutdown ordering, backup/restore
commands, release rollback and lifecycle event surface.
[quickstart.md](quickstart.md) contains focused runnable validation scenarios.

### Documentation (this feature)

```text
specs/011-operational-lifecycle/
├── plan.md
├── research.md
├── data-model.md
├── contracts/operations.md
├── quickstart.md
└── tasks.md                 # generated later by /speckit-tasks
```

### Source and tests (proposed)

```text
config/systemd/opendsc.service
config/sys.config
src/opendsc.erl
src/opendsc_app.erl
src/opendsc_sup.erl
src/lifecycle/opendsc_lifecycle.erl
src/lifecycle/opendsc_systemd.erl
src/lifecycle/opendsc_backup.erl
src/diameter/opendsc_service.erl
src/diameter/opendsc_diameter_cb.erl
src/peer/opendsc_registry.erl
src/logging/opendsc_log_events.erl
cli/mix.exs
cli/lib/opendsc_backup_cli.ex
scripts/opendsc-backup
scripts/interop/f11-lifecycle.sh
test/lifecycle/opendsc_lifecycle_tests.erl
test/lifecycle/opendsc_lifecycle_SUITE.erl
docs/operations/lifecycle.md
docs/deployment.md
docs/configuration.md
docs/interop/f11-lifecycle.md
README.md
CHANGELOG.md
```

`src/lifecycle/opendsc_systemd` isolates the library and systemd process
environment. `opendsc_lifecycle` owns readiness, watchdog health and drain
coordination but not Diameter state. `drain_timeout_ms` is read from bootstrap
application configuration and validated with the other bootstrap settings;
F10 operational JSON does not own it. The callback tracks each admitted
request through one terminal result and clamps every public `diameter:call/4`
attempt to the remaining monotonic drain budget. `opendsc_service` stops admission, removes
owned transports after drain and joins terminal observations. F10 supplies a
consistent durable snapshot operation. `opendsc_backup` exposes the versioned
bounded-chunk AEAD container and validates the allowlisted file set, output
location, key-file access and source identity before publication; it does not
read the registry's private ETS table. The Elixir CLI invokes these APIs
locally for offline operations and uses authenticated, loopback-only Erlang
distribution RPC to the service node for online snapshots. It passes a
key-file path; the core opens and validates the credential locally.

Add `test/lifecycle` once to the test profile's `extra_src_dirs` and Common
Test directory list. Do not list a parent alongside nested test roots. The
`rebar.config` dependency, `rebar.lock`, and `config/tooling.lock` must pin and
inventory the chosen systemd package; update the dependency audit evidence.
Pin the exact Elixir 1.20.x patch in `.tool-versions`, lock any external Mix
dependencies, and include the CLI/runtime in the release overlay.

**Structure Decision**: Keep one Erlang OTP application. Add a lifecycle
responsibility group under `src/lifecycle/`, reuse the current
app/supervisor/service/callback integration points, and add a thin Elixir CLI
project that depends on the documented Erlang core API, never the reverse.
Package the CLI/runtime and Linux unit through the release overlay. No REST API
or independent peer/transaction store is introduced.

## Validation and release gates

1. On pinned OTP/rebar and exact Elixir 1.20.x patch, format, compile, xref and
   Dialyzer pass; the Elixir CLI builds and invokes the documented Erlang core
   API without introducing an Elixir dependency into the Erlang application.
   The systemd dependency and logger configuration remain unchanged except for
   the approved notification package.
2. EUnit and loopback CT prove readiness ordering, startup failure behavior,
   request accounting under answer/deadline races, cause-2/DPA handling,
   priority control delivery, event privacy, and no new alarms. The existing
   exact alarm-definition catalogue assertion must pass unchanged.
3. Backup tests cover the fixed, non-configurable 30-second pending-F10
   persistence wait,
   offline durable-only behavior, authenticated corruption/wrong-key rejection,
   mode preservation, unsafe members, protected output/key-file checks,
   source-file mutation during capture, archive/chunk limit boundaries,
   injected file/publication errors, and interrupted restore recovery.
4. A real Type=notify unit demonstrates systemd active state only after
   readiness and bounded stop under both DPA and no-DPA peers.
5. The F7 interoperability lab verifies shutdown/drain/DPR against an
   independent Diameter peer, then proves schema migration and exact release
   plus configuration rollback. The results are recorded in
   `docs/interop/f11-lifecycle.md`.
6. Run the repository's full ordered acceptance sequence, combined coverage
   gate, generated catalogue/README checks, dependency audit and strict ExDoc.

`tasks.md` is not generated by this plan; `/speckit-tasks` owns dependency
ordering and implementation task breakdown.
