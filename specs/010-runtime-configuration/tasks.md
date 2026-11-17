---
description: "Executable F10 runtime configuration implementation tasks"
---

# Tasks: Runtime Configuration with Rollback and Recovery

**Input**: Approved design in `/specs/010-runtime-configuration/`.
**Prerequisites**: [plan.md](plan.md), [spec.md](spec.md),
[research.md](research.md), [data-model.md](data-model.md),
[API](contracts/configuration-api.md), [peer transitions](contracts/peer-transitions.md),
[persistence](contracts/persistence.md), [quickstart.md](quickstart.md),
[ADR-0011](../../docs/adr/0011-f10-dedicated-inbound-listeners.md) and
[constitution](../../.specify/memory/constitution.md).
**Context**: Feature `010-runtime-configuration`; actual Git checkout `main`.
No checkout, implementation, commit or deployment is performed by generation.

**Policy update**: FR-022 and SC-012 are satisfied by local
synthetic/loopback regression tests. Historical external-peer tasks (including
T070-T072 and later convergence duplicates) are optional evidence and do not
keep those criteria or F10 acceptance open.

**Tests**: Required by the specification and constitution XI. Author assertions
before the corresponding production paths; demonstrate the relevant failure
before implementing the fix. Existing topology evidence is not manager acceptance.
The former independent-peer acceptance requirement is superseded: local
synthetic-peer regressions satisfy the interoperability verification policy;
external F10 evidence is optional and does not gate acceptance.
All checkboxes start unchecked: T001 verifies existing evidence rather than
reimplementing the already passing spike.

## Format and execution rules

- Each task is `- [ ] Tnnn [P?] [USn?] Description with exact file paths`.
  `[P]` permits independent file edits in the explicitly described batch,
  not concurrent edits of shared files or concurrent network-heavy test runs.
- Paths are repository-relative. Reuse existing helpers and the single
  application; add no dependency, backend, management endpoint or F9 TLS support.
  Keep OTP 29.1.2/rebar3 3.28.0 and `config/tooling.lock` unchanged.
- Preserve unrelated dirty work. New public APIs/types/callbacks receive
  documentation with their implementation; public guides require ExDoc and
  inventory registration. No raw candidate/path/value/payload diagnostics.
- Authoring a red test is completion of a test-authoring task, not passing
  acceptance. Never skip, weaken or catch that failure to make a later gate
  green. Run the affected tests at each implementation step; the full suite
  becomes an acceptance gate only after all dependent paths are implemented.
- `opendsc_config` alone writes configuration; service owns transports,
  registry owns private live ETS. No test reads ETS directly. Do not equate
  add return with connected or remove return with complete owner termination.
- Keep old snapshots request-visible through all warm actions. A single
  snapshot put commits only after success; candidate-only application traffic
  is denied. No second activation call may be necessary after publication.
- Public stock OTP transport/framing/FSM/DPR ownership is mandatory. Dedicated
  inbound endpoints and coordinated cold legacy migration are approved;
  shared-ref selective removal, accept brokers/private adoption hooks and
  whole-service warm restarts are not.
- Run fatal-stop tests only in owned disposable BEAM nodes. Never stop/halt the
  contributor node or an existing service. Restore private permission fixtures
  and clean up owned sockets/files/processes even after failure.

## Phase 1: Setup (shared infrastructure)

**Purpose**: Establish repeatable pinned evidence and isolated test machinery.

- [X] T001 Verify exact runtime pins and rerun the existing eight TCP/SCTP topology cases in `test/transport/opendsc_config_lifecycle_spike_SUITE.erl`; record actual commands/results in `specs/010-runtime-configuration/quickstart.md`, retaining shared-listener negative characterization and treating unavailable SCTP as an open failure, not a pass.
- [X] T002 Register `test/config` exactly once in both test `extra_src_dirs` and CT directories in `rebar.config`; keep existing non-overlapping roots and generated dictionary exclusions unchanged, and prepare isolated F10 test paths without adding dependencies.
- [X] T003 Create `test/support/opendsc_config_fault_transport.erl` and `test/support/opendsc_config_test_support.erl` using existing loopback/codec/alarm helpers; provide deterministic start failure, delayed completion and inverse failure, private schema-2/catalogue fixtures and cleanup, with fault selection restricted to test builds and no operator-selectable production module.

## Phase 2: Foundational (blocking shared prerequisites)

**Purpose**: Build the common validator, model, durable store, guard and
startup boundary before exposing runtime mutations.

**Test-first gate**: T004-T010 must be authored before T011-T020. T007 must
demonstrate a feasible public-API lifetime/stop mechanism on the pinned build,
and T014 must pass its production guard tests before runtime API integration.
Stop dependent work if the hard deadline dies with application shutdown or
guard loss, or if unknown action outcomes cannot be fenced and joined. Prove
clean-stop disarming without a delayed fatal exit as well. Expected red
end-to-end assertions remain visible until their owning stories are integrated.

### Tests and proof machinery

- [X] T004 [P] Author strict file/API/schema/migration assertions in `test/config/opendsc_config_schema_tests.erl` and update conflicting permissive expectations in `test/governance/opendsc_config_tests.erl`: nested duplicate keys before map collapse, whitespace-only remainder, unknown fields, duplicates/references, unsupported TLS/policies/backends, malformed entries, compiler diagnostics, cold mixed changes, metadata context and invalid history/retry settings; include bounded malformed-input generators without inventing production limits.
- [X] T005 [P] Author revision/staging/retirement/default-deny tests through public functions in `test/peer/opendsc_registry_tests.erl`: owner association before add returns, exact endpoint/peer binding, duplicate admission, late events, captured-old revision versus replacement, and no direct ETS access.
- [X] T006 [P] Author durable-store unit/fault assertions in `test/config/opendsc_config_store_tests.erl` for canonical bytes/digests, seed versus stored metadata, immutable version conflicts, protected paths, every open/write/sync/close/rename/directory-sync failure, history manifest ordering, orphan non-authority, safe pruning and independent LKG preservation; post-rename sync failure must remain durability-unknown.
- [X] T007 [P] Create owned disposable-node support in `test/support/opendsc_config_node.erl` and author `test/config/opendsc_config_guard_tests.erl`; use test-only feasibility fixtures to prove the proposed mechanism can fence traffic, survive authority loss and application/supervisor shutdown, and detect unexpected guard loss during warm actions or active-unpersisted state without stale child restart. Detection and the absolute fatal deadline must survive guard loss and stalled teardown, request bounded graceful stop and enforce nonzero hard exit using public APIs only. Prove idle clean application stop quiesces mutation admission, safely disarms and leaves the disposable node alive beyond the fatal deadline with no delayed halt; unresolved armed shutdown stays fatal. Never execute node-stop primitives in the parent test VM.
- [X] T008 [P] Author seven-event/two-major-alarm definition and privacy assertions in `test/logging/opendsc_events_tests.erl`, `test/logging/opendsc_catalogue_tests.erl` and `test/alarms/core/opendsc_alarm_defs_tests.erl`; distinguish applied/persisted/rejected/rolled_back/restoration_failed, require every alarm transition to log, and reject raw paths, documents, values and unrestricted exceptions.
- [X] T009 [P] After T007 support is complete, author the critical warm-operation CT assertions in `test/config/opendsc_config_SUITE.erl` using T003/T007 support: fail after each earlier successful action, candidate traffic before peer-up delivery, same-ID replacement, complete pending/duplicate-owner joins, late results, unchanged peers, authority/guard loss, inverse failure and shutdown interruption; assert exact old version/intent or bounded fail-closed exit, never successful mixed state. Also author the T020 bootstrap smoke cases from copies of shipped `config/sys.config` and `config/peers.json`, substituting only owned private paths/loopback endpoints: valid schema-2 startup and protected storage, idle clean application stop with no delayed halt, plus explicit missing/invalid `config_state_dir` rejection; never write host production directories.
- [X] T010 Extend `test/config/opendsc_config_SUITE.erl` with the critical persistence/recovery/history assertions before implementation: every publication crash boundary, genuine permission denial after apply, A/B stale retry, primary bytes untouched after fallback, neither-source refusal, startup-only LKG promotion including failed startup, independent recovery-write failure, more-than-N retention and rollback while persistence is pending.

### Shared implementation

- [X] T011 Extract one strict handwritten validator/migrator into `src/config/opendsc_config_schema.erl` behind compatible pure/type facades in `src/opendsc_config.erl`; implement `schema_version` as "Integer 2 for current output; absent on legacy input means 1", `peers` as "Existing required array; unique exact IDs and case-insensitive Diameter identities", `peers[].listener_id` as "Required inbound, forbidden outbound; compatible catalogue reference, exclusive across candidate", `routes` as "Existing array, default []; order and F6 expression/pool semantics preserved", `default_route` as "Existing optional route; omit when absent, not a silently accepted arbitrary value", and `sctp_parameter_sets` as "Existing optional object, default empty; validate all names/values/references"; preserve existing scalar/address/SCTP/route constraints, reject the complete candidate on any diagnostic, use OTP JSON binary keys with duplicate/trailing rejection, and implement cold catalogue IDs/overlap/device compatibility and explicit legacy mapping exactly as the peer contract specifies. Validate `config_state_dir` as "Required private absolute directory outside release artifacts; no NUL", positive `config_history_limit` default 10 and `config_persist_retry_ms` default 5000/range 1-3600000; preserve opaque/nominal types without casts.
- [X] T012 Define prepared snapshot/revision and inverse-intent types in `src/opendsc_config.erl`, reusing/extracting dictionary descriptor construction from `src/diameter/opendsc_service.erl` into `src/routing/opendsc_routing.erl` as needed rather than duplicating the compiler; `schema_version` is "2", candidate `version` is "Reserved next applied version; visible only on commit", `operational` is "Complete normalized peer/route/parameter-set contents", `routing` is "Output of the existing pure compiler, with zero diagnostics", and `peer_revisions` is "Peer ID to immutable definition revision"; unchanged definitions retain revisions and snapshots exclude all live/persistence state.
- [X] T013 [P] Implement protected canonical JSON/version publication in `src/config/opendsc_config_store.erl`: envelope `version` is "Optional on external seed/candidate; positive manager-owned applied version on stored output", `history` is "Manager-owned primary manifest; optional on seeds/exported version documents", and `sha256` is "Manager-owned canonical version-content digest; required on generated stored documents"; sort binary keys, hash canonical operational version content excluding manifest/digest, separate exported-base validation from stored-own-content verification, enforce files 0600/directories 0700 and trusted path/ownership/inode checks, use exclusive sibling temp/write/sync/checked-close/rename/parent-sync, make numbered history durable before atomic primary/manifest, and preserve standalone LKG and unknown post-rename durability. Pinned OTP 29.1.2 compile succeeded; all 63 focused EUnit cases and formatting checks pass. Added the module to the documentation inventory. Real post-apply permission denial remains a T010 integration gate.
- [X] T014 [P] Implement the independently surviving lifecycle guard in `src/config/opendsc_config_guard.erl` using the mechanism proven by T007; monitor authority and armed changes without owning writes, default-fence unknown outcomes, and ensure guard-loss detection plus the absolute fatal deadline survive the guard and application shutdown. Unexpected operational guard loss takes the bounded nonzero fatal path, never stale child restart; planned shutdown quiesces mutation admission and disarms only after terminal change state with no indeterminate warm effects, without misreporting pending persistence. Pass graceful/stalled/authority-death/guard-loss and clean-stop/no-delayed-halt subprocess tests before enabling runtime changes. Production guard subprocess controls pass for normal quiescent stop/no delayed halt, guard loss, authority loss, warm timeout and stalled supervisor stop; full app/config lifecycle ordering remains T020.
- [X] T015 Define all seven bounded configuration events and their exact spec fields in `src/logging/opendsc_log_events.erl`; preserve full actual peer lifecycle context and payload-free allowlists, and pass T008 event/privacy assertions without unrestricted exception fallback. Added strict typed filtering for configuration details and bounded structured change/reason records; included the existing `config.snapshot_invalid` source event in the registry contract. Pinned `rebar3 eunit --module=opendsc_events_tests` passes (4/4); `rebar3 fmt --check` passes.
- [X] T016 Define node/major `configuration_persistence_failed` and `configuration_last_known_good` in `src/alarms/opendsc_alarm_defs.erl` through existing alarm facilities; preserve distinct raise/clear conditions, fail explicitly on unsupported platform/alarm support, regenerate `docs/operations/log-events.md` and `docs/operations/alarms.md` with `scripts/gen_catalogues.escript` after T015, and pass T008 definition/catalogue assertions. Alarm definition EUnit passes (5/5), catalogue EUnit passes (10/10), and both generated catalogues pass `--check`.
- [X] T017 Establish `src/opendsc_config.erl` as the locally registered single-writer `gen_server`, using OTP's serialized call mailbox for accepted mutations once the API is added; define the internal attempt/action/inverse model and redact `format_status/1`. Validate startup version/digest inputs, compute high-water from validated known source/history IDs, and reject a boot snapshot that aliases a known version with different content. This task establishes the manager foundation only: attempt-time version reservation, gap preservation and caller-timeout semantics are tested in T021 and implemented in T024/T057; active-unpersisted restart protection is integrated and tested in T020/T039. Manager EUnit passes 6/6; formatting, xref and Dialyzer pass; documentation suite passes 9/9.
- [X] T018 Implement private generation-aware state in `src/peer/opendsc_registry.erl` and synchronous start metadata in `src/transport/opendsc_transport.erl` / `src/transport/opendsc_sctp_transport.erl`; live `peer_id`, `peer_revision` must "Compare selected configuration definition", `listener_id` is "Inbound endpoint owning the listen Ref; never inferred from source IP alone", `change_id` must "Correlate stage/compensation, including pre-return startup", `transport_ref`, `owner` retain "Existing exact observed association", `lifecycle` is "staged, eligible, retiring, terminal", and endpoint/capability fields retain "Actual validated network context"; add `read_concurrency` without exposing ETS and preserve registry uniqueness plus `restrict_connections=false`. Exact listener/revision admission, one-generation-per-Ref binding, retirement fencing and Ref-scoped joins pass the focused registry suite (39/39), with formatting, xref, Dialyzer and documentation CT (9/9).
- [X] T019 Replace shared bootstrap listen ownership in `src/diameter/opendsc_service.erl` with one dedicated Ref per assigned inbound endpoint, retaining outbound connect ownership and existing wrappers; register expected peer/revision before start, install no Ref for unassigned catalogue entries, bind CER admission to the assigned peer rather than global identity lookup alone, check actual local startup and keep stock TCP/SCTP framing/FSMs, same-IP identities, multihoming and per-peer SCTP parameter semantics. The service listener CT suite passes 2/2, including same-IP CER identity isolation, no Ref for an unassigned endpoint, and recovery of a staged listener assignment after bind failure; registry EUnit passes 40/40; formatting, xref, Dialyzer, documentation CT (9/9), and `git diff --check` pass.
- [X] T020 Integrate guard/config/registry/alarm/service startup order and planned quiescent stop/disarm in `src/opendsc_sup.erl`, `src/opendsc_app.erl` and `src/opendsc.app.src`; bootstrap from a validated prepared primary, commit only after resources succeed, prevent an ordinary configuration-manager restart from forgetting active-unpersisted state, make restarted registry/service obtain current desired state instead of captured peer lists, and promote the captured boot configuration only after public application-start confirmation, retaining a distinct pending recovery-write obligation on failure. Update shipped `config/sys.config` with required private `config_state_dir` and operator-owned operational-file placement outside release artifacts, make `config/peers.json` a valid schema-2 example with compatible dedicated listener references, and document initial private-state provisioning in `docs/configuration.md`; pass T009 bootstrap smoke cases using isolated copies/substitutions. Default-deny dispatch before commit; primary-to-LKG selection and recovery policy are completed in US4, with no empty-config substitution in the interim. The manager/store/supervisor/guard/routing selectors pass 125/125 EUnit cases, the five owned-node bootstrap CT cases pass, and docs CT passes 9/9; formatting, xref, Dialyzer and `git diff --check` pass. The full config suite continues to expose unfinished warm-operation and persistence/recovery cases assigned to later tasks.

**Checkpoint**: Shared unit/proof and T009 bootstrap smoke gates pass;
later-story CT assertions are authored and tracked, not passed or skipped.
The dedicated topology is now
the production startup design. No runtime API or partial foundation is F10
acceptance.

## Phase 3: User Story 1 - Change routes without restarting (Priority: P1)

**Goal**: A serialized hot update affects the next request, with one complete
configuration per request and honest version/persistence outcomes.
**Independent test**: Starting from valid primary/schema-2 peers, add a route,
observe the first post-acknowledgement request and concurrent/retried traffic,
then reject stale/invalid/cold candidates without effects.

### Tests first

- [X] T021 [P] [US1] Author API/version/hot-update assertions in `test/governance/opendsc_config_tests.erl` for two queued callers from V, missing/nonpositive/noninteger expected-version rejection, processing-time conflict including active-unpersisted W, JSON versus binary-key map equivalence, cold mixed rejection, all compiler diagnostics, identical-content new versions, exported-base metadata, caller timeout not cancelling a mutation, non-reused attempt-version gaps and alias rejection; include crash-status marker redaction.
- [X] T022 [P] [US1] Author `test/config/opendsc_config_snapshot_tests.erl` against the real capture/route/peer path, not immutable-map primitives: successful/rejected hot changes, concurrent readers and retries retain one version and never use a failed candidate; provide bounded generators/replay entrypoints ready for US2 warm traces.
- [X] T023 [P] [US1] Add runtime-route traffic assertions to `test/routing/opendsc_routing_SUITE.erl` for the first request after acknowledgement, F6 precedence/pools/default routes, old request crossing commit, and forbidden-target non-delivery; distinguish F1 base 3002 from relay outcomes and mandatory protocol errors.

### Implementation and independent validation

- [X] T024 [US1] Implement `apply(ExpectedVersion, Document)` hot processing in `src/opendsc_config.erl` through strict validate/prepare/commit/persist, checking expected active version at execution before side effects; reserve a positive version above all validated known source/history IDs only after precondition and candidate validation, never reuse reserved IDs after rejection/compensation, reject version/content aliases, and preserve outcome-unknown behavior when callers time out. Use exact API rejection/result shapes and bounded reasons, publish only after successful preparation, and visibly reject not-yet-integrated warm actions rather than treating them as successful no-ops before US2.
- [X] T025 [US1] Replace startup-route callback authority in `src/diameter/opendsc_diameter_cb.erl` with one captured `{opendsc, config}` snapshot carried through route planning, pick/prepare, every public `diameter:call/4` attempt and retries; compare pinned peer revisions to registry live eligibility without refreshing configuration mid-request or taking over transaction correlation/timers.
- [X] T026 [US1] Implement `snapshot/0` and `status/0` in `src/opendsc_config.erl` with explicit `not_ready`, active version/source, bounded phase/outcome and separate durability ledger; do not rewrite persistent_term for peer flaps/retries or allow status reads to authorize a second writer.
- [X] T027 [US1] Wire successful hot commits to the complete durable store and in-memory applied-version ledger in `src/opendsc_config.erl`; report applied-but-not-persisted without rollback on storage failure, raise the required condition, preserve identical-content apply as a new version, and never promote LKG on runtime persistence. US3 completes automatic retry/clear behavior; this checkpoint is not a deployable route-only substitute for F10.
- [X] T028 [US1] Run T021-T023 against the real path, compile/type-check the compatible schema facade and record request/version/negative-target evidence in `specs/010-runtime-configuration/quickstart.md`; do not mark warm/retry/recovery/rollback or complete F10 acceptance from this internal MVP.

## Phase 4: User Story 2 - Change peers with reversible warm actions (Priority: P1)

**Goal**: Add/edit/remove peers through the core API, using spare inbound
endpoints, bounded targeted disconnect and verified reverse compensation.
**Independent test**: Remove one of two live peers for TCP and SCTP with
cause-2 DPR/DPA/no-DPA, keep the other serving, add/reassign peers without
restart, then inject every mid-action/inverse failure.
**Prerequisites**: Foundation and US1; the critical failure assertions
already exist from T009 before engine integration.

### Tests first

- [X] T029 [P] [US2] Extend `test/config/opendsc_config_SUITE.erl` with API-driven inbound/outbound add/edit/remove, spare endpoint activation, occupied-port startup failure, unknown/conflicting/wrong-endpoint rejection, two-peer targeted teardown and endpoint swaps/reuse; test accepted/pending/duplicate owners and exact previous intent after each injected failure, preserving the original eight-case spike rather than replacing it with mocks. The warm selection passes 15/15, including these cases; the separate real TCP/SCTP lifecycle spike passed 8/8.
- [X] T030 [P] [US2] Extend `test/routing/opendsc_routing_SUITE.erl` and `test/peer/opendsc_registry_tests.erl` with real callback-window/candidate-traffic races before delayed peer-up delivery, commit/rejection/compensation, same-ID replacement and old-request retries; assert no overlapping usable connection, no replacement generation chosen by old requests, and no forbidden-target payload. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): registry cases for revision gates, duplicate candidates, replacement with late events and same-ID fencing pass, and the routing suite runs `same_id_retry`; the candidate-traffic and same-ID replacement races are asserted in `test/config/opendsc_config_SUITE.erl` (`candidate_before_peer_up`, `same_id_replacement`) rather than in the routing suite.
- [X] T031 [P] [US2] Add dedicated runtime SCTP multihoming and parameter-set cases to `test/transport/opendsc_sctp_SUITE.erl`: per-peer options, local/remote address checks, one Ref for the assigned multihomed endpoint, reassignment, resource failure and unchanged unrelated associations; unavailable SCTP remains an unmet gate.

### Implementation and independent validation

- [X] T032 [US2] Add targeted action execution and exact Ref inventory to `src/diameter/opendsc_service.erl`, using documented add/remove/service inspection and registry-owned monitors; carry change/peer revision before starts can callback, distinguish local startup failure from normal remote unavailability, and avoid service/manager/registry callback deadlocks. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): `outbound_local_start`, `warm_outbound_targeted` and `warm_api_changes` pass, proving exact-Ref local-start rejection with `econnrefused` left applied. No dedicated deadlock test exists; absence of callback deadlock is shown only by every warm case finishing inside its step budget.
- [X] T033 [US2] Build deterministic peer/endpoint reconciliation in `src/opendsc_config.erl` with execution support in `src/diameter/opendsc_service.erl`: exclusive endpoint claims, complete effective transport options and inverse records, retire/join all conflicting old refs before installs for swaps, and never disconnect an unchanged peer or overlap usable same-ID definitions. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): `warm_api_changes`, `warm_outbound_targeted` and `same_id_replacement` pass.
- [X] T034 [US2] Implement bounded remove/start completion and late-event fencing in `src/diameter/opendsc_service.erl` and `src/peer/opendsc_registry.erl`; cause 2 uses the existing disconnect callback per RFC 6733 sections 5.4.2-5.4.5, all accepted/pending owners must terminate, and add/remove return or one down event is insufficient. Use absolute `shutdown_budget(Bootstrap)` per flattened step, at most `max(1,A) * StepBudget` for A actions and separately for inverses; unresolved late side effects are fatal, not successful compensation. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run and queued-action deadline regression in `quickstart.md`): `late_start_result`, `pending_and_duplicate_join`, registry retirement and `queued_action_deadline` pass; the queued request returns `action_deadline_expired` without changing the listener Ref or interrupting relay.
- [X] T035 [US2] Integrate the serialized warm pipeline and intent-before-effect/completion-after-known-success ledger in `src/opendsc_config.erl`; arm the lifecycle guard before effects, keep the old snapshot visible throughout, commit one complete snapshot only after every required action succeeds, and enter applied history/log success only on commit. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): `warm_step_failures` (failure after each of three actions), `candidate_before_peer_up` and the five `warm_condition_*` cases pass.
- [X] T036 [US2] Implement reverse compensation in `src/opendsc_config.erl` using `src/diameter/opendsc_service.erl`: remove/join new refs before restoring full old parameters under fresh refs, release staged endpoint claims, restore exact prior contents/version/revisions/transport intent, and report `rolled_back` only after verified restoration without resurrecting old sockets or in-flight work. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): `warm_step_failures` and `inverse_failure` pass, with manager cases `compensated_attempt_is_excluded_from_history` and `guard_expired_compensation_never_reports_rollback`.
- [X] T037 [US2] Complete ingress and egress revision/default-deny gates in `src/diameter/opendsc_diameter_cb.erl` and `src/peer/opendsc_registry.erl`; derive application authority from the captured snapshot with no post-put activation step, prevent retired-owner reconnect and stale-event demotion, retain mandatory protocol responses, and keep unaffected peers usable. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): `candidate_before_peer_up`, `same_id_replacement`, `wildcard_ipv4`, `wildcard_ipv6` and the registry revision/retirement cases pass.
- [X] T038 [US2] Expose full warm add/edit/remove/reassignment through `src/opendsc_config.erl` `apply/2`, replacing T024's interim warm rejection only after T032-T037 gates pass; inbound references select existing cold catalogue capacity, outbound additions require no listener slot, and mixed routes/peers remain one atomic candidate. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): `warm_api_changes` exercises add/edit/remove/reassignment through `apply/2` and passes.
- [X] T039 [US2] Wire restoration failure, action-outcome uncertainty, authority death, unexpected guard loss and shutdown-during-change through the independent T007/T014 mechanism in `src/config/opendsc_config_guard.erl`, `src/opendsc_sup.erl`, `src/opendsc_config.erl` and `src/peer/opendsc_registry.erl`; fence application traffic and stop the disposable test node nonzero within the separate `shutdown_budget(Bootstrap) + 1000` fatal bound, including guard loss with active-unpersisted state and stalled application teardown, never restart into stale durable state or emit rollback success. Preserve T007 clean-stop/no-delayed-halt assertions. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): `authority_loss`, `guard_loss`, `inverse_failure`, `shutdown_during_warm` and `late_start_result` pass in disposable nodes, with the guard module's `guard_loss_unpersisted`, `guard_loss_stalled`, `stalled_shutdown` and `stalled_fence` subprocess cases.
- [X] T040 [US2] Extend `test/config/opendsc_config_snapshot_tests.erl` generators to real successful/failed/compensated warm changes and same-ID replacements; pin decisions across all request attempts, observe zero mixed/failed candidate versions, and keep fatal-compensation tests in disposable nodes rather than killing a property runner. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): the 100-step seeded real trace (`warm_snapshot_traces`, seed 41) and `same_id_retry` pass; they live in `test/config/opendsc_config_SUITE.erl`, not in the snapshot module.
- [X] T041 [US2] Run the US2 API, registry, routing, SCTP, compensation/fatal and existing concurrent-shutdown regressions, recording exact results in `specs/010-runtime-configuration/quickstart.md`; retain targeted two-outbound-peer and inbound proofs, pending-CER joins, no-DPA bounds, duplicate/late events and F1/F3 rejection distinctions. Reconciled 2026-11-12 (see the regression evidence and queued-action deadline result in `quickstart.md`): registry EUnit 56/56, warm lifecycle CT 21/21, SCTP CT 13/13, and queued-action CT 1/1 pass; the full CT run additionally reports the configuration and routing suites pass, with failures isolated to legacy F10 startup fixtures in T065.

## Phase 5: User Story 3 - Keep service active through persistence failure (Priority: P1)

**Goal**: Keep committed changes active after storage failure, expose pending
status and alarm, allow further changes and persist only the latest required state.
**Independent test**: Deny storage after apply, commit A then B, restore it,
and observe durable B with correct history/recovery obligations and alarm clear.
**Prerequisites**: Foundation/US1; warm variants additionally use US2.

### Tests first

- [X] T042 [P] [US3] Extend manager assertions in `test/governance/opendsc_config_tests.erl` for single-timer serialized retries, obsolete timer/result delivery, active versus durable versions, allowed subsequent updates, no extra apply version/event on retry, and independent older proven-startup recovery obligations. The manager performs writes synchronously, so there is no asynchronous result message; stale timer tokens are tested. The pinned manager EUnit module passes 137/137.
- [X] T043 [P] [US3] Complete real-storage CT failures in `test/config/opendsc_config_SUITE.erl`: genuine unprivileged `eacces` introduced after apply/before persist with restored permissions, deterministic full/open/write/sync/rename/cleanup failures, A/B newer changes during failure, and major alarm/log transitions; do not pass root-bypassed permissions or a preparation-only rejection as applied-but-not-persisted. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): `permission_stale_retry` (asserted unprivileged `eacces` after commit, A then B, restored permissions) and the 12-point `storage_failure_matrix` pass with alarm and log transitions.

### Implementation and independent validation

- [X] T044 [US3] Implement the obligation/retry queue in `src/opendsc_config.erl`: current publication is "Latest active document plus required retained history", recovery promotion is "Exact configuration proven by the last successful startup", and retry is "One timer/attempt at a time; reread current target, not captured old payload"; serialize physical writes with mutations and prevent an older retry or recovery write from overwriting newer primary state. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): `permission_stale_retry`, `recovery_obligation` and manager case `retry_preserves_older_startup_recovery_obligation` pass.
- [X] T045 [US3] Complete durable status/outcome bookkeeping in `src/opendsc_config.erl` and `src/config/opendsc_config_store.erl`: acknowledged durable version is "Exact last completely acknowledged primary/history publication", pending/uncertain reason is "Bounded code; post-rename sync failure is not acknowledged success"; keep applied versions serving, distinguish already-renamed primary from pending history/recovery/cleanup, and never return a rollback-shaped error after commit. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): `storage_failure_matrix` asserts active versus persisted version and pending obligations per fault point; manager sync-uncertainty cases pass.
- [X] T046 [US3] Drive persistence major raise/clear and `config.persistence_failed` / `config.persisted` through existing definitions from `src/opendsc_config.erl`; clear only after all current required obligations finish, preserve a newer pending alarm after obsolete success, and keep recovery-from-LKG as a separate condition rather than clearing it on fallback persistence. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): raise/clear and `config.persistence_failed` / `config.persisted` are asserted in `storage_failure_matrix` and `permission_stale_retry`; the manager alarm-retry cases pass.
- [X] T047 [US3] Finish interruption/crash/cleanup retry integration in `src/config/opendsc_config_store.erl` and `src/opendsc_config.erl` using the preauthored T006/T010 fault matrix; never publish partial manifests, activate orphans, prune required recovery/history, lose uncertain durability or permit late writers after authority failure. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): the 17-point `publication_crashes` crash/restart sequence and the manager restart/cleanup recovery cases pass.
- [X] T048 [US3] Run storage/manager failure tests plus the T010 storage-publication crash cases and US2-backed warm-update variants; T010 startup/fallback/promotion cases run at T056 and history/rollback cases at T063, not as prerequisites here. Record current/durable versions, real permission outcome, retry ordering and exact condition transitions in `specs/010-runtime-configuration/quickstart.md` without claiming physical power-loss certification. Reconciled 2026-11-12: the storage/manager matrix, publication-crash cases and hot-change retry are recorded in the 2026-11-12 reconciliation run; `storage_failure_warm` additionally passes 1/1, proving an inbound-peer addition and route switch remain active during a primary `enospc`, then persist on retry and clear the persistence alarm.

## Phase 6: User Story 4 - Start safely from valid recoverable configuration (Priority: P1)

**Goal**: Migrate and validate both startup sources, recover without repairing
primary automatically, and promote only a configuration proven by successful boot.
**Independent test**: Corrupt/miss/deny primary, use valid LKG unchanged, reject
both invalid, migrate legacy endpoints explicitly, and exercise promotion failures.
**Prerequisites**: Foundation/US1 and US3 recovery-write retry semantics.

**Checkpoint scope**: T056 covers startup and apply-based recovery. The
rollback-repair branch of US4 scenario 6 / SC-009 is mandatory cross-story
acceptance owned by T058/T063 after rollback implementation, not a prerequisite
to US5. Do not mark that branch passed or skipped at T056.

### Tests first

- [X] T049 [P] [US4] Complete legacy fixture/fuzz coverage in `test/config/opendsc_config_schema_tests.erl` for every accepted address/route shorthand/SCTP form, unversioned schema 1 to 2, generated/explicit endpoint IDs, ambiguous/shared assignment, mapping type/reference errors and different primary/LKG peer sets; preserve identities/routes and reject whole invalid sources without silent endpoint selection or dropped entries. The pinned schema EUnit module passes 21/21, including 128 seeded valid/invalid legacy-form trials and device-compatible endpoint inference; startup/recovery integration remains T050/T056.
- [X] T050 [P] [US4] Complete startup/lifecycle assertions in `test/config/opendsc_config_SUITE.erl`: invalid/unreadable/missing primary, valid/invalid/unusable LKG, byte-preserving fallback and zero primary repair/retry, failed-start non-promotion, later successful valid-primary startup, explicit identical-content apply repair, pending LKG promotion followed by a newer runtime version and missing alarm support. Rollback-repair assertions belong to T058 and pass at T063, not T056. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): `fallback_untouched`, `neither_source`, `startup_promotion`, `recovery_obligation` and `bootstrap_failed_start_no_lkg` pass. Unusable-primary-without-recovery and missing-alarm-support are asserted at manager EUnit level (`startup_refuses_unusable_primary_without_recovery`, `startup_requires_alarm_support_before_confirming`), not in the CT suite.

### Implementation and independent validation

- [X] T051 [US4] Implement primary-then-LKG loading/validation/migration/preparation in `src/opendsc_config.erl` with `src/config/opendsc_config_store.erl` / `src/opendsc_app.erl`; validate managed metadata/referenced history and current resources for each source, expose the selected source/version, reject both-unusable startup, and never choose highest orphan, empty peers or a partially valid document. Reconciled 2026-11-12: primary/LKG selection and both-unusable refusal remain covered; `startup_resource_fallback` now verifies real listener failure selects a valid LKG, exposes its source/version, preserves both primary and LKG bytes, and serves traffic from the recovered topology.
- [X] T052 [US4] Finish cross-source legacy import integration in `src/config/opendsc_config_schema.erl` and `src/opendsc_config.erl`, closing T049 fixture gaps: use the cold map only for schema-1 import, infer only unique compatible exclusive assignment, allow mapping entries for peers absent from that source, persist resolved schema-2 references and emit bounded `config.migrated` with source/target schema and known version without implying activation; document coordinated cold remote endpoint migration, not transparent warm conversion. Managed schema-1 primary and referenced history are now digest-validated, mapped independently, rewritten as schema 2 with fresh versions, and covered by `startup_legacy_managed_primary`; migration emits no `config.applied`. The focused startup/fallback selectors pass 5/5, configuration/schema/store/manager EUnit passes 247/247, and formatting, xref and Dialyzer pass.
- [X] T053 [US4] Complete captured-startup LKG promotion in `src/opendsc_app.erl`, `src/opendsc_config.erl` and `src/config/opendsc_config_store.erl`; public application confirmation plus successful resources is required, later runtime apply never changes the promotion target, failed startup/write preserves prior valid LKG, and required older recovery promotion remains separately retryable without replacing newer primary. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): `startup_promotion` and `recovery_obligation` pass, with manager promotion-retry cases.
- [X] T054 [US4] Implement fallback `config.loaded_last_known_good` and major recovery raise/clear policy in `src/opendsc_config.erl`: fallback performs zero primary rewrites/primary-repair retries, required history/recovery obligations keep their ordinary failure handling, and only explicit valid applied-and-persisted update/rollback or later valid-primary startup clears recovery; identical-content apply deliberately creates/persists a new version. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): `fallback_untouched` asserts untouched primary bytes, the recovery alarm and its clear only after an explicit identical-content apply; manager fallback cases pass.
- [X] T055 [US4] Complete restart/current-state integration tests and fixes in `src/opendsc_sup.erl`, `src/diameter/opendsc_service.erl` and `test/config/opendsc_config_SUITE.erl`: registry/service restart obtains latest active desired state, not stale supervisor peers; authority death cannot silently lose active-unpersisted state via child restart, and partial boot neither exposes requests nor promotes LKG. `authority_loss` and failed-start non-promotion remain covered; new `registry_restart_after_apply` applies a route to peer `c`, restarts the registry through its supervisor, and proves both registry and service restart while the new version and relay path remain active. Focused CT passes 1/1.
- [X] T056 [US4] Run T049/T050 and T010 startup/fallback/promotion cases, including legacy, malformed-source, recovery-alarm, apply-based repair and lifecycle assertions; record source/version, untouched-primary observations and migration mapping evidence in `specs/010-runtime-configuration/quickstart.md`, keeping neither-source refusal and unsupported-platform failures explicit. Record US4 scenario 6 / SC-009 rollback repair as outstanding T058/T063 cross-story acceptance; no rollback assertion must pass to enter US5. The schema legacy EUnit module passes 21/21; eight startup/fallback/migration CT selectors pass, covering untouched fallback, neither-source refusal, promotion, resource fallback, managed migration, registry/service restart, recovery obligation and failed-start non-promotion. Rollback-repair remains assigned to T058/T063.

## Phase 7: User Story 5 - Inspect history and explicitly roll back (Priority: P2)

**Goal**: Inspect retained/durable versions and reapply retained or LKG contents
as a new version through the same complete guarded pipeline.
**Independent test**: Apply more than N versions, retain exactly N plus
independent LKG, export and roll back, then reject stale/unusable targets safely.
**Prerequisites**: US1-US4; rollback reuses warm, persistence and recovery behavior.

### Tests first

- [X] T057 [P] [US5] Author history/export/version assertions in `test/governance/opendsc_config_tests.erl`: positive high-water IDs across valid primary/history/LKG, rejected/compensated attempts excluded, gaps permitted, immutable content versus mutable persistence status, exactly newest N including active, standalone LKG outside N, canonical protected exports and runtime exported-base versus stored-own digest validation. The manager EUnit module passes 137/137; compensation bookkeeping uses service/registry stand-ins, not live transport evidence.
- [X] T058 [P] [US5] Complete `test/config/opendsc_config_SUITE.erl` rollback cases for retained/LKG targets, newly assigned version/source provenance, stale expected version, missing/tampered/pruned/incompatible endpoint resources, warm inverse failure, pending persistence and identical-content recovery repair; explicitly own US4 scenario 6 / SC-009 rollback-repair assertions deferred from T050/T056, including recovery-alarm clear only after applied-and-persisted rollback. Assert no bypass of validation, admission, compensation or condition policy. `history_pending_rollback` covers LKG provenance, stale version, pending persistence and retention; manager EUnit covers unavailable/tampered/rehashed targets. New CT cases prove occupied endpoint rollback compensation (`rollback_incompatible_resources`), bounded fail-closed warm inverse failure (`rollback_inverse_failure`), and fallback recovery alarm retention until rollback persistence (`fallback_rollback_repair`). The four rollback CT selectors pass 4/4 and manager EUnit passes 150/150.

### Implementation and independent validation

- [X] T059 [US5] Implement `history/0` and `export/1` in `src/opendsc_config.erl` using `src/config/opendsc_config_store.erl`; expose newest N summaries with independent LKG availability and per-version persistence state, return explicit unavailable errors, export only canonical validated configuration/references, and never leak live/secret/request state or permit metadata edits to allocate versions/history. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): `history_pending_rollback` and the manager export cases pass.
- [X] T060 [US5] Complete retention/high-water indexing in `src/opendsc_config.erl`: newest N applied including active, independent LKG, immutable contents with separate persistence progress, all currently known validated IDs considered, no rejected/rolled-back candidates in history and no impossible promise to recover lost unpersisted versions after restart. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): newest-3-of-5 retention with independent LKG passes in `history_pending_rollback`; manager indexing and compensated-attempt exclusion cases pass.
- [X] T061 [US5] Implement `rollback(ExpectedVersion, TargetVersion)` in `src/opendsc_config.erl` by checking expected active version first, verifying retained/LKG integrity, stripping target-managed metadata and revalidating/repreparing contents through the ordinary guarded apply pipeline; allocate a new version with source provenance and preserve failure/persistence semantics. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): `history_pending_rollback` and the manager rollback cases pass.
- [X] T062 [US5] Complete retention cleanup in `src/config/opendsc_config_store.erl` and `src/opendsc_config.erl` with the rule "Remove unreferenced obsolete files after durable manifest commit"; preserve current referenced history and standalone LKG, keep cleanup failures pending/alarmed, exclude files awaiting cleanup from API-retained count and prevent pruning before replacement durability. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): cleanup fault points in `storage_failure_matrix` / `publication_crashes` and the manager retention-cleanup recovery cases pass.
- [X] T063 [US5] Run history/export/rollback and pending-storage/recovery combinations, including more than N applies and warm rollback; pass T058's deferred US4 scenario 6 / SC-009 rollback-repair branch and all T010 history/rollback cases, completing recovery acceptance without weakening T056's earlier subset. Record target/new version, retained count, independent LKG and truthful persistence/condition outcomes in `specs/010-runtime-configuration/quickstart.md`. `history_pending_rollback` and the three new rollback integration cases pass together 4/4; manager history/rollback EUnit passes 150/150. The record includes target/new versions, three-version retention, independent LKG, pending-to-persisted transition and recovery-alarm clear only after successful persistence.

## Phase 8: Polish and cross-cutting acceptance

**Purpose**: Close whole-feature regression, documentation, independent
interoperability and exact repository acceptance; no partial deployment claim.

- [X] T064 Run at least 1000 bounded malformed schema/API trials and 100 bounded real request/route/peer change traces from `test/config/opendsc_config_schema_tests.erl` / `test/config/opendsc_config_snapshot_tests.erl`, retaining safe seed/replay/minimized cases and covering success, rejection and compensation; demonstrate relevant negative controls in isolated test work only, restore them, and keep fatal cases confined to `test/config/opendsc_config_guard_tests.erl` subprocesses. Reconciled 2026-11-12: the 1,000 seeded malformed inputs and 100 real warm steps (seed 41) pass; the isolated `oracle_negative_controls` CT case now passes 1/1. Fatal guard evidence remains in owned-node subprocess tests.
- [X] T065 Update directly affected startup/fixture expectations in `test/support/opendsc_alarm_disk_test_support.erl`, `test/support/opendsc_s6a_peer.erl`, `test/peer/opendsc_peer_SUITE.erl`, `test/routing/opendsc_routing_SUITE.erl` and `test/transport/opendsc_sctp_SUITE.erl`, plus other directly affected fixtures found by focused regression runs: supply private state directories/dedicated endpoints, expect intentional strict F10 whole-source rejection and preserve all existing routing/admission/privacy/DPR assertions rather than weakening them to accommodate the new manager. The fuzz suite now uses private state, schema-2 documents and dedicated peer endpoints; startup diagnostics distinguish decoder detail from manager refusal, and the independent expectations reflect endpoint-scoped admission (`source` => `unknown_address`, outbound-only identity => `identity_mismatch`). `opendsc_fuzz_SUITE` passes 5/5. The full Common Test run passes 203 tests with one Windows-only skip; the SCTP-unavailable startup case asserts the bounded fallback failure when no configuration manager/LKG is available. Existing private-state/compatibility, peer, routing, SCTP, privacy, DPR and fatal-stop fixture assertions remain in place.
- [X] T066 [P] Complete public module/function/type/callback documentation alongside `src/opendsc_config.erl` / `src/config/opendsc_config_schema.erl` / `src/config/opendsc_config_store.erl` / `src/config/opendsc_config_guard.erl`, update `docs/configuration.md` and `test/fixtures/documentation-inventory.config` reader classifications for every cold/warm/hot setting/default/validity rule, and document exact API/status/timeout/rollback/export behavior without unsupported REST/CLI claims. Complete T020's shipped-template/private-state provisioning reference, including operator-owned paths, protected seed placement and dedicated listener references; cross-check it against T009's passing bootstrap smoke cases. The schema and every affected module table now distinguish cold bootstrap settings, format metadata, warm peer/endpoint changes and hot route changes; invalid operational documents are documented as whole-document rejection. The reader inventory describes runtime-class distinctions and context collisions. Documentation CT passes 9/9, schema EUnit passes 21/21, and `rebar3 fmt --check` passes.
- [X] T067 [P] Update `docs/development/architecture.md`, `docs/architecture.md`, `docs/adr/0011-f10-dedicated-inbound-listeners.md`, `docs/security/threat-model.md` and `docs/operations/lifecycle.md` with actual owner/supervisor/guard lifetime, snapshot/revision gates, dedicated listener capacity/cold migration, protected state and fail-closed consequences; preserve F9 STOP and distinguish implemented evidence from proposed work. The startup listener-failure limitation and current focused evidence are explicit; documentation CT passes 9/9.
- [X] T068 [P] Update `README.md`, `CHANGELOG.md` and `docs/increments/F10.md` with actual feature/configuration/migration status and evidence pointers, preserving README validator rules and the F1 T051 waiver; keep F10 acceptance pending until T070-T072 succeed and do not stage/revert unrelated F7 work. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): README, changelog and `docs/increments/F10.md` describe F10 as in progress with acceptance open, and `check_readme.escript --check` passes.
- [X] T069 Regenerate and check `docs/operations/log-events.md` / `docs/operations/alarms.md` from `src/logging/opendsc_log_events.erl` / `src/alarms/opendsc_alarm_defs.erl` with `scripts/gen_catalogues.escript`; verify every seven-event outcome and both alarm raise/clear/operator actions, then run all documentation/privacy/negative-control checks including annotated examples and guide links. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): `gen_catalogues.escript --check` and the documentation suite pass.
- [ ] T070 (optional external evidence) Verify runtime route activation and targeted graceful removal against an independent Diameter implementation and record exact versions/topology/commands/privacy-safe results in `docs/interop/f10-runtime-configuration.md` if an external lab is available; register and cross-link the report when it exists. Missing external peers, SCTP, or correlated external observations do not block F10 acceptance and must not be used to replace required local synthetic tests. Reconciled 2026-11-12: the partial report is registered and cross-linked; TCP peers were admitted; removing HSS applied/persisted version 2, sent DPR, left MME connected without DPA timeout; re-add applied/persisted version 3 and HSS reconnected. The user reported successful ULR/ULA, but no correlated routing events were recorded. SCTP HSS admitted; MME SCTP, exact external build versions and runtime command transcript remain unverified. These are optional external-evidence gaps.
- [ ] T071 Run the exact ordered acceptance sequence in `docs/development/testing.md` on pinned OTP/rebar3, using one freshly resolved run-specific `REBAR_BASE_DIR` for coverage begin, EUnit and CT, freshness check and combined handwritten-core coverage >=80%; include full formatting/compile/xref/Dialyzer, dependency check/audit, generated catalogue/README checks and strict ExDoc, serialize resource-heavy suites, and record commands/exits/coverage/external failures in `specs/010-runtime-configuration/quickstart.md` without broad `_build` deletion, stale exports, new exclusions or clean results from unavailable scanners. Reconciled 2026-11-12: the ordered run passed through dependency check with 81.70% combined coverage, then exited 2 at the then-incomplete inventory audit. On 2026-11-13 F2 T007 inventory was proven complete, but T010's latest all-group default scan exits 1 / vulnerable. The current-checkout retry fails dependency check because the existing `_build/default/plugins` inventory differs from the lock; no test-profile check or audit ran. See the 2026-11-13 quickstart reconciliation.
- [ ] T072 Close the 22-FR/12-SC and 20-scenario traceability below against actual local synthetic test evidence in `specs/010-runtime-configuration/quickstart.md`, `docs/increments/F10.md` and `specs/010-runtime-configuration/tasks.md`; update final README/status wording only after required local tests and ordered repository acceptance gates pass, recheck affected documentation/README/catalogues, and report F10 not deployable when required evidence or services remain unavailable. Optional independent interoperability does not gate completion. Partial 2026-11-12 reconciliation is recorded in the quickstart and increment: FR-001-FR-021 have local evidence mapped to implementation/assertion tasks, all 12 SC and 20 story scenarios are mapped to checkpoint evidence; FR-022's optional external evidence is incomplete, and T071 remains open.

## Dependencies and execution order

### Phase and story graph

All stories require the complete foundation, including a passing guard
feasibility/implementation proof. Numeric order is the safe default because
several stories edit the same authority, service and CT suite.

<!-- example: illustrative; story prerequisites, not executable shell commands -->
```text
Setup T001-T003
  -> Foundation tests/proof T004-T010
  -> Shared implementation T011-T020
  -> US1 T021-T028
       -> US2 T029-T041
       -> US3 T042-T048 -> US4 T049-T056
       -> US2 + US3 + US4 -> US5 T057-T063
  -> all five stories -> cross-cutting T064-T072
```

US3's hot/storage core is logically independent of US2 after US1; its warm
matrix waits for US2. US4 requires US3's retry/obligation semantics. US5
requires the four P1 implementation checkpoints because it reuses full apply,
retained/LKG sources and pending-persistence policy; US4's rollback-repair
acceptance is deferred to T058/T063, not required before US5. These are real
shared-engine dependencies, not permission to implement one API twice.

### Task prerequisites

Every listed predecessor is required; ranges include both ends. Transitive
phase barriers apply even when not repeated. Test-authoring dependencies are
mandatory before their corresponding implementation, not deferred polish.

| Task or group | Required predecessors |
| --- | --- |
| T001 | None |
| T002 | T001 |
| T003 | T002 |
| T004-T008 | T003; may author in parallel on their separate files |
| T009 | T003, T007 support complete; may author alongside other independent work only after these prerequisites |
| T010 | T004-T009 authored; T007 lifetime feasibility demonstrated |
| T011 | T001, T004-T010 |
| T012 | T011 |
| T013, T014 | T012; respective T006/T007 assertions exist |
| T015 | T012, T008 |
| T016 | T015, T008 |
| T017 | T013-T016 |
| T018 | T017, T005 |
| T019 | T018, T001, T011 |
| T020 | T019, T013-T017 |
| T021-T023 | T020 |
| T024 | T021-T023 |
| T025 | T024 |
| T026 | T025 |
| T027 | T026, T013 |
| T028 | T027; T021-T023 pass |
| T029-T031 | T028 |
| T032 | T029-T031, T009, T014 |
| T033-T040 | Each requires the immediately preceding task; T040 also requires T022 |
| T041 | T040; T009 and T029-T031 pass |
| T042, T043 | T028, T010; execute after US2 in the default sequential schedule |
| T044 | T042, T043 |
| T045-T047 | Each requires the immediately preceding task |
| T048 | T047, T041 for warm variants; T010 storage-publication and T042-T043 cases pass, excluding startup/fallback/promotion and history/rollback cases |
| T049 | T028, T011 |
| T050 | T048, T010 |
| T051 | T049, T050 |
| T052-T055 | Each requires the immediately preceding task |
| T056 | T055; T049-T050 and T010 startup/fallback/promotion cases pass; no rollback acceptance prerequisite |
| T057, T058 | T028, T041, T048, T056 |
| T059 | T057, T058 |
| T060-T062 | Each requires the immediately preceding task |
| T063 | T062; T057-T058 and T010 history/rollback cases pass, including deferred US4 scenario 6 / SC-009 rollback repair |
| T064 | T028, T041, T048, T056, T063 |
| T065 | T064 |
| T066-T068 | T065; may edit separate documentation/source files in parallel |
| T069 | T066-T068 |
| T070 | T069 |
| T071 | T070, all story checkpoints |
| T072 | T071, T070; all requested acceptance evidence passes |

T013/T014 edits can run together after T012; T015 can also be authored after
T012 but is deliberately not marked parallel because event/catalogue work
must remain coordinated with T016. Run verification commands serially when
they share a build directory or network fixtures. T066-T068 must not add
concurrent ExDoc registrations; the new report registration belongs to T070.

## Parallel examples by user story

These are authoring batches only, after the stated predecessors, not
instructions to launch agents or run shared network suites concurrently.

| Story | Independent authoring batch | Why safe |
| --- | --- | --- |
| US1 | T021 + T022 + T023 after T020 | Governance API tests, snapshot property module and routing suite are distinct files |
| US2 | T029 + T030 + T031 after T028 | Config CT, routing/registry tests and SCTP suite do not overlap |
| US3 | T042 + T043 after T028/T010, default after T041 | Manager-unit assertions and real-storage CT edit separate files |
| US4 | T049 + T050 after their prerequisites | Schema legacy cases and startup CT edit separate files |
| US5 | T057 + T058 after all P1 stories | History-unit and rollback CT assertions edit separate files |

Do not parallelize production story edits to `src/opendsc_config.erl`,
`src/diameter/opendsc_service.erl`, or successive edits of
`test/config/opendsc_config_SUITE.erl`. There is no independent-worker
assumption for the single configuration authority.

## Traceability and local acceptance

This table maps requirements to implementation **and assertions**; the task
checkboxes are not substitutes for recorded test results.

| Requirement | Main tasks | Success criteria |
| --- | --- | --- |
| FR-001 | T017, T020-T021, T024, T026, T038, T057-T061 | SC-004, SC-008 |
| FR-002 | T004, T011, T019, T029, T031, T038 | SC-003, SC-004 |
| FR-003 | T004, T011, T021, T049, T052, T064 | SC-004, SC-010 |
| FR-004 | T004, T012, T019, T021, T024, T029, T032 | SC-004 |
| FR-005 | T023-T025, T028, T070 | SC-001 |
| FR-006 | T001, T009, T019, T029-T039, T041 | SC-003, SC-005 |
| FR-007 | T004, T011, T021, T024, T029, T038 | SC-004 |
| FR-008 | T005, T009, T012, T018, T022-T025, T030, T035, T037, T040 | SC-001, SC-002 |
| FR-009 | T009, T017, T029, T033-T036, T040-T041 | SC-005 |
| FR-010 | T007, T009, T014, T020, T036, T039, T041 | SC-005 |
| FR-011 | T006, T010, T013, T027, T043, T045-T048 | SC-006 |
| FR-012 | T010, T042-T048, T053, T058, T061 | SC-007 |
| FR-013 | T012, T017, T021, T027, T057, T060-T061 | SC-008 |
| FR-014 | T006, T010, T013, T057-T060, T062-T063 | SC-008 |
| FR-015 | T010, T058, T061, T063 | SC-004, SC-008 |
| FR-016 | T004, T011, T049, T051-T052, T056, T064 | SC-010 |
| FR-017 | T010, T020, T050-T051, T054-T056, T058, T063 | SC-009 |
| FR-018 | T006, T010, T013, T020, T050, T053, T056 | SC-009 |
| FR-019 | T008, T015-T016, T027, T035-T036, T042-T048, T052-T054, T069 | SC-006, SC-011 |
| FR-020 | T004, T006, T008, T011, T013, T017, T021, T043, T059, T064, T067, T069 | SC-011 |
| FR-021 | T005, T009, T018-T019, T023, T025, T029-T041, T055, T065 | SC-002, SC-003 |
| FR-022 | T070-T072 | SC-012 |

| Story and scenario count | Independent checkpoint |
| --- | --- |
| US1: 3 | T028: next-request route, coherent concurrent reads, stale/invalid/cold rejection |
| US2: 5 | T041: targeted graceful teardown, every-step compensation, candidate traffic exclusion, fatal restoration, spare-endpoint addition |
| US3: 3 | T048: applied-not-persisted truth, newer updates/retries, all-obligation alarm clear |
| US4: 6 | T056: untouched-primary fallback, neither-valid refusal, explicit legacy import, invalid-source rejection, startup-only promotion, apply/startup recovery clear; scenario 6's rollback-repair branch closes at T063 via T058 |
| US5: 3 | T063: last-N/independent LKG, rollback new version/source, unusable-target rejection |

## Implementation strategy

### MVP first

Complete setup/foundation and US1, then stop to validate T028 as an **internal
development MVP** from a valid primary. This is not a deployable F10 or an
exception to peer/persistence/recovery obligations. Interim unsupported warm
work must reject visibly; it cannot silently succeed. Do not advertise missing retries, fallback, or rollback as complete; optional
external interoperability must be labeled as evidence rather than acceptance.

### Incremental delivery

Implement and validate US2, then US3, US4 and US5 in default numeric order.
The early test/proof gate prevents compensation/persistence/fatal-stop
assertions from being invented after their implementation. Unit or document
edits may use the parallel batches; shared authority and resource-heavy
validation remain serialized. Stop and record a genuine unsupported public
interface or failed feasibility gate instead of bypassing it.

After all story checkpoints, finish cross-cutting documentation and the
complete ordered local acceptance run. External interoperability is optional.
T072 is the full-feature acceptance checkpoint. Unavailable required
scanners or unresolved required evidence leave the relevant tasks open and
F10 not deployable. This task-generation command neither starts
implementation nor creates commits.

## Phase 9: Convergence

Reconciled on 2026-11-12. These four entries came from a convergence pass and
overlap the original tasks. They are kept as identifiers only: remaining work
is tracked on the original tasks named in each entry, and nothing here should
be counted or scheduled separately. Open after reconciliation: T070-T072.

- [X] T073 Diagnose and fix the `sctp_relay` case in `test/transport/opendsc_sctp_SUITE.erl` (two dedicated inbound SCTP listeners answered 3002). Fixed; the SCTP suite passes.
- [X] T074 Verify the already-implemented US2 warm pipeline against T029-T041. Superseded by the 2026-11-12 reconciliation: status is tracked only on T029-T041, where T034 and T041 remain open.
- [X] T075 Implement the US3-US5 behaviour that failed in `opendsc_config_SUITE` (`permission_stale_retry`, `fallback_untouched`, `recovery_obligation`, `history_pending_rollback`). Those cases pass; remaining US3-US5 work is tracked only on T048, T051, T052, T055, T056, T058 and T063.
- [X] T076 Re-run `rebar3 eunit`, `rebar3 ct` and `rebar3 fmt --check` in one `REBAR_BASE_DIR` and record exact results in `specs/010-runtime-configuration/quickstart.md`. On OTP 29.1.2/rebar3 3.28.0 with the repository's default `_build` base: EUnit 759/759, Common Test 203 passed with one Windows-only skip, and formatting check passed.

## Phase 10: Convergence

- [X] T077 Resolve the strict ExDoc references to excluded F9/F10 specification artifacts by correcting links or making the referenced documentation available to ExDoc; require `rebar3 ex_doc --ex_doc scripts/ex_doc_strict.escript` to pass without unresolved links, per Constitution XII (partial; CRITICAL). The four affected documentation files now use canonical GitHub links; strict ExDoc passes on OTP 29.1.2/rebar3 3.28.0 (2026-11-12; see quickstart).
- [ ] T078 (optional external evidence) Verify runtime route activation and targeted graceful peer removal against an independent Diameter implementation and record versions, topology, commands and privacy-safe observations if an external lab is available. Synthetic tests remain the required acceptance basis; external results supplement but do not gate F10. A source-tree run exercised TCP route removal/re-add with external MME/HSS peers, but the reported ULR/ULA has no correlated F10 routing logs; MME SCTP and exact external implementation versions remain unverified. See the partial evidence in `quickstart.md`; no interoperability claim.
- [ ] T079 Resolve acceptance blockers and run the complete ordered acceptance sequence from `docs/development/testing.md` on pinned OTP 29.1.2/rebar3 3.28.0, including fresh combined coverage and threshold, dependency checks/audit and strict ExDoc; record every command, exit status, coverage result and unavailable external service in the quickstart, per plan: ordered acceptance (partial). The 2026-11-12 run passed through dependency check (EUnit 759/759, CT 203 passed/one Windows-only skip, combined coverage 81.70%, threshold passed), then stopped at the then-incomplete inventory audit. F2's 2026-11-13 evidence now closes T007 but its all-group default audit returns exit 1 / vulnerable. A current-checkout retry instead fails dependency check because the existing `_build/default/plugins` does not match the lock; no test-profile check or audit ran. See the 2026-11-13 quickstart reconciliation.
- [ ] T080 Reconcile all 22 functional requirements, 12 buildable success criteria and 20 acceptance scenarios against recorded implementation and acceptance evidence; update final status only after T078-T079 gates are satisfied, per T072 (partial).

## Phase 11: Convergence

- [ ] T081 (optional external evidence) Complete independent route-activation and graceful-removal verification, recording correlated routing evidence, external implementation versions, topology, commands and SCTP observations in `docs/interop/f10-runtime-configuration.md` if available. This evidence does not gate local synthetic F10 acceptance (partial).
- [ ] T082 Resolve F2-owned dependency readiness blockers (T007 inventory is complete; T010's valid all-group scan reports unresolved vulnerabilities), then rerun the complete ordered acceptance sequence from `docs/development/testing.md` on pinned OTP 29.1.2/rebar3 3.28.0 and record every result in `specs/010-runtime-configuration/quickstart.md`, per plan: ordered acceptance (partial).
- [ ] T083 Finalize the 22-FR/12-SC/20-scenario traceability and update final feature-status wording after T082 and all required local acceptance gates pass; record any remaining blocker and keep F10 not deployable otherwise, per T072 (partial). Optional external evidence in T081 is not a prerequisite.

## Phase 12: Convergence

- [ ] T084 (optional external evidence) If an external lab is available, record runtime route-activation and graceful peer-removal observations, versions, topology, commands and SCTP peer results in `docs/interop/f10-runtime-configuration.md`. This does not gate local synthetic F10 acceptance (not run).
- [ ] T085 Resolve the remaining F2 T010 advisory blockers (F2 T007 inventory is complete; the latest valid all-group scan reports vulnerable), then run every remaining step of the ordered acceptance sequence and record command results in `specs/010-runtime-configuration/quickstart.md`, per plan: ordered acceptance / Constitution XIX (partial).
- [ ] T086 Finalize the 22-FR/12-SC/20-scenario evidence reconciliation and F10 status only after required local evidence and T085 pass; retain explicit blockers and the not-deployable status otherwise, per T072 / SC-001-SC-012 (partial). Optional external evidence in T084 is not a prerequisite.

## Phase 13: Convergence

- [ ] T087 (optional external evidence) If an external lab is available, record independent route-activation and graceful peer-removal observations with correlated ULR/ULA, implementation versions, topology, commands and SCTP peer results in `docs/interop/f10-runtime-configuration.md`. This does not gate local F10 acceptance (not run).
- [ ] T088 Resolve remaining F2 T010 advisory blockers (F2 T007 inventory is complete; the latest valid all-group scan reports vulnerable), then run the full ordered acceptance sequence on pinned OTP 29.1.2/rebar3 3.28.0 and record commands, exits, coverage and blockers in `specs/010-runtime-configuration/quickstart.md`, per plan: ordered acceptance / Constitution XIX (partial).
- [ ] T089 Finalize the FR/SC/scenario evidence reconciliation and F10 status only after required local evidence and T088 pass; retain the explicit not-deployable status otherwise and verify affected documentation/README/catalogues, per T072 / SC-001-SC-012 (partial). Optional external evidence in T087 is not a prerequisite.

## Phase 14: Convergence

- [ ] T090 (optional external evidence) If an external lab is available, record independent runtime route-activation and graceful peer-removal observations with correlated ULR/ULA, implementation versions, topology, commands and SCTP peer results in `docs/interop/f10-runtime-configuration.md`. This does not gate local F10 acceptance (not run).
- [ ] T091 Resolve remaining F2 T010 advisory blockers (F2 T007 inventory is complete; the latest valid all-group scan reports vulnerable), then complete the ordered acceptance sequence on pinned OTP 29.1.2/rebar3 3.28.0 and record results in `specs/010-runtime-configuration/quickstart.md`, per plan: ordered acceptance / Constitution XIX (partial).
- [ ] T092 Finalize the FR/SC/scenario evidence reconciliation and F10 status only after required local evidence and T091 pass; retain explicit blockers and the not-deployable status otherwise, per T072 / SC-001-SC-012 (partial). Optional external evidence in T090 is not a prerequisite.
- [X] T093 [P] Add F10 regressions for optional default-enabled peer administrative state, manager authorization/version checks, separated snapshot projection, disabled outbound suppression, durable exports/rollback, and graceful inbound disable/re-enable in `test/config/opendsc_config_schema_tests.erl`, `test/config/opendsc_config_manager_tests.erl`, `test/peer/opendsc_registry_tests.erl`, and `test/peer/opendsc_peer_SUITE.erl`.
- [X] T094 Persist and enforce `{set_peer_enabled, PeerId, Boolean}` through F10 schema, manager, OTP transport planning and registry admission/view; document warm disable semantics and retain backward compatibility for documents without the field. Focused EUnit (159 tests) and inbound/outbound management peer CT cases pass.
