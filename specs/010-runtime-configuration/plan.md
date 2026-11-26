# Implementation Plan: Runtime Configuration with Rollback and Recovery

**Feature context**: `010-runtime-configuration` | **Git checkout**: `main`
**Date**: 2026-11-10 | **Spec**: [spec.md](spec.md)
**Input**: [F10 refinement](../../docs/increments/F10.md), the six recorded
user decisions, and the requested `opendsc_config` single-writer design.

## Approved revision: authoritative Diameter globals (2026-11-25)

The ten requested Diameter-wide settings move from `sys.config` into the
required `global` object of `diameter.json`. Production startup rejects moved
environment keys and derives effective settings from the same verified
primary/seed/LKG document as its peers and routes. Runtime omission preserves
active JSON globals; explicit null and missing required global members fail.

The single audited manager permits a global change only with all current and
resulting peers disabled. The service owner additionally proves its owned and
raw OTP transports/connections empty, and registry/lifecycle quiescent, before
recreating hosted services. This narrowly approved quiescent recreation
supersedes the general prohibition on whole-service warm restarts only for
global changes. Existing compensation, publication and fail-closed machinery
remains authoritative. Owner-managed shutdown uses the current bounded budget,
with an infinite supervisor child timeout to avoid a stale startup budget.

Upgrade class is **rolling restart**. An explicit offline
`opendsc-backup migrate-globals` command prepares a new private configuration
tree from verified existing state and operator-supplied globals; it never
modifies source configuration or activates the result, guesses globals or
provisions administrators. Constitution 8.0.0 VII authorizes this narrow
exception, approved by Stefano Bertuola on 2026-11-25. The command authenticates
an existing administrator through the core-owned command boundary. It runs in
explicit maintenance mode under the existing `opendsc.service` audit identity,
without starting the source Diameter node. Native audit admission precedes
output writes; the existing journal and sequence counter advance. Sequence
handoff includes the terminal reservation, so a successful prepared tree
cannot reuse its migration's sequence numbers. No alternative audit sink,
new administrator or implicit schema conversion is permitted.
Old verified history/LKG bytes are preserved, not rehashed or falsely promoted.
The three OpenAPI contracts and REST configuration projection carry `global`;
enabled-peer conflicts return HTTP 409. This section supersedes references
below to bootstrap-owned Diameter globals. Validation evidence is recorded
with tasks T155-T160, not inferred from earlier acceptance runs.

## Approved revision: peer-local endpoints (2026-11-22)

**Status: implementation and current Build-tier acceptance evidence are
recorded; formal F10 acceptance remains open pending maintainer sign-off.**
This section and the updated [specification](spec.md), [model](data-model.md) and
[peer contract](contracts/peer-transitions.md) supersede earlier references
below to a cold listener catalogue, old schemas and legacy migration.
Historical results below do not establish this revision's acceptance; use the
current schema-1 evidence in [quickstart.md](quickstart.md). No release
publication or future N/N-1 compatibility result is claimed.

1. **Fresh schema:** Support a versioned format with required peer-local
   addresses and `local_port`; outbound 0 means ephemeral, and outbound
   `port` remains remote. No legacy import or bootstrap listener catalogue is
   required. The first supported F10 release uses explicitly versioned schema
   1, as required by Constitution VII. Reject unversioned input, unsupported
   schema numbers, old-only fields, missing endpoints and overlapping inbound
   binds; do not migrate pre-release data.
2. **Runtime ownership:** Change schema validation, config store/export and
   snapshot preparation, registry staging/admission and service transport
   planning to carry complete peer-local endpoints. Keep one dedicated OTP
   listen Ref per inbound peer and bind outbound TCP/SCTP using supported
   socket options. Do not introduce a shared acceptor or private OTP API.
3. **Warm transaction:** Retire and join replaced refs before installing
   conflicting new endpoints; validate actual socket startup. Preserve old
   intent in inverse records, keep candidate traffic fenced until commit,
   compensate on bind or other failures, and fail closed when restoration
   cannot be verified. Unaffected peers remain connected and usable.
4. **Contract and upgrade:** Update management/OpenAPI peer resources and
   backup/restore handling, bootstrap/sample configuration, operational docs,
   ADR and fresh-install guidance. All mutations, including local API calls, must
   use one attributable audited command path before effects; the core must not
   depend on the management application. The typed core command boundary,
   synchronized audit intent and one-use manager authorization are defined
   in [configuration-api.md](contracts/configuration-api.md#audited-mutation-boundary).
   Pre-provision the first administrator in protected initial configuration;
   an empty authority can start but admits no runtime mutations. Activate
   native audit independently of management without holding the config manager.
   Never treat direct file edits as runtime apply. **Upgrade class: rolling
   restart** for this incompatible schema/runtime change; the initial install
   is fresh provisioning, not an upgrade or downgrade. The initial release has no earlier supported release or
   downgrade target. Preserve its release artifact and fixtures as
   the N-1 baseline for subsequent releases, which must each test
   bidirectional compatibility and downgrade. If runtime or ETS state shape changes,
   version it and provide the matching `code_change/3` conversion.
5. **Test first:** Add focused schema and canonical storage tests, including
   generated malformed inputs for the new endpoint validation paths,
   then loopback TCP and supported SCTP integration tests for fixed and
   ephemeral outbound ports, inbound port changes, endpoint conflicts,
   unaffected peers, bind failure, compensation, rollback and restart/LKG.
   Include malformed/unsupported inputs, backup/history and management
   round trips. Run pinned OTP 29.1.2 fast-tier checks; report missing SCTP
   or other unavailable prerequisites as gaps, not passes.

6. **Diameter timer profiles:** The implemented schema-1 operational document
   supports optional named profiles and peer references. Supplied fields reuse
   the corresponding authoritative JSON global validation; omitted assignments and fields
   inherit the current global values. Whole-candidate validation rejects
   unknown fields, invalid values, unresolved references and in-use profile
   deletion. Profile fan-out is one warm peer replacement set: retire old
   transports with old timers, start replacements with candidate timers, and
   preserve compensation/fail-closed behavior. CLI/REST presentation remains
   F15. Synthetic tests cover direction-specific Tc/Tw behavior, Capx,
   outgoing-DPR DPA, compensation, and isolation from application deadlines
   and SCTP heartbeat/RTO.

   Timer profiles are optional additions to schema 1; absence preserves
   global behavior. The initial release has no supported predecessor, and
   no migration, downgrade, or cross-release N/N-1 compatibility result is
   claimed for these fields. Future releases must establish their compatibility
   against the preserved N-1 baseline.

## Summary

Design `opendsc_config` as the sole configuration-writing `gen_server`.
Validate one JSON schema, prepare a coherent snapshot and action plan,
perform recorded warm actions, then publish
`persistent_term:put({opendsc, config}, Snapshot)` **after** all warm actions
succeed. Persist only after commit. This ordering deliberately supersedes
the publish-before-warm shorthand in project-plan section 9.1: publishing a
failed candidate would contradict the user's committed-only decision.

**Implementation status: the schema-1 runtime configuration and peer-local
endpoint revision are implemented; current Build-tier acceptance evidence is
recorded in [quickstart.md](quickstart.md).** Each configured inbound peer owns
a listen Ref, so public removal no longer affects another peer. The originally
approved spare-endpoint catalogue and migration requirement are superseded as
described above.

The standalone pinned TCP/SCTP spike passes eight cases, retaining the negative
shared-listener characterization. [Research R1](research.md#r1-shared-inbound-removal-is-a-hard-stop)
and the [peer contract](contracts/peer-transitions.md) record the decision and
limits of that design proof. [ADR-0011](../../docs/adr/0011-f10-dedicated-inbound-listeners.md)
is registered in ExDoc and the documentation inventory. Formal F10 acceptance
remains open pending maintainer sign-off. No release publication or future
N/N-1 compatibility result is claimed; external Diameter interoperability is
optional. `setup-plan.sh` reports the feature context as BRANCH; actual Git
checkout remains `main`.

## Technical Context

**Language/Version**: Erlang/OTP **29.1.2**, rebar3 **3.28.0**; exact existing
`.tool-versions` and `config/tooling.lock`.

**Primary Dependencies**: Existing OTP `diameter` 2.7.2, `stdlib` JSON,
`persistent_term`, `file`, `crypto`, SASL/alarm manager and existing transport
adapters. No new dependency or Elixir management layer.

**Storage**: One immutable configuration snapshot under `{opendsc, config}`;
manager-owned history/status; private registry ETS with `read_concurrency`;
protected operational JSON, numbered version files, primary history manifest
and independent last-known-good. No network state in snapshots or files.

**Testing**: EUnit, loopback Common Test, PropEr and malformed-input tests.
Author compensation, fatal-stop and persistence fault assertions before
their production paths. Independent external Diameter interoperability is
optional evidence, not an acceptance gate.

**Target Platform**: Linux with the existing alarm manager and working file
and directory sync. Other platforms fail explicitly rather than omit alarms.

**Project Type**: Existing single Erlang/OTP application and trusted Erlang API.

**Performance Goals**: Correctness, not a throughput/latency target
(constitution I). Fetch the snapshot once per request; only operator-driven
commits update `persistent_term`.

**Constraints**: Mandatory expected active version for update/rollback;
old snapshot visible through warm actions; no candidate-only dispatch;
fail-closed on unprovable restoration; no automatic primary repair on fallback;
no private OTP access, base-protocol reimplementation or F9 TLS activation.

**Scale/Scope**: Single node, existing peers/realm/default routes and SCTP
parameter sets; N=10 retained applied versions by default; retry=5000 ms.
No new configuration-size or throughput promise. Existing field/expression
bounds remain authoritative. The target design uses peer-local endpoints;
no hidden fixed inbound slot count is introduced.

## Constitution Check

| Principle / gate | Before research | Post-design |
| --- | --- | --- |
| I-II: standards and public OTP base-protocol ownership | Original shared topology failed | Dedicated peer-local endpoints implemented; stock TCP/SCTP ownership retained |
| III-VI: one core application, explicit owners, no backend dependency | Pass by scope | Pass by design; config authority and lifecycle guard have distinct roles |
| VII: one schema, snapshot, hot/warm/cold, history/rollback | Required | Schema-1 runtime and warm endpoint assignment implemented; no legacy migration required |
| VIII-IX, XV-XVI: bounded events, two major alarms, protected data | Required | Definitions, failure/clear handling and privacy checks are implemented |
| X-XIII: refined increment, test-first, coverage and docs | Pass: increment/spec exist | Current Build-tier and documentation evidence is recorded in [quickstart.md](quickstart.md); formal acceptance awaits maintainer sign-off |
| XIV, XIX: exact runtime, governance and dependencies | Pass | Pins unchanged; no exception approved |
| XXI: audit every security-relevant action through one command path | Required for all mutations | Local and management configuration changes use the core-owned audited boundary; audit admission precedes effects and failure refuses mutation (FR-024; T123-T126; [quickstart.md](quickstart.md)) |
| XVII: synthetic protocol verification | Required | Local synthetic-peer regressions verify runtime behavior; external evidence is optional |
| XVIII: bounded cause-2 DPR, unaffected peers | Original shared topology failed | Production join, compensation, fatal-stop and unaffected-peer proofs are implemented; current evidence is in [quickstart.md](quickstart.md) |

`B-INBOUND` is resolved by the implemented peer-local topology, not waived or
declared fixed for shared listeners. Formal F10 acceptance remains open
pending maintainer sign-off. An empirical private-message trick is never an
unblock.
F9 remains independently blocked.

## Project Structure

### Documentation (generated now)

<!-- example: illustrative; feature design artifact inventory, not commands -->
```text
specs/010-runtime-configuration/
  spec.md
  plan.md
  research.md
  data-model.md
  quickstart.md
  contracts/configuration-api.md
  contracts/persistence.md
  contracts/peer-transitions.md
  checklists/requirements.md
```

`tasks.md` belongs to `/speckit-tasks` and is not generated here.

### Implemented source and test touch-points

<!-- example: illustrative; integration points in the implemented schema-1 design -->
```text
src/opendsc_config.erl                 single writer plus compatible pure facade
src/config/opendsc_config_schema.erl   strict decoding and validation
src/config/opendsc_config_store.erl    private durable JSON publication
src/config/opendsc_config_guard.erl    independent fatal lifecycle watchdog
src/opendsc_app.erl                    bootstrap/startup-confirmation integration
src/opendsc_sup.erl                    ordered supervision and current-state restarts
src/diameter/opendsc_service.erl        targeted action executor and transport ledger
src/diameter/opendsc_diameter_cb.erl    one captured snapshot and revision-aware gates
src/peer/opendsc_registry.erl           private live state and staged bindings
src/routing/opendsc_routing.erl         reused pure compiler/dictionary construction
src/logging/opendsc_log_events.erl      bounded configuration event definitions
src/alarms/opendsc_alarm_defs.erl       two configuration condition definitions
test/governance/opendsc_config_tests.erl
test/peer/opendsc_registry_tests.erl
test/routing/opendsc_routing_tests.erl
test/config/opendsc_config_schema_tests.erl
test/config/opendsc_config_store_tests.erl
test/config/opendsc_config_snapshot_tests.erl
test/config/opendsc_config_SUITE.erl
test/transport/opendsc_config_lifecycle_spike_SUITE.erl
test/support/opendsc_config_fault_transport.erl
```

Reuse the current application, helpers, public registry boundary and test
patterns. Add `test/config` once to test `extra_src_dirs` and CT directories;
never include a parent alongside its nested directories. Existing config
opaque types/pure exports remain a compatible facade over the extracted
validator; preserve nominal types and prove them with Dialyzer, not casts.
Do not duplicate permissive and strict operational parsers.

## Phase 0 - Research decisions

[research.md](research.md) records decisions, sources, rejected broker/socket
handoff alternatives, primitive-probe results and the approved topology's
eight-case TCP/SCTP proof. Full production lifecycle, crash and fatal-stop
acceptance proofs had not run at that planning checkpoint; current Build-tier
evidence is recorded in [quickstart.md](quickstart.md).

## Phase 1 - Architecture

### Authority, startup and supervision

Retain `opendsc_service` as the sole Diameter-service owner. The configuration
manager owns desired state, write ordering, versions and inverse-action ledger;
the service executes its targeted `add_transport`/`remove_transport` commands.
The registry owns private live ETS and admission; no caller reads ETS directly.
`read_concurrency` does not relax that ownership boundary.

Proposed `rest_for_one` order: lifecycle guard, config authority, registry,
alarm supervisor, Diameter service. Child start arguments carry bootstrap
only, not a captured startup peer list. A restarted registry/service obtains
the latest desired configuration, not stale supervisor arguments.

Manager initialization loads/validates/prepares primary or last-known-good,
but does not publish an application-ready candidate before all children and
resources succeed. Registry/service can obtain the prepared boot candidate
without a registry-to-manager callback cycle. Admission defaults to deny
application dispatch while no committed snapshot exists.

After supervisor startup, the application completes the initial commit.
Recovery promotion waits until public `application:which_applications/0`
also confirms successful application startup. Never promote merely because
the config child initialized or a runtime apply succeeded. Startup fallback
does not enqueue primary persistence; explicit update/rollback is required.
Required history/recovery-copy write failures still raise persistence alarm.

The independent guard monitors authority failure and an armed warm operation.
It owns no config writes. A manager death or indeterminate action outcome
must not restart into an old file and silently forget active unpersisted
state/history. Fence application traffic, request bounded node shutdown via
public `init:stop/1`, and enforce a tested nonzero `erlang:halt/1` deadline if
graceful shutdown stalls. Test this only in disposable BEAM subprocesses.
The guard must survive config-child failure; never put the fatal timer solely
inside the process whose failure it must detect.

Unexpected guard loss while the application is operational is itself fatal,
including during a warm action or while active state is not persisted.
Detection and the fatal deadline must not depend solely on that guard or
the application supervision tree. Fence traffic and take the same bounded
nonzero stop path; never turn guard loss into ordinary `rest_for_one`
recovery from stale durable state. The public-API feasibility proof must
cover guard loss and stalled teardown before dependent production work.

A planned clean shutdown first quiesces mutation admission and permits guard
disarming only after the current change is terminal with no indeterminate
warm effects. Shutdown interrupting an unresolved armed change remains fatal.
An idle clean application stop must preserve normal DPR/DPA handling and
leave no fatal timer that later halts the node. Pending persistence must not
be misreported as durable success merely to permit disarming.

Use the existing `shutdown_budget(Bootstrap)` as each action/join budget;
the default is 5000 ms (`dpa_timeout_ms` 2000 plus 3000). A transition with
A flattened actions has at most `max(1,A) * StepBudget` warming time and
the corresponding bound for its inverse list. Fatal shutdown has a separate
`shutdown_budget(Bootstrap) + 1000` deadline. Never reset an absolute deadline
on each event. Expiry with an unknown action outcome is fatal, not successful
compensation. The guard proof must also establish that its deadline remains
effective through application/supervisor shutdown; a timer dying with the
application is insufficient and leaves the fatal-stop gate ERROR.

### Shipped bootstrap configuration

Update `config/sys.config` and the `config/diameter.json` example seed during
T020 startup integration, not only test fixtures. Declare the required
private `config_state_dir` and operator-owned operational-file placement
outside release artifacts, and provide a valid supported seed with peer-local
endpoint definitions. Document initial provisioning in
`docs/configuration.md` with that change; T066 completes the reference.
T009 authors the startup smoke test before implementation. At T020 it must
boot an owned disposable node from copies of those shipped templates, with
only isolated path/endpoint substitutions, check protected storage and reject
missing/invalid state-directory settings. Never provision or modify host
production directories for this test.

### Runtime change sequence

1. Authenticate the typed core command and synchronize the attributable audit
   intent. Register its one-use authorization with the manager before effects.
   The effect worker submits it to the manager without a synchronous callback
   from the manager to the busy audit owner.
2. Consume the authorization and recheck current actor authorization and
   `ExpectedVersion` against the active version **at execution**, not when
   the request was queued. Strictly decode/validate the complete document. Reject cold fields,
   unresolved references, unavailable transport features and compile diagnostics.
3. Compile once with `opendsc_routing:compile/4`; any diagnostic rejects the
   whole candidate. Reuse/extract existing pure dictionary descriptor building
   rather than compiling a second routing interpretation in the service.
4. Prepare desired peer revisions, resource checks and a deterministic warm
   action plan. Validate exclusive peer-local inbound endpoints. Register
   staging metadata before starting transports.
5. Execute actions with intent and completion records. For replacements:
   retire old admission, remove/join old resources, then add replacement.
   For endpoint swaps, join all conflicting old refs before any new installs.
   Record the exact prior parameters; re-add creates fresh refs, not old sockets.
6. On a known failure, compensate completed actions in reverse and verify
   restoration before reporting rollback. Unknown/late side-effect outcomes
   that cannot be fenced and joined are restoration failure, not success.
7. Once all required effects are confirmed, publish the entire new snapshot
   in one `persistent_term:put/2`, enter applied history and emit `config.applied`.
   No separate post-publication activation call may create a mixed version.
8. Persist the latest active state/history. Return applied/persisted or
   applied/not-persisted accurately. On error retain active state, alarm and
   schedule one version-safe retry; allow subsequent serialized mutations.
   Synchronize the audit outcome before returning a definite result. If the
   outcome or effect is uncertain, report uncertainty rather than success or
   cancellation.

An explicit identical-content apply is still a new application version. This
lets an operator deliberately repair primary storage after fallback without
inventing a no-op path that skips persistence. Retries never create versions.
Rollback validates retained contents and uses this same sequence with a new
version and a recorded source version.

### Request and admission consistency

Replace the startup `Routes` callback extra argument as the request authority:
capture `{opendsc, config}` once at request entry and carry it through attempt
planning, peer selection, preparation and retries. Do not fetch it separately
for peers/routes or replace pinned routing decisions during retry. The maintainer-approved
2026-11-25 distinction permits reading the current snapshot solely for fail-closed
authorization: current ingress/outbound policy and revision checks may remove a pinned
attempt, but never add candidates, change their order/weights or substitute generations.

Snapshot peer definitions have configuration revisions. Unchanged definitions
retain their revision; replacement changes it. Registry records stage/live
bindings by peer ID, definition revision, transport ref and owner. Eligibility
requires the request's pinned revision plus current live/watchdog eligibility.
Thus an old request cannot use a newly replaced connection with the same ID.
Network liveness may change and requests may fail; configuration decisions
must not change version. Current authorization is deny-only and cannot expand the
attempt set already authorized and planned at request entry.

Preinstall old and candidate bindings in private registry state, default-deny
unknown/staged owner dispatch, and derive authority from the captured snapshot.
Existing synchronous transport-start association avoids relying on delayed
`up` events. Preserve the existing `restrict_connections=false` plus registry
uniqueness policy; do not replace it with cluster-wide OTP election behavior.
Keep mandatory protocol-error handling; candidate-only application requests
must never reach a relay target or backend. Base CER/DWR/DPR remain OTP-owned.

The standalone topology spike does not, by itself, exercise these production
gates. The pinned integration and callback-window/race proofs are covered by
the current regression evidence in [quickstart.md](quickstart.md). Formal F10
acceptance remains open pending maintainer sign-off.

### Dedicated inbound transport topology

The [peer contract](contracts/peer-transitions.md#dedicated-listener-endpoints)
is authoritative. Peers define local addresses and ports directly;
each inbound endpoint belongs to at most one configured peer and is not an
OS reservation before its transport starts.
Adding a peer creates its dedicated stock Diameter listen Ref; removal retires
and joins that Ref. A replacement/reassignment removes old before adding new.
Actual local startup must be checked; remote unavailability is not a failed
configuration. Same-IP identities are admitted only on their assigned endpoint.

There is no physical accept broker, per-accepted-socket Ref or new framing
adapter. Existing transport wrappers keep their current responsibilities.
Service inventory and registry owner/revision bindings remain private live
state; network accepts do not update the configuration snapshot or its version.

Peer endpoint addresses and ports are warm. Operational documents persist
peer-local endpoint values rather than legacy `listener_id` references.
The initial release neither migrates old data nor uses a shared-ref fallback.

### Persistence, retries and recovery

Follow [persistence.md](contracts/persistence.md): publish immutable numbered
versions and sync their directory first, then replace the primary document
and its managed history manifest using a same-directory temporary file,
file sync, rename and parent-directory sync. Last-known-good is a standalone
document, not a link to a history file that retention may delete.

The manager serializes physical publication, including retry and recovery
promotion. A retry resolves the **current** active state and history; stale
timer messages never publish a captured older payload. A separately typed
startup recovery obligation may remain for an older proven-startup version
without overwriting the newer primary.

Normal reads use the immutable snapshot; status/persistence bookkeeping lives
in the manager. Neither peer flaps nor retry success rewrites `persistent_term`.
Never return an error that implies rollback after commit. Caller timeout is
outcome-unknown, not cancellation or rejection; inspect status before retrying.

## Test-first delivery and acceptance

The table below records the earlier F10 sequence. For the peer-local revision,
Phase 15 in [tasks.md](tasks.md#phase-15-schema-1-peer-local-endpoint-revision)
supplies the new test-first and compatibility prerequisites. Its Build-phase
fast tier supersedes older full-pipeline acceptance wording in this section.

| Order | Required evidence before the corresponding production path |
| --- | --- |
| A | **Done at topology level:** approved dedicated endpoints and eight-case stock TCP/SCTP spike, including shared-listener negative characterization |
| B | Author strict schema, unsupported-input rejection, exclusive assignment, duplicate-key, AVP-compile, cold/stale rejection and shipped-template startup assertions |
| C | Author warm inverse-action, every-step failure, late-result, admission-window, fatal-compensation, guard-loss and clean-stop tests; prove independent fatal-stop lifetime before dependent production work |
| D | Author file/directory-sync, rename, crash-point, retention, fallback and stale-retry tests |
| E | Implement schema/store/authority and integrate current-state supervision and startup confirmation |
| F | Integrate public transport lifecycle only after A and C; integrate request pinning and revision gates |
| G | Run the Build-phase fast tier; review the nightly full pipeline according to Part B. External interoperability is optional |

The C/D tests are prerequisites, not tasks scheduled after compensation or
persistence implementation. The PropEr property must exercise real F10
snapshot capture and route/peer decisions under generated commits/failures,
not merely prove that immutable maps or `persistent_term` work.

The US4 checkpoint T056 validates startup and apply-based recovery without
requiring rollback implementation. T058/T063 own the rollback-repair branch
of US4 scenario 6 and finish SC-009 after T061 implements rollback. This
cross-story acceptance remains mandatory at T072; it is not a US5 prerequisite
or a waived recovery case.

| Requirements | Success criteria | Design / validation owner |
| --- | --- | --- |
| FR-001-FR-004 | SC-004, SC-010 | API/schema contracts, expected-version and resource/compile rejection tests |
| FR-005-FR-008 | SC-001-SC-004 | Request capture, peer revisions, lifecycle contract and CT traffic assertions |
| FR-009-FR-010 | SC-005 | Reverse ledger, default-deny/fatal guard, fault and disposable-node tests |
| FR-011-FR-012 | SC-006-SC-007 | Persistence protocol, serialized latest-state retries, storage faults/crashes |
| FR-013-FR-015 | SC-008 | Model/history, identical apply, rollback/source/version and retention tests |
| FR-016-FR-018 | SC-009-SC-010 | Strict fresh-schema validation, startup confirmation, primary preservation and LKG tests |
| FR-019-FR-020 | SC-011 | Generated definitions/catalogues, alarm lifecycle and marker-leakage tests |
| FR-021-FR-022 | SC-003, SC-012 | Local synthetic-peer regressions; external evidence is optional |
| FR-023 | SC-013 | Peer-local socket observation, warm replacement and compensation |
| FR-024 | SC-014 | Attributable local/management audit-before-effect and failure tests |
| FR-025 | SC-015 | Initial release baseline; actual N/N-1 upgrade/downgrade tests in every subsequent release |
| FR-026 | SC-016 | Shared Application-Id alias/numeric validation and canonical normalization |
| FR-027 | SC-017 | Timer-profile schema, inheritance and whole-candidate rejection tests |
| FR-028 | SC-018-SC-020 | Timer-profile warm fan-out, OTP timer semantics and compensation tests |

Use the fast tier as the Build-phase definition of done. The full ordered
sequence in [testing.md](../../docs/development/testing.md) is nightly,
report-only; when collecting combined coverage use one `REBAR_BASE_DIR`.
Before delivery update public module/type/callback documentation,
configuration reference, generated event/alarm catalogues, architecture/ADR,
threat model, README and CHANGELOG. Preserve the F1 T051 waiver.

## Post-design gate result and next phase

The topology design gate and task generation are complete. Implementation
tasks and convergence reconciliations are complete; current Build-tier
evidence is recorded in [quickstart.md](quickstart.md). Dynamic peer definition
add/edit/remove is part of F10's core API, not deferred to management F15.
Formal F10 acceptance remains open pending maintainer sign-off. No release
publication or future N/N-1 compatibility result is claimed.

## Complexity Tracking

The offline Diameter-global exception is authorized by Constitution 8.0.0 VII;
it does not relax authentication, audit, source preservation or Build gates.
The independent guard is necessary
because a failed authority cannot reliably execute its own fatal-stop timer.
The primary history manifest is necessary because several independent renames
are not an atomic history transaction. Dedicated endpoints are necessary
because public OTP teardown selects a configured transport Ref, not one
accepted peer. Their per-peer endpoint capacity cost is explicitly approved.
