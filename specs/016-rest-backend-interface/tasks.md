---
description: "Test-first implementation tasks for the F16 REST backend interface"
---

# Tasks: REST Backend Interface

**Input:** [specification](./spec.md), [plan](./plan.md), [research](./research.md), [data model](./data-model.md), [v1 contract](./contracts/rest-backend-v1.md), and [acceptance guide](./quickstart.md).

**Tests:** Write the specified tests first, confirm they fail for the expected reason, then implement. Use synthetic data and loopback peers only for required acceptance. Keep the public backend API placeholder until the canonical contract is implemented and verified.

## Format: `Tnnn [P?] [USn?] Description`

`[P]` marks independent tasks that can run together after their phase prerequisites are met; do not edit the same files concurrently. Paths are relative to the repository root.

## Phase 1: Setup

- [ ] T001 Verify the exact OTP, Elixir and rebar3 pins in `.tool-versions` using `scripts/check_otp.escript` and record the F13 baseline (`test/diameter/opendsc_backend_SUITE.erl`) in `specs/016-rest-backend-interface/quickstart.md`; report existing failures separately.
- [ ] T002 Scaffold the optional `:opendsc_rest_backend` Mix OTP app in `rest_backend/mix.exs`, `rest_backend/lib/opendsc_rest_backend/application.ex`, `rest_backend/.formatter.exs` and `rest_backend/test/test_helper.exs`; pin compatible Finch, Plug, Bandit and StreamData versions in `rest_backend/mix.lock`, with the Erlang core as a path dependency and no dependency on F15.
- [ ] T003 Create the loopback-only certificate, ephemeral port and isolated state-directory fixture in `rest_backend/test/support/fixtures.exs`; generate distinct node and backend identities, a private CA, and test-only bearer credentials with cleanup and no checked-in secrets.

## Phase 2: Foundational prerequisites

- [ ] T004 [P] Add pinned-stack compatibility tests in `rest_backend/test/compatibility_test.exs` for Finch `[:http2]` isolated pools, cancellable `async_request/3`, and no automatic second send during connection drain; prove Bandit rejects absent or untrusted client certificates and exposes verified certificate evidence to Plug. Treat an unproven boundary as blocking.
- [ ] T005 [P] Probe generated OTP dictionary metadata and decoded shape in `test/diameter/opendsc_rest_dictionary_tests.erl` and `test/fixtures/backend/opendsc_backend_test.dia` for supported types, arity, enum fallback, grouped unknown AVPs and fixed-order wire encoding; record any required narrow callback metadata in `specs/016-rest-backend-interface/research.md`.
- [ ] T006 [P] Add tests in `test/config/opendsc_config_schema_tests.erl` and `test/config/opendsc_config_SUITE.erl` for legacy module normalization, REST variants, invalid instance sets/references, cold restart and hot retry changes, atomic rejection and rollback without a partial snapshot.
- [ ] T007 Extend F10 validation and snapshot projection in `src/config/opendsc_config_schema.erl` and `src/opendsc_config.erl`: "`type` defaults to module when absent"; "REST has nonempty unique stable instance IDs and retry applications must be bound"; "URL must be HTTPS, no userinfo, fragment or redirect; trust and credential references must resolve before enabling the adapter." Preserve F13 thresholds and existing module projections, resolve adapter modules from trusted release data without creating atoms, and apply "Membership and trust are cold; safe retry policy is hot."
- [ ] T008 [P] Add journal and owner fault tests in `rest_backend/test/store_test.exs` and `rest_backend/test/recovery_test.exs`: concurrent claim, uncertain sync, corrupted/truncated or stale state, owner crash, expired vs live records, and byte/record bounds without evicting protected records.
- [ ] T009 Implement the protected journal/checkpoint provider in `rest_backend/lib/opendsc_rest_backend/store.ex`, `rest_backend/lib/opendsc_rest_backend/journal.ex` and `rest_backend/lib/opendsc_rest_backend/recovery.ex` behind `src/state/opendsc_state_store.erl`; use exclusive ownership, authenticated encryption, synced commits, bounded read/compaction and distinct replay/affinity namespaces, each capped at 10,000 protected entries. "Do not load historical backups as current transaction state"; treat unknown freshness and loss as recovery, never a successful empty load.
- [ ] T010 Implement common bounded JSON input/output and sanitized RFC 9457 helpers in `rest_backend/lib/opendsc_rest_backend/json_boundary.ex` and `rest_backend/lib/opendsc_rest_backend/problem.ex` against tests in `rest_backend/test/json_boundary_test.exs`; enforce 1 MiB per body, 32 nested containers, reject duplicate keys before map creation, and omit sensitive values from errors.
- [ ] T011 Implement test-first shared TLS and principal/scoping primitives in `rest_backend/lib/opendsc_rest_backend/tls.ex`, `rest_backend/lib/opendsc_rest_backend/principal.ex` and `rest_backend/test/principal_test.exs`; verify server trust and hostname, use verified certificate evidence or service bearer credentials, "Deny unless explicitly permitted," and authorize the hosted identity/application/command before replay lookup or routing. "Credential rotation retains the principal identity; never reuse deleted principal identifiers for another service while replay records exist." "Secrets are owned by protected bootstrap."
- [ ] T012 Implement trusted schema projection and baseline converters needed for independently testing the S6a delivery and origin paths in `rest_backend/lib/opendsc_rest_backend/dictionary.ex`, `rest_backend/lib/opendsc_rest_backend/codec.ex` and `rest_backend/test/codec_baseline_test.exs`; preserve OTP wire ownership, validate runtime keys and values, use `Map.fetch!/2` only after fixed-shape validation, and make unsupported conversion fail explicitly until US3 completes the matrix.
- [ ] T013 Wire feature startup, readiness and bounded drain in `rest_backend/lib/opendsc_rest_backend/application.ex`, `rest_backend/lib/opendsc_rest_backend/bootstrap.ex`, `rest_backend/config/runtime.exs` and `rest_backend/test/application_test.exs`; ensure the adapter stays quiescent without validated config, trust, and protected state, and distinguish disabled service from unavailable recovery state. Keep the listener off unless configured and separate from F15. Fail the foundation gate if T004/T005 cannot be satisfied within the approved core integration boundary.

**Checkpoint:** The adapter's shared boundaries and fixture are usable. The baseline codec is not the full public contract.

## Phase 3: User Story 1 - Serve hosted requests outside the node (P1, MVP)

**Goal:** Deliver permitted hosted Diameter requests to a standalone backend and return its correlated answers.

**Independent test:** With one instance and no origination endpoint required, send synthetic ULR and AIR and an unknown-subscriber request; verify correlated results, zero HTTP requests for edge rejections, and unchanged legacy module behavior.

- [ ] T014 [P] [US1] Write delivery contract tests in `rest_backend/test/delivery_contract_test.exs` for `POST {base_url}/v1/{application}/{command}`, context allowlist, fixed request identifier, exactly one answer variant, and wrong answer/correlation/deadline rejection.
- [ ] T015 [P] [US1] Write loopback delivery parity tests in `test/diameter/opendsc_rest_backend_SUITE.erl` for ULR/AIR, Experimental-Result 5001/10415, zero deliveries for screened or nonlocal requests, wire errors 5001/5009 where applicable, and preservation of the in-node path on invalid or restart-required configuration.
- [ ] T016 [US1] Add the standalone synthetic service in `rest_backend/test/support/synthetic_hss.exs` and hook its lifecycle into `test/diameter/opendsc_rest_backend_SUITE.erl`; implement fixture-only ULR/AIR and unknown-subscriber outcomes over verified HTTPS.
- [ ] T017 [US1] Extend only documented adapter metadata/outcomes in `src/diameter/opendsc_backend.erl`, `src/diameter/opendsc_diameter_cb.erl` and `src/diameter/opendsc_backend_dispatch.erl`; take canonical Origin-Host and End-to-End ID from the admitted request, pin bindings and deadline from the existing context, and retain core correlation, OTP wire handling, and F13 module and relay/proxy paths.
- [ ] T018 [US1] Implement the adapter callback and one outbound attempt in `rest_backend/lib/opendsc_rest_backend/backend.ex` and `rest_backend/lib/opendsc_rest_backend/delivery.ex`; isolate HTTP/2 pools per instance, cap pool checkout/reads/in-flight work within `deadline - now - 25 ms`, cancel owned I/O on timeout or exit, and disable redirects and hidden retries. "The delivery ID is identical across attempts; raw identifiers are not logged." Keep F13 5012/3004 handling and count completed callback failures through its existing monitor.

**Checkpoint:** One authenticated HTTPS backend can answer hosted traffic with no cross-instance retry.

## Phase 4: User Story 2 - Originate a request and safely replay it (P1)

**Goal:** Route authorized CLR using the public core API and protect origination across concurrent calls, restarts and state loss.

**Independent test:** Use an authorized synthetic caller and loopback Diameter peer, without outbound REST delivery, to originate CLR, verify the correlated CLA and count one logical dispatch across concurrent, completed and post-restart repeats.

- [ ] T019 [P] [US2] Write inbound contract tests in `rest_backend/test/origination_contract_test.exs` for the two auth modes, auth before lookup, exactly one required `Idempotency-Key` of 1-128 printable non-space ASCII characters (excluding comma), 400 on invalid keys, and all defined problem mappings without sensitive details.
- [ ] T020 [P] [US2] Write replay state tests in `rest_backend/test/replay_test.exs` for concurrent reserve, exact replay, request mismatch, isolation between callers, credential rotation, window limits, capacity, failed sync, crash after dispatch, lost state, and recovery after quarantine.
- [ ] T021 [P] [US2] Write the independent CLR/CLA and logical-dispatch counter cases in `test/diameter/opendsc_rest_origination_SUITE.erl`; confirm missing or invalid keys, scope denial and conflict add zero dispatches; exercise stored-answer and uncertain-outcome replay after restart and zero sends while fenced.
- [ ] T022 [US2] Implement `rest_backend/lib/opendsc_rest_backend/replay.ex`: "Reserve and durably sync before calling `opendsc:request/5`." Use the stable caller plus a keyed digest of the key, request identity including major, local identity, application, command and normalized AVPs; "object order is immaterial, array order matters." Default the window to 240000 ms, range 1..240000 ms. Persist completed outcomes encrypted, "Never expire a still-running dispatch to admit a second one," and fence all origination after proven quiescence if state is unavailable until every affected window has elapsed.
- [ ] T023 [US2] Implement the separate Plug/Bandit listener and `POST /v1/requests` in `rest_backend/lib/opendsc_rest_backend/endpoint.ex` and `rest_backend/lib/opendsc_rest_backend/origination.ex`; enforce authentication and authorization before replay access, return pending/conflict/uncertain as distinct problems, and call only documented `opendsc:request/5` to dispatch. Preserve valid Diameter error answers as successful HTTP exchanges and do not retry an uncertain call.

**Checkpoint:** An authorized caller can originate a request independently of US1 and cannot implicitly repeat a protected dispatch.

## Phase 5: User Story 3 - Integrate against a stable message contract (P1)

**Goal:** Publish a versioned, dictionary-aware OpenAPI contract and prove both conversion directions preserve values.

**Independent test:** Round-trip fixtures through the real dictionary and validate canonical v1 request, answer and problem examples without a live backend or successful origination.

- [ ] T024 [P] [US3] Write per-major OpenAPI contract and compatibility tests in `rest_backend/test/openapi_contract_test.exs` for both paths, both auth modes, required keys, exact response variants, unknown additive envelope fields and unchanged public AVP semantics.
- [ ] T025 [P] [US3] Write StreamData properties and generated malformed-input tests in `rest_backend/test/codec_properties_test.exs` plus OTP wire checks in `test/diameter/opendsc_rest_codec_SUITE.erl` for every enabled dictionary type, finite/nonfinite floats, 64-bit bounds, enum without name, optional singleton/ordered repeat shapes, scoped unknowns, fixed positions, and invalid encoding and arity paths.
- [ ] T026 [US3] Complete `rest_backend/lib/opendsc_rest_backend/dictionary.ex` and `rest_backend/lib/opendsc_rest_backend/codec.ex` using trusted generated metadata: enforce required/optional and maximum arity, retain exact 64-bit strings, bounded finite floats and named nonfinite tokens, base64, UTF-8/identity/URI text, IP and UTC Time, and enum `value` with `name` only when defined. Preserve unknown AVP order and enclosing scope with code/vendor/flags/raw data; do not accept known or unsupported mandatory AVPs through the opaque list.
- [ ] T027 [US3] Publish canonical OpenAPI 3.1 JSON in `docs/api/backends.openapi.json` after the T024 tests cover the verified v1 endpoints; document major-in-path, additive envelope compatibility and one minor release of deprecation notice in `docs/api/README.md` and reconcile prior optional-key and numeric-only enum descriptions in `docs/project-plan.md`.

**Checkpoint:** Contract, codec and wire tests pass independently of a successful live exchange.

## Phase 6: User Story 4 - Operate a secure, multi-instance binding (P2)

**Goal:** Preserve session assignment and original deadlines through backend failure, and report failures and reachability without disclosing sensitive data.

**Independent test:** Use two synthetic HTTPS instances, change health and membership, and verify default no retry, opted-in reassignment only on valid answer, idle expiry, F13 failure outcomes, alarm transitions and rejection of unauthenticated transport.

- [ ] T028 [P] [US4] Write affinity and deadline tests in `rest_backend/test/affinity_test.exs` and `rest_backend/test/delivery_retry_test.exs` for existing assignment after health/membership changes and restart, epoch races, zero default alternate attempts, one opted-in retry, invalid/late answer, no-Session-Id fallback and no expiry while in flight.
- [ ] T029 [P] [US4] Write health and alarm tests in `rest_backend/test/health_test.exs` and `test/alarms/core/opendsc_alarm_defs_tests.erl` for stale probes, unknown state, all-down raise/one-healthy clear per binding, reconciliation after manager restart, and independence from the rate-based F13 alarm.
- [ ] T030 [P] [US4] Write privacy and callback error tests in `rest_backend/test/privacy_test.exs` and `test/logging/opendsc_events_tests.erl` for sampled success and error paths, verified TLS in both directions including probes, a distinct F15 listener, and omission of AVPs, credentials, raw URLs, raw IDs and keys.
- [ ] T031 [US4] Implement durable affinity in `rest_backend/lib/opendsc_rest_backend/affinity.ex`: key by binding ID and a keyed digest of the exact Session-Id, with one state owner and initial rendezvous hashing over eligible instances. Default idle expiry to 900000 ms (1000..86400000 ms). "Serialize alternate admission per session; require a valid response and current epoch before committing replacement." "Do not send new work to the old and alternate instance concurrently during a transition"; use delivery ID without affinity when the dictionary permits no Session-Id.
- [ ] T032 [US4] Add the conditional alternate attempt in `rest_backend/lib/opendsc_rest_backend/delivery.ex` and `rest_backend/lib/opendsc_rest_backend/backend.ex`; retain the original binding snapshot, request ID and deadline, gate on explicit per-application opt-in (default off), and move the session only after a validated response and synced commit. Run the F13 5012/3004 and single-completion controls in `test/diameter/opendsc_rest_backend_SUITE.erl`.
- [ ] T033 [US4] Implement periodic verified/authenticated probes in `rest_backend/lib/opendsc_rest_backend/health.ex`, with defaults of 10000 ms interval and 2000 ms timeout and timeout strictly less than interval. "A stale probe cannot alter current membership. Raise once when every configured instance is known unhealthy; clear once any is known healthy." Register the binding-scoped Major alarm in `src/alarms/opendsc_alarm_defs.erl` and reconcile with the existing SASL/`opendsc_alarm` path after service recovery.
- [ ] T034 [US4] Implement bounded attempt, failure, origination and replay events in `rest_backend/lib/opendsc_rest_backend/events.ex`, wire them into `rest_backend/lib/opendsc_rest_backend/delivery.ex` and `rest_backend/lib/opendsc_rest_backend/origination.ex`, and register allowed fields in `src/logging/opendsc_log_events.erl`; retain required peer context and never emit sensitive payloads or raw provider errors.

**Checkpoint:** Two-instance fault tests verify secure transport, deadline and affinity invariants, safe diagnostics, and one alarm raise/clear per confirmed outage.

## Phase 7: Polish & cross-cutting acceptance

- [ ] T035 [P] Update `docs/backends.md`, `docs/development/backend-development.md`, `docs/configuration.md`, `docs/security/threat-model.md` and new `docs/adr/0017-f16-rest-backend-state.md`; document setting readers, defaults, deployment boundaries, state loss and operator actions. Update `README.md`, `CHANGELOG.md`, `rebar.config` ExDoc extras and `test/fixtures/documentation-inventory.config` only as needed for F16.
- [ ] T036 [P] Integrate the optional application in `scripts/prepare_release.sh`, `scripts/verify_release.escript`, `.github/workflows/ci.yml` and `.github/workflows/release.yml`; prove pinned dependency inventory, startup after core, conditional enablement, separated F15 listener, bounded shutdown and Linux packaging. Do not start the production adapter in the release by default.
- [ ] T037 Generate and check log and alarm catalogues with `scripts/gen_catalogues.escript` for `docs/operations/log-events.md` and `docs/operations/alarms.md`; verify privacy and drift in `test/logging/opendsc_catalogue_tests.erl`.
- [ ] T038 Run pinned Linux synthetic acceptance in `test/diameter/opendsc_rest_backend_SUITE.erl`, `test/diameter/opendsc_rest_origination_SUITE.erl` and the existing F13 suites, including restart/loss barriers, and record actual counts and platform limits in `specs/016-rest-backend-interface/quickstart.md`. Independent-stack evidence remains optional.
- [ ] T039 Run the ordered gates from `docs/development/testing.md` (format, warnings-as-errors, xref, Dialyzer, full EUnit/CT in the same build dir with combined core coverage at least 80%, core/Elixir docs and dependency audits). Run the locked adapter Mix checks at at least 80% coverage and record results and any blocked checks in `specs/016-rest-backend-interface/quickstart.md`; no feature or release acceptance claim if a required gate is unproven.

## Dependencies & execution order

- Phase 1 → Phase 2 → story phases → Phase 7. After T003, T004-T006 and T008 can run concurrently. T007 needs T006, T009 needs T008, T011 needs T004, T012 needs T005, and T013 closes the shared foundation.
- **US1:** T014/T015 can run in parallel. T016 and T017 produce the fixture and callback boundary T018 needs for integration.
- **US2:** T019-T021 can run in parallel. T022 precedes T023. No dependency on US1; the origination suite uses its own loopback peer and shared fixture.
- **US3:** T024/T025 can run in parallel. T026 precedes T027. US3 can be developed on the Phase 2 codec boundary without US1/US2; run the published-contract parity checks with both transport stories before release.
- **US4:** T028-T030 can run in parallel after the foundation; the integrated checkpoint needs US1 delivery and US2 for end-to-end privacy verification. T031 precedes T032. T033 can be implemented independently of the retry path after its tests; T034 integrates after the delivery and origination paths are stable.
- T035/T036 touch different delivery assets and can run in parallel after the story implementation. T037 follows the event/alarm definitions. T038 follows all story checkpoints; T039 is the final gate.

## Parallel examples by story

| Story | Independent work that can run together |
|---|---|
| US1 | T014 delivery HTTP contract tests + T015 Diameter wire parity tests |
| US2 | T019 ingress contract tests + T020 replay transition tests + T021 origination wire tests |
| US3 | T024 OpenAPI compatibility tests + T025 property and wire tests |
| US4 | T028 affinity/deadline tests + T029 alarm tests + T030 privacy tests |

## Implementation strategy

**MVP:** Complete Phases 1-3 and stop to validate one authenticated HTTPS backend with ULR/AIR and the vendor-specific rejection. Keep origination disabled and do not advertise a released public v1 contract at this checkpoint.

**Incremental delivery:** Add authorized idempotent origination, complete and publish the contract, then enable and verify opt-in multi-instance operation. Run the full cross-cutting gates before treating F16 as delivered.
