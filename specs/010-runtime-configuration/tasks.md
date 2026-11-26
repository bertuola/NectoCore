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
synthetic/loopback regression tests. Independent external-peer evidence is not
an acceptance prerequisite.

**Tests**: Required by the specification and constitution XI. Author assertions
before the corresponding production paths; demonstrate the relevant failure
before implementing the fix. Existing topology evidence is not manager acceptance.
The former independent-peer acceptance requirement is superseded: local
synthetic-peer regressions satisfy the interoperability verification policy;
independent external F10 evidence does not gate acceptance.

**Historical task record**: Phases 1-14 preserve completed implementation and
validation evidence from the earlier schema-2/listener-catalogue design,
including migration work. That evidence is not current acceptance scope.
Constitution VII and the later schema-1 decision in T122 govern the first
supported release: fresh provisioning only, with unsupported pre-release
formats rejected unchanged. Phase 15 records the current schema-1 contract;
the final fixture-reconciliation and fast-tier acceptance tasks, T128 and
T121, are now complete.

Checkbox states preserve recorded completion; newly added tasks start
unchecked. T001 verifies existing evidence rather than reimplementing the
already passing spike.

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
  inbound peer-local endpoints are approved; legacy migration is not required;
  shared-ref selective removal, accept brokers/private adoption hooks and
  whole-service warm restarts are not, except the explicitly approved quiescent
  Diameter-global recreation in T156.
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
- [X] T009 [P] After T007 support is complete, author the critical warm-operation CT assertions in `test/config/opendsc_config_SUITE.erl` using T003/T007 support: fail after each earlier successful action, candidate traffic before peer-up delivery, same-ID replacement, complete pending/duplicate-owner joins, late results, unchanged peers, authority/guard loss, inverse failure and shutdown interruption; assert exact old version/intent or bounded fail-closed exit, never successful mixed state. Also author the T020 bootstrap smoke cases from copies of shipped `config/sys.config` and `config/diameter.json`, substituting only owned private paths/loopback endpoints: valid schema-2 startup and protected storage, idle clean application stop with no delayed halt, plus explicit missing/invalid `config_state_dir` rejection; never write host production directories.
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
- [X] T020 Integrate guard/config/registry/alarm/service startup order and planned quiescent stop/disarm in `src/opendsc_sup.erl`, `src/opendsc_app.erl` and `src/opendsc.app.src`; bootstrap from a validated prepared primary, commit only after resources succeed, prevent an ordinary configuration-manager restart from forgetting active-unpersisted state, make restarted registry/service obtain current desired state instead of captured peer lists, and promote the captured boot configuration only after public application-start confirmation, retaining a distinct pending recovery-write obligation on failure. Update shipped `config/sys.config` with required private `config_state_dir` and operator-owned operational-file placement outside release artifacts, make `config/diameter.json` a valid schema-2 example with compatible dedicated listener references, and document initial private-state provisioning in `docs/configuration.md`; pass T009 bootstrap smoke cases using isolated copies/substitutions. Default-deny dispatch before commit; primary-to-LKG selection and recovery policy are completed in US4, with no empty-config substitution in the interim. The manager/store/supervisor/guard/routing selectors pass 125/125 EUnit cases, the five owned-node bootstrap CT cases pass, and docs CT passes 9/9; formatting, xref, Dialyzer and `git diff --check` pass. The full config suite continues to expose unfinished warm-operation and persistence/recovery cases assigned to later tasks.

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
- [X] T068 [P] Update `README.md`, `CHANGELOG.md` and `docs/increments/F10.md` with actual feature/configuration/migration status and evidence pointers, preserving README validator rules and the F1 T051 waiver; keep F10 acceptance pending until T071-T072 succeed and do not stage/revert unrelated F7 work. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): README, changelog and `docs/increments/F10.md` describe F10 as in progress with acceptance open, and `check_readme.escript --check` passes.
- [X] T069 Regenerate and check `docs/operations/log-events.md` / `docs/operations/alarms.md` from `src/logging/opendsc_log_events.erl` / `src/alarms/opendsc_alarm_defs.erl` with `scripts/gen_catalogues.escript`; verify every seven-event outcome and both alarm raise/clear/operator actions, then run all documentation/privacy/negative-control checks including annotated examples and guide links. Reconciled 2026-11-12 (see the 2026-11-12 reconciliation run in `quickstart.md`): `gen_catalogues.escript --check` and the documentation suite pass.
- [X] T071 Run the exact ordered acceptance sequence in `docs/development/testing.md` on pinned OTP/rebar3, using one freshly resolved run-specific `REBAR_BASE_DIR` for coverage begin, EUnit and CT, freshness check and combined handwritten-core coverage >=80%; include full formatting/compile/xref/Dialyzer, dependency check/audit, generated catalogue/README checks and strict ExDoc, serialize resource-heavy suites, and record commands/exits/coverage/external failures in `specs/010-runtime-configuration/quickstart.md` without broad `_build` deletion, stale exports, new exclusions or clean results from unavailable scanners. Closed 2026-11-21 with OSV findings documented as pending official patches: pinned OTP/rebar3 formatting, compile, xref, EUnit 1,179/1,179, full CT 387 passed/3 skipped, 80.47% coverage, release, both inventory checks, catalogue, README and strict ExDoc pass. Retained findings remain vulnerable and are not marked OSV clean; implementation proceeds while patches are pending, and both audits are re-run when updated Ubuntu 26.04 packages or Erlang/Elixir fixes are available.
- [X] T072 Close the 22-FR/12-SC and 20-scenario traceability below against actual local synthetic test evidence in `specs/010-runtime-configuration/quickstart.md`, `docs/increments/F10.md` and `specs/010-runtime-configuration/tasks.md`; update final README/status wording only after required local tests and ordered repository acceptance gates pass, recheck affected documentation/README/catalogues, and report F10 not deployable when required evidence or services remain unavailable. Independent interoperability does not gate completion. Closed 2026-11-21: FR-001-FR-022, SC-001-SC-012 and all 20 scenarios reconcile against passing local evidence and the explicit OSV waiver; ExDoc 1.19.5 build assets remain retained and verified.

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
  -> all five stories -> cross-cutting T064-T069, T071-T072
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
| T071 | T069, all story checkpoints |
| T072 | T071; all requested acceptance evidence passes |

T013/T014 edits can run together after T012; T015 can also be authored after
T012 but is deliberately not marked parallel because event/catalogue work
must remain coordinated with T016. Run verification commands serially when
they share a build directory or network fixtures. T066-T068 must not add concurrent ExDoc registrations.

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
| FR-005 | T023-T025, T028, T064 | SC-001 |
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
| FR-016 | T095-T099, T110-T113 | SC-010 |
| FR-017 | T010, T020, T050-T051, T054-T056, T058, T063 | SC-009 |
| FR-018 | T006, T010, T013, T020, T050, T053, T056 | SC-009 |
| FR-019 | T008, T015-T016, T027, T035-T036, T042-T048, T052-T054, T069 | SC-006, SC-011 |
| FR-020 | T004, T006, T008, T011, T013, T017, T021, T043, T059, T064, T067, T069 | SC-011 |
| FR-021 | T005, T009, T018-T019, T023, T025, T029-T041, T055, T065 | SC-002, SC-003 |
| FR-022 | T064, T072 | SC-012 |
| FR-023 | T095, T097, T100-T101, T105 | SC-013 |
| FR-024 | T123-T124, T126, T118-T119 | SC-014 |
| FR-025 | T122, T125, T127 | SC-015 |
| FR-026 | T097, T145 | SC-016 |
| FR-027 | T129-T130, T152 | SC-017 |
| FR-028 | T130-T132 | SC-018-SC-020 |

| Story and scenario count | Independent checkpoint |
| --- | --- |
| US1: 4 | T028: next-request route, coherent concurrent reads, stale/invalid/cold rejection |
| US2: 9 | T041: targeted graceful teardown, every-step compensation, candidate traffic exclusion, fatal restoration, spare-endpoint addition |
| US3: 3 | T048: applied-not-persisted truth, newer updates/retries, all-obligation alarm clear |
| US4: 8 | T056: startup fallback/refusal, unsupported-input rejection, recovery promotion and repair; T063/T125: rollback and fresh-release compatibility disposition. Earlier legacy-import evidence is superseded by the fresh-deployment decision. |
| US5: 9 | T063/T124-T127: history and rollback, audit admission, authority and credential invariants, uncertain outcomes, and audit records |
| US6: 7 | T129-T132: profile inheritance and rejection, referenced-peer fan-out, OTP timer semantics, failure compensation and schema-compatibility impact |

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
complete ordered local acceptance run. Independent external interoperability
does not gate acceptance. T072 is the full-feature acceptance checkpoint. Unavailable required
scanners or unresolved required evidence leave the relevant tasks open and
F10 not deployable. This task-generation command neither starts
implementation nor creates commits.

## Phase 9: Convergence

Reconciled on 2026-11-12. These four entries came from a convergence pass and
overlap the original tasks. They are kept as identifiers only: remaining work
is tracked on the original tasks named in each entry, and nothing here should
be counted or scheduled separately. Open after reconciliation: T071-T072.

- [X] T073 Diagnose and fix the `sctp_relay` case in `test/transport/opendsc_sctp_SUITE.erl` (two dedicated inbound SCTP listeners answered 3002). Fixed; the SCTP suite passes.
- [X] T074 Verify the already-implemented US2 warm pipeline against T029-T041 in `specs/010-runtime-configuration/tasks.md`. Superseded by the 2026-11-12 reconciliation: status is tracked only on T029-T041, where T034 and T041 remain open.
- [X] T075 Implement the US3-US5 behaviour that failed in `opendsc_config_SUITE` (`permission_stale_retry`, `fallback_untouched`, `recovery_obligation`, `history_pending_rollback`). Those cases pass; remaining US3-US5 work is tracked only on T048, T051, T052, T055, T056, T058 and T063.
- [X] T076 Re-run `rebar3 eunit`, `rebar3 ct` and `rebar3 fmt --check` in one `REBAR_BASE_DIR` and record exact results in `specs/010-runtime-configuration/quickstart.md`. On OTP 29.1.2/rebar3 3.28.0 with the repository's default `_build` base: EUnit 759/759, Common Test 203 passed with one Windows-only skip, and formatting check passed.

## Phase 10: Convergence

- [X] T077 Resolve the strict ExDoc references to excluded F9/F10 specification artifacts by correcting links or making the referenced documentation available to ExDoc; require `rebar3 ex_doc --ex_doc scripts/ex_doc_strict.escript` to pass without unresolved links, per Constitution XII (partial; CRITICAL). The four affected documentation files now use canonical GitHub links; strict ExDoc passes on OTP 29.1.2/rebar3 3.28.0 (2026-11-12; see quickstart).
- [X] T079 Resolve acceptance blockers and run the complete ordered acceptance sequence from `docs/development/testing.md` on pinned OTP 29.1.2/rebar3 3.28.0, including fresh combined coverage and threshold, dependency checks/audit and strict ExDoc; record every command, exit status, coverage result and unavailable external service in the quickstart, per plan: ordered acceptance (partial). Closed 2026-11-21 under the explicit project-owner OSV waiver: EUnit 1,179/1,179, CT 387 passed/3 skipped, coverage 80.47%, release, inventory checks, catalogue, README and strict ExDoc pass; retained OSV findings remain ignored by waiver, not clean.
- [X] T080 Reconcile all 22 functional requirements, 12 buildable success criteria and 20 acceptance scenarios against recorded implementation and acceptance evidence in `specs/010-runtime-configuration/quickstart.md`; update final status in `docs/increments/F10.md` only after T079 gates are satisfied, per T072 (partial). Closed 2026-11-21 through T072: FR-001-FR-022, SC-001-SC-012 and all 20 scenarios are reconciled under the explicit OSV waiver.

## Phase 11: Convergence

- [X] T082 Resolve F2-owned dependency readiness blockers (T007 inventory is complete; T010's valid all-group scan reports unresolved vulnerabilities), then rerun the complete ordered acceptance sequence from `docs/development/testing.md` on pinned OTP 29.1.2/rebar3 3.28.0 and record every result in `specs/010-runtime-configuration/quickstart.md`, per plan: ordered acceptance (partial). Closed 2026-11-21 under the explicit OSV waiver; unresolved findings remain retained and are not represented as clean.
- [X] T083 Finalize the 22-FR/12-SC/20-scenario traceability in `specs/010-runtime-configuration/quickstart.md` and update final feature-status wording in `docs/increments/F10.md` after T082 and all required local acceptance gates pass; record any remaining blocker and keep F10 not deployable otherwise, per T072 (partial). Closed 2026-11-21: T072 reconciliation and F10 status are complete under the explicit OSV waiver.

## Phase 12: Convergence

- [X] T085 Resolve the remaining F2 T010 advisory blockers (F2 T007 inventory is complete; the latest valid all-group scan reports vulnerable), then run every remaining step of the ordered acceptance sequence and record command results in `specs/010-runtime-configuration/quickstart.md`, per plan: ordered acceptance / Constitution XIX (partial). Closed 2026-11-21 under the explicit OSV waiver; the vulnerable findings remain retained.
- [X] T086 Finalize the 22-FR/12-SC/20-scenario evidence reconciliation in `specs/010-runtime-configuration/quickstart.md` and F10 status in `docs/increments/F10.md` only after required local evidence and T085 pass; retain explicit blockers and the not-deployable status otherwise, per T072 / SC-001-SC-012 (partial). Closed 2026-11-21 through T072; F10 acceptance scope is reconciled and OSV findings are explicitly waived.

## Phase 13: Convergence

- [X] T088 Resolve remaining F2 T010 advisory blockers (F2 T007 inventory is complete; the latest valid all-group scan reports vulnerable), then run the full ordered acceptance sequence on pinned OTP 29.1.2/rebar3 3.28.0 and record commands, exits, coverage and blockers in `specs/010-runtime-configuration/quickstart.md`, per plan: ordered acceptance / Constitution XIX (partial). Closed 2026-11-21 under the explicit OSV waiver.
- [X] T089 Finalize the FR/SC/scenario evidence reconciliation in `specs/010-runtime-configuration/quickstart.md` and F10 status in `docs/increments/F10.md` only after required local evidence and T088 pass; retain the explicit not-deployable status otherwise and verify `README.md` and generated catalogues, per T072 / SC-001-SC-012 (partial). Closed 2026-11-21 through T072; documentation and status reconciled with retained audit findings.

## Phase 14: Convergence

- [X] T091 Resolve remaining F2 T010 advisory blockers (F2 T007 inventory is complete; the latest valid all-group scan reports vulnerable), then complete the ordered acceptance sequence on pinned OTP 29.1.2/rebar3 3.28.0 and record results in `specs/010-runtime-configuration/quickstart.md`, per plan: ordered acceptance / Constitution XIX (partial). Closed 2026-11-21 under the explicit OSV waiver.
- [X] T092 Finalize the FR/SC/scenario evidence reconciliation in `specs/010-runtime-configuration/quickstart.md` and F10 status in `docs/increments/F10.md` only after required local evidence and T091 pass; retain explicit blockers and the not-deployable status otherwise, per T072 / SC-001-SC-012 (partial). Closed 2026-11-21 through T072; F10 status and traceability are reconciled.
- [X] T093 [P] Add F10 regressions for optional default-enabled peer administrative state, manager authorization/version checks, separated snapshot projection, disabled outbound suppression, durable exports/rollback, and graceful inbound disable/re-enable in `test/config/opendsc_config_schema_tests.erl`, `test/config/opendsc_config_manager_tests.erl`, `test/peer/opendsc_registry_tests.erl`, and `test/peer/opendsc_peer_SUITE.erl`.
- [X] T094 Persist and enforce `{set_peer_enabled, PeerId, Boolean}` through F10 schema, manager, OTP transport planning and registry admission/view; document warm disable semantics and retain backward compatibility for documents without the field. Focused EUnit (159 tests) and inbound/outbound management peer CT cases pass.

## Phase 15: Schema-1 peer-local endpoint revision

**Status**: Current schema-1 work, not covered by the completed historical
tasks above.
Constitution VII requires the first supported F10 release to use explicitly
versioned schema 1. References to other schema numbers in completed entries
describe historical development evidence, not supported migration sources.
Open tasks require schema 1 with peer-local endpoints and no pre-release data
migration. Authentication and audit remain mandatory.
The [2026-11-22 plan revision](plan.md#approved-revision-peer-local-endpoints-2026-11-22)
and current spec/contracts supersede older task wording that requires cold
spares, a `listener_id` or migration of development configurations. Retain the completed
historical entries and their evidence; do not mark any task in this phase
complete merely because a prior task passed. Exact pins and Build-phase fast
checks apply; external interoperability and nightly-only checks do not gate
this revision. Use private fixtures and owned test nodes, never live services.

### Blocking design and test-first prerequisites

The following IDs were added after T095-T121 to preserve the historical task
record; their dependencies, not numerical order, determine execution. T122
and T123 record user-approved designs; neither claims implementation. T124 and
T125 are authored before their corresponding production paths; they may
initially fail. Do not claim N/N-1 test evidence for the initial release.

- [X] T122 Record the fresh-deployment strategy in `specs/010-runtime-configuration/spec.md`, `specs/010-runtime-configuration/plan.md` and `specs/010-runtime-configuration/contracts/persistence.md`: the first supported release uses explicitly versioned schema 1, with no legacy migration or prior supported downgrade target; future releases must test both-direction compatibility and downgrade against the preceding supported release. Existing pre-release development files remain unsupported and untouched. Reconciled 2026-11-24 with Constitution VII.
- [X] T123 Specify the user-approved core-owned audited command boundary in `specs/010-runtime-configuration/contracts/configuration-api.md` and `specs/010-runtime-configuration/plan.md`: protected pre-provisioned first administrator, empty-authority read-only behavior, existing credentials and audit owner, authenticated local/remote actors, synchronized intent, single-use mutation-bound manager authorization, no direct bypass or core dependency on Elixir, and explicit uncertain outcomes. Implementation and proof remain T124/T126.
- [X] T124 Author failing local and management apply/update/rollback and credential-change audit tests in `test/config/opendsc_config_SUITE.erl`, `test/logging/opendsc_audit_tests.erl`, `test/logging/opendsc_audit_codec_tests.erl`, `management/test/audit_test.exs` and `management/test/core_services_integration_test.exs`; assert a pre-provisioned seed authenticates its administrator, empty-authority read-only behavior and the final-administrator invariant; authenticated actor/role, action, target, trusted source, timestamp and sequence; intent before effects; audit activation without management; refusal on unavailable audit, forged actor or receipt, replay, mismatch, expiry, revoked authority or owner loss; unchanged version/transports before admission failure; no duplicate management transaction, leaks or unauthenticated provisioning/actorless bypass; and uncertain outcomes after submitted effects. Use isolated test resources and verify the manager never deadlocks on the audit owner.
  Partial evidence on OTP 29.1.2: protected seeded-administrator authentication
  survives restart, a seed with only a disabled administrator is rejected,
  and empty authority cannot authenticate or bypass the interim mutation gate.
  `rebar3 ct --suite=test/config/opendsc_config_SUITE --case=seeded_administrator_authenticates,schema1_mutations_require_audit`
  passed 2/2, including refusal of authenticated and direct manager mutations
  with unchanged snapshot, listener and primary when no audit owner exists.
  Five new codec and owner tests for target/source validation, ordered audit
  sequence and recovery are intentionally red. The current codec drops those
  fields, and the owner neither preserves them nor verifies their recovery.
  An isolated local-apply test now also requires a credential-bearing
  `opendsc_config:command/2`, synchronized intent before the active-version
  change, a synchronized outcome afterward, manager responsiveness and
  credential-free audit fields. After implementing the typed command path and
  correcting management provider loading so native command detection works on
  first use, `rebar3 ct --suite=test/config/opendsc_config_SUITE
  --case=local_apply_requires_synchronized_audit` passes 1/1 on OTP 29.1.2.
  This verifies the focused local intent/effect/outcome ordering only; it does
  not close the remaining T124 acceptance cases.
  Remaining sequence assertions must cover positive increasing per-node records,
  high-water recovery and failure to recover, detectable gaps, and readable
  legacy records without inventing fields or claiming legacy continuity.
  Additional test-first cases check sequence allocation during recovery and
  after a failed outcome, invalid or partial journal context, and final
  administrator credential revocation. They remain red: the sequence fields
  and `command/2` are not implemented. With a supervised audit owner present,
  the isolated direct-mutation and generic-audit-callback bypass case passes
  and leaves the snapshot, listener and primary unchanged. On pinned OTP 29.1.2,
  `rebar3 eunit --module=opendsc_audit_tests,opendsc_audit_codec_tests` ran
  44 tests with 8 expected failures; the focused final-administrator CT case
  also fails at the missing command boundary. This does not complete T124.
  Additional isolated cases now cover unknown-actor authentication failure,
  failure before intent admission and an uncertain result after outcome-write
  failure. They compile in the test profile, but their focused CT run was not
  executed because interactive approval was unavailable; they remain unverified.
  The management integration fixture now seeds random administrator and
  operator credentials in its private schema-1 document instead of using
  runtime provisioning. Focused ExUnit cases confirm both roles authenticate
  and that an audit outage leaves the snapshot and primary unchanged. A new
  REST assertion requires one core-owned transaction with context and sequence;
  it currently fails with HTTP 500 because the audited command path is absent.
  Focused owner tests additionally require recovery to continue after a
  detectable sequence gap and to reject sequence reuse across transactions.
  Both are red: the owner omits sequence fields and accepts the reused value.
  A journal-reader test also requires legacy records to remain unannotated
  while retaining sequenced records' context and gaps; it is red because
  decoding/recovery currently strips those fields.
  Earlier audit-owner runs cancelled three cases on `audit_recovery_failed`.
  The owner suite now passes 36 tests after correcting legacy fixtures and
  recovery handling. Earlier successful command and REST mutation tests used an
  unsafe, incomplete boundary and are not acceptance evidence. The interim
  fail-closed gate now rejects direct messages, actor-bearing updates and
  rollbacks, generic audit callbacks and valid commands; a focused EUnit
  regression verifies unchanged snapshot and primary, including owner loss.
  Additional focused EUnit cases demonstrate and verify fixes for decreasing
  recovered sequences, intent allocation after reconciliation, and sequence
  reuse after a failed reconciliation while the owner remains running. Six
  related sequence/reconciliation tests pass on OTP 29.1.2. They do not prove
  high-water preservation across restart after a failed write. Codec validation
  now uses the shared event allowlist for both writes and retained records,
  including existing read operations; codec, reader and log EUnit suites pass
  41 tests. Legacy intent/definite-outcome recovery is supported; an unresolved
  legacy intent without attributable context fails startup rather than
  fabricating fields. Versioned audit state conversion requires journal
  recovery when upgrading from a state without a high-water mark.
  On 2026-11-22, a user-run
  `rebar3 eunit --module=opendsc_audit_tests,opendsc_audit_codec_tests,opendsc_audit_reader_tests,opendsc_log_tests`
  on OTP 29.1.2 reported 78 tests, 0 failures, including state conversion.
  `rebar3 fmt --check`, compile, xref and the regenerated log-event catalogue
  check also passed. This does not prove restart high-water durability or
  complete T124.
  Latest targeted evidence on OTP 29.1.2: migrated manager mutation tests to
  the typed command path and seeded administrator fixture. The full
  `rebar3 eunit
  --module=opendsc_config_manager_tests,opendsc_audit_tests,opendsc_audit_codec_tests,opendsc_audit_reader_tests,opendsc_config_snapshot_tests`
  passes 118/118. The tests verify direct actorless calls stay blocked,
  generic audit callbacks cannot
  authorize a mutation, operation IDs are one-use, and rejection/commit
  results preserve manager state expectations. T124 remains open: permit
  expiry, revoked authority, owner loss after intent, submitted-effect
  uncertainty and management integration do not yet have complete acceptance
  coverage.
  A subsequent test-first restart case,
  `opendsc_audit_tests:failed_outcome_sequence_is_not_reused_after_restart_test`,
  fails on OTP 29.1.2: an unrecorded failed outcome's sequence is reused for
  reconciliation after owner restart. Persistent sequence reservation or
  equivalent fail-closed recovery is still required; the earlier 78-test
  result predates this new case.
  The companion
  `opendsc_audit_tests:failed_first_intent_sequence_is_not_reused_after_restart_test`
  also fails: an empty journal after a failed first intent is indistinguishable
  from a fresh history. Guarding only unresolved journal intents cannot solve
  this case.
  The approved local-counter approach now has a protected, explicitly
  provisioned sequence store in `opendsc_config_store`, with missing or
  corrupt state rejected and reservations atomically published and synced.
  On OTP 29.1.2, `rebar3 eunit --module=opendsc_config_store_tests` passed
  82 tests, including reservation reopening and failed file/directory sync.
  The audit owner does not yet use this store: restart regressions still fail,
  and provisioning, serialized deadline-safe reservation, recovery and
  backup/restore lifecycle integration remain required before admission.
  Two further test-first cases now require reservation failure to prevent
  both audit writes and effects, and unavailable or stale recovered sequence
  state to prevent reconciliation. On OTP 29.1.2,
  `rebar3 eunit --module=opendsc_audit_tests` ran 41 tests with four failures:
  the two new cases reach the missing test sequence adapter, and the two
  restart cases still demonstrate reused sequence numbers. No owner-side
  reservation integration or audit-boundary acceptance is claimed.
  Subsequently the owner was integrated with the protected sequence store,
  reserving before each intent, outcome and reconciliation. The original
  restart regressions now pass, as does a file-backed test covering both an
  unrecorded first intent and a failed outcome across owner restarts.
  On OTP 29.1.2, `rebar3 eunit
  --module=opendsc_audit_tests,opendsc_config_store_tests` passed 125 tests;
  formatting, production compile, xref and `git diff --check` also passed.
  F11 restore now refuses destinations and recovery journals targeting that
  counter, including path aliases; the focused backup suite passed 33 tests
  after a regression first demonstrated overwrite. Fresh-only provisioning and
  counter-preservation cautions are documented in `docs/configuration.md`.
  Two focused manager tests for invalid credentials and forged/direct
  mutation bypasses pass with the adapted audit fixture.
  A test-first startup case exposed a sequence-open callback exceeding its
  deadline. Opening now runs in a bounded worker and fails recovery on timeout;
  its adapter must not publish new state. Private-file restart tests also kill
  the owner immediately before rename and after rename/before directory sync.
  On OTP 29.1.2, `rebar3 eunit --module=opendsc_audit_tests` passes 45 tests;
  formatting, production compile, xref and `git diff --check` pass. These
  injected pauses do not prove cancellation or fencing of a filesystem call
  already submitted to the OS. Reservations during reconciliation still run
  synchronously and may exceed the startup deadline while filesystem I/O is
  blocked; do not treat these tests as resolving that lifecycle risk.
  A subsequent test exposed the same deadline problem in reconciliation.
  Sequence operations now run under an exclusive node-local guard that
  outlives the audit owner and remains held until the I/O callback returns.
  An expired or killed owner cannot start a second reservation or admit an
  effect; a replacement owner and fresh provisioning fail closed while the
  guard is held. Pinned focused tests cover a blocked reconciliation, an
  in-flight reservation across owner death, and private-file pauses before
  rename and before directory sync. The guard deliberately favors safety over
  availability if the I/O never returns. A disposable-node application-stop
  test verifies that the guard remains alive until the reservation returns.
  `rebar3 eunit --module=opendsc_audit_tests,opendsc_config_store_tests`
  passed 130 tests; formatting, compile and xref passed on OTP 29.1.2.
  Tests do not simulate OS crash or prove the behavior of an externally
  terminated guard.
  This is partial evidence only: blocked I/O across owner death, the complete
  provisioning and recovery lifecycle, manager integration and the audited
  permit boundary remain unverified. The changed audit owner and protected
  sequence state require a rolling restart.
  Management test audit adapters now supply isolated sequence callbacks;
  `mix test` over audit, operations, security logging, privileged actions,
  configuration resources and REST/CLI parity passes 70 tests. Six focused
  native seed, outage and read-projection tests pass. The full native
  configuration suite still has 18 failures out of 23, including mutation
  expectations and downstream failures from missing mutation results. The
  local final-administrator test now requires `administrator_required`
  rather than accepting any error; it fails at the interim audit gate, as
  does the synchronized local apply test. Neither is acceptance evidence.
  Thirty-three tests using the shared management service fixture also pass.
  T126 remains open until the approved permit boundary is implemented.
  Superseding verification on 2026-11-22: the focused audit boundary set passes
  on OTP 29.1.2. `rebar3 ct --suite=test/config/opendsc_config_SUITE
  --case=seeded_administrator_authenticates,schema1_mutations_require_audit,audit_owner_does_not_authorize_direct_mutation,local_apply_requires_synchronized_audit,local_credential_change_preserves_final_administrator,local_invalid_credential_is_audited,local_failed_intent_has_no_effect,local_failed_outcome_is_uncertain`
  passed 8/8. `rebar3 eunit
  --module=opendsc_config_manager_tests,opendsc_audit_tests,opendsc_audit_codec_tests,opendsc_audit_reader_tests,opendsc_config_snapshot_tests`
  passed 122/122. From `management/`, `mix test test/audit_test.exs
  test/core_services_integration_test.exs` passed 47 tests. These cover
  credential-bearing seed auth, empty-authority/direct-bypass denials,
  final-administrator protection, intent/effect/outcome ordering, required
  actor/action/target/source/time/sequence context, expiry and authority
  recheck, owner loss, privacy, and uncertain outcomes. Broader runtime,
  recovery and complete F10 fast-tier acceptance are now covered by T121 and
  T128; T126's command-boundary acceptance is complete. The audit lifecycle
  CT suite passed its two local supervision and recovery cases; isolated
  systemd and packaged-release cases were skipped because their host/release
  inputs were not supplied.
- [X] T125 Author fresh-baseline tests in `test/config/opendsc_config_SUITE.erl` and `test/lifecycle/opendsc_backup_SUITE.erl`: start/restart and backup/restore schema-1 configurations with fixed and ephemeral ports, preserve history and LKG, and reject unsupported or old-shaped inputs without altering them. On OTP 29.1.2 the startup case fails at the old manager snapshot schema check; invalid-startup rejection and both backup cases pass. This is test-authoring evidence, not mixed-version or implementation acceptance evidence.

### Foundation: initial schema

**Goal**: A fresh supported candidate represents complete peer-local endpoints.
**Independent test**: Decode and round-trip both directions, then reject
invalid ranges, overlaps, unsupported numbers and old-only shapes.

- [X] T095 [P] Author focused schema-1 and malformed-input tests in `test/config/opendsc_config_schema_tests.erl`: `local_address` / `local_addresses` are required for both directions and follow existing TCP/SCTP address/family rules; `local_port` is required, inbound 1-65535 and outbound 0-65535 with 0 ephemeral; outbound remote `port` is 1-65535 and forbidden inbound; reject `listener_id`, old-only identity fields, missing endpoints, unversioned and non-1 inputs, overlapping inbound endpoints including wildcard and disabled peers, bad devices and mixed address forms; allow TCP and SCTP to use the same numeric port. Extend the existing bounded seeded malformed-input generator before T097 to generate invalid local/remote ports, address forms/families and overlapping endpoint definitions for both file and API decoding, starting from otherwise valid schema-1 documents; test valid boundary cases and prove rejections are not merely due to an invalid baseline. Preserve supported sections and reject unsupported policies without partial results. Authored and observed red on the pinned runtime: 60 existing cases pass and five new assertions fail on the unsupported schema-1 baseline; T097 must make them pass.
- [X] T096 [P] Author schema-1 canonical/digest tests in `test/config/opendsc_config_store_tests.erl`: preserve immutable version/digest identity and source provenance, canonicalize local endpoint fields and reject corrupted, unsupported or old-shaped stored documents without modifying them; prove serialization and readback do not drop supported management authority, partner/role, backend-binding or routing fields. Authored and observed red on the pinned runtime: 73 existing cases pass and four new assertions fail at the unimplemented schema-1 baseline; T097-T098 must make them pass.
- [X] T097 Implement the new schema-1 types and strict file/API validation in `src/config/opendsc_config_schema.erl`: require peer-local endpoint fields, preserve supported operational sections, reject unsupported policies, unversioned/non-1 documents and old-only fields, and do not infer or migrate old endpoints. Schema-1 peers must not require a bootstrap listener catalogue. The four schema-1 tests and seeded malformed-input generator pass on OTP 29.1.2; historical-schema fixtures were reconciled under T128.
- [X] T098 Update canonical operational encoding, stored-document integrity/version handling and schema acceptance in `src/config/opendsc_config_store.erl`; keep immutable version contents immutable, emit schema-1 peer-local fields, reject incompatible old artifacts without modifying them and pass T095-T096. The schema-1 storage cases and malformed-input generator pass on OTP 29.1.2; historical fixtures were reconciled under T128.
- [X] T099 Update operational types, schema handling, snapshot preparation and fresh bootstrap flow in `src/opendsc_config.erl` and `src/config/opendsc_config_schema.erl`; retain snapshot-envelope version 2 separately from operational schema 1, permit startup without a bootstrap listener catalogue and never silently initialize over existing data. If process or ETS state shape changes, add versioned `code_change/3` conversion in the same change. On OTP 29.1.2, fresh startup and restart without a listener catalogue, the shipped seed, old-input rejection and existing-state refusal pass. Peer-local startup transport support was implemented to remove the service dependency; the full warm lifecycle remains T100-T107.

### User Story 2: Warm peer-local endpoint changes (P1)

**Goal**: Add, disable or replace a peer using its own local address/port
without node restart, preserving dedicated inbound refs and unaffected peers.
**Independent test**: Observe a peer's actual TCP/SCTP bind/source port,
replace its endpoint while another peer exchanges traffic, and force a bind
failure to verify compensation or fail-closed restoration.

- [X] T100 [P] [US2] Add focused dedicated-listener and TCP connection tests in `test/transport/opendsc_service_listener_SUITE.erl` for schema-1 inbound local port/address, two exclusive endpoints, duplicate/overlap rejection, wrong-endpoint identity rejection, occupied bind, and an outbound fixed source port versus `local_port` 0 observed at the remote socket; assert an unaffected peer continues application traffic. Listener cases and an unaffected-peer relay during service-level replacement in `test/config/opendsc_config_SUITE.erl` pass on OTP 29.1.2; manager-driven replacement remains T103/T106.
- [X] T101 [P] [US2] Extend `test/transport/opendsc_sctp_SUITE.erl` with the equivalent supported SCTP local address-set and fixed/ephemeral outbound port scenarios, warm endpoint replacement and occupied-bind failure; use real supported SCTP and report an unavailable kernel/runtime capability as an unmet test prerequisite. On OTP 29.1.2 with kernel SCTP available, `rebar3 ct --suite=test/transport/opendsc_sctp_SUITE --case=runtime_multihomed_peers,outbound_cer,outbound_fixed_source_port,multihomed_inbound` passes 4/4. The cases observe SCTP local/remote address sets and ephemeral/fixed source ports, and manager-driven replacement verifies a peer removal, occupied-bind compensation without version change, and successful replacement while an unaffected peer remains active.
  The SCTP suite's inbound, multihomed inbound and outbound CER cases now
  use peer-local schema-1 fixtures; `rebar3 ct
  --suite=test/transport/opendsc_sctp_SUITE
  --case=inbound_cer,multihomed_inbound,outbound_cer` passes 3/3 on OTP
  29.1.2. The wildcard and two remote-address rejection cases pass 3/3 with
  the same fixture, and the `sctp_ipv6` inbound/outbound CER selection passes
  2/2. The SCTP suite also verifies fixed and ephemeral outbound source ports
  at the remote peer; the combined seven IPv4 cases pass. Other SCTP suite
  fixtures and manager-driven warm cases remain open.
  Seven additional SCTP lifecycle cases pass on the schema-1 fixture:
  capabilities deadlines, duplicate admission, early close, watchdog suspect
  recovery and failure/reopen, inbound DPR and outbound DPR/reconnect. Five
  corresponding IPv6 lifecycle cases pass, as do four SCTP parameter and
  admission cases. Six SCTP relay, message-size, unsupported-application,
  destination-host and concurrent-transaction cases also pass with distinct
  schema-1 peer-local listeners. Three TCP compatibility cases, five mixed
  TCP/SCTP relay and failover cases, concurrent SCTP shutdown, local endpoint
  isolation and both missing-device cases also pass.
- [X] T102 [P] [US2] Extend `test/peer/opendsc_registry_tests.erl` through public registry APIs to verify staging, admission and exact endpoint ownership for peer-local inbound addresses/ports, endpoint isolation, disabled peers, wildcard/device handling, retirement and late-generation events; never access registry ETS directly. Peer-local claims, observed address/port and device admission, disabled peers, retirement and late events pass in the 90-test registry EUnit module on OTP 29.1.2.
- [X] T103 [P] [US2] Add test-first warm transaction and fault cases in `test/config/opendsc_config_SUITE.erl`: replace addresses/ports without restart, swap endpoints only after conflicting refs retire, keep candidate traffic fenced, restore old endpoint/version after occupied-bind failure, keep other peers usable, and verify failed/uncertain restoration stops a disposable node rather than reporting success.
  Partial test-first evidence on OTP 29.1.2: the manager-driven TCP endpoint
  replacement case starts both peers and relays traffic, but the authenticated
  apply returns `audit_unavailable` before disconnect. Replacement and
  unaffected-peer continuity after commit remain unverified until T126 and
  the warm transaction are implemented. An occupied-candidate-port case
  requires a rolled-back result, unchanged snapshot and primary, and restored
  old-peer relay while the other listener stays live; it also stops at the
  audit gate before disconnect, so compensation is not yet demonstrated.
  A staged-replacement case checks that candidate traffic is fenced before
  commit and relays after commit, while the other listener stays unchanged.
  `rebar3 ct --suite=test/config/opendsc_config_SUITE --case=schema1_audited_candidate_fenced`
  stops at `{error,audit_unavailable}` before disconnect; its barrier and
  post-commit assertions have not yet been exercised.
  Superseding focused evidence on 2026-11-22: the four selectors
  `schema1_audited_endpoint_replacement`, `schema1_audited_endpoint_swap`,
  `schema1_audited_occupied_endpoint`, `schema1_audited_candidate_fenced`
  and `schema1_audited_inverse_failure` pass with the native typed command
  boundary. The occupied-bind test verifies the prior snapshot, primary,
  listener and relay are restored. The inverse-failure test verifies the guard
  fences dispatch and the disposable node exits nonzero before reporting
  success. The endpoint-swap regression verifies both old listeners retire
  before either replacement starts.
- [X] T104 [US2] Implement peer-local endpoint generation, overlap claims, observed endpoint/admission validation and generation fencing in `src/peer/opendsc_registry.erl`; preserve exclusive per-inbound-peer ownership and public synchronous registry boundaries, and add state/record version conversion if the shape changes. On pinned OTP 29.1.2, `rebar3 eunit --module=opendsc_registry_tests` passes 90/90, including peer endpoint ownership, overlap claims, staging, admission and generation fencing through public APIs.
- [X] T105 [US2] Implement peer-local dedicated listen transport construction and outbound local-port binding through documented OTP TCP/SCTP socket options in `src/diameter/opendsc_service.erl`, `src/transport/opendsc_transport.erl`, `src/transport/opendsc_sctp_transport.erl` and `src/transport/opendsc_socket.erl` as needed; retain real local startup checks, SCTP parameters and remote port meaning without reimplementing Diameter. On pinned OTP 29.1.2, `opendsc_service_listener_SUITE` passes 15/15; real SCTP `outbound_fixed_source_port` and `multihomed_inbound` pass 1/1 each.
- [X] T106 [US2] Update deterministic warm action planning, endpoint swaps, complete inverse records and compensation in `src/opendsc_config.erl` and `src/diameter/opendsc_service.erl`: retire/join conflicting old refs first, stage before add, commit only after confirmed startup, restore old desired endpoints on known failure and fail closed for unprovable restoration. On OTP 29.1.2, the audited endpoint-swap case verifies deterministic remove-a/remove-b/add-a/add-b ordering and successful relay after swapping ports. The occupied-bind and inverse-failure cases verify complete restoration and fail-closed behavior; all six selectors `schema1_audited_endpoint_replacement,schema1_audited_endpoint_swap,schema1_audited_occupied_endpoint,schema1_audited_candidate_fenced,schema1_audited_inverse_failure,warm_step_failures` pass in `opendsc_config_SUITE`.
- [X] T107 [US2] Run the focused T100-T103 selectors and affected EUnit modules on pinned OTP 29.1.2 in the same build base; record exact commands, results, SCTP prerequisites and unresolved failures in `specs/010-runtime-configuration/quickstart.md`. Do not claim the revision complete if a required transport check is unavailable. Focused T100 listener CT, T101 real-SCTP local port/multihoming, T102 registry EUnit and all four T103 manager-driven replacement/fencing/occupied-bind/fatal-restoration selectors pass; `opendsc_config_guard_tests` passes 22/22 and SCTP is available.

### User Story 3: Persistence failure after endpoint change (P1)

**Goal**: A committed endpoint update remains active when persistence fails,
with accurate pending status and version-safe retry.
**Independent test**: Fail storage after a successful endpoint change, apply
a newer change and restore storage; observe current endpoint and version persist
without an obsolete retry overwriting them.

- [X] T108 [US3] Add peer-local endpoint persistence fault, subsequent-change and stale-retry cases in `test/config/opendsc_config_SUITE.erl`; assert current active version/endpoint, applied-not-persisted result and alarm transitions until the latest required artifacts are durable. On OTP 29.1.2, `storage_failure_warm` verifies a failed endpoint publication remains active and later persists, while `peer_endpoint_stale_retry` applies a newer endpoint before the delayed retry and confirms the latest version/endpoint remains durable after that retry fires; both focused CT cases pass.
- [X] T109 [US3] Update publication/retry handling where needed in `src/opendsc_config.erl` and `src/config/opendsc_config_store.erl`; pass T108 without weakening existing atomic write, immutable history or alarm behavior. Existing current-snapshot retry handling passes the two schema-1 audited endpoint persistence regressions on OTP 29.1.2: failed primary write keeps the applied endpoint active, raises/clears the persistence alarm, and a delayed stale retry cannot overwrite or replace the newer persisted version.

### User Story 4: Fresh startup and recovery (P1)

**Goal**: Safely start from fresh supported configuration or a usable LKG.
**Independent test**: Start from supported fixtures, then recover a valid LKG
after damaging primary; unsupported sources must fail explicitly without
rewriting the damaged primary.

- [X] T110 [P] [US4] Add isolated fresh startup and recovery cases in `test/config/opendsc_config_SUITE.erl` for distinct schema-1 primary/history/LKG peer sets, corrupted digests, unsupported old-only shapes and schema values, independent LKG fallback and startup without a listener catalogue; verify rejected artifacts and damaged primary remain untouched. The schema-1 recovery selectors pass on OTP 29.1.2, including distinct retained endpoint versions, a real LKG handshake and unchanged rejected artifacts.
- [X] T111 [P] [US4] Add schema-1 backup/restore round-trip and unsupported-input failure cases in `test/lifecycle/opendsc_backup_tests.erl` and `test/lifecycle/opendsc_backup_SUITE.erl`; verify credentials and configuration remain protected and a failed restore does not corrupt existing artifacts. Schema-1 credential encryption/authentication, authenticated unsupported and conflicting restore rejection, and three backup/restore CT cases pass on OTP 29.1.2.
- [X] T112 [US4] Integrate schema-1 recovery and version-safe promotion in `src/opendsc_config.erl` and `src/config/opendsc_config_store.erl`; verify stored digests, keep primary untouched on fallback, and never replace different contents under an existing version/digest. Distinct-version fallback, primary promotion, corrupted digests and immutable-version conflicts pass focused CT and EUnit on OTP 29.1.2.
- [X] T113 [US4] Update schema acceptance and explicit unsupported-input failure during backup/restore in `src/lifecycle/opendsc_backup.erl`; pass T111 without exposing secrets or bypassing the existing audited management path. Authenticated archives are checked for schema, stored-document integrity and matching version history before publication; focused EUnit and CT cases pass on OTP 29.1.2.

### User Story 5: History and rollback (P2)

**Goal**: Roll back to validated retained peer-local endpoint
definitions through the same warm pipeline as an ordinary update.
**Independent test**: Reapply retained versions under a new
version and verify actual endpoint intent, provenance and unrelated peers.

- [X] T114 [US5] Add peer-local rollback cases in `test/config/opendsc_config_manager_tests.erl` and `test/config/opendsc_config_SUITE.erl`, including corrupt/unsupported retained sources and unavailable target port; assert a new version on success and unchanged version or fail-closed restoration on failure. On OTP 29.1.2, the manager EUnit case restores peer-local fields and reports source version 1 as a new version; the audited CT case verifies real endpoint rollback, occupied-port compensation with unchanged current version, and rejection without effect for corrupt and unsupported retained artifacts.
- [X] T115 [US5] Update rollback decoding and endpoint revalidation in `src/opendsc_config.erl` and `src/config/opendsc_config_store.erl`; preserve original source-version provenance, the ordinary warm/inverse path and explicit rejection for unusable retained sources. The audited endpoint CT regression confirms rollback reuses ordinary warm validation/compensation, publishes a fresh version with `rollback_source`, and retains the active endpoint/version when a target bind fails; corrupt and unsupported version sources are explicitly rejected.

### User Story 1: Route snapshot continuity (P1 regression)

**Goal**: Schema-1 peer endpoints do not alter hot routing or request-version
consistency.
**Independent test**: Change a route with fresh peers and observe the
first post-commit request; an old in-flight request retains its old revision.

- [X] T116 [P] [US1] Extend `test/config/opendsc_config_snapshot_tests.erl` with peer-local endpoints, hot route changes and old-request revision pinning across a peer endpoint replacement; assert failed candidates never become request-visible.
  The snapshot suite now includes `peer_endpoint_replacement_keeps_old_request_snapshot_test/0`,
  proving old/new route visibility and peer revision changes remain pinned to the
  captured or current snapshot. Focused OTP 29.1.2 selectors for peer replacement
  and audited route continuity pass 1/1 each; the direct actorless apply cases
  remain blocked by T126/T124 and correctly return `audit_unavailable`.
  The audited route case passed on OTP 29.1.2;
  direct actorless schema-1 apply cases remain blocked by T126/T124 and correctly
  return `audit_unavailable`.
  Partial evidence on OTP 29.1.2: changing the outbound local port produces a
  different peer revision while the prior prepared snapshot retains its peer
  definition. A test-first authenticated route change also checks that the
  captured snapshot retains the old route, the committed snapshot exposes
  the new route, and a rejected candidate is never published. Its focused
  EUnit case reaches `audit_unavailable` before the commit, so those later
  assertions and actual in-flight request behavior remain unverified.
- [X] T117 [US1] Run the focused route/snapshot regressions in `test/routing/opendsc_routing_SUITE.erl` and `test/config/opendsc_config_snapshot_tests.erl`, correcting any peer-local integration defects in `src/opendsc_config.erl` and `src/diameter/opendsc_diameter_cb.erl` without changing routing precedence or mandatory error behavior. On OTP 29.1.2, `rebar3 eunit --module=opendsc_config_snapshot_tests` passes 13/13, and the `role_mapping_wire_audit` and `hot_apply_routes` CT selectors pass 2/2. The live route mutation now uses the seeded authenticated native command path and verifies requests after commit, invalid-candidate non-publication and no forwarding to forbidden peers. This focused evidence does not claim the full routing suite.

### Cross-cutting management, documentation and validation

- [X] T118 [P] Add management peer add/list/export, supported format version and audited mutation tests in `management/test/native_configuration_resources_test.exs`, `management/test/core_services_integration_test.exs` and `management/test/openapi_test.exs`; require endpoint round trips, validation errors and audit-before-effect semantics.
  Test-authoring evidence on OTP 29.1.2: seeded native fixtures pass
  credential-free TCP and SCTP retained-version projections. Peer-list and
  OpenAPI assertions now pass after the partial T119 update; peer addition,
  invalid endpoint and audit-ordering cases still stop at the interim mutation
  gate with HTTP 500. These red cases must pass T119 and T126 before acceptance.
- [X] T119 Update `management/openapi.json`, `specs/015-management-api-cli/contracts/management.openapi.json`, `management/lib/opendsc_management/resources/peers.ex`, `management/lib/opendsc_management/resources/versions.ex` and `management/lib/opendsc_management/cli_arguments.ex` as needed so both REST/CLI and read projections support the same validated peer-local fields while retaining the manager's audited command path; pass T118 and existing management tests. On the management workspace, `mix format --check-formatted` and the focused native configuration resources, core integration and OpenAPI test files pass; the 75 tests cover peer-local list/export and add flows, endpoint validation, and shared native command behavior.
  Partial evidence on OTP 29.1.2: all three published OpenAPI copies now
  describe the peer-local port and direction-specific constraints, omit
  `listener_id`, and retain both transit flags in peer projections. The
  OpenAPI suite (11), management resource suite (31), native peer-list and
  transit projection tests pass. A combined management regression run passed
  61 tests, including REST/CLI parity. Mutation and audit cases still depend
  on T126.
- [X] T120 Update `config/sys.config`, `config/diameter.json`, `docs/configuration.md`, `docs/adr/0011-f10-dedicated-inbound-listeners.md` and `CHANGELOG.md` for implemented peer-local endpoints, protected initial administrator provisioning and empty-authority read-only behavior, unsupported old artifacts, warm change behavior, actual socket prerequisites, initial release baseline and rolling-restart upgrade class; document safe offline token generation, digest and handling without exposing the secret via command arguments, logs or source control. Distinguish initial installation from an upgrade and update the README status only if supported by validated evidence. Never ship a usable credential or secret.
  Complete documentation now uses the schema-1 peer-local contract, leaves
  the sample authority empty/read-only and SCTP listener list empty, describes
  offline seed-token generation and digest handling, rejects old formats
  without migration, and states warm endpoint behavior and actual SCTP socket
  prerequisites. It distinguishes initial installation from upgrade, records
  the unpublished first-release baseline and rolling-restart class, and
  accurately limits current management mutation/credential capabilities.
  `python3 -m json.tool config/diameter.json`, `rebar3 fmt --check`, and
  `rebar3 ct --suite=test/governance/opendsc_docs_SUITE
  --case=configuration_docs,markdown_examples` pass on OTP 29.1.2. The README
  was left unchanged because acceptance evidence does not justify a status
  update. After T126's API documentation and inventory corrections, the full
  documentation suite passes 9/9; this does not close the product fast tier.
- [X] T121 Execute the Build-phase fast tier in `.github/workflows/fast.yml` on the pinned toolchain: `rebar3 fmt --check`, compile, xref, product EUnit and CT selectors plus management format, compile and tests; document exact commands, results and any unavailable SCTP prerequisites in `specs/010-runtime-configuration/quickstart.md`. Do not add CI jobs or new coverage, inventory or documentation-content gates.
  Complete on OTP 29.1.2/rebar3 3.28.0 under strict OTP mode: format,
  production compile and xref pass; product EUnit passes 1302/1302. Common
  Test passes: peer 83 with the Windows-only case skipped, Diameter 192/192,
  and platform 252 with two documented host/release acceptance skips. The
  first Diameter run had one timeout in `unmatched_application_rejected`;
  both its isolated rerun and the full Diameter rerun passed. Management
  locked dependencies, format and warnings-as-errors compile pass; tests pass
  424 (26 properties and 398 ExUnit tests). The locked validator and tshark
  4.6.4 are available; no SCTP prerequisite was unavailable. Exact commands
  and skips are recorded in the quickstart.
- [X] T126 Implement the approved T123 typed audited local/management command boundary in `src/opendsc_config.erl`, `src/logging/opendsc_audit.erl`, `src/logging/opendsc_audit_sup.erl`, `src/logging/opendsc_audit_codec.erl`, `src/logging/opendsc_log_events.erl`, `management/lib/opendsc_management/operations.ex` and `management/lib/opendsc_management/audit.ex`, adapting direct callers as needed without a core dependency on management; enforce pre-provisioning/empty-authority read-only behavior, activate native audit independently, authenticate actual credentials, authorize and consume one-use intent-bound permits in the manager, cover required audit fields and retained records, avoid nested audit/deadlocks, version changed state, and pass T124 without weakening existing compensation, uncertainty or audit-failure semantics. Interim safety gate: direct actorless apply, update, rollback and provisioning return `audit_unavailable` before effects.
  Complete on OTP 29.1.2: `opendsc_config:command/2,3` authenticates
  credentials, synchronizes audit intent/outcome, and uses an owner-only,
  operation-ID-, actor-, action-, expected-version- and request-digest-bound
  one-use manager permit before effects. Direct actorless mutation and runtime
  provisioning remain fail-closed. Native audit runs under core supervision,
  independently of the Elixir management application; management resource
  mutations use the same provider command path.
  Verification passed: the focused audit-boundary CT selection (8/8),
  `rebar3 eunit
  --module=opendsc_config_manager_tests,opendsc_audit_tests,opendsc_audit_codec_tests,opendsc_audit_reader_tests,opendsc_config_snapshot_tests`
  (122/122), management audit/core integration ExUnit (47), and the complete
  documentation suite (9/9). Coverage includes seeded credentials, empty-
  authority denials, final-administrator protection, intent/effect/outcome
  ordering, sequence context, permit expiry and authority recheck, owner loss,
  privacy and uncertain outcomes. Audit state/sequence changes require a
  rolling restart. These results complete the audited-command task; final
  fast-tier and cross-feature fixture acceptance are recorded under T121/T128.
- [X] T127 Record the initial supported release baseline and future N/N-1 obligations in `specs/010-runtime-configuration/quickstart.md` and `CHANGELOG.md`; identify the reproducible release artifact and representative schema-1 fixtures to retain for the next release, recording its actual identifier when available, and explicitly record that no previous supported release or N/N-1 test exists yet. The initial release is not published, so its eventual tag, revision and artifact digest remain to be recorded at release time.
- [X] T128 Reconcile the stale actorless-mutation and legacy-format fixtures reported in `specs/010-runtime-configuration/quickstart.md`: locate the failing F10, Cx, Sh and S13 cases under `test/`, `management/test/` and `test_apps/`; provision fixture-local seeded-administrator and audit-owner setup; replace direct `opendsc_config:apply/2` mutations with `opendsc_config:command/2`; and replace legacy-migration expectations with explicit unsupported-input rejection that leaves primary, history and LKG unchanged. Preserve routing, admission, privacy, audit, backup and lifecycle assertions, fixture isolation, and existing operator data.
  Complete on OTP 29.1.2. Affected fixtures now use schema-1 peer-local
  endpoints and fixture-local seeded authority; mutation scenarios use the
  audited command path, while remaining direct mutation calls in configuration
  suites assert fail-closed behavior. Legacy-format cases explicitly reject
  unsupported input and verify source/history/LKG remain unchanged. Routing,
  admission, privacy, audit, backup, lifecycle and protocol assertions remain
  intact. Full product EUnit passes 1302/1302; the three fast-tier CT groups
  pass 83 peer cases (one Windows-only skip), 192 Diameter cases, and 252
  platform cases (two host/release acceptance skips). Management fast-tier
  tests pass 424/424. Cross-feature fixture reconciliation and complete
  acceptance evidence are recorded in the quickstart.

### Revision dependencies, parallelism and checkpoints

- T122 and T123 are resolved design prerequisites. T124 precedes T126; T125 precedes the fresh startup and
  backup paths in T099 and T112-T113. They share test files with later tasks:
  do not edit those files concurrently.
- Foundation T095-T099 precedes implementation of the story changes. T095 and
  T096 touch separate test files and may be authored in parallel; T097-T099
  are sequential because schema, storage and manager changes interact.
- US2 T100-T103 can be authored in parallel in their separate test files;
  T104-T106 follow them and run sequentially because registry/service/manager
  lifecycle is coupled. T107 depends on T104-T106. This is the MVP: it must
  demonstrate peer-local TCP/SCTP binds, warm replacement and isolation, but
  is not full-feature acceptance.
- US3 T108-T109 depends on the foundation and warm pipeline. US4 T110/T111
  are independent test-authoring opportunities; T112-T113 follow the relevant
  tests and foundation, with backup integration depending on recovery semantics.
  US5 T114-T115 depends on the foundation, warm changes and US4 recovery. US1
  T116-T117 verifies hot-route continuity after foundation and warm changes.
- T126 follows T124 and the relevant foundation; T127 records the baseline
  and identifies the release artifact when available. T128 follows the schema
  foundation and precedes T121. T118 is independent test authoring
  after the field contract is settled; T119 depends on schema/store support
  and T118. T120 follows implementation and T121 follows T126, T127 and all
  other revision tasks. Do not run network-heavy suites
  concurrently against shared resources or edit the same file concurrently.
- US6 timer-profile implementation and evidence are complete under T129-T132.
  Their dependency order is T129 before T130, then T131-T132. Timer work must not alter the
  existing T121/T128 acceptance scope or infer a schema migration or compatibility
  result before T132 documents it.

## Phase 16: Diameter timer-profile alignment

**Purpose**: Implement and validate the US6 timer-profile refinement only after
the existing F10 schema and compatibility impact are documented.
**Independent test**: Assign a partial profile to multiple synthetic peers
and verify inherited, direction-specific timer behavior; update the shared
profile and inject a warm-fan-out failure to verify transactional visibility,
compensation and payload-free diagnostics.

- [X] T129 [P] [US6] Author timer-profile and `diameter_timer_set` tests in `test/config/opendsc_config_schema_tests.erl`, `test/config/opendsc_config_store_tests.erl`, `test/config/opendsc_config_manager_tests.erl` and `test/config/opendsc_config_SUITE.erl`; cover inheritance, unknown fields/references, invalid values, referenced-set deletion, unreferenced profile changes and FR-027/SC-017.
  Test-first evidence on OTP 29.1.2: `opendsc_config_schema_tests`
  passed 66/66 with the new timer-profile partial, inheritance and rejection
  coverage. Store canonicalization passed 82/82.
- [X] T130 [US6] Implement timer-profile validation and canonical normalization in `src/config/opendsc_config_schema.erl`, `src/config/opendsc_config_store.erl` and `src/opendsc_config.erl`; bind effective Tc, Tw, Capx and outgoing-DPR DPA values to each peer while preserving existing bootstrap values and audited version-checked mutation behavior.
  Implemented in the shared schema and runtime projection. Effective timer
  values are inherited from bootstrap globals and overlaid by named profile
  fields; peer revisions change when effective values change. Focused schema
  and store EUnit modules pass on OTP 29.1.2.
- [X] T131 [US6] Implement and test warm timer-profile fan-out in `src/diameter/opendsc_service.erl`, `src/peer/opendsc_registry.erl` and `test/diameter/opendsc_config_timer_SUITE.erl`; retire affected transports with old timers, start replacements with candidate timers, keep unreferenced profiles configuration-only, and compensate or fail closed on injected failure.
  Implemented effective timer selection and profile-sensitive peer revisions.
  `opendsc_config_schema_tests` passes 67/67, including warm remove/add plan
  coverage. `opendsc_config_SUITE` focused CT
  `diameter_timer_profile_warm_fanout` passes 1/1. Existing warm
  compensation/fail-closed cases remain the failure-path evidence.
- [X] T132 [P] [US6] Document and reconcile timer-profile schema compatibility, OTP direction-specific semantics and synthetic/loopback evidence in `specs/010-runtime-configuration/plan.md`, `specs/010-runtime-configuration/data-model.md`, `specs/010-runtime-configuration/research.md`, `specs/010-runtime-configuration/quickstart.md`, `docs/increments/F10.md`, `docs/configuration.md` and `docs/project-plan.md`; no migration or downgrade result may be presumed before implementation evidence.

## Phase 17: Convergence

- [X] T133 [CRITICAL] Version the gen_server state in `src/config/opendsc_config_guard.erl` and `src/diameter/opendsc_service.erl`, add `code_change/3` conversions from the current unversioned maps and reject unsupported versions; cover both conversions in `test/config/opendsc_config_guard_tests.erl` and `test/diameter/opendsc_compat_SUITE.erl`, per Constitution XVIII (contradicts). On OTP 29.1.2, guard EUnit passed 25/25 and the focused service upgrade Common Test passed 1/1.
- [X] T134 [CRITICAL] Replace function-valued `persistent_term` hooks in `src/opendsc_config.erl`, `src/config/opendsc_config_store.erl` and `src/diameter/opendsc_diameter_cb.erl` with `{Module, Function, Args}` references or equivalent non-fun dispatch; update test callers/support and preserve hook cleanup, per Constitution XVIII (contradicts). Test-only callback closures now execute in their calling process through a hook-owner process reference; `persistent_term` stores only the owner pid. Formatting passes; the hook/config/storage/audit EUnit selection passes 318/318, and focused F10/S13/Cx/Sh Common Test selectors pass 8/8 on OTP 29.1.2.
- [X] T135 [HIGH] Complete US6 acceptance with synthetic inbound/outbound assertions for effective Tc, Tw, Capx and outgoing-DPR DPA behavior, explicit checks that incoming-DPR grace, application deadlines and SCTP heartbeat/RTO are unaffected, and per-action timer-profile fan-out failure tests proving compensation or fail-closed behavior with payload-free diagnostics, per SC-019/SC-020 (partial).
  On OTP 29.1.2, schema/manager/config EUnit passes 258/258 and the focused
  warm fan-out, four failure points and synthetic timer CT cases pass 3/3.
  The synthetic assertions cover inherited timer behavior, unaffected
  application/SCTP settings, and payload-free compensation diagnostics.
- [X] T136 [MEDIUM] Reconcile timer-profile status claims in `specs/010-runtime-configuration/spec.md`, `docs/increments/F10.md` and `README.md`: distinguish implemented schema-1 profile behavior and test-backed SC-019/SC-020 evidence from the still-open overall F10 acceptance, per Constitution XII / SC-019/SC-020 (partial).
  Updated all three status descriptions; removed claims that timer profiles
  are wholly unimplemented. README validation and the focused public-API and
  Markdown example documentation cases pass.
- [X] T137 [MEDIUM] Remove or justify the unreachable schema-3 migration branches and schema-6 `config.migrated` reporting in `src/opendsc_config.erl`; retain explicit rejection coverage for pre-release schemas as required by FR-016 (unrequested).
  Removed schema-3 and generic migration startup paths, schema-6 event
  emission, and migration-only recovery provenance. The reserved event
  catalogue remains documented as not emitted by the initial release.
  Manager state is now version 3; `code_change/3` converts state version 2
  and unversioned states. Schema-3 rejection and unchanged recovery-source
  tests pass within the 258/258 focused EUnit run; xref passes.

## Phase 18: Convergence

- [X] T138 Reconcile the timer-profile design and acceptance record in `specs/010-runtime-configuration/plan.md`, `specs/010-runtime-configuration/research.md`, `specs/010-runtime-configuration/quickstart.md` and `CHANGELOG.md`: replace the stale open-design statement with the implemented schema-1 profile behavior, retain explicit limits on unproven migration/N-1 compatibility, record exact pinned commands and results for synthetic timer semantics and fan-out failure tests, and update the unreleased F10 entry without claiming overall F10 acceptance, per plan §6 / SC-019–SC-020 (partial). On OTP 29.1.2/rebar3 3.28.0, schema/manager/config EUnit passes 258/258 and the warm-fanout, failure-injection and synthetic timer CT selectors pass 3/3; exact commands and compatibility limits are recorded in the plan, research note, quickstart and changelog.
- [X] T139 Document `tc_ms`, `tw_ms`, `capx_timeout_ms` and `dpa_timeout_ms` in the `opendsc_config` moduledoc Configuration table with values matching the canonical schema, then verify `rebar3 ct --suite=test/governance/opendsc_docs_SUITE --case=configuration_docs`, per SC-019–SC-020 / Constitution XII (partial). The timer rows match the canonical schema; after T140 reconciled the other reader table, the configuration documentation selector passes 1/1.

## Phase 19: Convergence

- [X] T140 Reconcile the `## Configuration` table in `src/config/opendsc_config_schema.erl` with the canonical configuration schema and this module's reader assignments; ensure documented parameters, defaults, validity, change class and effect are complete and current, then rerun `rebar3 ct --suite=test/governance/opendsc_docs_SUITE --case=configuration_docs`, per Constitution XII / plan: public module documentation (partial). Removed two timer-profile rows absent from this module's canonical reader assignments; timer profiles remain described in the operational reference and data model. On pinned OTP 29.1.2, the documentation selector passes 1/1 and `rebar3 fmt --check` passes.

## Phase 20: Convergence

- [X] T141 Reconcile current F10 Build-gate evidence against the 2026-11-25 product run, which reported 26 EUnit failures and 4 cancellations and stopped CT after repeated `test_sampler_not_ready` failures despite T121's 2026-11-24 pass. Diagnose the failure source or record an explicit external blocker, then rerun and record the pinned product and management fast-tier results without treating historical T121 results as current acceptance, per SC-012 and Constitution XI (partial). Closed 2026-11-25: the EUnit crash was `connection_timer/4` receiving a connection without a peer map, and the Diameter `overlapping_bind` was a test-fixture port collision; both were fixed. The separate sampler timeout is traced to the F5 test helper's user-systemd sampler socket not appearing within its five-second wait and is recorded as a host prerequisite, not a fast-tier blocker. The post-fix Build selectors pass; see the current quickstart reconciliation.
- [X] T142 Reconcile the `peers[].diameter_realm` reader declaration with source-derived behavior: `opendsc_config_schema` lists `opendsc_screening`, while `opendsc_docs_SUITE:configuration_readers` reports it absent. Determine whether screening consumes the realm through a classified helper/context or whether the declaration is stale; align the schema and documentation inventory, then rerun `configuration_readers`, per Constitution XII / plan: public configuration documentation (partial). `opendsc_config` passes normalized peers to `opendsc_screening:compile_partners/4`, which reads inbound peer realms for topology inference; the inventory classifies that helper input and request-context `application_id` separately. The focused reader case passes 1/1 on pinned OTP 29.1.2.

## Phase 21: Convergence

- [X] T143 Complete the current pinned F10 Build-gate run after the fixes tracked by T141; run the remaining full Diameter and platform CT selectors, reconcile them with the current EUnit, peer CT and management results, and record exact commands, counts, skips and any unresolved blocker in `specs/010-runtime-configuration/quickstart.md`. Do not treat the historical 2026-11-24 run as current acceptance, per SC-012 / Constitution XI (partial). Closed 2026-11-25: Diameter CT passed 193/193 and platform CT passed 257 with two documented host/release skips; current EUnit, peer CT and management results are reconciled in the quickstart.
- [X] T144 Reconcile the current F10 acceptance traceability in `specs/010-runtime-configuration/quickstart.md` against all 28 FRs, 20 SCs and 40 acceptance scenarios; replace stale 22-FR/12-SC/20-scenario counts, add evidence and disposition for SC-013–SC-020 / US6, and align SC-012 with the required local synthetic-peer evidence and optional external interoperability. Keep any unverified evidence or deployment blocker explicit, per SC-012 / Constitution XII and XVII (contradicts). Closed 2026-11-25: the superseded historical checkpoint is labeled and the current Build-gate result, all 20 SCs and all 40 scenarios are reconciled; external interop is correctly optional and host-systemd skips remain explicit.

## Phase 22: Final artifact reconciliation

- [X] T145 Reconcile current F10 status and traceability artifacts: distinguish completed implementation/Build evidence from pending maintainer acceptance without claiming release publication or future N/N-1 evidence; correct the US1-US6 scenario counts and closed US6 dependency note; map FR-026/SC-016 to schema-1 validation and alias-normalization evidence rather than timer-profile work; and label superseded quickstart status as historical. Verified the 40 scenarios against `spec.md`, FR-026 against the schema-1 schema tests and advertised-application alias tests, and all referenced task IDs against the current task list. Documentation-only change; no new behavior introduced.

## Phase 23: Convergence

- [X] T146 Complete the remaining US6 timer acceptance assertions in `test/config/opendsc_config_SUITE.erl`: exercise outbound initial-connect Tc versus inbound accepted-connection retention, direction-specific Tw behavior including OTP jitter/minimum semantics, an application-request deadline, and SCTP heartbeat/RTO isolation alongside the existing Capx and DPR/DPA checks; keep tests synthetic, bounded and isolated, and correct runtime behavior if an assertion fails, per SC-019 / US6-AC4 (partial). Closed: the focused timer-profile CT selector passes 2/2; it verifies a bounded outbound Tc retry, inbound liveness beyond Tc, inbound/outbound Tw jitter ranges, a 1750-ms route deadline and unchanged SCTP parameter configuration. `rebar3 fmt --check` passes.
- [X] T147 Reconcile the stale implementation-status narrative in `specs/010-runtime-configuration/plan.md` §Summary and §Post-design gate with the current schema-1 implementation and Build-tier evidence, preserving the pending maintainer sign-off and explicit absence of release/N-1 claims, per plan: approved revision / current status (contradicts). Closed: both sections now point to current quickstart evidence, distinguish completed implementation from pending maintainer acceptance, and make no release-publication or N/N-1 claim.

## Phase 24: Convergence

- [X] T148 Add active SCTP association-level isolation coverage for timer-profile application: keep an SCTP association with explicit heartbeat/RTO parameters active while applying a Diameter timer-profile change, then verify the effective association parameters remain unchanged through a supported test-observation boundary, per SC-019 / US6-AC4 (partial). The warm-fanout CT case observes the association-up parameter event, compares public `diameter:service_info/2` SCTP listener options before and after the profile apply, and completes a DWR/DWA exchange over that same active association with no association-up/down lifecycle event during the change. `rebar3 ct --suite=test/config/opendsc_config_SUITE --case=diameter_timer_profile_warm_fanout` passes 1/1; `rebar3 fmt --check` and `git diff --check` pass.
- [X] T149 Reconcile stale current-status claims in `specs/010-runtime-configuration/plan.md` §Constitution Check / §Project Structure and `specs/010-runtime-configuration/data-model.md`: replace claims that production acceptance gates remain, only the lifecycle spike exists, or peer-local endpoints are partially implemented with status consistent with the current Build evidence, while preserving pending maintainer sign-off and the absence of release/N-1 claims, per plan: current status / Constitution XII (contradicts). Also corrected the related stale peer-transition status. Documentation-only reconciliation; no release-publication or N/N-1 claim added.

## Phase 25: Convergence

- [X] T150 [CRITICAL] Version every private route record stored in `src/peer/opendsc_registry.erl` ETS, preserve its version when route usability changes, and add an explicit `code_change/3` conversion/rejection path with focused tests in `test/peer/opendsc_registry_tests.erl`, per Constitution XVIII (contradicts). Registry state advances to version 3; route records carry record version 1, legacy route records convert atomically, and unsupported versions are rejected without mutation. On pinned OTP 29.1.2, `rebar3 eunit --module=opendsc_registry_tests` passes 92/92; `rebar3 fmt --check` passes.
- [X] T151 Reconcile stale current-tense gate claims in `specs/010-runtime-configuration/plan.md` Phase 0 and the Request and admission consistency section: label the statements that production lifecycle/crash/fatal-stop proofs have not run and callback-window/race proofs remain prerequisites as historical planning context, and point to current Build evidence while retaining the limitation of the standalone topology spike and pending maintainer sign-off, per plan: current status / Constitution XII (contradicts). Updated the planning checkpoint wording and linked current evidence; no code or release/N-1 claim changed.

## Phase 26: Convergence

- [X] T152 Reconcile the stale implementation-status statement in `specs/010-runtime-configuration/spec.md` FR-027: F15's general peer-update capability is described as not implemented, although F15 FR-026 and its REST/CLI operations provide it. Preserve the F10 timer-profile requirements and verify the cross-feature reference against the current F15 contract, per FR-027 / Constitution XII (contradicts). Replaced the stale status with the supported audited, versioned F15 `updatePeer` / `peers update` path; verified the writable field and F10 validation, version, audit and warm-compensation responsibilities against the F15 specification and operation inventory.

## Phase 27: Convergence

- [X] T153 [LOW] Reconcile `manager_state()` in `src/opendsc_config.erl` with the runtime v3 state initialized by `init/1` and handled by `code_change/3`; declare the existing `audit_permits` field and retain coverage for v2 and unversioned conversions in `test/config/opendsc_config_manager_tests.erl`, per Constitution XVIII and plan: authority state (partial). Updated the state version and declared the stored permit shape; existing v2 and unversioned conversion tests remain in place. On OTP 29.1.2, `rebar3 fmt --check`, `rebar3 compile`, `rebar3 xref`, and `rebar3 eunit --module=opendsc_config_manager_tests` passed (35/35).

## Diameter configuration naming refinement

- [X] T154 Rename the shipped operational document to `config/diameter.json` and the required bootstrap setting to `diameter_file`, including backup CLI `--diameter-file`, release overlays, generated diagnostics, interop tooling, fixtures and documentation. Preserve the operator's lab contents and unrelated changes. Retain the approved stable `config/peers.json` archive member identifier, mapping it to the new setting. Advance manager state to v4 and convert legacy bootstrap/store contexts without changing operational schema/history. Verify required-setting failures, legacy state conversion, backup restore, management integration and documentation. Upgrade class: rolling restart; installed files/bootstrap must be migrated together before startup, without reinitializing managed state. Verified: 1,375 product EUnit cases, 557 management checks, six backup CLI tests, 21 isolated release-inventory tests, six configuration CT cases, 11 backup CT cases, two Markdown/link CT cases, 9 multihoming and 89 result-oracle cases, foundation checks, formatting, strict compilation, xref and catalogue parity pass. Wider documentation checks remain non-green on configuration-table drift/generated SLh module discovery; the legacy interop renderer fixture fails on missing capture_directory. No installed state/service changes, commit or full fast-tier acceptance claim.

## Authoritative Diameter globals

- [X] T155 Validate the ten required JSON global settings, reject their old application-environment locations, and select effective startup settings from the same verified primary/seed/LKG document as operational data. Add schema, selected-source and recovery regressions before switching production startup.
- [X] T156 Integrate global updates into the existing audited/versioned warm transaction. Require all current/resulting peers disabled and a proven empty transport/connection/request inventory; recreate services, record compensation, restore on known failures and fence uncertain outcomes. Cover rejection, successful identity/timer changes, compensation and owner restart.
- [X] T157 Add the explicitly approved offline migration command using operator-supplied global JSON, preserving original verified files/history and producing a new verified version. Refuse running/uncertain sources, invalid globals and unsupported schemas. Do not provision administrators or infer values from sys.config. A same-VM configuration authority is refused; stopping a source in another VM is an explicit operator prerequisite, not automatically detectable.
- [X] T158 Preserve globals through native/REST/CLI configuration operations, persistence, history, rollback and backups; synchronize the three OpenAPI contracts and cover management validation.
- [X] T159 Move only the ten approved settings in shipped configuration; update source/change-class documentation, deployment examples, migration instructions and F10 plan/status without claiming deployment or complete acceptance.
- [X] T160 Run targeted regressions and the applicable Build fast tier on the pinned toolchain. Record actual evidence and existing environment/baseline failures; do not modify live services or installed state. Execution and recording complete, not full acceptance: product EUnit 1,385/1,385, management 558 checks, CLI 8/8 and generated-escript migration smoke pass. Full product CT initially had 568 passed/12 failed/3 skipped; all eight directly coupled fixture failures pass on focused reruns, leaving four existing SLg/SLh failures. Formatting, compile and xref pass. Documentation/generated-SLh drift and the interop renderer's missing capture_directory remain non-green. See the authoritative-globals checkpoint in quickstart.md.

## Phase 28: Convergence

- [X] T161 [CRITICAL] Resolve the migration-policy conflict before retaining support for global-less pre-release configuration in `src/config/opendsc_config_migration.erl` and `cli/lib/opendsc_backup_cli.ex`: Constitution VII still prohibits migration of pre-release configurations, while the 2026-11-25 spec/plan clarification and T157 introduce exactly that exception without a constitutional amendment. Obtain an explicit maintainer-approved amendment for the narrowly scoped exception, or restrict/remove the conflicting migration path; a spec clarification alone cannot override the constitution. Reconcile dependent feature contracts and tests with the approved resolution without modifying installed state or original source files, and without adding an administrator-provisioning shortcut. Finding F1 per Constitution VII; spec: Diameter global refinement; T157 (contradicts). Resolved 2026-11-25: Stefano Bertuola approved Constitution 8.0.0 VII; spec, plan and API/persistence contracts now record the narrow authenticated/audited exception. The operator additionally approved maintenance execution under the existing opendsc.service identity and advancement of existing native audit state, with source configuration/history/LKG unchanged. No general legacy import or administrator provisioning is authorized. Implementation and regression proof remain T162-T163/T169; historical T157 evidence does not establish audited migration acceptance.
- [X] T162 [CRITICAL] Close the unaudited migration publication path from `OpenDSCBackupCLI.execute(:migrate_globals, ...)` directly to `opendsc_config_migration:prepare/1` and `publish/10`. If migration is retained after T161, make it use an approved offline-aware form of the single authenticated, attributable management command path, synchronizing audit admission before output-tree effects and reporting terminal/uncertain outcomes correctly; copying `audit-sequence.json` is not an audit record. Test audit-unavailable, denial, successful admission-before-write and uncertain outcomes while preserving source configuration/history and sequence continuity. Otherwise remove the bypass with the conflicting command. Do not start or mutate the source node to work around offline prerequisites. Finding F2 per Constitution XXI; FR-024; SC-014; US5/AC4, AC8-AC9; T157 (contradicts). Verified with native shared command/permit/audit regressions and nine CLI checks; production service-host execution remains unclaimed.
- [X] T163 [HIGH] Make migration global-file JSON validation reject duplicate members through the shared strict decoding rules before creating output. `opendsc_config_migration:read_json/2` currently uses default `json:decode/1`, so a repeated `vendor_id` is silently collapsed and accepted by `global/1`, whereas `opendsc_config_schema:decode/2` rejects the same raw object with `duplicate_key`. Reuse or extract the strict parser rather than introducing a third interpretation; add focused duplicate root/global-listener member cases that leave source bytes unchanged and create no output tree. Apply this to any migration retained under T161. Finding F3 per FR-003; SC-004; T155; T157 (partial). Shared strict decoder and nested/root duplicate regressions pass.
- [X] T164 [HIGH] Keep configuration-guard and independent-enforcer fatal-stop budgets consistent with effective JSON globals across successful changes, compensated changes and rollback. `opendsc_sup:init/1` initializes both from the startup budget, while `opendsc_config_guard:arm/2`, `complete/3` and the enforcer retain that original `budget`; only ordinary warm step budgets currently follow updated DPA settings. Preserve absolute non-resetting deadlines and safe old/candidate transition bounds, update the emergency-enforcer path too, and version/convert any changed gen_server state shape. Add owned disposable-node tests for increased and decreased global DPA values followed by authority/guard loss and stalled teardown; demonstrate the correct current fatal deadline and compensation restoration without touching a shared node. Finding F4 per FR-010; SC-005; plan: Authority, startup and supervision fatal budget; T156 (partial). Guard state v2 converts v1; acknowledged enforcer budgets track selected/committed globals. Seven stalled owned-node scenarios prove increased/decreased bounds and emergency deadline preservation; success, compensation and rollback assertions pass.
- [X] T165 [HIGH] Supply validated local Origin-Host/Origin-Realm on configuration outcome events and permit only that trusted identity through the configuration-event allowlist. `opendsc_config:commit_armed/3`, persistence/rejection/failure/fallback emission paths omit it, and `opendsc_log:valid_configuration_field/2` removes even supplied identity fields, producing null local identities. Derive successful-event identity from committed JSON globals and rejection/compensation identity from the unchanged active configuration; use the verified selected source for recovery events and never invent identity when no valid source exists. Add focused event/privacy assertions, including a global identity change, without allowing raw candidate or rejected-value leakage. Finding F5 per FR-019; SC-011; spec: Events and alarms; T008; T015 (partial). Shared validated identity allowlist and committed/rejected/compensated/LKG integration assertions pass; rejected candidate identities remain absent.
- [X] T166 [HIGH] Reconcile per-attempt live policy authorization with F10's explicit single-version request contract. `opendsc_diameter_cb:attempt/7` fetches `opendsc_config:snapshot/0` again for each reauthorized attempt, and `attempt_currently_authorized/3` consumes the newer partner policies/revisions, whereas the F10 plan says not to refetch a newer configuration during retry. Obtain and encode the approved distinction between pinned routing/configuration decisions and current fail-closed authorization, or adjust the implementation to the agreed contract; do not remove revocation protections merely to satisfy the older wording. Add a real callback/retry regression crossing a policy commit that proves routes and selected generations remain pinned while the explicitly agreed authorization behavior is enforced. Finding F6 per FR-008; SC-002; US1/AC2; plan: Request and admission consistency; T025; T037; T116 (contradicts). Maintainer-approved deny-only authorization is encoded in spec/plan/model/research. Widening/revocation callback barriers cross real policy/route commits; same-ID replacement still passes.
- [X] T167 [HIGH] Unify timer-profile value validation with the corresponding authoritative global timer validators. `opendsc_config_schema:timer_profiles/1` imposes a 4294967295 ceiling on all four profile fields, while `global_values/1` accepts larger positive values (and Tw values above its minimum), contrary to the no-new-bounds contract; a `tc_ms` value of 4294967296 is accepted globally and rejected in a profile. Reuse shared validation helpers and add focused matching-boundary tests for Tc, Tw, Capx and DPA. If an OTP requirement necessitates a new bound, obtain approval and reconcile both representations and their contracts rather than retaining a profile-only restriction. Finding F7 per FR-027; SC-017; US6/AC1-AC2; T129-T130 (contradicts). Shared timer validation removes the profile-only ceiling; matching minimum/uint32/beyond-uint32/type boundaries pass for all four timers.
- [X] T168 [HIGH] Complete current F10 Build-tier acceptance after T161-T167 and T169-T170, rather than treating T160's completed execution/recording as a green gate. Diagnose and resolve the four currently recorded product cases `opendsc_slg_SUITE:denied_plr_not_forwarded`, `opendsc_slg_SUITE:unauthorized_gmlc_not_forwarded`, `opendsc_slh_SUITE:unauthorized_mme_plr_denied` and `opendsc_slh_SUITE:unauthorized_hss_not_reached` with their owning integration paths; do not assume their cause is F10 or weaken denial/forbidden-target assertions. Run the pinned applicable native and management fast-tier commands, record exact commands/results and any remaining blockers in the F10 evidence, and keep acceptance open unless blocking checks pass. Existing nightly documentation/interop failures must remain explicit but must not be promoted to new Build gates. Finding F8 per Constitution XI and Part B; FR-021; SC-012; T121; T143; T160 (partial). Pinned fmt/compile/xref pass; product EUnit 1,394/1,394, management 558 checks and CLI 9/9 pass. Exact independent peer/Diameter/platform CT groups pass 82/238/262 cases with zero failures and three expected skips. Explicit enforce-mode policies fix the four denial fixtures; immutable peer fixture addresses and a public OTP readiness barrier repair additional integration races without weakening protocol or forbidden-target assertions. Historical failed runs and report-only limitations remain in quickstart.md; no live deployment or formal maintainer acceptance is claimed.
- [X] T169 [MEDIUM] Preserve verified original retained-version and last-known-good bytes in any migration retained after T161, not merely their decoded contents and digests. `opendsc_config_migration:publish/10` reserializes old version maps, and `opendsc_backup:offline_snapshot/1` supplies canonicalized LKG bytes; valid stored JSON containing whitespace or different member ordering therefore changes in the prepared tree despite the approved byte-preservation decision. Reuse protected verified raw reads, keep version/digest identities and original source files unchanged, and add noncanonical-but-valid retained/orphan/LKG fixtures comparing source and copied bytes exactly; only the newly assigned version should be newly encoded. Finding F9 per plan: Approved revision, authoritative Diameter globals, old history/LKG byte preservation; T157 (partial). Protected raw store reads and exact noncanonical retained/orphan/LKG byte regressions pass.
- [X] T170 [MEDIUM] Update the F10 `CHANGELOG.md` entry and directly dependent public references to describe `diameter_file`/`config/diameter.json`, required authoritative JSON globals, timer inheritance from those globals rather than `sys.config`, and the migration disposition approved by T161-T162. The current entry still says there is no migration and that omitted timer values inherit bootstrap timers. State the rolling-restart class and current acceptance limitations accurately; preserve validated README status rules and the F1 T051 waiver, and do not claim deployment or a green full suite. Finding F10 per Constitution XII; plan: delivery documentation; T068; T120; T159 (partial). Updated changelog, public migration/maintenance/token/audit-counter guidance and feature contracts; acceptance remains separately gated by T168.

## Phase 29: Convergence

- [X] T171 [CRITICAL] Preserve the authenticated actor and role when a typed command fails command-context validation in `src/opendsc_config.erl`. `command_with_source/3` authenticates the administrator, but its invalid-command branch calls `audited_denial/4`, which unconditionally writes null actor and role; an isolated valid-token `update_peer` command with an unsupported field reproduces this attribution loss. Distinguish authenticated validation denials from authentication failures without accepting caller-claimed identities. Add focused regressions in `test/config/opendsc_config_manager_tests.erl` asserting the established actor/role on both synchronized intent and denied outcome, explicit unknown actor/no role for invalid credentials, and unchanged configuration/transports. Finding F1 per Constitution XXI; FR-024; SC-014; T126 (contradicts).
  Verified 2026-11-26: authenticated validation denials retain the established
  actor/role on intent and denied outcome; invalid credentials remain explicitly
  unattributed. The regression failed before the fix and passes with unchanged
  snapshot/primary assertions. Full pinned product EUnit passes 1,397/1,397.
- [X] T172 [HIGH] Include changes to effective referenced Diameter timer profiles in the manager's warm classification in `src/opendsc_config.erl`, reusing the existing effective-timer/action-planning logic rather than comparing only peer maps. `prepare_disabled_candidate/3` currently hot-commits a profile-only edit with unchanged peer references even though `peer_revisions/4` assigns new generations and `peer_warm_plan/3` requires replacements; an isolated two-peer edit commits without `opendsc_service` while skipping four required warm actions. Add manager-level and synthetic integration regressions in the existing configuration tests that edit an already assigned shared profile without changing peer definitions, verify every affected transport retires under old settings and is replaced under candidate settings in one version, preserve unaffected peers and no-op/unreferenced-profile behavior, reject required warm work when the service is unavailable, and exercise compensation/fail-closed behavior after partial fan-out. Finding F2 per FR-028; SC-018; SC-020; US6/AC3; US6/AC6; plan: approved peer-local revision item 6; T130-T131; T135 (partial).
  Verified 2026-11-26: warm classification reuses prepared peer revisions,
  which already account for effective timers, while preserving global and
  disabled-peer change classification. Tests cover unavailable service,
  unreferenced/equivalent edits, two-peer profile-only replacement with old
  retirement/new startup timers, stable unrelated SCTP association/generation,
  compensation after all four steps and fatal fencing after inverse failure.
  Focused integration and the complete platform CT group pass.
- [X] T173 [HIGH] Derive SCTP parameter-condition event identity in `src/opendsc_config.erl` from the validated committed/effective configuration and appropriate local service context, not retained startup `bootstrap` globals. `commit_armed/3` updates the active snapshot before reconciling conditions, but `sctp_parameter_context/2` still reads the original Origin-Host/Origin-Realm, so a later `diameter.sctp.parameters_inconsistent` event can identify the old node after a successful global identity change. Add focused coverage in the existing configuration tests for a committed global host/realm change followed by a newly raised or changed SCTP parameter condition; assert the normalized event's current local identity and preserved peer context, without leaking rejected candidate values or widening logging allowlists. Finding F3 per FR-019; spec: Events and alarms; plan: authoritative Diameter globals; T156; T165 (partial).
  Verified 2026-11-26: condition context uses committed effective globals and
  configured local service identity, and includes the configured local port.
  The new owned-node regression first reproduced the stale host/realm, then
  passed with current normalized identity and peer/endpoint context. No logging
  allowlist or state/persisted-format shape changed. See the Phase 29 quickstart
  checkpoint for complete current Build evidence and the initial fixture failure.

## Phase 30: Convergence

- [X] T174 [CRITICAL] Audit authentication denials reached during native owner admission in `src/logging/opendsc_audit.erl` without weakening the current credential recheck. `admit_config_command/6` currently returns `authentication_failed` directly when authentication fails after a command has queued, producing no audit record despite an available owner. An isolated real-command regression queues an initially authenticated apply behind a credential revocation, commits the revocation, then observes the queued apply refused with only the revocation's two records and no denied-command record. Use an owner-local audited-denial path with correlated operation ID, trusted source, bounded action/target, synchronized outcome and increasing sequence; follow Constitution XXI's authentication-failure identity policy without trusting request claims or restoring authority from a cached actor. Do not synchronously re-enter the busy audit owner, issue a mutation permit, replay the effect or broaden authorization. Add focused regressions in the existing manager/audit tests using a real queued credential change, asserting denied-command records, unchanged post-revocation snapshot/primary/transport intent, and explicit denial-audit write failure/uncertainty without deadlock or credential/payload leakage. Finding F1 per Constitution XXI; FR-024; SC-014; US5/AC6; US5/AC9; plan: Runtime change sequence and audited command boundary; T126 (contradicts).
  Owner-admission authentication failures now use the existing private admission
  transaction with the original operation ID/deadline, null actor/role, bounded
  unknown action and trusted source. The denial-only effect receives no mutation
  permit. Three real queued-revocation regressions failed first with zero denial
  records, then passed, including intent failure and uncertain outcome failure.
  The focused manager/audit run passed 121 tests; the final product EUnit run
  passed 1,400. Full Build validation remains blocked by the unchanged
  `diameter_timer_profile_synthetic` watchdog timing assertion in the platform
  group; its isolated rerun passed, but two complete reruns still failed that
  assertion. See the Phase 30 quickstart checkpoint for complete evidence.

## Phase 31: Watchdog validation follow-up

- [X] T175 Correct the inbound watchdog measurement in `test/config/opendsc_config_SUITE.erl:diameter_timer_profile_synthetic` per T146, SC-019 and US6/AC4. Anchor Tw to the last received request rather than the later application-timeout answer, following RFC 3539 section 3.4.1 and stock OTP behavior. Preserve the existing jitter/minimum bounds, route-timeout and incoming-DPR grace assertions; rerun the focused case and complete platform CT group, then reconcile the current Build evidence without hiding the Phase 30 failures.
  Corrected the stopwatch to use the request-send boundary already observed by
  the synthetic target. Waiting for the generated 1750-ms timeout answer had
  incorrectly shortened the measured Tw interval. Three fresh focused runs pass
  with the original 3800-9000-ms assertion, and fmt/compile/xref pass on pinned
  OTP 29.1.2. The complete platform group passes 263 cases with two expected
  opt-in audit skips on rerun; its first attempt passed the timer case but halted
  during separate SCTP setup for `role_mapping_wire_audit`. No production code,
  timer bounds or protocol assertions changed. Phase 31 quickstart evidence
  reconciles this result with the unchanged production tree's Phase 30 checks.

## Phase 32: Convergence

- [X] T176 [CRITICAL] Make typed audit-owner authentication denials work with the offline configuration authority in `src/logging/opendsc_audit.erl` without crashing or omitting the denial transaction. `admit_authentication_denial/4` handles only `{error, not_ready}` from `opendsc_config:snapshot/0`, but the legitimate offline authority has no published snapshot and returns `{error, maintenance_only}`. A disposable fixture using the current compiled code reproduces an invalid-credential `execute_config_command/3` returning uncertain, the owner exiting with that case clause, and zero denial writes. Handle the supported offline/unpublished-snapshot case explicitly, using an appropriate nullable version and retaining unknown actor/no authenticated role, trusted source, the original operation ID/deadline, no mutation permit/effect, synchronized denial records, and explicit audit-write failure/uncertain reconciliation behavior. Add focused offline-owner regressions alongside the existing runtime queued-denial coverage; do not activate migration output, mutate source configuration, or touch installed services/state. Finding F1 per Constitution XXI; FR-024; SC-014; T162; T174 (contradicts).
  Verified 2026-11-26: explicit maintenance-only snapshot handling preserves the
  existing denial transaction. Three offline regressions cover synchronized
  denial, intent-write failure and uncertain outcome-write failure, with an
  alive owner, null actor/role/version, unchanged source files, no permit/service
  or output activation, and retained pending reconciliation where required.
- [X] T177 [HIGH] Complete the documented unwrapped native `{update, ExpectedVersion, Operation}` path for `{update_peer, PeerId, Fields}` and `{remove_default_route, Fields}` in `src/opendsc_config.erl`. Both operations are documented for `command/2` and implemented by `management_candidate/2`, but `command_context/2` assigns `unknown_operation` and `permit_request_matches/2` lacks their action mappings. With a valid administrator and available audit owner, a disposable fixture reproduces native default-route removal returning `audit_failure`, while the equivalent existing audit-wrapped operation applies and persists version 2. Reuse the existing validated action mapping so command context and permit matching agree rather than requiring callers to discover an undocumented wrapper workaround. Preserve current authorization, execution-time expected-version checks, field validation and actor attribution; add focused native success and invalid-field/stale-version regressions in `test/config/opendsc_config_manager_tests.erl` without weakening existing wrapped REST/CLI coverage or adding an unaudited path. Finding F2 per FR-001; FR-002; FR-024; SC-004; SC-014; plan: Runtime change sequence; T126 (partial).
  Verified 2026-11-26: native context and permit checks share validated action
  mapping, including the existing peer/default-route validators. Native success,
  audit attribution, viewer denial, stale-version and invalid-field regressions
  pass. The combined manager/audit selector passes 126 tests; full product EUnit
  passes 1,405 tests on pinned OTP 29.1.2, with fmt/compile/xref also passing.
