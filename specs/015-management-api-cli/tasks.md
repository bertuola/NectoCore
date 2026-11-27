# Tasks: Operator Management API and CLI (F15)

**Input**: Design artifacts in `specs/015-management-api-cli/`: `spec.md`, `plan.md`, `research.md`, `data-model.md`, `quickstart.md`, and `contracts/`.

**Prerequisites**: OTP 29.1.2, Rebar3 3.28.0, and Elixir 1.20.5-otp-29 from `.tool-versions`. F10/F11 own configuration and lifecycle. F12/F13/F14/F17 may provide additional operations; when their public provider is absent, F15 must return an explicit, role-correct, audited unsupported result. Provider implementation is not an F15 prerequisite.

**Tests**: Required by the supplied implementation instructions, acceptance scenarios, and constitution. Write focused failing tests before behavior changes. ExUnit covers HTTP, CLI, roles, and structured logs; Erlang EUnit/Common Test remain authoritative for the core. Tests must distinguish real available providers from explicit unsupported behavior; absent F14/F17 providers are not acceptance blockers.

**Organization**: Setup, foundation, then US1, US2, US4 (P1), US3 (P2), and cross-cutting acceptance. US4's complete live parity gate necessarily waits for US3. Tasks are checked only after their outcomes are verified; approved design clarification does not constitute implementation of the management feature.

**Acceptance clarification (2026-11-18)**: Historical checkpoints below may describe F14/F17 provider acceptance as blocked; that was superseded by the clarified contract. F15 accepts explicit unsupported results for absent providers and does not require implementing F14/F17.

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
- [X] T009 Define and test secure first-administrator provisioning and digest lifecycle through documented F10 operations in `src/opendsc_config.erl`, `test/config/opendsc_config_manager_tests.erl`, and `docs/installation.md`; avoid an unauthenticated bootstrap REST route, built-in token, recoverable secret, or last-administrator lockout, and honor the T001 decision.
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
- [X] T016 Integrate audit supervision/lifecycle and logger save/restore with `src/opendsc_sup.erl`, `src/opendsc_app.erl`, and `src/opendsc.app.src`; configure independently retained `opendsc-audit` journald transport with least-privilege writer/reader access in `config/systemd/opendsc.service`, `config/systemd/journald@opendsc-audit.conf`, and `docs/installation.md`, without moving all general logs into the audit namespace or adding a file sink.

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
- [X] T024 [P] [US1] Add configuration endpoint tests in `management/test/configuration_resources_test.exs` for peers/routes/screening/topology/backends, exact core result/version semantics, stale 412, invalid 422, concurrent edits, hot/warm failure compensation, cold restart-required, unsupported F14/provider schemas, and no secret-bearing projections.

### Implementation

- [X] T025 [US1] Add the serialized allowlisted peer-view query to `src/peer/opendsc_registry.erl` and documented `opendsc:peers/0` in `src/opendsc.erl`, combining configured identity with public live status; satisfy "No private ETS or protocol payload is exposed." and return unavailable/consistency outcomes explicitly rather than fabricating a disconnected snapshot.
- [X] T026 [US1] Implement manager-backed resource reads and candidate construction in `management/lib/opendsc_management/configuration.ex` using documented F10 APIs; preserve unedited fields and credential records, bind the expected version to the snapshot, and never write operational files or duplicate F10 validation.
- [X] T027 [US1] Implement peers list/add/remove/enable/disable handlers in `management/lib/opendsc_management/resources/peers.ex` and register their operation IDs in `management/lib/opendsc_management/router.ex`; enforce administrator writes, viewer-safe views with separate administrative/live state, required version preconditions, synchronized audit, and core-owned validation/persistence.
- [X] T028 [P] [US1] Implement routing-table show/replace in `management/lib/opendsc_management/resources/routes.ex` using T026 and the shared dispatcher, including expected versions and unmodified effective F10 failure/change-class semantics.
- [X] T029 [P] [US1] Implement screening/topology show/replace in `management/lib/opendsc_management/resources/policies.ex` using T026 and documented F12/F14 schema/provider capabilities; report absent support explicitly and never implement screening/topology algorithms in Elixir.
- [X] T030 [P] [US1] Implement backend-binding show/replace in `management/lib/opendsc_management/resources/backends.ex` using T026 and F13's schema; preserve cold classification and hosted-identity constraints rather than claiming an active runtime update.
- [X] T031 [US1] Register routes/policies/backends in `management/lib/opendsc_management/router.ex`, complete their request/success/error schemas in `management/openapi.json`, and run `management/test/configuration_resources_test.exs` against real documented F10 providers for atomicity, persistence, compensation, and restart-required assertions.
- [X] T032 [US1] Document configuration operations, live-status consistency, version preconditions, redaction, and cold outcomes in `docs/installation.md` and `specs/015-management-api-cli/contracts/operations.md`, preserving the existing F10 semantics and distinguishing unsupported capabilities from accepted changes.

**Checkpoint**: Secure configuration REST MVP. US1's full REST/CLI acceptance remains pending US4.

## Phase 4: User Story 2 - Authenticate and Act Within a Role (P1)

**Goal**: Individually attributable credentials, exact role permissions, and audited privileged actions, including capture/key capability adapters.

**Independent test**: Execute the complete operation/role matrix over TLS; allowed operations reach their provider only when available, forbidden requests never reach it, revoked credentials stop working, and every change/privileged success/failure/denial has an appropriate audit record. Successful real captures remain gated by F17.

### Tests first

- [X] T033 [P] [US2] Expand `management/test/authorization_test.exs` and `management/test/operations_test.exs` into table-driven tests for every operation ID and viewer/operator/administrator, including conditional unmasked permissions, administrator-only audit reads, unauthenticated health queries, no protected-existence leak, and denial before core side effects.
- [X] T034 [P] [US2] Add lifecycle and rollback/restore authority tests in `management/test/credentials_test.exs` and the shared native fixture in `management/test/native_configuration_resources_test.exs` for issuance/rotation policy from T001, digest-only storage, unique users/token ownership, disabled users, immediate revocation/role changes, first/final administrator protection, manager-atomic operator denial for rollback changing users/roles/enabled states/credentials (including historical admin roles and revoked tokens), and secret absence except the approved one-time delivery channel.
- [X] T035 [P] [US2] Add provider-boundary and audit tests in `management/test/privileged_actions_test.exs` and `management/test/core_services_integration_test.exs` for role-correct capture/key outcomes when F14/F17 providers are absent: permitted calls return explicit unsupported, forbidden calls are denied before dispatch, operator stop fails closed without authoritative ownership, no identifiers/key material are fabricated, and unsupported privileged calls retain synchronized audit admission/outcomes. No successful provider implementation is required by F15.

### Implementation

- [X] T036 [US2] Implement administrator user listing/role assignment in `management/lib/opendsc_management/resources/users.ex` through versioned F10 operations; enforce "Preserve at least one enabled administrator.", conceal credentials, and audit role changes without enabling operator/viewer self-escalation.
- [X] T037 [US2] Implement administrator token create/rotate/revoke in `management/lib/opendsc_management/resources/tokens.ex` and `management/lib/opendsc_management/credentials.ex` only after T001; enforce "High-entropy opaque secret generated once", "A token belongs to one user.", and "store only a one-way digest.", and apply the approved one-time delivery policy without logging or exporting credentials.
- [X] T038 [US2] Implement the fixed capability registry in `management/lib/opendsc_management/capabilities.ex`; dispatch only reviewed public providers, and otherwise return explicit unsupported without guessed APIs, synthetic identifiers, fabricated results, or a new capture/key engine.
- [X] T039 [US2] Implement capture start/stop boundaries in `management/lib/opendsc_management/resources/captures.ex`: preserve role checks, require authoritative ownership for operator stop, audit privileged attempts, and report unsupported when F17 is absent. Do not implement capture behavior or require F17 acceptance for F15.
- [X] T040 [US2] Implement key metadata/rotation boundaries in `management/lib/opendsc_management/resources/keys.ex`: enforce administrator authorization, version/audit admission, explicit unsupported when F14 is absent, and no key material in responses. Do not implement key behavior or require F14 acceptance for F15.
- [X] T041 [US2] Register user/token/capture/key routes and conditional role rules in `management/lib/opendsc_management/router.ex` and `management/lib/opendsc_management/operations.ex`; update `management/openapi.json` for T001's approved issuance semantics and the capture owner/masking constraints.
- [X] T042 [US2] Verify structured request/denial and dedicated audit events in `management/test/security_logging_test.exs` using ExUnit.CaptureLog's `:formatter`; inject secrets, digests, payloads, malformed authentication, and privileged failures and prove diagnostics do not replace durable audit records or disclose protected data.
- [X] T043 [US2] Document per-user provisioning, revocation/rotation, exact role matrix, administrator audit-read assumption, token delivery policy, capture ownership/expiry, and explicit unavailable-provider behavior in `docs/security/threat-model.md` and `specs/015-management-api-cli/contracts/operations.md`; clarify that F14/F17 implementation is outside F15 acceptance.

**Checkpoint**: Roles and credential lifecycle are enforced server-side. Capture/key operations with absent providers are accepted only as explicit role-correct, audited unsupported results; no successful provider behavior is claimed.

**Credential/role execution checkpoint (2026-11-17)**: 43/83 tasks complete.
T034/T036-T038/T041-T043 are verified against native F10, including encrypted
F11 restore/restart authority and rollback checks for historical/revoked actors.
The full Mix suite passes 262 checks (14 properties, 248 tests), seed 152450,
at 92.03% coverage; formatting, strict compilation, forced-PLT Dialyzer,
strict ExDoc and all nine documentation CT cases pass. Public capture/key
routes fail explicitly after security/audit admission; operator stop denies
without authoritative provider state. At this historical checkpoint,
T035/T039/T040 and T072 were still scoped to positive provider behavior. The
2026-11-18 clarification supersedes that scope: explicit unsupported behavior
completes F15's capability boundary; no capture/key engine or successful
provider schema is claimed.

## Phase 5: User Story 4 - Use Either Interface Consistently (P1)

**Goal**: One operation inventory for REST and a thin HTTPS CLI, with equivalent results, preconditions, errors, and authorization.

**Independent test**: Build the escript, drive each command against a TLS test server, verify method/path/body/If-Match and normalized outcomes against its inventory row, and compare available real provider results from equivalent starting states. Complete all live endpoint parity after US3.

### Tests first

- [X] T044 [P] [US4] Add CLI parser/client tests in `management/test/cli_test.exs` for every command in `contracts/cli.md`, backup metadata view, help/available-option errors, invalid options and subcommands, nonzero failures, matching RFC 9457 codes, cold changes, and timeout uncertainty.
- [X] T045 [P] [US4] Add HTTPS/credential tests in `management/test/client_test.exs` for CA/hostname validation, plaintext rejection, protected mode-0600 token files and `OPENDSC_TOKEN`, no token argument/output, conflicting credential-source behavior, bounded requests, unsafe redirects, and no automatic replay of uncertain mutations.
- [X] T046 [P] [US4] Add operation and schema parity tests in `management/test/openapi_test.exs` comparing router inventory, role/precondition/audit metadata, CLI mapping, and all 35 current contract operation IDs; validate OpenAPI 3.1 with repository-standard schema tooling and reject missing request/success/error schemas rather than only parsing JSON. Completion evidence: pinned `openapi-spec-validator` 0.9.0 with hash-locked dependencies validates the canonical document; its negative test rejects an invalid OpenAPI version. The tests enforce all 35 current inventory IDs and request/success/problem schemas.

### Implementation

- [X] T047 [US4] Implement the HTTPS-only REST client in `management/lib/opendsc_management/client.ex` with certificate/hostname verification, the approved credential-source policy, timeouts, built-in JSON, and RFC 9457 decoding; depend on no direct core operation from the CLI and never forward bearer tokens to another origin.
- [X] T048 [US4] Implement OptionParser global options and command dispatch in `management/lib/opendsc_management/cli.ex`; provide `--base-url`, `--token-file`, `--ca-cert`, `--expected-version`, `--format`, `--timeout-ms`, and `--help` exactly as bounded in the contract, with parse errors listing available options.
- [X] T049 [US4] Implement all resource/subcommand mappings in `management/lib/opendsc_management/cli_commands.ex`, including configuration, alarm/version/health, backup metadata/create/restore, audit history, user/token, capture, and key operations; use the T002 inventory and preserve If-Match, URI escaping, conditional permissions, and unsupported outcomes.
- [X] T050 [US4] Implement redacted text/JSON rendering and exit statuses in `management/lib/opendsc_management/cli_output.ex`; preserve actual result/version and restart-required/pending/uncertain state, honor T001 token delivery, and never print success for failed/unsupported actions or secret-bearing raw errors.
- [X] T051 [US4] Wire the executable as `opendsc-management` in `management/mix.exs`, build it through `scripts/build_management.sh`, and add an actual escript-over-TLS smoke test in `management/test/cli_release_test.exs` proving it is a REST client and leaves `cli/opendsc-backup` independently usable.
- [X] T052 [US4] Finish `management/openapi.json` and synchronize `docs/api/management.openapi.json` and `specs/015-management-api-cli/contracts/management.openapi.json`; include explicit schemas/statuses/authentication/roles for all operations, and wire deterministic document/router/CLI parity checks in `management/test/openapi_test.exs`.
- [X] T053 [US4] Document CLI commands, secure token sources, TLS trust setup, available-option errors, exit/result semantics, and full operation mappings in `specs/015-management-api-cli/contracts/cli.md` and `docs/installation.md`; validate the currently available US1/US2 operations against both interfaces without declaring unavailable US3/F17 scenarios passed.

**Checkpoint**: CLI and complete contracts are available. US4 is not fully accepted until US3 and the final real-provider parity gate pass.

**CLI component checkpoint (2026-11-17)**: T048-T051 are verified (47/83
tasks). Command metadata comes from canonical OpenAPI; dispatch never invokes
the core directly. JSON stdin, credential sources, TLS, request/result sizes,
deadlines and rendering are bounded. Token delivery reserves a new protected
file before HTTP, synchronizes it and never prints the secret. Real TLS tests
verify cold errors and failed post-issuance delivery without replay. The actual
production escript works from an unprovisioned directory; F11's separate
backup escript still builds and runs independently.

T047 remains blocked: pinned OTP `httpc` normalizes `%2E%2E` into a parent
path. A real wire test reproduced the rewrite. The current client rejects
changed decoded path segments before HTTP; it cannot yet support all valid
identifiers. The desired byte-preserving wire test is explicitly skipped,
not passed. Mint 1.11.0 was selected from official release metadata (Apache-2.0,
compatible with existing HPAX 1.1.0), but `mix deps.get` was denied because
interactive approval was unavailable. The attempted dependency declaration
was removed; neither lock file nor the installed dependency set changed.
Do not bypass the approval or weaken URI escaping. Add/fetch the exact pin,
replace the normalizing transport, then enable and pass the retained wire test.

Formatting, strict compilation, forced-PLT Dialyzer (zero errors or ignored
warnings) and strict ExDoc pass. The full Mix run passes 297 checks
(17 properties, 280 tests), seed 152472, with 89.69% coverage and one explicitly
blocked/skipped wire test. T044-T047/T052-T053, complete service/release
integration, and real F14/F17 acceptance remain open. No shared-host settings,
native Erlang behavior or audit fixture changed at this checkpoint.

**HTTPS client checkpoint (2026-11-17)**: T044/T045/T047 are verified
(50/83 tasks), superseding the transport blocker above. The ordinary dependency
fetch succeeded on resumption. Exact Mint 1.11.0 and its checksum are recorded
in both dependency inventories. One passive HTTP/1 connection preserves
encoded identifiers, prefixes and queries without URI normalization; the
retained wire test now runs and passes. TLS trust/hostname checks remain
mandatory. Header/parser and body limits, one monotonic connect/send/receive
deadline, no redirects/retries, and explicit uncertain failures are tested.
Every inventoried CLI command parses with its required positional arguments
and token-delivery policy. Success exits normally without a handwritten
Elixir signature; failure escript exits retain their documented codes.

The full Mix run passes 302 checks (17 properties, 285 tests), seed 152477,
with 89.78% coverage and no skipped tests. Formatting, strict compilation,
forced-PLT Dialyzer (zero errors/ignored warnings) and strict ExDoc pass.
Hex's scanner initially found CVE-2026-120287 in existing Plug 1.20.3 even
though MixAudit reported no findings. The published Plug 1.20.4 patch is
now pinned and checksummed; both `mix hex.audit` and `mix deps.audit` pass.
T046/T052-T053, service/release integration and positive F14/F17 acceptance
remain open. No host configuration or audit fixture changed.

## Phase 6: User Story 3 - Inspect and Operate Node Services (P2)

**Goal**: Alarm inspection/acknowledgement, configuration versions/rollback, bounded backup/restore, distinct core health, and administrator audit history.

**Independent test**: Against controlled core state, compare documented core results with REST and CLI for all service operations, role permissions, failures, version changes, and audit results. Inject provider outages and confirm there is no success-shaped fallback.

### Tests first

- [X] T054 [P] [US3] Add provider-scoped backup list/metadata/restore tests in `test/lifecycle/opendsc_backup_tests.erl` and `test/lifecycle/opendsc_backup_SUITE.erl` covering bounded pagination, protected directory confinement, identifier validation, symlinks/traversal, missing/corrupt backups, create/restore failures, credential policy, and preservation of the F11 backup CLI.
- [X] T055 [P] [US3] Add alarm and version tests in `management/test/service_operations_test.exs` for active/history consistency, acknowledgement actor attribution, viewer denial, version listing/view redaction, operator rollback creating a new version, stale preconditions, retention misses, persistence uncertainty, and cold outcomes.
- [X] T056 [P] [US3] Add health/backup/audit tests in `management/test/service_queries_test.exs` for distinct not-live/not-ready results, no dependence on remote-peer availability, viewer-safe backup metadata, administrator create/restore, bounded administrator-only audit reads that are themselves audited, and provider/journal failures.

### Implementation

- [X] T057 [US3] Add documented bounded backup identifier/list/metadata wrappers in `src/lifecycle/opendsc_backup.erl` around existing F11 operations; restrict access to the configured protected directory, reject path traversal/symlink escapes and unbounded queries, and retain core snapshot/restore semantics without implementing file copying in Elixir.
- [X] T058 [P] [US3] Implement configuration version list/view/rollback in `management/lib/opendsc_management/resources/versions.ex` through documented F10 APIs; add a manager-serialized role-aware rollback entry point in `src/opendsc_config.erl` preserving trusted Erlang `rollback/2`, reject operator effective changes to users/roles/enabled states/credentials atomically, uphold "Rollback submits the selected content as a new F10 change." and "Cold changes are not presented as active.", use current expected versions, and redact exported credentials.
- [X] T059 [P] [US3] Implement alarm list/history/acknowledgement in `management/lib/opendsc_management/resources/alarms.ex` using `opendsc_alarm:active/0`, `history_query/1`, and `ack/2`; attribute acknowledgements to the authenticated user, retain core eligibility/failure semantics, bound queries, and add no alarm definition.
- [X] T060 [P] [US3] Implement health projections in `management/lib/opendsc_management/resources/health.ex` from `opendsc:status/0`; uphold "liveness and readiness remain distinct.", preserve bounded core reason codes and lifecycle failures, require viewer authentication, and do not redefine F11 Diameter readiness or require remote peers.
- [X] T061 [US3] Implement backup list/view/create/restore in `management/lib/opendsc_management/resources/backups.ex` using T057's documented scoped APIs; enforce viewer metadata versus administrator actions, required mutation preconditions from T002, audit all privileged outcomes, and never claim partial restore success or allow arbitrary filesystem paths.
- [X] T062 [P] [US3] Implement administrator audit-history queries in `management/lib/opendsc_management/resources/audit.ex` using `opendsc:audit_history/1`; uphold "History is administrator-only and paginated.", reject viewer/operator access without contents, bound filters/cursors/results, redact secrets/payloads, and audit the read without recursive self-query.
- [X] T063 [US3] Register service routes in `management/lib/opendsc_management/router.ex` and update `management/lib/opendsc_management/operations.ex` and `management/openapi.json`; verify every version/alarm/backup/health/audit inventory row has its documented provider, role, precondition, audit requirement, and RFC 9457 mapping.
- [X] T064 [US3] Add real-provider integration checks in `management/test/core_services_integration_test.exs` for acknowledgement, version rollback, scoped backup/restore, health, and audit history through REST and the T049 CLI; reset fixtures between equivalent runs and keep Erlang Common Test authoritative for underlying lifecycle behavior.
- [X] T065 [US3] Document alarm/version/backup/health/audit workflows and failure recovery in `docs/operations/lifecycle.md`, `docs/installation.md`, and `specs/015-management-api-cli/contracts/operations.md`; reference rather than manually edit the generated `docs/operations/alarms.md` catalogue, document independent journal retention and pending audit reconciliation, and preserve F11 backup commands.

**Checkpoint**: All available core service operations are exposed through both surfaces. Audit-history role assumption and F17 capture dependency remain explicit.

**Service component checkpoint (2026-11-18)**: T058/T060/T062 are verified
(53/83 tasks). Version list/view/rollback, authenticated lifecycle queries
and administrator audit history are registered through the shared security
boundary. Version views select the exact retained export and exclude authority;
rollback uses the existing manager-atomic `rollback/3`, with no core behavior
change. Real F10 and lifecycle owners are exercised through REST and the HTTPS
CLI in the existing native configuration fixture, including operator denial
without a version change, successful credential-neutral rollback as a new
version, stale rejection and starting/ready/stopping health without a registry.
Audit query/outcome tests use a controlled reader and synchronized native owner;
they are not deployed-journal HTTP acceptance.

The full Mix suite passes 318 checks (20 properties, 298 tests), seed 152483,
at 89.64% coverage without skips. Formatting, strict compilation, forced-PLT
Dialyzer (zero errors/ignored warnings) and strict Mix ExDoc pass. The updated
OpenAPI/spec copy and four contract tests pass, seed 152484. T055/T056 remain
unchecked because their alarm/backup cases are not implemented. Alarm and
scoped backup adapters, complete service parity/registration/documentation,
release integration and positive F14/F17 acceptance remain open. No host
settings or native audit transport fixture changed.

## Phase 7: Release, Documentation, CI, and Cross-Cutting Acceptance

**Purpose**: Ship a reproducible Linux release and validate the whole reviewed inventory without weakening existing acceptance gates.

- [X] T066 Write build/release regression tests in `test/governance/opendsc_release_inventory_tests.erl` and `test/lifecycle/opendsc_release_SUITE.erl` for Mix-app staging, single core inclusion, OTP startup order, management TLS listener failure, unchanged core readiness, backup escript availability, runtime dependency closure, and reproducible executable/package metadata.
- [X] T067 Complete `scripts/build_management.sh` and `rebar.config` release integration to stage only locked runtime Mix applications through relx `lib_dirs`, include/start `opendsc_management` after `opendsc`, avoid recursive root-release/path-dependency builds and duplicate core copies, include `opendsc-management`, preserve the F11 backup hook, and respect `REBAR_BASE_DIR`.
- [ ] T068 Extend `scripts/dependencies.escript`, `config/tooling.lock`, `test/governance/opendsc_dependency_tests.erl`, and `test/governance/opendsc_release_inventory_tests.erl` to reconcile `management/mix.lock`, path-core identity, staged release apps, tooling classifications, checksums/provenance, SBOM components, and advisory/retirement results; fail on missing/extra packages or unavailable scanners. Locked Mix reconciliation and staged release tests pass; the real default/test SBOM and audit runs are still blocked by source provenance.
- [X] T069 Update `.github/workflows/ci.yml` and `.github/workflows/release.yml` with exact Elixir/tool pins, lock-sensitive caches, release staging, and required `mix format --check-formatted`, `mix compile --warnings-as-errors`, `mix test --cover --warnings-as-errors`, `mix dialyzer`, `mix docs`, `mix deps.audit`, and `mix hex.audit`; retain ordered Erlang acceptance and independently enforced 80% Mix coverage.
- [X] T070 [P] Add cross-language privacy and architecture regression tests in `management/test/privacy_test.exs` and `management/test/core_boundary_test.exs` for every request/result/error/audit/output path, malformed and oversized inputs, unknown fields, no private core/ETS calls, no Logger backends, no direct CLI core dispatch, and no duplicated validation/protocol/capture engine.
- [X] T071 Run the complete REST/core/CLI parity matrix in `management/test/parity_test.exs` from identical resettable starting states, exercising every T002 inventory row across all roles and checking effective state/version, problem code, cold classification, denied side effects, and synchronized audit actor/action/time/version/result; separately label tests using substituted providers.
- [X] T072 Verify capability-boundary acceptance in `management/test/core_services_integration_test.exs` and `management/test/privileged_actions_test.exs`, and document it in `specs/015-management-api-cli/quickstart.md` and `docs/increments/F15.md`: available providers use their documented operations; absent F14/F17 providers produce explicit, role-correct, audited unsupported outcomes through REST and HTTPS CLI, without fabricated success. F14/F17 implementation is not an F15 prerequisite.
- [X] T073 Add host-level audit acceptance in `test/lifecycle/opendsc_audit_SUITE.erl` for journal namespace isolation, independent retention, bounded synchronization under failure, pending result recovery across process/node restart, and least-privilege queries; document required host/systemd prerequisites and do not relabel an unrun host test as a pass. Evidence: the opt-in CT case ran the rootless systemd fixture through `scripts/check_audit_namespace.sh`; all three suite cases passed without changing shared-host units or permissions. This is component-level host evidence, not packaged-node acceptance (T098).
- [X] T074 Finish public API/module/configuration documentation and the management ADR in `src/opendsc.erl`, `src/logging/opendsc_audit.erl`, `src/logging/opendsc_audit_handler.erl`, `management/lib/opendsc_management/application.ex`, `docs/adr/0016-f15-management.md`, and `docs/installation.md`, including cold settings, operational credentials, timeout/uncertainty behavior, and no application file logging.
- [X] T075 Update `rebar.config` ExDoc extras and `test/fixtures/documentation-inventory.config` for new documentation/examples and shifted fence locations, annotate executable examples, and extend `test/governance/opendsc_docs_SUITE.erl` for F15 documentation/OpenAPI inventory while respecting its existing example-execution conventions.
- [X] T076 Regenerate log/alarm catalogues from definitions using `scripts/gen_catalogues.escript`, check no new alarm definition appears, and validate `docs/operations/log-events.md`, `docs/operations/alarms.md`, and the synchronized OpenAPI copies without hand-editing generated content.
- [X] T077 Update `README.md`, `CHANGELOG.md`, `docs/development/testing.md`, `docs/development/releasing.md`, `docs/security/threat-model.md`, and `docs/increments/F15.md` with shipped capabilities, secure setup, roles, audit retention/reconciliation, release/tooling changes, and genuine acceptance status; preserve validated status/coverage conventions and the F1 T051 waiver.
- [ ] T078 Execute and record the pinned ordered core acceptance sequence from `docs/development/testing.md` and all requested Mix gates plus the 80% threshold in `specs/015-management-api-cli/quickstart.md`; use one `REBAR_BASE_DIR` for EUnit/CT coverage, run dependency/SBOM checks in their required clean-source context, preserve F11 backup smoke tests, and report unavailable audits or host tests as blockers. Record absent F14/F17 providers as explicit unsupported outcomes, not blockers.
- [X] T079 Execute the end-to-end TLS release walkthrough in `specs/015-management-api-cli/quickstart.md`, covering each role, every available operation and explicit unsupported capability outcome, restart-required changes, invalid/stale input, revocation/role rollback/restore, audit-write/sync failures, and plaintext/invalid-certificate rejection; attach reproducible results and leave F15 acceptance open until T071-T073 and T078 pass. Evidence: the opt-in packaged Common Test case passed with the real TLS listener and journal, exercising all 35 CLI command forms for 34 operations across the three roles. This does not close T097's three-interface matrix.
- [X] T080 Add generated malformed-input/property tests with reproducible seeds and bounded trial counts for JSON bodies/depth, bearer headers, If-Match, identifiers/cursors, and CLI arguments in `management/test/input_property_test.exs` and `management/test/cli_property_test.exs`; register the chosen generator in `management/mix.exs`, `management/mix.lock`, and `config/tooling.lock`, assert explicit bounded rejection/no protected effects/no secret-bearing output, and run them in `.github/workflows/ci.yml` before T078-T079.
- [X] T081 Extend generated credential-record validation tests in `test/config/opendsc_config_schema_tests.erl` using existing PropEr infrastructure for duplicate/malformed IDs, role/digest/enabled fields, size boundaries, and enabled-administrator invariants; run the generated cases in the existing core CI test sequence before T078-T079.
- [X] T082 [US1] Add regression coverage for optional peer administrative enable/disable in `test/config/opendsc_config_schema_tests.erl`, `test/config/opendsc_config_manager_tests.erl`, `test/peer/opendsc_registry_tests.erl`, `test/peer/opendsc_peer_SUITE.erl`, and `management/test/configuration_resources_test.exs`; cover default-enabled compatibility, administrator authorization/version fencing, separate administrative/live view state, disabled outbound suppression, durable exports/rollback, and OTP-owned graceful inbound retirement/re-enable.
- [X] T083 [US1] Implement persisted, default-enabled peer administrative state and manager-owned `{set_peer_enabled, PeerId, Boolean}` in F10 schema/manager/service/registry paths plus `Configuration.set_peer_enabled/5`; document the administrator-only versioned F15 operation, OpenAPI/CLI contracts and operation-event allowlist. REST routing is implemented in T027; CLI command handlers remain pending.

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
release integration and full acceptance remained pending. The later
2026-11-18 clarification removes F14/F17 provider implementation from F15
acceptance. The router stays closed until resource implementation; this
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
was changed or rerun. Core documentation governance also passes all nine CT
cases after the progress-document updates.

T024 remains open for its complete endpoint cases; T027-T031 must provide actual
resource handlers, registration, bounded peer projection/pagination and real
provider assertions. No public REST/CLI resource is enabled by T026, and full
F15 acceptance remains pending.

**Peer REST checkpoint (2026-11-17)**: T027 is verified, bringing progress to
30/83 tasks. Seven registered-route cases first failed against the closed
router. The HTTPS router now binds only the four peer operation IDs: list,
add, remove and administrative-state update. All traverse the existing
authentication/RBAC/precondition/audit boundary. Plaintext invocation stays
closed; unknown HTTPS routes use the same anonymous authentication/audit
boundary and return 404 only after authentication.

Lists join canonical, credential-free F10 JSON with public native peer
observations at the same version. They expose only OpenAPI peer properties
and separate administrative/live state, reject inconsistent or duplicate
observations, and never turn outages into disconnected peers. Bounded,
version-bound continuations fail stale with 412. Writes retain F10 validation,
compare-and-swap, persistence and rejection results; effects cannot run without
audit admission. The concurrent diameter_host/diameter_realm migration is
preserved.

Registered-route tests cover every peer mutation, all three roles, query,
identifier and body bounds, malformed and stale continuations, empty pages,
private-field projection, rejected candidates, stopped authority and failed
audit admission. The new generated query/cursor property runs 200 trials.
The complete management suite passes 235 checks (12 properties, 223 tests),
seed 152430, at 93.60% total coverage (93.06% for the peer resource).
Formatting, warnings-as-errors compilation, forced-PLT Dialyzer (zero errors
or skipped warnings) and strict ExDoc pass. Verified TLS tests reach the
authenticated router; absent native audit authority fails closed, and
plaintext HTTP still receives no HTTP response.
All nine core documentation-governance CT cases also pass after these progress
and operation-inventory updates.

These are real route/shared-boundary tests with substituted resource providers,
not full live F10 endpoint acceptance. T024 remains open for all configuration
resource cases; T028-T031 still require other handlers, shared integration and
real-provider assertions. The CLI, release and full F15 acceptance remain
incomplete. No dependency, Erlang implementation or host configuration changed,
and no host-audit fixture was rerun.

**Configuration REST checkpoint (2026-11-17)**: T024 and T028-T032 are verified
(36/83 tasks). Routing, screening and backend handlers are registered and share
F10 request/result framing. Reads retain their reviewed JSON schemas and add a
strong version ETag; writes enforce the contract envelope and preserve native
validation, CAS, persistence, compensation and cold classification. Topology
routes enforce roles/preconditions/audit but explicitly report absent F14
support, with no invented schema.

The real-provider cases are isolated in
`management/test/native_configuration_resources_test.exs` alongside the shared
endpoint cases. They start the production F10 authority and private durable
store, provision a real administrator, and verify persisted version publication,
credential preservation, invalid input, concurrent CAS and cold backend
rejection. A real F10 warm pipeline and registry execute a recorded inverse
after a fault-injected transport add fails; active/exported/disk content stays
unchanged. Alarm submission, transport failure and audit writes are controlled
test boundaries: this is not deployed-release/journald acceptance.

These tests exposed and fixed T026's incorrect assumption that native history
contains `active_version`. The helper now selects the sole active entry from
the public `versions` list, rejecting missing/malformed/ambiguous authority.
Test providers now use that same native response shape.

The full Mix suite passes 243 checks (12 properties, 231 tests), seed 152438,
at 92.99% total coverage. Formatting, warnings-as-errors compilation,
forced-PLT Dialyzer (zero errors/skips), strict docs and all nine documentation
CT cases pass. OpenAPI/spec copies remain identical and document the ETags.
The CLI, credential/capability/service handlers and release/full acceptance
remain pending; required successful F14/F17 acceptance is still blocked on
their documented core providers. No host configuration or audit proof changed.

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
- **US2 (P1)**: T033-T035 precede T036-T042. Credential operations depend on T001/T008-T010. Capability authorization and explicit unavailable-provider outcomes are testable without substituted successful providers; real F14/F17 behavior belongs to those increments, not F15.
- **US4 (P1)**: CLI/contract implementation T044-T053 can start after foundation and T002-T003, independently of unfinished service providers using contract-driven TLS fixtures. Live US1/US2 parity follows their completion; complete real-provider parity T071 waits for US3 as well. This dependency is inherent in the requirement for identical interfaces, not an excuse to omit service commands.
- **US3 (P2)**: T054-T056 precede T057-T064. T061 depends on T057. T058-T060/T062 depend only on foundation and their documented core owners, not configuration UI implementation. T064 uses the US4 CLI.
- **Capture acceptance**: T072 verifies authorized and denied outcomes, synchronized auditing, and explicit unsupported responses while F17 is absent. Successful capture behavior remains owned by F17 and is not required to complete F15.

### Shared-file integration and final gates

- Order story changes to `router.ex`, `operations.ex`, `core.ex`, and `management/openapi.json`; do not run writers to these files concurrently. Resource modules and disjoint test files may be parallelized as listed below.
- T066 precedes T067; T068 depends on the staged application graph and lock. T069 depends on reproducible builds/inventories and must not remove existing core gates.
- T070 can run after implemented interfaces exist, independently of release staging. T071 depends on all implemented story resources and CLI integration.
- T073 depends on the audit mechanism and an appropriately configured systemd host. T074-T077 follow finalized APIs/contracts; T078-T079 follow release/CI/docs/contract integration.
- T079 does not authorize an acceptance claim with T072/T073/T078 incomplete. T072 is complete because unsupported behavior is the reviewed contract for absent providers; never claim successful capture/key behavior without a provider.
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
5. **No false closure**: Retain explicit unsupported outcomes for absent F14/F17 capabilities and required host-audit acceptance. Full F15 completion requires available-operation parity, synchronized audit evidence, documentation, release/CI gates, and both coverage floors, not the future provider implementations.

## Phase 8: Convergence

Assessment date: 2026-11-18. These tasks consolidate remaining obligations and
correct observed contradictions; they do not replace or rewrite T001-T083.
The current inventory contains 35 operations, including the peer
administrative-state operation added by T082/T083 and general peer update:
28 routes are registered and seven alarm/backup routes are absent. Earlier
references to 33 operations must not cause either peer operation to be dropped.
Assess the resulting behavior, reuse existing tests and fixtures, and close
original task obligations alongside the corresponding convergence work rather
than building duplicate implementations. Write failing regression tests before
behavioral fixes. F14/F17 success behavior belongs to those increments;
absent-provider unsupported outcomes satisfy the F15 capability boundary.

- [X] T084 CRITICAL: Add required management quality and audit gates to `.github/workflows/ci.yml` and `.github/workflows/release.yml`, retaining the exact `.tool-versions` pins, lock-sensitive Mix/Hex caches and ordered native acceptance. Run Mix formatting, warnings-as-errors compilation, coverage with the independent 80% floor, existing generated malformed-input properties, Dialyzer, warning-fatal docs and both Hex/MixAudit scanners; fail explicitly on unavailable scanners and exercise the staged management release once T087 is available. Reuse the existing property modules rather than duplicating them solely to match old proposed filenames. Evidence F01: neither workflow currently invokes these Mix gates. Resolve T069 and the CI portion of T080 per Constitution XI/XIX and plan: quality gates (partial)

- [ ] T085 CRITICAL: Extend `scripts/dependencies.escript`, `config/tooling.lock`, `test/governance/opendsc_dependency_tests.erl` and `test/governance/opendsc_release_inventory_tests.erl` to reconcile `management/mix.lock`, exact versions/checksums/classifications, the path-core identity, staged runtime applications and executable contents with complete release checks, provenance, SBOM and advisory/retirement audits. Add failing inventory tests before integration, reject missing/extra packages and unavailable scanners, and complete staged-release checks after T087. The canonical native script now reconciles Mix inventory, and the gated release/Mix selection passed. Both profiles' actual checks and audits exit 2 before scanning on the dirty source; this evidence does not close T068 or the Constitution XIX acceptance gate.

- [X] T086 CRITICAL: Bring `README.md`, `CHANGELOG.md`, `docs/installation.md`, `docs/operations/lifecycle.md`, `docs/development/testing.md`, `docs/development/releasing.md`, `docs/security/threat-model.md` and `docs/adr/0016-f15-management.md` into agreement with the actual partial F15 implementation, then complete workflows as their providers land. Document secure TLS/token-file setup, roles, commands/results, cold/uncertain changes, native credential schema, separate journal retention/reconciliation and both language toolchains without claiming unavailable operations or whole-feature acceptance. Keep F11 backup commands and the F1 T051 waiver intact; update `rebar.config` extras and `test/fixtures/documentation-inventory.config` only as needed for added documentation or shifted annotated examples, and run documentation/catalogue governance checks. Evidence F03: README still labels F15 not started, getting-started says no management API exists, canonical testing/releasing guidance omits Mix, and the ADR still describes schema-5 authority while the current core uses schema 6. Resolve remaining T053/T065/T074-T077 documentation obligations per Constitution XII and plan: documentation with code (partial)

- [X] T087 CRITICAL: Add failing release integration tests in `test/governance/opendsc_release_inventory_tests.erl` and `test/lifecycle/opendsc_release_SUITE.erl`, then finish `scripts/build_management.sh` and `rebar.config` staging through relx `lib_dirs`. Include/start `opendsc_management` after one core application, stage only locked runtime applications, package the HTTPS CLI, retain the independent F11 backup hook, avoid recursive root/path-dependency release builds, and honor a nondefault `REBAR_BASE_DIR` for artifacts. Verify enabled TLS startup, fail-closed prerequisite/bind failures, unchanged core readiness and reproducible application/executable inventory. Evidence F04: relx currently includes only the core/SASL/os_mon graph and the helper only builds an escript at hard-coded `_build/management`. Resolve T066/T067 per FR-001, Constitution XIV and plan: Linux OTP release staging (missing)

- [X] T088 Add failing active/history/acknowledgement cases to `management/test/service_operations_test.exs`, complete the native history contract in T093, then implement `management/lib/opendsc_management/resources/alarms.ex`, documented `core.ex` wrappers and all three alarm routes in `router.ex`. Use only public `opendsc_alarm:active/0`, `history_query/1` and `ack/2`; resolve a stable public alarm identifier against authoritative state, attribute acknowledgement to the verified user, enforce roles/audit admission, preserve unavailable/not-found/idempotence behavior and bound pagination without inventing state or adding alarms. Evidence F05: there is no alarm adapter and all three declared alarm paths fall through the unknown-route handler. Resolve the alarm portions of T055/T059/T063 per FR-012 and US3/AC1 (missing)

- [X] T089 Write provider-scoped regression tests in `test/lifecycle/opendsc_backup_tests.erl` and `test/lifecycle/opendsc_backup_SUITE.erl`, then add documented identifier/list/metadata and scoped operation wrappers to `src/lifecycle/opendsc_backup.erl`. Restrict identifiers and pagination to a protected server-owned backup directory, reject traversal/symlinks and missing/corrupt artifacts, keep key/path options server-owned, preserve encrypted credential recovery and native offline-only restore semantics, and retain the independent F11 CLI. Evidence F06: the current public exports expose path-based create/verify/restore but no scoped list/metadata management API. Resolve T054/T057 per FR-013, FR-022 and plan: public core ownership boundary (missing)

- [X] T090 After T089, add failing backup queries/actions to `management/test/service_queries_test.exs`, implement `management/lib/opendsc_management/resources/backups.ex` and `core.ex` wrappers, and register all four backup routes in `router.ex`. Enforce viewer-safe metadata versus administrator actions, the reviewed version precondition on restore, bounded queries/results and synchronized privileged auditing. Delegate to scoped core APIs only; return explicit incompatible-state for unsupported online restore and preserve native failures without partial success or client-selected filesystem paths. Evidence F07: no backup adapter or backup route exists although CLI commands and OpenAPI entries are declared. Resolve backup portions of T056/T061/T063 per FR-013 and US3/AC3 (missing)

- [X] T091 Add native-provider REST and CLI regression cases for a valid 129-byte peer ID and a peer ID exceeding a smaller configured management-ID limit, then correct `management/lib/opendsc_management/resources/peers.ex` and `cli_commands.ex` so peer remove/enable/disable preserve F10 identifier semantics within documented overall transport/argument bounds. Do not apply user/token/operation-ID restrictions to native peer identities, invent aliases, weaken TLS/encoding protections or duplicate F10 validation. Evidence F08: F10 `peer_identifier/2` accepts nonempty binaries and the Peer schema permits long IDs, but `Peers.target/2` and the CLI's generic `Input.identifier/1` reject them; a 129-byte CLI removal reproducibly returns invalid_arguments. Revisit completed T027/T049/T083 behavior per FR-007, FR-010, FR-020 and spec: Introduced Configuration identifier ownership (contradicts)

- [X] T092 Add end-to-end issuance/rotation/revocation regression tests under valid nondefault `identifier_max_bytes` settings below 32, then make `management/lib/opendsc_management/credentials.ex`, `resources/tokens.ex`, `bootstrap.ex` and any necessary documented F10 integration consistently honor the configured management-ID contract and native token identity. Successful issuance/rotation must not return an ID that the same configured adapter refuses to rotate or revoke. Preserve F10 authority, strong random secrets, current-actor checks and final-administrator protection; do not silently narrow the accepted 1..128 setting range or create a separate credential/alias store. Evidence F09: native `new_token/0` produces 32-byte hex IDs, while `Credentials.token/5` rejects those IDs at the accepted cold limit 3. Revisit T021/T037 per FR-021 and spec: Introduced Configuration identifier_max_bytes (contradicts)

- [X] T093 Before T088 history implementation, correct the alarm-history request/result contract in `management/openapi.json` and its specification copy, and add focused native-record/schema tests in `management/test/service_operations_test.exs` and `openapi_test.exs`. Represent raised/changed/cleared/acknowledged transitions and native history incompleteness/gap metadata accurately, retain acknowledgement state only where the core provides it, and define bounded continuation handling compatible with native history query criteria/cursors. Do not fabricate false acknowledgement values or silently present gapped history as complete. Evidence F10: history currently reuses `AlarmPage` of `Alarm`, which requires acknowledged and forbids gap fields, while `opendsc_alarm_history_record:project/1` deliberately omits acknowledgement/operator state from durable records. Revisit T003 and complete the history portion of T055/T059 per FR-012, SC-001 and spec: Alarm record (contradicts)

- [X] T094 Finish `management/test/openapi_test.exs` and the canonical `management/openapi.json` using repository-standard schema-validation tooling, then synchronize `specs/015-management-api-cli/contracts/management.openapi.json` and `docs/api/management.openapi.json`. Verify the actual router methods/paths, `Operations` roles/version/audit metadata, CLI mappings and every current inventory operation, including peer administrative state and general peer update; validate supported request/success/problem examples and OpenAPI 3.1 structure rather than only JSON references. Retain explicit unsupported-provider contracts without invented success schemas; future success schemas are outside F15 unless a provider already exists. Complete missing-route validation after T088/T090. Completion evidence: all three copies are byte-identical and validated; tests compare the real router, all 35 operations, policy/CLI metadata and every required request/success/problem schema. The document declares no examples, so there are no embedded examples to validate. Resolve T046/T052, the remaining T063/T076 contract obligations and plan: deterministic three-copy contract parity per FR-018, FR-019, FR-023 and SC-006.

- [X] T095 Verify the F15 capture contract without requiring an F17 implementation: through `management/test/privileged_actions_test.exs` and `management/test/core_services_integration_test.exs`, check operator/admin start outcomes, viewer denial, operator stop denial when authoritative ownership is unavailable, administrator stop's explicit unsupported result, secret-free responses and REST/CLI parity with audit admission/outcomes. Keep any future successful capture implementation in F17. Evidence: capture routes are registered, fail closed, and do not fabricate IDs or success; resolve T035/T039 and capture portions of T072 per FR-005, FR-006, FR-015 and US2/AC4-AC5.

- [X] T096 Verify the F15 topology/key boundaries without requiring an F14 implementation: registered topology and key operations preserve their documented roles, version preconditions, explicit unsupported responses, audit behavior and secret-free output through REST/HTTPS CLI. Keep topology/key algorithms and future provider-owned success schemas in their owning increments; do not invent APIs or success results. Evidence: `management/test/core_services_integration_test.exs` and `management/test/privileged_actions_test.exs` cover absent providers and role outcomes. Resolve T035/T040/T072 obligations per FR-008, FR-015 and plan: explicit unavailable-provider behavior.

- [X] T097 After available adapters and identifier fixes, complete the resettable role/outcome matrix in `management/test/parity_test.exs` and service integration in `core_services_integration_test.exs` or the existing shared native fixture. Compare native core, REST and HTTPS CLI from equivalent starting states for every reviewed operation and all roles, including peer administration, credentials, rollback/restore, alarms, backup, health and audit. For F14/F17 operations with no provider, compare the documented unsupported/denied outcomes and audit effects; do not require provider implementation. Assert resulting state/version/persistence, cold/stale/uncertain problem outcomes, no denied effects and synchronized actor/action/time/version/result records. Reuse real F10/lifecycle fixtures where available and label substituted readers/providers accurately. Evidence: the inventory-driven role matrix, reset native-backed resource suites, and packaged three-interface real-journal comparison passed; see the T097 checkpoint in `quickstart.md`. Trusted local APIs are compared at their native boundary, without inventing bearer-role gates.

- [X] T098 Complete `test/lifecycle/opendsc_audit_SUITE.erl` and approved isolated Linux/systemd fixture integration for the packaged node's real management audit path per FR-016, FR-024, FR-025, SC-003, SC-008 and SC-009. The opt-in packaged case passed against the shipped TLS listener and CLI: authorized history, viewer denial, native intent/outcome correlation, writer/query/sync errors, and a retained intent reconciled after node restart without replay. The separate real-journal component case covers namespace isolation, independent age/space retention, least-privilege broker access, and owner-restart recovery. Both use rootless Podman and leave shared-host units and permissions untouched.

- [X] T099 Complete whole-inventory privacy and architecture regression coverage in `management/test/privacy_test.exs`, `core_boundary_test.exs` or shared existing test modules. Exercise public request/result/error/audit/CLI-output paths, malformed/oversized inputs and failed delivery without secret/payload reflection, and add automated checks for documented core-only dispatch, no registry ETS access, no Elixir Logger backend, no CLI core dispatch and no duplicated protocol/configuration/capture engine. Reuse existing bounded generated input and credential tests; extend only uncovered/new validation paths and wire them through T084. Completion evidence: `core_boundary_test.exs` allowlists direct core API calls exclusively in `Core.Erlang`; `security_logging_test.exs` verifies oversized request sentinels are absent from problem responses and audit diagnostics. Existing shared tests cover malformed input, failed audit synchronization, CLI output, and failed token delivery. Resolve remaining T070/T080 validation obligations per FR-017, FR-021, FR-022, SC-007 and plan: privacy/architecture regression (resolved)

- [ ] T100 Once the available release, contract and CI work is integrated, execute and record the pinned ordered native acceptance sequence and all Mix gates in `specs/015-management-api-cli/quickstart.md`, including fresh combined EUnit/CT core coverage in one `REBAR_BASE_DIR`, the independent Mix 80% floor, release inventory/SBOM/audits, strict docs/catalogues and unchanged F11 CLI. Complete the end-to-end TLS release walkthrough for every operation/role, including explicit unsupported F14/F17 outcomes, invalid/stale/cold input, authority rollback/restore, journal failures and plaintext/certificate rejection. Record reproducible commands, seeds, exit statuses and real versus substituted evidence; unavailable scanners and host tests remain blockers, not passes. Evidence F17: present quickstart evidence covers verified components, not the complete release walkthrough and ordered whole-feature acceptance. Resolve T078/T079 and final T076 verification per SC-001-SC-009 and plan: shipping gates (partial)

## Phase 9: Convergence

- [X] T101 Implement administrator-only general peer-field updates through REST and HTTPS CLI per FR-026 and US1/AC5-AC6 (missing). Preserve the target ID, unspecified peer fields and unrelated configuration; define explicit optional-field clearing; reject unknown, read-only, ambiguous and invalid fields. Use the strong version precondition, synchronized audit intent/outcome, F10 validation and warm compensation. Add REST/CLI parity and failure-path tests. Completion evidence: `PUT /v1/peers/{peer_id}` and `peers update` use the audited F10 update command; native-backed integration tests cover administrator/viewer access, field preservation and clearing, invalid/read-only fields, stale versions, and warm transport replacement/compensation. Focused and full management tests pass.
- [X] T102 Add an explicit, validated way to remove `default_route` through REST and CLI per FR-027 and US1/AC7 (partial). Define the request representation in the OpenAPI and CLI contracts, preserve unrelated configuration, and verify F10 validation, expected-version handling, audit-before-effect and equivalent outcomes with focused tests. Completion evidence: `default_route: null` removes the setting while omission preserves it; native-backed REST/HTTPS CLI tests verify resulting configuration, version advancement, stale-version rejection and synchronized audit outcomes. The earlier `replaceRoutes` interface has been superseded by `PATCH /v1/configuration` and `config patch`.

## Phase 10: Convergence

- [X] T103 CRITICAL: Require HTTPS for authenticated management traffic per FR-002, US2/AC1 and Constitution XV (contradicts). Reject `auth: "token"` with an HTTP listener and reject bearer credentials on HTTP even when `auth` is `"none"`; make the CLI refuse to send credentials to an HTTP origin. Preserve unauthenticated viewer access under the documented HTTP exposure policy. Add bootstrap, router and CLI tests proving credentials are not transmitted or used and no privileged effect occurs; synchronize the configuration and transport contract.
- [ ] T104 Complete reproducible clean-source release inventory and dependency audit evidence per T068/T085 and plan: release inventory (partial). Reconcile both default and test profiles against locked Rebar/Mix/tooling inventories, staged artifacts, SBOM and advisory scans; resolve the recorded native build/release manifest provenance mismatches without adopting unverified hashes. Record passing results and fail explicitly if required scanners or evidence are unavailable.
- [ ] T105 After T104, complete and record the pinned ordered native, Mix, release and TLS acceptance sequence per T078/T100 and SC-001-SC-009 (partial). Resolve applicable current fast-tier, documentation and fresh-build failures rather than relying on focused or historical passes; record commands, seeds, exit statuses, coverage and real versus substituted evidence in `quickstart.md`.
- [X] T106 Reconcile the stale implementation-status prose in `specs/015-management-api-cli/spec.md` per FR-026 (contradicts): its opening peer-update refinement says general peer update is not implemented although REST and CLI support it. Update only the status prose, preserve the normative FR-026 contract, and verify the spec and published API contract remain aligned.

## Phase 11: Convergence

- [X] T107 [CRITICAL] Enforce the plain-HTTP exposure boundary per Constitution XV and FR-002: `Bootstrap.validate/1` accepts any bind address with `scheme: "http"` and `auth: "none"`, and `Application.listener_options/1` binds it while anonymous viewer routes are available. Restrict HTTP to loopback unless a separately reviewed protected-network mode is defined and enforced before binding; add bootstrap/listener tests and align the spec, deployment/configuration docs, current task checkpoint, and bootstrap moduledoc. Preserve tokenless loopback viewer access and reject Authorization headers over HTTP (contradicts). Bootstrap now permits only IPv4 127/8 and IPv6 `::1` for HTTP; added bootstrap validation and listener rejection tests while retaining tokenless viewer and Authorization-header rejection coverage. F15 FR-002/configuration, deployment and security docs, CLI contract, OpenAPI copies, and bootstrap/application moduledocs state the loopback-only boundary.

- [X] T108 Consolidate peer reads per the operator-approved F15 refinement: remove GET `/v1/peers` and `/v1/peers/{peer_id}`; status collection/item reads return allowlisted configuration plus live/admin state with consistent versions, named negotiated applications, pagination and item ETags. Keep configuration-only reads and all writes unchanged; retain `peers list/show` as CLI aliases to the consolidated endpoints. Update router, operation inventory, all OpenAPI copies, CLI/docs and focused removed-route, privacy, outage, version-race and HTTPS parity tests. Upgrade class: management restart. Verified: 560 management checks (26 properties, 534 tests), both formatters, warnings-as-errors compilation, native xref, OpenAPI validation/copy parity and two focused documentation checks passed.

- [X] T109 Move all peer mutations to configuration collection/item paths; implement create-only item POST and native atomic RFC 7396 collection/item PATCH. Replace the public enabled boolean with administrative_state (enabled/disabled), retaining native storage and audit/version rules. Remove the separate administrative-state endpoint; make CLI enable/disable PATCH conveniences and preserve peers update as a PATCH alias. Synchronize OpenAPI/docs and test paths, peer representations, atomic failures, immutable IDs, create conflicts, access control, media types, ETags, audit-before-effect and HTTPS CLI parity. Upgrade class: core hot patch plus management restart. Verified before the subsequent collection-write removal: 566 management checks, 1,373 product EUnit tests, native compile/xref and both formatters passed. T110 supersedes the collection mutation surface.

- [X] T110 Make `/v1/peers/configuration` GET-only per the subsequent operator refinement. Remove POST/PUT/PATCH/DELETE routes, their HTTP policies, controllers, CLI commands and unused merge-patch contract; retain item POST/PUT/PATCH/DELETE and administrative_state. Update all OpenAPI copies, installation guidance and operation/CLI contracts. Verify removed methods across all roles without native state changes, retain HTTPS item lifecycle/audit parity, and reject removed CLI commands. Upgrade class: management restart; native commands and durable formats unchanged. Verified: 555 management checks (26 properties, 529 tests), strict compilation, formatting, OpenAPI validation/parity and two focused documentation checks passed. The broader native CT attempt remains non-green and is not acceptance evidence.

- [X] T111 Enforce the approved disabled-state precondition for item POST/PUT/PATCH/DELETE atomically inside F10 after actor/version checks. POST requires explicit disabled state; existing-peer edits require stored disabled state, except a state-only disabling PATCH of an enabled peer. Disabled peers may be re-enabled. Use typed deletion, preserve audit-before-effect and reject state conflicts with 409/peer_not_disabled without state/history/persistence/transport changes. Update OpenAPI creation constraints, CLI/native lifecycle fixtures and installation instructions. Upgrade class: core hot patch plus management restart; no persisted/state-shape migration. Verified: 557 management checks (26 properties, 531 tests), a focused parity rerun after correcting typed-deletion fixture behavior, 1,373 native EUnit tests, formatting, strict compilation, xref, synchronized/alphabetical OpenAPI contracts and two documentation CT cases. Configuration CT: 69 passed; bootstrap_clean_stop failed with startup_resource_failure/eaddrinuse and reproduced in isolation on the shared host. No aggregate native CT/full fast-tier pass is claimed.

- [X] T112 Consolidate screening to GET/POST partner and role collections and GET/PATCH/DELETE items; remove the aggregate and collection mutations. Implement manager-atomic RFC 7396 item patches with immutable identities, version/audit fencing, 201/canonical Location creation, consistent 404/409 errors and bounded native page/item reads. Tighten removal-rule and patch schemas; synchronize OpenAPI, CLI, spec and operations documentation. Verify focused merge/null/array, conflict, missing-item, pagination/stale-cursor, removed-method, authorization, audit and REST/HTTPS CLI parity tests. Upgrade class: rolling restart; state shape and persisted formats unchanged. Verified on pinned OTP 29.1.2: 124 focused screening/route/CLI/schema checks passed; final management suite passed 560/563 checks, with only the three existing F14 topology-provider failures. Native formatting and strict compilation, management formatting/strict compilation, OpenAPI 3.1 validation and copy parity passed. Product EUnit passed 1417/1422 tests; all five failures reference missing F14 pseudonym functions. Product CT passed 582 tests, failed three and skipped three: two failures reference missing pseudonym functions and `opendsc_compat_SUITE:restart_ipv6` received a DPR instead of immediate socket closure. Configuration CT passed all 76 cases. Xref is blocked by the same missing F14 functions. No full fast-tier pass is claimed.

- [X] T113 Redesign topology hiding as GET/PATCH global settings, GET/POST peer collection and GET/PATCH/DELETE peer items. Remove aggregate PUT. Add narrow version-bound native reads and atomic audited mutations with immutable peer IDs, pagination, canonical creation Location, explicit conflicts/misses and strict native field validation. Support registered application/command names with numeric durable identities and duplicate-alias rejection; command selectors preserve absent/all versus empty/none semantics. Fail closed on activation without an available provider/key ring, and reject active command selectors until the provider implements scoped processing. Synchronize OpenAPI operation order (GET, POST, PATCH, DELETE), CLI and documentation; verify native schema, lifecycle, merge/null, access/audit/version, outage, identifier and contract parity regressions. Upgrade class: rolling restart; optional command selectors extend persisted policy data without changing process-state shapes. Verified on pinned OTP 29.1.2: all 582 management checks (26 properties, 556 tests), 237 affected native EUnit tests, native and management formatting/strict compilation, OpenAPI validation/copy parity/exact method order, all 76 configuration CT cases and two documentation CT cases passed. The full product EUnit attempt passed 1421/1424; its new snapshot-guard test fixture was corrected and the affected 237 tests re-passed. The other two EUnit failures reference missing F14 backup functions. Product CT passed 582, failed three and skipped three: two missing F14 pseudonym/key-provider failures and the existing IPv6 DPR-versus-immediate-close failure. Xref still reports missing F14 provider functions. No aggregate native fast-tier pass is claimed; no live deployment was changed.

- [X] T114 Enhance the public ReDoc reference with a pinned integrity-checked renderer supporting responsive three-panel navigation, synchronized menu/scroll behavior, native light/dark controls and CSS-variable theming; disable renderer telemetry. Document every operation under exactly one tag and group all tags in the high-level sidebar without changing API contracts or method ordering. Synchronize all three OpenAPI copies and verify documentation routes, complete grouping, schema validity, copy parity, management formatting, strict compilation and tests. Upgrade class: management restart; no core or persisted-format changes. Verified on pinned OTP 29.1.2: all 583 management checks (26 properties, 557 tests), formatting and warnings-as-errors compilation passed. OpenAPI validation, byte-identical copies, unchanged definitions/path/method order for all 67 operations, renderer JavaScript syntax and downloaded-asset SHA-384 integrity passed. Native renderer capabilities were checked against the pinned upstream source; browser/visual verification was unavailable because browser tooling is absent and installation approval was unavailable. No deployment was changed.

- [X] T115 Make alarm history without time bounds return the newest 50 retained transitions, or the requested limit, with bounded native newest-first pagination. Accept RFC 3339 timestamps with timezone/microsecond precision as well as existing Unix microseconds through REST and CLI; from alone uses until=now. Preserve the implicit upper bound in authenticated continuation cursors, existing explicit-interval ordering/cursors, gap metadata and unavailable/evicted-history errors. Synchronize OpenAPI, CLI and F15 documentation; verify recent/older pages, concurrent appends, fixed cutoffs, cursor tampering, malformed/generated timestamps, native and REST/HTTPS CLI parity, schema validity and copy parity. Upgrade class: rolling restart; no durable history or process-state shape changes. Verified on pinned OTP 29.1.2: all 330 native alarm EUnit tests, 87 affected management checks and the complete 586-check management suite (27 properties, 559 tests), both formatters, strict compilation, OpenAPI validation/structural timestamp schemas and exact three-copy parity passed. Runtime tests verify calendar validity; the optional system Python date-time format checker is unavailable. Full documentation CT passed four checks and failed five unrelated source/API/configuration/example inventory checks involving the generated opendsc_slh_r19 dictionary and configuration-reader inventory. Xref still reports the three existing missing F14 provider functions. No aggregate native fast-tier pass is claimed; no deployment was changed.

- [X] T116 Apply FR-028 consistent backend-ID validation in `src/config/opendsc_config_schema.erl` and add focused/generated ASCII-control, UTF-8 and byte-boundary cases in `test/config/opendsc_config_schema_tests.erl`.
- [X] T117 Add narrow backend page/item queries and audited manager-atomic runtime-setting merge patches in `src/opendsc_config.erl`; reuse collection presentation/pagination and verify stale cursors, null/default handling, immutable fields, failures and unchanged persistence in `test/config/opendsc_config_manager_tests.erl`. Depends on T116.
- [X] T118 Align REST and CLI backend resources, 201/encoded Location creation framing, pagination and PATCH with the native APIs; synchronize all three OpenAPI copies, `contracts/operations.md`, `contracts/cli.md` and `docs/increments/F15.md`. Document cold rejection without staging, PUT defaults and ownership/alarm constraints. Verify focused native/REST/HTTPS CLI, role/audit/version and schema regressions. Depends on T117.
- [X] T119 Run the pinned Build fast-tier checks and record actual results for T116-T118. Upgrade class: rolling restart; no process-state shape or persisted-format changes. Existing invalid backend IDs require offline correction before restarting; no automatic migration or staging is introduced. Depends on T118. Verified on pinned OTP 29.1.2: 138 focused native tests, all 1,659 product EUnit tests, the complete 600-check management suite (27 properties, 573 tests), and a final 183-check native-backed REST/CLI/schema/boundary rerun (3 properties, 180 tests) passed. Native and management formatting, warnings-as-errors compilation, native xref, OpenAPI validation, exact backend method order and three-copy parity passed. Completed product CT suites passed 631 cases and skipped three existing platform/opt-in cases, including all 30 backend cases. The full CT command and an isolated `opendsc_f15_management_SUITE` rerun both aborted in `management_peer_views` with `guard_completion_failed`/`f10_fatal` during its concurrent snapshot/route-update scenario. Execution of a separate pre-change native-module comparison was denied, so the failure is not declared pre-existing. No aggregate fast-tier pass is claimed; no commit or deployment was made.
