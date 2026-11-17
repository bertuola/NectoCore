# Tasks: Operator Management API and CLI (F15)

**Input**: Design artifacts in `specs/015-management-api-cli/`: `spec.md`, `plan.md`, `research.md`, `data-model.md`, `quickstart.md`, and `contracts/`.

**Prerequisites**: OTP 29.1.2, Rebar3 3.28.0, and Elixir 1.20.5-otp-29 from `.tool-versions`. F10/F11 own configuration and lifecycle; F12/F13/F14 supply their respective policy, binding, and key capabilities. F17 owns captures.

**Tests**: Required by the supplied implementation instructions, acceptance scenarios, and constitution. Write focused failing tests before behavior changes. ExUnit covers HTTP, CLI, roles, and structured logs; Erlang EUnit/Common Test remain authoritative for the core. Tests with substituted core providers prove adapter behavior, not acceptance of an absent provider.

**Organization**: Setup, foundation, then US1, US2, US4 (P1), US3 (P2), and cross-cutting acceptance. US4's complete live parity gate necessarily waits for US3. Tasks are checked only after their outcomes are verified; approved design clarification does not constitute implementation of the management feature.

## Format and Path Conventions

- Checklist format: `- [ ] Tnnn [P?] [USn?] Description with exact file paths`.
- `[P]` identifies disjoint-file work eligible to run concurrently after its stated prerequisites; it never overrides dependencies.
- `management/` is the new Mix application. Existing `cli/` remains the F11 backup escript.
- Erlang ownership stays under `src/`; new test directories must be registered individually in `rebar.config`, never alongside an overlapping parent.
- Add public module/function/type documentation with implementation; configuration-owning modules need configuration tables. Do not introduce user-written Elixir signatures contrary to the supplied Elixir 1.20 direction; retain Dialyxir.
- Do not commit credentials, rewrite unrelated local configuration, edit generated catalogues directly, or invent successful unsupported operations.

## Phase 1: Setup

**Purpose**: Resolve design gates and establish the separately built application.

- [X] T001 Resolve the token-disclosure contradiction in `specs/015-management-api-cli/spec.md`, `data-model.md`, `research.md`, and `contracts/cli.md`; approved 2026-11-17: one-time administrator TLS issuance/rotation delivery, CLI exclusive new mode-0600 output file only, no stdout or subsequent raw-token disclosure. Also record approved manager-atomic administrator authorization for credential-changing rollback in `contracts/operations.md`.
- [X] T002 Complete the reviewed operation inventory in `specs/015-management-api-cli/contracts/operations.md`: enumerate all 33 planned route/method operations, add the missing CLI backup metadata-view command to `contracts/cli.md`, identify existing versus proposed provider functions and explicit unavailable F14/F17 providers, specify mutation/precondition/audit outcomes, and exclude protocol-data APIs such as `opendsc:request/5` from management scope.
- [X] T003 Define bounded request bytes, nesting, identifiers, page/result sizes, call deadlines, capture lifetime, and audit retention/query limits in `specs/015-management-api-cli/contracts/management.openapi.json` and `data-model.md`; replace unconstrained supported request/success placeholders with explicit schemas and error/status mappings, including cold restart-required and uncertain outcomes. Unavailable F14/F17 providers explicitly promise no successful response or invented provider-owned schema; add those schemas with their owning capabilities.
- [X] T004 Create `management/mix.exs`, `management/.formatter.exs`, `management/.gitignore`, `management/config/config.exs`, and `management/test/test_helper.exs` for Elixir 1.20.5 with `{:opendsc, path: "..", manager: :rebar3}`, Plug/Bandit, Dialyxir, native Mix coverage, ExDoc, MixAudit, and StreamData; configure built-in JSON, warnings-as-errors, an enforced 80% coverage floor, and the REST-client escript without modifying `cli/mix.exs`.
- [X] T005 Resolve exact approved dependency versions into `management/mix.lock` and record their runtime/build/test/docs/audit classification in `config/tooling.lock`; preserve the existing pins in `.tool-versions` and root locks, allow inventoried development-only MixAudit parser dependencies, and reject a second runtime JSON codec or Logger backend.
- [X] T006 Create the supervised application skeleton in `management/lib/opendsc_management/application.ex`, `management/lib/opendsc_management/core.ex`, and `management/lib/opendsc_management/router.ex` with a documented injectable core boundary for tests, an explicit dependency on `:opendsc`, and no listener exposure before validated TLS/authentication/audit startup.

**Checkpoint**: Mix skeleton builds with the pinned toolchain; T001's approved one-time delivery policy must be honored by token issuance, not interpreted as general authorization to disclose secrets.

**Execution status (2026-11-17)**: T001-T006 are complete. After the operator
resolved dependencies, `mix format` corrected extra trailing blank lines from
the earlier fallback formatter. `mix format --check-formatted`,
`mix compile --warnings-as-errors`, and
`mix test --cover --warnings-as-errors` now pass: 11 tests and 100% coverage of
the four skeleton modules. `management/mix.lock` contains 23 Hex packages;
`config/tooling.lock` classifies and pins their versions/checksums. Tests check
lock parity, the shared Erlang runtime pins, and the runtime dependency closure
excluding audit-only codecs. Root `rebar3 compile` and whitespace checks pass.
Supported schemas previously passed Draft 2020-12 meta-validation. Third-party
`yamerl` and `enough` deprecation warnings observed during the first dependency
build remain unsuppressed; this does not establish a warning-free clean
dependency build. No listener or privileged dispatcher is enabled. T012
independently blocks privileged dispatch, not the unblocked credential work
starting with T007; full release/SBOM inventory integration remains T068.

## Phase 2: Foundational Prerequisites

**Purpose**: Secure common infrastructure before any management resource is exposed.

### Core authority and credentials

- [X] T007 Write failing schema/manager tests in `test/config/opendsc_config_schema_tests.erl` and `test/config/opendsc_config_manager_tests.erl` for users, token digests, duplicate identifiers, invalid roles, removal of the final enabled administrator, credential rotation/revocation, atomic failures, restart/recovery, and credentials surviving unrelated resource updates.
- [X] T008 Extend `src/config/opendsc_config_schema.erl`, `src/opendsc_config.erl`, and `src/config/opendsc_config_store.erl` only as required for F10-owned management users/credentials, explicit schema migration and change classification; enforce the model constraints verbatim: "User IDs are unique.", "Roles are `viewer`, `operator`, or `administrator`.", "Preserve at least one enabled administrator.", "A token belongs to one user.", and "store only a one-way digest."
- [X] T009 Define and test secure first-administrator provisioning and digest lifecycle through documented F10 operations in `src/opendsc_config.erl`, `test/config/opendsc_config_manager_tests.erl`, and `docs/configuration.md`; avoid an unauthenticated bootstrap REST route, built-in token, recoverable secret, or last-administrator lockout, and honor the T001 decision.
- [X] T010 Extend `src/opendsc_config.erl`, `src/config/opendsc_config_store.erl`, `src/lifecycle/opendsc_backup.erl`, and `test/lifecycle/opendsc_backup_tests.erl` for the documented credential policy: management/configuration exports and diagnostics omit raw tokens and token digests, backups/restores preserve or reprovision access according to an explicit policy, and public manager-owned candidate updates never erase credentials by round-tripping a redacted export.

**Credential checkpoint (2026-11-17)**: T007-T010 and T081 are verified; 11/81
tasks are complete overall. `opendsc_config_credentials` is a pure Erlang
helper; only F10 commits its candidates. Existing pre-schema-6 documents and
hashes remain unchanged until an update publishes current schema 6.
Credentials are hot changes. Trusted local first provisioning, authentication,
versioned user views, credential/resource updates and role-aware rollback are
documented. Cached identities are reauthorized against current authority inside
mutations. Public snapshots, supervised-child views, exports and process status
omit credential records; authentication RPC failures do not expose bearer-bearing
exit contexts. Encrypted F11 backup/restore preserves complete authority, with
legacy reprovisioning and offline-only restore documented.

Test-first failures were reproduced for the new authority/schema APIs, schema-5
backup support, snapshot digest disclosure, and authentication-timeout disclosure
before their fixes. The focused schema/manager/backup EUnit selection passes
100 tests. Four PropEr properties run 1000 trials each with seeds 151-154;
an additional malformed-credential corpus runs 1000 trials with seed 915.
Existing EUnit discovery includes these properties in core CI. Configuration
CT passes 44 cases and documentation CT passes 9. Compile, xref, Dialyzer,
configured erlfmt checks, strict ExDoc and whitespace checks pass. The unchanged
Mix skeleton passes formatting, warnings-as-errors compilation, and 11 tests
with 100% coverage of its four modules, not of F15 as a whole. A broader
configuration EUnit selection was denied execution permission and is not
claimed as run. Full acceptance and core coverage remain pending. No management
listener or privileged dispatcher is enabled.

### Durable audit and logging

- [X] T011 Write failing durability, query, and reconciliation tests in `test/logging/opendsc_audit_tests.erl` and `test/lifecycle/opendsc_audit_SUITE.erl` for intent-before-effect ordering, synchronized outcomes, denied/failed actions, journal/socket/sync failure, bounded deadlines, crash between effect and outcome, restart reconciliation, administrator history access, and independent retention.
- [X] T012 Prove and document a bounded namespace-aware journald write/synchronization mechanism for the pinned Linux/systemd baseline in `docs/adr/0016-f15-management.md` and `specs/015-management-api-cli/research.md`; demonstrate that the synchronization barrier covers the emitted event rather than merely draining an asynchronous logger mailbox, and block privileged-action enablement if durability cannot be confirmed.
- [X] T013 Implement the core-owned namespace-aware OTP logger handler in `src/logging/opendsc_audit_handler.erl` and audit owner in `src/logging/opendsc_audit.erl` using `opendsc_json_formatter`, the T012 mechanism, and an allowlisted envelope; preserve the model rule "A synchronized intent precedes each privileged action; a synchronized outcome follows it." and leave a failed outcome pending without returning success or blindly replaying side effects.
- [X] T014 Add documented bounded `opendsc:audit_history/1` in `src/opendsc.erl` backed by `src/logging/opendsc_audit.erl`, with validated cursors/filters, explicit journal failures, response allowlists, and startup/request reconciliation against documented core version/operation history; expose unresolved outcomes explicitly rather than guessing completion.
- [X] T015 Extend `src/logging/opendsc_log_events.erl`, `src/logging/opendsc_json_formatter.erl`, and `test/logging/opendsc_events_tests.erl` for bounded `management.request`, `authorization.denied`, and distinct audit intent/result/reconciliation envelopes carrying actor, role, operation, event/operation IDs, time, applicable configuration version, and result; omit tokens, digests, keys, subscriber data, and payloads and add no alarm definitions.
- [X] T016 Integrate audit supervision/lifecycle and logger save/restore with `src/opendsc_sup.erl`, `src/opendsc_app.erl`, and `src/opendsc.app.src`; configure independently retained `opendsc-audit` journald transport with least-privilege writer/reader access in `config/systemd/opendsc.service`, `config/systemd/journald@opendsc-audit.conf`, and `docs/operations/logging.md`, without moving all general logs into the audit namespace or adding a file sink.

### HTTP security and common dispatch

- [X] T017 Write failing foundation tests in `management/test/auth_test.exs`, `management/test/authorization_test.exs`, `management/test/audit_test.exs`, and `management/test/problem_test.exs` for invalid/revoked/disabled credentials, central deny-by-default role checks, audit failures, redaction, malformed JSON, unknown routes, and core failures; use ExUnit.CaptureLog with its `:formatter` option for actual shared-format JSON assertions.
- [X] T018 Implement `management/lib/opendsc_management/auth.ex` and `management/lib/opendsc_management/authorization.ex` with high-entropy opaque tokens, one-way digest verification resistant to timing disclosure, immediate F10 role/revocation visibility, protected-resource existence concealment, and an explicit operation allowlist; never infer permissions from the CLI or retain stale authority after rollback/restore.
- [X] T019 Implement `management/lib/opendsc_management/operations.ex`, `management/lib/opendsc_management/core.ex`, and `management/lib/opendsc_management/audit.ex` as the single server operation-to-role/provider/audit boundary using only documented Erlang APIs; authorize before core calls, audit denied and failed privileged attempts, synchronize intent/outcome around effects, and preserve explicit unavailable/timeout/uncertain results.
- [X] T020 Implement `management/lib/opendsc_management/problem.ex`, `management/lib/opendsc_management/input.ex`, and `management/lib/opendsc_management/router.ex` with built-in JSON and RFC 9457 `application/problem+json` for every failure path, validated `If-Match`, T003 limits, safe identifiers/cursors, and bounded timeouts; map stale versions to 412 and invalid candidates to 422 while keeping restart-required outcomes distinguishable from runtime application.
- [X] T021 Implement validated cold listener bootstrap and Bandit HTTPS-only startup in `management/config/runtime.exs` and `management/lib/opendsc_management/application.ex`; require certificate/key and secure bind settings, fail explicitly on invalid TLS/auth/audit prerequisites, preserve core liveness/readiness semantics, and add real TLS/no-plaintext/invalid-certificate tests in `management/test/tls_test.exs`.
- [X] T022 Register the new non-overlapping Erlang test locations, documentation modules, and dependencies in `rebar.config` and `src/opendsc.app.src`, then validate Phase 2 tests and documented API/xref boundaries with the pinned toolchain before exposing resources in `management/lib/opendsc_management/router.ex`.

**Checkpoint**: No HTTP resource is publicly enabled without TLS, authentication, server RBAC, bounded inputs, explicit errors, and synchronized privileged-action auditing. The Erlang core has no Elixir dependency.

## Phase 3: User Story 1 - Manage Node Configuration (P1, MVP)

**Goal**: Safely read and mutate peers, routes, screening/topology policies, and backend bindings through F10.

**Independent test**: Starting from a known core configuration and administrator credential, compare core and REST outcomes for every resource; verify live peer status, stale/invalid rejection, compensation, version changes, and cold restart-required results. Repeat through the CLI after US4 is available.

### Tests first

- [X] T023 [P] [US1] Add serialized peer-snapshot EUnit and loopback CT cases in `test/peer/opendsc_registry_tests.erl` and `test/peer/opendsc_peer_SUITE.erl` for connected/disconnected/configured peers, concurrent version changes, registry/service unavailability, and response privacy without reading ETS.
- [ ] T024 [P] [US1] Add configuration endpoint tests in `management/test/configuration_resources_test.exs` for peers/routes/screening/topology/backends, exact core result/version semantics, stale 412, invalid 422, concurrent edits, hot/warm failure compensation, cold restart-required, unsupported F14/provider schemas, and no secret-bearing projections.

### Implementation

- [X] T025 [US1] Add the serialized allowlisted peer-view query to `src/peer/opendsc_registry.erl` and documented `opendsc:peers/0` in `src/opendsc.erl`, combining configured identity with public live status; satisfy "No private ETS or protocol payload is exposed." and return unavailable/consistency outcomes explicitly rather than fabricating a disconnected snapshot.
- [X] T026 [US1] Implement manager-backed resource reads and candidate construction in `management/lib/opendsc_management/configuration.ex` using documented F10 APIs; preserve unedited fields and credential records, bind the expected version to the snapshot, and never write operational files or duplicate F10 validation.
- [ ] T027 [US1] Implement peers list/add/remove/enable/disable handlers in `management/lib/opendsc_management/resources/peers.ex` and register their operation IDs in `management/lib/opendsc_management/router.ex`; enforce administrator writes, viewer-safe views with separate administrative/live state, required version preconditions, synchronized audit, and core-owned validation/persistence.
- [ ] T028 [P] [US1] Implement routing-table show/replace in `management/lib/opendsc_management/resources/routes.ex` using T026 and the shared dispatcher, including expected versions and unmodified effective F10 failure/change-class semantics.
- [ ] T029 [P] [US1] Implement screening/topology show/replace in `management/lib/opendsc_management/resources/policies.ex` using T026 and documented F12/F14 schema/provider capabilities; report absent support explicitly and never implement screening/topology algorithms in Elixir.
- [ ] T030 [P] [US1] Implement backend-binding show/replace in `management/lib/opendsc_management/resources/backends.ex` using T026 and F13's schema; preserve cold classification and hosted-identity constraints rather than claiming an active runtime update.
- [ ] T031 [US1] Register routes/policies/backends in `management/lib/opendsc_management/router.ex`, complete their request/success/error schemas in `management/openapi.json`, and run `management/test/configuration_resources_test.exs` against real documented F10 providers for atomicity, persistence, compensation, and restart-required assertions.
- [ ] T032 [US1] Document configuration operations, live-status consistency, version preconditions, redaction, and cold outcomes in `docs/configuration.md` and `specs/015-management-api-cli/contracts/operations.md`, preserving the existing F10 semantics and distinguishing unsupported capabilities from accepted changes.

**Checkpoint**: Secure configuration REST MVP. US1's full REST/CLI acceptance remains pending US4.

## Phase 4: User Story 2 - Authenticate and Act Within a Role (P1)

**Goal**: Individually attributable credentials, exact role permissions, and audited privileged actions, including capture/key capability adapters.

**Independent test**: Execute the complete operation/role matrix over TLS; allowed operations reach their provider only when available, forbidden requests never reach it, revoked credentials stop working, and every change/privileged success/failure/denial has an appropriate audit record. Successful real captures remain gated by F17.

### Tests first

- [X] T033 [P] [US2] Expand `management/test/authorization_test.exs` and `management/test/operations_test.exs` into table-driven tests for every operation ID and viewer/operator/administrator, including conditional unmasked permissions, administrator-only audit reads, unauthenticated health queries, no protected-existence leak, and denial before core side effects.
- [ ] T034 [P] [US2] Add lifecycle and rollback/restore authority tests in `management/test/credentials_test.exs` for issuance/rotation policy from T001, digest-only storage, unique users/token ownership, disabled users, immediate revocation/role changes, first/final administrator protection, manager-atomic operator denial for rollback changing users/roles/enabled states/credentials (including historical admin roles and revoked tokens), and secret absence except the approved one-time delivery channel.
- [ ] T035 [P] [US2] Add provider and audit tests in `management/test/privileged_actions_test.exs` for masked capture start/owner stop, non-owner denial, administrator unmasked capture with explicit bounded expiry, administrator key metadata/rotation without key material, unavailable F14/F17 providers, and journal failure before/after a core effect.

### Implementation

- [ ] T036 [US2] Implement administrator user listing/role assignment in `management/lib/opendsc_management/resources/users.ex` through versioned F10 operations; enforce "Preserve at least one enabled administrator.", conceal credentials, and audit role changes without enabling operator/viewer self-escalation.
- [ ] T037 [US2] Implement administrator token create/rotate/revoke in `management/lib/opendsc_management/resources/tokens.ex` and `management/lib/opendsc_management/credentials.ex` only after T001; enforce "High-entropy opaque secret generated once", "A token belongs to one user.", and "store only a one-way digest.", and apply the approved one-time delivery policy without logging or exporting credentials.
- [ ] T038 [US2] Implement capture/key adapters in `management/lib/opendsc_management/capabilities.ex` using only documented F17/F14 APIs and explicit capability discovery; missing providers return unsupported/unavailable errors, never synthetic identifiers, fabricated results, or a new capture/key engine.
- [ ] T039 [US2] Implement capture start/stop in `management/lib/opendsc_management/resources/captures.ex` with masked operator start, "An operator may stop a capture that the operator started", administrator-only explicit time-limited unmasking, synchronized audit, and ownership checks through documented provider state rather than private storage.
- [ ] T040 [US2] Implement administrator key metadata/rotation in `management/lib/opendsc_management/resources/keys.ex` with public F14 providers and synchronized audit; uphold "key material MUST NOT be returned through management responses" and leave unavailable provider acceptance open.
- [ ] T041 [US2] Register user/token/capture/key routes and conditional role rules in `management/lib/opendsc_management/router.ex` and `management/lib/opendsc_management/operations.ex`; update `management/openapi.json` for T001's approved issuance semantics and the capture owner/masking constraints.
- [ ] T042 [US2] Verify structured request/denial and dedicated audit events in `management/test/security_logging_test.exs` using ExUnit.CaptureLog's `:formatter`; inject secrets, digests, payloads, malformed authentication, and privileged failures and prove diagnostics do not replace durable audit records or disclose protected data.
- [ ] T043 [US2] Document per-user provisioning, revocation/rotation, exact role matrix, administrator audit-read assumption, token delivery policy, capture ownership/expiry, and F14/F17 acceptance gates in `docs/security/threat-model.md` and `specs/015-management-api-cli/contracts/operations.md`.

**Checkpoint**: Roles and credential lifecycle are enforced server-side. Authorization tests with substituted capture/key providers do not close missing-provider acceptance.

## Phase 5: User Story 4 - Use Either Interface Consistently (P1)

**Goal**: One operation inventory for REST and a thin HTTPS CLI, with equivalent results, preconditions, errors, and authorization.

**Independent test**: Build the escript, drive each command against a TLS test server, verify method/path/body/If-Match and normalized outcomes against its inventory row, and compare available real provider results from equivalent starting states. Complete all live endpoint parity after US3.

### Tests first

- [ ] T044 [P] [US4] Add CLI parser/client tests in `management/test/cli_test.exs` for every command in `contracts/cli.md`, backup metadata view, help/available-option errors, invalid options and subcommands, nonzero failures, matching RFC 9457 codes, cold changes, and timeout uncertainty.
- [ ] T045 [P] [US4] Add HTTPS/credential tests in `management/test/client_test.exs` for CA/hostname validation, plaintext rejection, protected mode-0600 token files and `OPENDSC_TOKEN`, no token argument/output, conflicting credential-source behavior, bounded requests, unsafe redirects, and no automatic replay of uncertain mutations.
- [ ] T046 [P] [US4] Add operation and schema parity tests in `management/test/openapi_test.exs` comparing router inventory, role/precondition/audit metadata, CLI mapping, and all 33 contract operation IDs; validate OpenAPI 3.1 with repository-standard schema tooling and reject missing request/success/error schemas rather than only parsing JSON.

### Implementation

- [ ] T047 [US4] Implement the HTTPS-only REST client in `management/lib/opendsc_management/client.ex` with certificate/hostname verification, the approved credential-source policy, timeouts, built-in JSON, and RFC 9457 decoding; depend on no direct core operation from the CLI and never forward bearer tokens to another origin.
- [ ] T048 [US4] Implement OptionParser global options and command dispatch in `management/lib/opendsc_management/cli.ex`; provide `--base-url`, `--token-file`, `--ca-cert`, `--expected-version`, `--format`, `--timeout-ms`, and `--help` exactly as bounded in the contract, with parse errors listing available options.
- [ ] T049 [US4] Implement all resource/subcommand mappings in `management/lib/opendsc_management/cli_commands.ex`, including configuration, alarm/version/health, backup metadata/create/restore, audit history, user/token, capture, and key operations; use the T002 inventory and preserve If-Match, URI escaping, conditional permissions, and unsupported outcomes.
- [ ] T050 [US4] Implement redacted text/JSON rendering and exit statuses in `management/lib/opendsc_management/cli_output.ex`; preserve actual result/version and restart-required/pending/uncertain state, honor T001 token delivery, and never print success for failed/unsupported actions or secret-bearing raw errors.
- [ ] T051 [US4] Wire the executable as `opendsc-management` in `management/mix.exs`, build it through `scripts/build_management.sh`, and add an actual escript-over-TLS smoke test in `management/test/cli_release_test.exs` proving it is a REST client and leaves `cli/opendsc-backup` independently usable.
- [ ] T052 [US4] Finish `management/openapi.json` and synchronize `docs/api/management.openapi.json` and `specs/015-management-api-cli/contracts/management.openapi.json`; include explicit schemas/statuses/authentication/roles for all operations, and wire deterministic document/router/CLI parity checks in `management/test/openapi_test.exs`.
- [ ] T053 [US4] Document CLI commands, secure token sources, TLS trust setup, available-option errors, exit/result semantics, and full operation mappings in `specs/015-management-api-cli/contracts/cli.md` and `docs/getting-started.md`; validate the currently available US1/US2 operations against both interfaces without declaring unavailable US3/F17 scenarios passed.

**Checkpoint**: CLI and complete contracts are available. US4 is not fully accepted until US3 and the final real-provider parity gate pass.

## Phase 6: User Story 3 - Inspect and Operate Node Services (P2)

**Goal**: Alarm inspection/acknowledgement, configuration versions/rollback, bounded backup/restore, distinct core health, and administrator audit history.

**Independent test**: Against controlled core state, compare documented core results with REST and CLI for all service operations, role permissions, failures, version changes, and audit results. Inject provider outages and confirm there is no success-shaped fallback.

### Tests first

- [ ] T054 [P] [US3] Add provider-scoped backup list/metadata/restore tests in `test/lifecycle/opendsc_backup_tests.erl` and `test/lifecycle/opendsc_backup_SUITE.erl` covering bounded pagination, protected directory confinement, identifier validation, symlinks/traversal, missing/corrupt backups, create/restore failures, credential policy, and preservation of the F11 backup CLI.
- [ ] T055 [P] [US3] Add alarm and version tests in `management/test/service_operations_test.exs` for active/history consistency, acknowledgement actor attribution, viewer denial, version listing/view redaction, operator rollback creating a new version, stale preconditions, retention misses, persistence uncertainty, and cold outcomes.
- [ ] T056 [P] [US3] Add health/backup/audit tests in `management/test/service_queries_test.exs` for distinct not-live/not-ready results, no dependence on remote-peer availability, viewer-safe backup metadata, administrator create/restore, bounded administrator-only audit reads that are themselves audited, and provider/journal failures.

### Implementation

- [ ] T057 [US3] Add documented bounded backup identifier/list/metadata wrappers in `src/lifecycle/opendsc_backup.erl` around existing F11 operations; restrict access to the configured protected directory, reject path traversal/symlink escapes and unbounded queries, and retain core snapshot/restore semantics without implementing file copying in Elixir.
- [ ] T058 [P] [US3] Implement configuration version list/view/rollback in `management/lib/opendsc_management/resources/versions.ex` through documented F10 APIs; add a manager-serialized role-aware rollback entry point in `src/opendsc_config.erl` preserving trusted Erlang `rollback/2`, reject operator effective changes to users/roles/enabled states/credentials atomically, uphold "Rollback submits the selected content as a new F10 change." and "Cold changes are not presented as active.", use current expected versions, and redact exported credentials.
- [ ] T059 [P] [US3] Implement alarm list/history/acknowledgement in `management/lib/opendsc_management/resources/alarms.ex` using `opendsc_alarm:active/0`, `history_query/1`, and `ack/2`; attribute acknowledgements to the authenticated user, retain core eligibility/failure semantics, bound queries, and add no alarm definition.
- [ ] T060 [P] [US3] Implement health projections in `management/lib/opendsc_management/resources/health.ex` from `opendsc:status/0`; uphold "liveness and readiness remain distinct.", preserve bounded core reason codes and lifecycle failures, require viewer authentication, and do not redefine F11 Diameter readiness or require remote peers.
- [ ] T061 [US3] Implement backup list/view/create/restore in `management/lib/opendsc_management/resources/backups.ex` using T057's documented scoped APIs; enforce viewer metadata versus administrator actions, required mutation preconditions from T002, audit all privileged outcomes, and never claim partial restore success or allow arbitrary filesystem paths.
- [ ] T062 [P] [US3] Implement administrator audit-history queries in `management/lib/opendsc_management/resources/audit.ex` using `opendsc:audit_history/1`; uphold "History is administrator-only and paginated.", reject viewer/operator access without contents, bound filters/cursors/results, redact secrets/payloads, and audit the read without recursive self-query.
- [ ] T063 [US3] Register service routes in `management/lib/opendsc_management/router.ex` and update `management/lib/opendsc_management/operations.ex` and `management/openapi.json`; verify every version/alarm/backup/health/audit inventory row has its documented provider, role, precondition, audit requirement, and RFC 9457 mapping.
- [ ] T064 [US3] Add real-provider integration checks in `management/test/core_services_integration_test.exs` for acknowledgement, version rollback, scoped backup/restore, health, and audit history through REST and the T049 CLI; reset fixtures between equivalent runs and keep Erlang Common Test authoritative for underlying lifecycle behavior.
- [ ] T065 [US3] Document alarm/version/backup/health/audit workflows and failure recovery in `docs/operations/lifecycle.md`, `docs/deployment.md`, and `specs/015-management-api-cli/contracts/operations.md`; reference rather than manually edit the generated `docs/operations/alarms.md` catalogue, document independent journal retention and pending audit reconciliation, and preserve F11 backup commands.

**Checkpoint**: All available core service operations are exposed through both surfaces. Audit-history role assumption and F17 capture dependency remain explicit.

## Phase 7: Release, Documentation, CI, and Cross-Cutting Acceptance

**Purpose**: Ship a reproducible Linux release and validate the whole reviewed inventory without weakening existing acceptance gates.

- [ ] T066 Write build/release regression tests in `test/governance/opendsc_release_inventory_tests.erl` and `test/lifecycle/opendsc_release_SUITE.erl` for Mix-app staging, single core inclusion, OTP startup order, management TLS listener failure, unchanged core readiness, backup escript availability, runtime dependency closure, and reproducible executable/package metadata.
- [ ] T067 Complete `scripts/build_management.sh` and `rebar.config` release integration to stage only locked runtime Mix applications through relx `lib_dirs`, include/start `opendsc_management` after `opendsc`, avoid recursive root-release/path-dependency builds and duplicate core copies, include `opendsc-management`, preserve the F11 backup hook, and respect `REBAR_BASE_DIR`.
- [ ] T068 Extend `scripts/dependencies.escript`, `config/tooling.lock`, `test/governance/opendsc_dependency_tests.erl`, and `test/governance/opendsc_release_inventory_tests.erl` to reconcile `management/mix.lock`, path-core identity, staged release apps, tooling classifications, checksums/provenance, SBOM components, and advisory/retirement results; fail on missing/extra packages or unavailable scanners.
- [ ] T069 Update `.github/workflows/ci.yml` and `.github/workflows/release.yml` with exact Elixir/tool pins, lock-sensitive caches, release staging, and required `mix format --check-formatted`, `mix compile --warnings-as-errors`, `mix test --cover --warnings-as-errors`, `mix dialyzer`, `mix docs`, `mix deps.audit`, and `mix hex.audit`; retain ordered Erlang acceptance and independently enforced 80% Mix coverage.
- [ ] T070 [P] Add cross-language privacy and architecture regression tests in `management/test/privacy_test.exs` and `management/test/core_boundary_test.exs` for every request/result/error/audit/output path, malformed and oversized inputs, unknown fields, no private core/ETS calls, no Logger backends, no direct CLI core dispatch, and no duplicated validation/protocol/capture engine.
- [ ] T071 Run the complete REST/core/CLI parity matrix in `management/test/parity_test.exs` from identical resettable starting states, exercising every T002 inventory row across all roles and checking effective state/version, problem code, cold classification, denied side effects, and synchronized audit actor/action/time/version/result; separately label tests using substituted providers.
- [ ] T072 Close supported capability acceptance in `management/test/capabilities_integration_test.exs`, `specs/015-management-api-cli/quickstart.md`, and `docs/increments/F15.md` only against documented real F12/F13/F14 providers and, for capture start/stop/owner/masking/expiry success, the future F17 provider; leave this task blocked and F15 not fully accepted while required providers are absent rather than weakening the role matrix or fabricating success.
- [ ] T073 Add host-level audit acceptance in `test/lifecycle/opendsc_audit_SUITE.erl` for journal namespace isolation, independent retention, bounded synchronization under failure, pending result recovery across process/node restart, and least-privilege queries; document required host/systemd prerequisites and do not relabel an unrun host test as a pass.
- [ ] T074 Finish public API/module/configuration documentation and the management ADR in `src/opendsc.erl`, `src/logging/opendsc_audit.erl`, `src/logging/opendsc_audit_handler.erl`, `management/lib/opendsc_management/application.ex`, `docs/adr/0016-f15-management.md`, and `docs/configuration.md`, including cold settings, operational credentials, timeout/uncertainty behavior, and no application file logging.
- [ ] T075 Update `rebar.config` ExDoc extras and `test/fixtures/documentation-inventory.config` for new documentation/examples and shifted fence locations, annotate executable examples, and extend `test/governance/opendsc_docs_SUITE.erl` for F15 documentation/OpenAPI inventory while respecting its existing example-execution conventions.
- [ ] T076 Regenerate log/alarm catalogues from definitions using `scripts/gen_catalogues.escript`, check no new alarm definition appears, and validate `docs/operations/log-events.md`, `docs/operations/alarms.md`, and the synchronized OpenAPI copies without hand-editing generated content.
- [ ] T077 Update `README.md`, `CHANGELOG.md`, `docs/development/testing.md`, `docs/development/releasing.md`, `docs/security/threat-model.md`, and `docs/increments/F15.md` with shipped capabilities, secure setup, roles, audit retention/reconciliation, release/tooling changes, and genuine acceptance status; preserve validated status/coverage conventions and the F1 T051 waiver.
- [ ] T078 Execute and record the pinned ordered core acceptance sequence from `docs/development/testing.md` and all requested Mix gates plus the 80% threshold in `specs/015-management-api-cli/quickstart.md`; use one `REBAR_BASE_DIR` for EUnit/CT coverage, run dependency/SBOM checks in their required clean-source context, preserve F11 backup smoke tests, and report unavailable audits, host tests, or F17 capabilities as blockers rather than passes.
- [ ] T079 Execute the end-to-end TLS release walkthrough in `specs/015-management-api-cli/quickstart.md`, covering each role, every available operation, restart-required changes, invalid/stale input, revocation/role rollback/restore, audit-write/sync failures, and plaintext/invalid-certificate rejection; attach reproducible results and leave F15 acceptance open until T071-T073 and T078 pass.
- [ ] T080 Add generated malformed-input/property tests with reproducible seeds and bounded trial counts for JSON bodies/depth, bearer headers, If-Match, identifiers/cursors, and CLI arguments in `management/test/input_property_test.exs` and `management/test/cli_property_test.exs`; register the chosen generator in `management/mix.exs`, `management/mix.lock`, and `config/tooling.lock`, assert explicit bounded rejection/no protected effects/no secret-bearing output, and run them in `.github/workflows/ci.yml` before T078-T079.
- [X] T081 Extend generated credential-record validation tests in `test/config/opendsc_config_schema_tests.erl` using existing PropEr infrastructure for duplicate/malformed IDs, role/digest/enabled fields, size boundaries, and enabled-administrator invariants; run the generated cases in the existing core CI test sequence before T078-T079.
- [X] T082 [US1] Add regression coverage for optional peer administrative enable/disable in `test/config/opendsc_config_schema_tests.erl`, `test/config/opendsc_config_manager_tests.erl`, `test/peer/opendsc_registry_tests.erl`, `test/peer/opendsc_peer_SUITE.erl`, and `management/test/configuration_resources_test.exs`; cover default-enabled compatibility, administrator authorization/version fencing, separate administrative/live view state, disabled outbound suppression, durable exports/rollback, and OTP-owned graceful inbound retirement/re-enable.
- [X] T083 [US1] Implement persisted, default-enabled peer administrative state and manager-owned `{set_peer_enabled, PeerId, Boolean}` in F10 schema/manager/service/registry paths plus `Configuration.set_peer_enabled/5`; document the administrator-only versioned F15 operation, OpenAPI/CLI contracts and operation-event allowlist. REST route and CLI command handlers remain pending.

**Implementation gate status (2026-11-17)**: 28/83 tasks are complete. T012's
transport proof now passes in an isolated rootless Podman fixture with the
pinned OTP toolchain, Linux 6.8.0-149-generic and systemd 255.4-1ubuntu8.18.
`bash scripts/check_audit_namespace.sh` verifies native receipt before the
fixed namespace's synchronization acknowledgement, persistent-directory reads,
default-journal isolation, bounded daemon-stall failure/recovery, restricted
broker access, and unavailable-namespace errors. Direct non-root control calls
are rejected despite socket permissions; the documented fixed-purpose broker
is therefore necessary. Its units are fixtures only; none were installed on
the shared host. The owner, reconciliation, production permissions and T073
remain pending. No listener or privileged dispatcher is enabled.

T018 authentication/authorization helpers and the corresponding subset of
T017/T033 tests are implemented but remain unchecked pending required Mix
type/documentation validation. Tests were first observed failing for the
missing APIs. The management suite now passes 119 checks (118 tests and one
200-trial bearer property) with seed 151 and 96.77% total module coverage.
The role matrix covers all 33 contract operation IDs across three roles;
additional cases cover masked/owned capture restrictions, unknown operations,
current authority, duplicate/malformed/oversized credentials and safe provider
failures. These are helper tests, not HTTP dispatch, live-provider parity or
capture acceptance. Mix warnings-as-errors compilation passes. The combined
Mix type/docs command and separate attempts were denied execution permission;
neither Dialyzer nor rendered Mix documentation is claimed as run.
Root documentation CT passes all 9 cases and strict ExDoc passes with ADR-0016
registered. Full core acceptance was not repeated for this isolated change.

**Shared-envelope checkpoint (2026-11-17)**: T015 is verified; 13/81 tasks
are complete. Five registered management/audit events use the existing shared
formatter with strict field, identifier and operation/result allowlists.
Management-reserved fields cannot bleed into other event families. The focused
logging selection passes 37 tests, including 1000 reproducible malformed
metadata trials and UTF-8/length boundaries. A contract-derived Mix test proves
that every advertised operation survives the native audit allowlist; the full
management suite passes 120 checks with seed 151 and 96.77% coverage.
Audit-history schemas explicitly allow unknown actors/roles for unauthenticated
denials and bound operation/result projections. Compile, xref, core Dialyzer,
configured formatting, generated catalogue parity, 9 documentation CT cases
and strict core ExDoc pass. No alarm definitions were changed. Mix Dialyzer
remains denied execution permission, so T018 remains unchecked.
These envelopes do not establish synchronized audit ownership or privileged
dispatch; T011/T013/T014/T016 remain pending.

**Additional foundation work (2026-11-17)**: T017/T020 input/problem helpers
are implemented, but those tasks remain unchecked until audit/common-dispatch
integration is complete. Tests first reproduced missing APIs, late-body
acceptance, malformed percent escapes, maximum encoded-cursor rejection,
malformed trusted-identity admission and public problem-code drift. The
helpers now enforce byte/depth/UTF-8 limits before JSON decoding, one body-read
deadline, exact strong version preconditions, duplicate-free pagination and
management identifier bounds. Authentication/authorization reuse that identifier
validator. Fixed RFC 9457 responses use canonical OpenAPI codes, no-store
caching, Bearer challenges and explicit uncertain outcomes; unknown errors
emit payload-free shared-format events. The fail-closed router reuses these
responses without exposing any resources.

The native `opendsc_audit_sync` client implements the fixed broker protocol,
root/socket identity checks and one monotonic deadline. Six in-process socket
tests pass, including wrong-peer, incomplete/malformed acknowledgement,
fragment timeout and 200 seeded malformed frames. The test-only expected-UID
override is absent from production exports. These tests do not establish
production journal receipt, owner ordering, reconciliation or installed broker
permissions; T011/T013/T014/T016 remain unchecked. The full focused logging
selection now passes 43 tests. The management suite passes 135 checks
(132 tests and three 200-trial properties), seed 151, with 95.27% coverage;
formatting and warnings-as-errors compilation pass. Core compile/xref/Dialyzer
pass. Mix Dialyzer and Mix documentation execution remain denied permission,
not passed. No listener or privileged dispatcher is enabled.

**Native envelope/query checkpoint (2026-11-17)**: The new pure
`opendsc_audit_codec` constructs native audit packets through the shared
formatter and returns only allowlisted public history fields. Message/journal
JSON is byte/depth/UTF-8 bounded and duplicate-key rejecting. Trusted UID/unit,
correlated native IDs, canonical UTC timestamps and bounded opaque cursors are
validated; receipt additionally requires current PID and byte-for-byte message
equality. Tests first reproduced missing encoding/decoding APIs and admission
of a receipt without a current PID. Eleven codec tests pass, including 1000
seeded malformed inputs through all three decoding APIs. The combined focused
core selection now passes 54 tests. Compile/xref/Dialyzer, formatting, generated
catalogue parity, all 9 documentation CT cases, strict ExDoc and whitespace
checks pass.

The rootless systemd proof now runs these production components inside an
unprivileged transient service using read-only OTP/module/client mounts. It
passes trusted sender and exact persistent-message observation before the
native root-peer-checked sync barrier, plus verified oldest-first and cursor
query semantics. Existing stalled/absent namespace, unrelated-user denial,
isolation and restart/persistence tests still pass. The optional missing SCTP
library warning is visible; the fixture tests Unix sockets, not SCTP.
This does not implement a production query worker, audit owner/handler,
reconciliation or deployed lifecycle/permissions. T011/T013/T014/T016 remain
unchecked and the count remains 13/81. Full release/REST/CLI acceptance and
the previously denied Mix checks remain pending. No shared-host settings changed.

**Audit ownership/reader checkpoint (2026-11-17)**: T013 is now verified;
14/81 tasks are complete. The serialized owner admits effects only after a
synchronized intent and returns original provider results only after a
synchronized definite outcome. It preserves one deadline across queueing,
publication and effects. Failed/uncertain outcomes remain pending; restart
recovery never replays effects or infers completion from configuration versions.
New unresolved intents receive synchronized reconciliation records; already
uncertain records are not repeatedly written. Process status and callback
exception boundaries omit provider payloads. A failing regression reproduced
raw provider exceptions entering runtime logs before the boundary was fixed.

The production native handler now supplies exact current-PID/message receipt,
root-peer-checked synchronization, recovery and bounded history. The shell-free
command runner restricts journalctl arguments, checks protected root-owned
directories and readable restricted single-link journal files, and runs bounded
integrity verification. A real corrupted-journal test reproduced journalctl
returning zero while ignoring a corrupt file; verification diagnostics now
fail explicitly rather than producing successful partial history.
The bounded reader rejects malformed/untrusted rows, repeated cursors, excess
results and cursors vacuumed before or during continuation.
`opendsc:audit_history/1` is implemented with bounded page/time options and
requires a recovered registered owner. Management authorization and auditing of
this privileged read are still pending; T014 remains unchecked.

The latest focused owner/handler/reader/command/store run passes 42 EUnit
tests, including seeded 1000-input corpora for native machine IDs, query
options and journal batches. An earlier combined audit/logging run passed
92 tests; its rerun after the latest changes was denied execution permission
and is not claimed as passed. Compile, xref, Dialyzer, formatting, strict
ExDoc, generated catalogue parity, all 9 documentation CT cases and whitespace
checks pass. The rootless systemd proof now uses the production handler,
writer, reader and owner, verifies public history pagination and owner restart,
tests the actual OTP logger callback without redirecting general events, and
rejects unreadable/corrupt stores. Its optional missing SCTP-library warning
remains visible. No shared-host settings changed.

T011's remaining lifecycle/role/retention CT coverage, T014 integration and
T016 deployed supervision/permissions remain incomplete. The management
listener and privileged dispatcher remain disabled. Earlier denied Mix checks,
release/REST/CLI integration and real F14/F17 acceptance remain pending.

**Boundary, TLS and retention checkpoint (2026-11-17)**: T011, T016 and
T033 are now verified; 17/81 tasks are complete. Earlier checkpoints above
remain historical. Dormant audit supervision, owner-only restart, logger
save/restore and the narrowly classified logger-ID documentation collision
pass the lifecycle/documentation CT selection (11 cases). Core formatting,
compile, xref, Dialyzer and strict ExDoc passed at that checkpoint.

The common server-owned operation boundary authenticates before operation
lookup, authorizes before provider effects, parses version preconditions and
reauthenticates after audit admission. Its single policy inventory covers all
33 OpenAPI operations; the effect matrix executes all three roles, not just
policy lookups. Effects receive the verified actor and expected version and
must call documented core APIs; callbacks, providers and capture ownership
cannot come from client JSON. The audit adapter preserves definite original
results, including persistence flags and approved one-time token delivery,
without logging payloads. Privileged denials and invalid preconditions are
audited. Anonymous authentication failures are audited for known, unknown and
health operations alike; audit failures do not reveal protected existence.
Denial events remain visible even if durable admission fails.

Cold TLS validation now checks bounded regular PEM files, protected private
keys, leaf validity and matching keys. ECDSA, RSA and Ed25519 cases pass.
A real verified TLS 1.3 connection reaches only the closed router; plaintext
does not produce HTTP. Generated malformed addresses, certificate bytes and
private-key bytes cannot escape as decoder exceptions. The complete Mix run
passes 159 checks (5 properties, 154 tests), seed 199135, with 93.75% coverage;
formatting and warnings-as-errors compilation pass.

The isolated production-unit systemd proof exits zero, including native
owner/history integration, restart/rotation permissions and actual independent
age/space expiry. Native continuation requests reject expired cursors and
history becomes empty while a default-journal sentinel survives. Retention
uses test-only limits and automatic journald expiry, not manual vacuum or host
clock changes. The fixture cleans its own temporary directory. No shared-host
unit, journal configuration or permission was changed.

T014 remains open for concrete management-history integration/reconciliation
review. T018/T019 have implemented and tested components but remain unchecked
pending the previously denied Mix type-analysis/documentation gates and
foundation integration. T017/T020 still need common HTTP integration; T021
still needs runtime bootstrap/application startup, core-owned
`audit_timeout_ms` wiring and prerequisite/readiness integration. T022 still
blocks public resources. Production management remains disabled; no bootstrap
REST route exists. The previously denied combined core rerun, full release,
REST/CLI parity and real F14/F17 acceptance are not claimed as passed.

**Approved type/documentation gate follow-up (2026-11-17)**: After explicit
approval to run the previously denied checks, `mix dialyzer` passes with zero
errors and no skipped warnings, and `mix docs --warnings-as-errors` succeeds.
T018 and T019 are now verified; the persisted count is 19/81. The earlier
denials remain historical evidence, not current blockers for these checks.
Documentation CT passes all 9 cases and strict core ExDoc succeeds after the
status/evidence updates. T014, T017, T020, T021 and T022 remain open; the
management listener and all public resources remain disabled. Component
validation does not close HTTP/CLI, release or real-provider acceptance.

**Request reconciliation and response checkpoint (2026-11-17)**: T014 is now
verified; 20/81 tasks are complete. Before publishing each subsequent valid
intent, the native owner reconciles unsynchronized pending outcomes under the
new request's original deadline. Failure blocks the new intent/effect, partial
progress is retained, and synchronized uncertain outcomes are not rewritten.
No effect is replayed; without durable F10 operation-ID linkage, versions alone
cannot prove unrecorded completion. The isolated production-unit proof exits
zero after an injected outcome-write failure followed by an admitted public
history read; persisted reconciliation is present and the original effect
count remains one. This adds request-time evidence, not REST/release acceptance.

The trusted HTTP operation helper now joins role/audit enforcement to explicit
public success projections and bounded RFC 9457 error mapping. Built-in JSON
encoding enforces exact byte/depth budgets, rejects ambiguous normalized map
keys and projects core nulls correctly. Post-success projection/encoding failures
retain the audit operation ID and an applied outcome. F10 restoration failure
is uncertain, and oversized problem metadata cannot erase uncertainty or its
correlation. Exceptions never expose provider payloads. Public resources remain
disabled; global body/resource integration and sanitized validation-reason
parity remain open under T017/T020.

Final Mix checks pass 176 checks (6 properties, 170 tests), seed 116571, with
94.43% coverage, plus formatting, warnings-as-errors compilation, Dialyzer
(zero errors/no skipped warnings) and strict docs. The latest core selection
passes 34 owner/reader/store EUnit tests and 11 lifecycle/documentation CT cases.
Core formatting, compile, xref, Dialyzer, catalogue parity, strict ExDoc and
whitespace checks pass. T021 runtime bootstrap/core-owned audit timeout and
T022's foundation gate remain incomplete. No shared-host settings changed.

**Common HTTP foundation checkpoint (2026-11-17)**: T017 and T020 are now
verified; 22/81 tasks are complete. New failing regressions first reproduced
duplicate-key acceptance, missing optional-body/request orchestration,
payload-bearing adapter exceptions, omitted validation reasons and unsafe
validation-metadata acceptance.

The shared request helper performs bounded body I/O on the HTTP process and
passes prepared input through the existing authenticated role/precondition/audit
boundary. Admitted effects receive only verified actor, expected version and
decoded input, never a Plug connection. Input errors cannot bypass anonymous
audit availability, role denials or required preconditions. Empty input differs
from JSON null, bodyless operations reject representations, duplicate decoded
keys fail at every depth, and adapter exceptions never enter responses/logs.
F10 rejections retain only bounded symbolic field/reason labels and optional
indexes; oversized diagnostics preserve correlation/outcome and fail rather
than truncate. Cold, applied and uncertain meanings are unchanged.

Mix formatting, warnings-as-errors compilation, coverage, Dialyzer and strict
docs pass: 189 checks (8 properties, 181 tests), seed 4854, 95.23% coverage;
Dialyzer reports zero errors/no skipped warnings. Both OpenAPI copies are
byte-identical and all 33 component schemas pass Draft 2020-12 meta-validation.
Core documentation CT passes all 9 cases, strict core ExDoc and whitespace
checks pass. No dependency or Erlang behavior changed. Listener bootstrap/core-owned audit
timeout/readiness integration (T021), the foundation exposure gate (T022), all
concrete REST resources and the CLI remain pending. No shared-host settings
were changed, and production management remains disabled.

**Cold listener checkpoint (2026-11-17)**: T021 is verified; 23/81 tasks are
complete. Complete cold bootstrap validation and explicit typed runtime
overrides precede TLS/credential/audit checks. The ordered management-only
supervisor starts prerequisites before Bandit; invalid, unprovisioned, failed,
timed-out or exceptional checks and occupied binds leave no listener.
Actual TLS 1.3 tests verify trust, plaintext rejection, incomplete-header
transport deadlines and the closed resource gate. Current readiness rechecks
authority/audit availability without changing core/Diameter health.

F10 adds credential-free `management_status/0` and validates core-owned
`audit_timeout_ms`. Production audit startup reads F10's runtime bootstrap
once and publishes only the immutable PID-bound budget after successful
recovery; stale/recovering owners cannot expose a usable budget. Pending
transaction state remains private to the owner. Native admission/history
deadlines cannot exceed that budget. Endpoint byte/depth/deadline limits are
inherited by common helpers and cannot be increased by controller defaults.

Latest Mix formatting, warnings-as-errors compilation, coverage, Dialyzer and
strict docs pass: 204 checks (10 properties, 194 tests), seed 419501, 93.87%
coverage. Local-core API changes required a forced PLT check; no warnings are
ignored. Native formatting, compile, xref and Dialyzer pass, along with 184
focused EUnit tests and 55 configuration/audit/documentation CT cases.
Catalogue parity and strict core ExDoc pass. Existing test directories and
module/dependency registration remain non-overlapping; the configuration and
public API documentation inventories include the new setting/functions.

T022 remains open: a fresh `scripts/check_audit_namespace.sh` run against the
changed owner was denied execution permission, and the approval request could
not be answered because the user was unavailable. Earlier isolated namespace
evidence remains historical, not a fresh pass for this owner. Do not retry
without approval or change host settings. Resource routes remain closed and
release/REST/CLI/provider acceptance remains pending.

**Foundation gate checkpoint (2026-11-17)**: After explicit user approval,
the fresh isolated native proof passes against the current audit owner.
The first run reproduced the fixture's missing F10 bootstrap prerequisite.
Its supervised-owner check now starts a real F10 authority from validated
prepared bootstrap and a protected disposable store; it verifies the
non-default 3500 ms budget before and after owner restart. Only the native
child-startup budget contract is exercised here, not confirmed full-node
startup or management readiness. The authority/store are stopped/removed
within the disposable container. No production prerequisite was weakened.

The proof verifies synchronized native receipt, owner/history integration,
request-time reconciliation without effect replay, isolation, persistent
history, corruption/unreadable-store rejection, bounded failures/recovery,
least-privilege broker access and independent automatic age/space expiry.
It exits zero and cleans its container/socket directory; optional missing
SCTP-library warnings and intentional permission/namespace failures remain
visible. No shared-host unit, journal setting or permission changed.

Phase 2's non-overlapping test roots, documentation registration, native
application declarations and one-way Mix/core dependencies are verified.
Pinned formatting, compile, xref and Dialyzer pass, with 184 focused EUnit
tests and 55 configuration/audit/documentation CT cases. Catalogue parity and
strict core ExDoc pass. Mix formatting, warnings-as-errors compile, Dialyzer
(zero errors/no skipped warnings) and strict docs pass; 204 checks
(10 properties, 194 tests), seed 853489, retain 93.87% coverage.

T022 is complete; 24/81 tasks are verified. Earlier denied-run checkpoints
remain historical, not current blockers. Concrete REST resources and CLI,
release integration, full acceptance and real F14/F17 capability gates remain
pending. The router stays closed until resource implementation; this
foundation evidence is not a deployed-release or full F15 acceptance claim.

**Native peer-view checkpoint (2026-11-17)**: T023/T025 are verified; 26/81
tasks are complete. Test-first failures reproduced the absent serialized
registry query and public facade. `opendsc:peers/0` now joins the F10 snapshot,
the service owner's public Diameter observation and serialized current-revision
registry state. It fences configuration versions and owner identities, returns
explicit outage/consistency errors and exposes only allowlisted configuration
and observed states. Idle inbound acceptors, terminal and dead owners do not
become connections. No external ETS read or new protocol decision is added.

The focused registry/backend selection passes 94 EUnit tests, including
1000 malformed records with reproducible seed `{1523,25,1000}`. IPv4 peer
management and existing inbound regression pass two CT cases; IPv6 management
passes one. The concurrent-version test uses a public `sys` debug gate after
the query reaches the registry, avoiding a race with Diameter callbacks that
can also need the registry. Configuration changes still use the real F10
manager. Outage/restart and missing Diameter-service cases fail explicitly.

Pinned native formatting, compile, xref and Dialyzer pass. Documentation
inventory/reader checks pass all nine CT cases and strict ExDoc succeeds;
the reader inventory distinguishes top-level peers from route candidates.
Mix formatting, warnings-as-errors compile, coverage, forced-PLT Dialyzer
(zero errors/no skipped warnings) and strict docs pass: 204 checks
(10 properties, 194 tests), seed 83883, 93.87% coverage.

T024 and all REST/CLI resource adapters remain pending. The native peer query
does not enable an HTTP route, paginate or perform JSON address conversion.
No new dependency, host setting, journal proof, staging or commit is part of
this checkpoint; the earlier isolated audit evidence remains unchanged.

**Resource-construction checkpoint (2026-11-17)**: T026 is verified; with the
separately completed T082/T083 peer-administration work, 29/83 tasks are
complete. T024's adapter-boundary cases were written first: ten cases failed
against the absent helper before implementation. The new configuration helper
uses only documented history/export/update APIs. Reads select resource fields
from an exact captured version; peer candidates retain all unedited definitions
and submit that same version to F10's final compare-and-swap. Writes submit only
selected fields, never a complete redacted export. F10 alone validates,
authorizes and preserves private credential authority.

Tests cover selected-field privacy, unrelated-field preservation, duplicate
peer delegation, missing peers, stale/concurrent updates, captured read versions,
invalid resource envelopes, malformed/oversized/deep exports, provider outages,
native result/persistence/error propagation, cold rejection and compensation.
The existing HTTP request boundary is exercised with trusted test bindings:
role/precondition failures and failed audit admission never reach a resource
effect. One generated envelope property runs 200 trials with seed 152426.
These substituted providers test adapter semantics, not live F10 resource
acceptance or an enabled endpoint. Concurrent peer-administrative additions
were preserved and pass the combined management suite.

Management formatting, warnings-as-errors compile, forced-PLT Dialyzer
(zero errors/no skipped warnings) and strict ExDoc pass. The final coverage run
passes 222 checks (11 properties, 211 tests), seed 152426, at 93.82% total
coverage. No Erlang source, dependency, router or HTTP contract was changed by
this resource-construction checkpoint. No host configuration or audit fixture
was changed or rerun.

T024 remains open for its complete endpoint cases; T027-T031 must provide actual
resource handlers, registration, bounded peer projection/pagination and real
provider assertions. No public REST/CLI resource is enabled by T026, and full
F15 acceptance remains pending.

## Dependencies and Execution Order

### Foundational gates

1. T001 is a disclosure-policy gate, not permission to change the specification unilaterally. Credential issuance/rotation (T009/T037/T041 and related acceptance) cannot complete without it.
2. T002 establishes the authoritative operation inventory; T003 establishes concrete schemas/limits before HTTP/resource implementation. T004-T006 establish the Mix skeleton, lock, and supervision.
3. T007 precedes T008-T010. Credential authorization depends on these F10 contracts; all candidate updates must preserve manager-owned credential state.
4. T011 precedes the audit owner/handler and lifecycle implementations T013-T014/T016. T012 is an independently executable transport proof with its own isolated failure tests; it may precede T011 to establish the actual systemd interface and permission contract. T015's independently tested shared envelopes likewise precede their use by the owner/handler. T012's proven mechanism blocks T013/T014/T019 privileged success and cannot be replaced by an asynchronous logger flush.
5. T017 precedes T018-T021. T018 depends on credential authority; T019 depends on core authority, audit durability, and event definitions. T020/T021 depend on bounded contracts and the common security boundary.
6. T022 closes the foundation; it blocks public enablement of all user stories.

### Story graph

`Setup -> Foundation -> {US1, US2, US3}; {US1, US2, US3} -> complete US4 parity -> final acceptance`

- **US1 (P1)**: Core provider tests T023 precede T025. T024 supplies test-first coverage for T026-T031: shared-helper cases precede T026, and endpoint cases precede their corresponding handlers; T024 remains unchecked until all its cases exist. T025 supplies T027's live provider independently of T024. T026 precedes all resource writes. T028-T030 use separate resource files and may run together; T031 performs their shared router integration.
- **US2 (P1)**: T033-T035 precede T036-T042. Credential operations depend on T001/T008-T010. Capability authorization can be developed with explicit substituted providers; real capture/key acceptance depends on F17/F14.
- **US4 (P1)**: CLI/contract implementation T044-T053 can start after foundation and T002-T003, independently of unfinished service providers using contract-driven TLS fixtures. Live US1/US2 parity follows their completion; complete real-provider parity T071 waits for US3 as well. This dependency is inherent in the requirement for identical interfaces, not an excuse to omit service commands.
- **US3 (P2)**: T054-T056 precede T057-T064. T061 depends on T057. T058-T060/T062 depend only on foundation and their documented core owners, not configuration UI implementation. T064 uses the US4 CLI.
- **Capture acceptance**: T072 remains blocked until the documented F17 capture capability exists. Unsupported behavior is a valid adapter failure-path test, not successful capture acceptance or completion of all F15 requirements.

### Shared-file integration and final gates

- Order story changes to `router.ex`, `operations.ex`, `core.ex`, and `management/openapi.json`; do not run writers to these files concurrently. Resource modules and disjoint test files may be parallelized as listed below.
- T066 precedes T067; T068 depends on the staged application graph and lock. T069 depends on reproducible builds/inventories and must not remove existing core gates.
- T070 can run after implemented interfaces exist, independently of release staging. T071 depends on all implemented story resources and CLI integration.
- T073 depends on the audit mechanism and an appropriately configured systemd host. T074-T077 follow finalized APIs/contracts; T078-T079 follow release/CI/docs/contract integration.
- T079 does not authorize an acceptance claim with T072/T073/T078 incomplete. Do not change unchecked blockers to completed merely because an unsupported response is tested.
- T080-T081 are test-first prerequisites for their corresponding input/schema implementations and must run before T078-T079; their appended IDs preserve existing task references, not execution order.

## Parallel Execution Examples

These are scheduling examples, not additional tasks or authorization to launch agents.

| Story | Concurrent work after prerequisites | Integration barrier |
|---|---|---|
| US1 | T023 peer core tests and T024 HTTP configuration tests; later T028 routes, T029 policies, T030 backends after T026 | T031 serializes router/contract changes |
| US2 | T033 role matrix, T034 credential cases, T035 capture/key cases in different test files | T036-T041 integrate shared identity, dispatcher, and router state sequentially |
| US4 | T044 CLI behavior, T045 TLS client security, T046 OpenAPI parity tests in different files | T047-T052 serialize client/CLI/contract integration; T071 waits for US3 |
| US3 | T054 backup core tests, T055 alarm/version tests, T056 health/backup/audit tests; later T058 versions, T059 alarms, T060 health, T062 audit resources | T061 waits for T057; T063 registers routes; T064 exercises complete REST/CLI flows |

Foundation work may separate credential-schema tests (T007) from audit tests (T011) once setup is ready, but implementations touching core exports, supervision, event definitions, or `rebar.config` must be integrated serially.

## Implementation Strategy

1. **Secure MVP**: Complete setup and foundation, then US1 configuration resources. This is a REST MVP, not full F15 acceptance. Add the US4 CLI configuration commands to meet US1's two-interface acceptance.
2. **Attributable controls**: Finish US2 credential lifecycle and role matrix. Keep unresolved issuance policy and absent capability providers visibly blocked.
3. **Common client and operations**: Build US4's REST-backed CLI and complete OpenAPI schemas; add US3 service endpoints and validate live equivalence for every available inventory row.
4. **Shipping gates**: Integrate Mix into the canonical Rebar release, retain the independent backup escript, extend complete supply-chain inventories and CI, finish governance documentation, and run pinned acceptance.
5. **No false closure**: Retain explicit pending F17 capture and required host-audit acceptance. Full F15 completion requires real provider behavior, synchronized audit evidence, all role/parity checks, documentation, and both coverage floors.
