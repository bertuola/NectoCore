# Tasks: F9 TLS over TCP with Identity Validation

**Input**: `specs/009-tls-identity/spec.md`, `plan.md`, `research.md`,
`data-model.md`, `contracts/`, and `quickstart.md`.

**Feature identifier**: `009-tls-identity`; actual Git branch: `main`.
Regenerated on 2026-11-10 after the reviewed-platform-upgrade clarification.

**Tests**: Required by the spec and constitution. Add behavioral assertions
before implementation and demonstrate their intended failure; an undefined
module or missing tool is not a behavioral test failure.

**Inventory**: 48 tasks: 3 verified tasks complete, 45 open.
T001-T002 retain their original text and completion markers. T003 was
subsequently verified as test-only work; all remaining tasks are unchecked.
Task generation itself executed no feature work, and T003 does not approve
production integration.

**Platform scope update (2026-11-12):** Linux-only deployment acceptance
supersedes the former Windows acceptance obligation. Windows portions of
mixed-platform tests and the FR-014/SC-009 mapping below are optional
compatibility validation, not release blockers. Preserve the design's
per-entry rejection and unaffected plaintext behavior; no task is marked
complete by this scope change. See the
[platform policy](../../docs/deployment.md#supported-platform-policy).

The former 61-task list contained duplicate convergence aggregates. This
generation consolidates those obligations into the phases below; it does not
waive unfinished work. Historical IDs are mapped at the end of this file.

## Format and execution rules

Tasks use a checkbox, sequential ID, optional `[P]`, story label for story
phases, and exact file paths. `[P]` means independent authoring only after
the dependency table's prerequisites pass, not permission to bypass gates.
Never parallelize writes to the same files or listeners on the shared host.

Use the existing non-overlapping test roots. Preserve unrelated work,
plaintext TCP/SCTP, routing/error semantics and the F1 T051 waiver. Document
public interfaces with code, update generated catalogues from definitions,
and keep all diagnostics bounded and payload/path/secret-free. Tests restore
application/logger state, stop only their own processes, and clean protected
synthetic credentials on normal and exceptional exits.

## Phase 1: Setup

**Purpose**: Preserve reproducible baseline and synthetic fixtures.

- [X] T001 Verify OTP 29.1.2 and rebar3 3.28.0 using `.tool-versions` and `scripts/check_otp.escript`, record the actual revision/branch, tool versions, pre-existing worktree changes, and intended isolated loopback endpoints in `specs/009-tls-identity/quickstart.md`; do not change global toolchains, claim existing work passes, or overwrite unrelated work.
- [X] T002 Add runtime-generated synthetic CA/certificate/key and TLS-peer helpers in `test/support/opendsc_tls_test_support.erl`, reusing `test/support/opendsc_test_peer.erl` for Diameter messages; support valid, expired/not-yet-valid, untrusted, missing-client-cert, wrong-SAN, CN-only, wildcard, malformed-file, and key-mismatch cases, with bounded sockets and guaranteed temporary-secret cleanup.

**Checkpoint**: These are verified historical completions, not approval of
the revised TLS profile or public metadata integration.

## Phase 2: Foundational Integration and Approval Gates

**Purpose**: Prove the supported integration before production changes.
T003 is safe test-only fixture work on the existing baseline. T004 is
currently blocked: no supported handoff or newer published OTP 29 candidate
has been demonstrated. A negative release assessment does not complete it.
Do not repeatedly regenerate tasks or rerun unchanged characterization as
a substitute for a concrete interface proposal.

- [X] T003 [P] Extend `test/support/opendsc_tls_test_support.erl` and suite setup/teardown in `test/transport/opendsc_tls_spike_SUITE.erl` to generate the private CA/certificates at suite start, keep raw private material out of logged CT configuration, preserve 0700/0600 temporary-file protections and exceptional cleanup, and support default TLS 1.3 plus explicit TLS 1.2 compatibility profiles without forcing the production key-exchange group; keep P-256 certificate keys distinct from group preference and disable session reuse/tickets in both test roles.
- [ ] T004 [P] Establish a concrete documented public pre-admission certificate/session-to-Diameter-owner integration in `specs/009-tls-identity/research.md`, `specs/009-tls-identity/plan.md`, and `docs/adr/0010-f9-tls-identity.md`, either on the current pin or through an identified published exact upgrade candidate; cite interface ordering, authenticated completion, endpoints and actual negotiated fields, and retain STOP while no usable path exists. Preserve the recorded no-newer-release result; an OpenSSL-only capability change, reporting-only fix, undocumented socket hook, private peer accessor, tracing or fabricated metadata is insufficient.
- [ ] T005 Record the selected exact-build decision and any separately reviewed platform-change approval in `docs/adr/0010-f9-tls-identity.md` and `specs/009-tls-identity/quickstart.md`; if the current baseline suffices, record that no upgrade is needed, otherwise obtain approval before installation, rebuild or proposed pin changes in an isolated qualification worktree. Inventory applicable `.tool-versions`, `config/tooling.lock`, `rebar.config.script`, and `scripts/check_otp.escript` validation changes; preserve the active checkout/shared runtime, use separate build/coverage/PLT artifacts, and require a constitutional review for another OTP major rather than self-approving it.
- [ ] T006 Extend and run `test/transport/opendsc_tls_spike_SUITE.erl` on the T005-approved exact build using stock `diameter_tcp` and `{ssl_options, true}` on loopback 5658; prove direct mutual TLS before CER/CEA, required-client-cert and untrusted/expired/future/plaintext rejection, default TLS 1.3 and opted-in TLS 1.2, earlier-version rejection, and public endpoint observation compatible with the existing socket adapter. Record exact calls, versions and positive/failure evidence in `specs/009-tls-identity/research.md`.
- [ ] T007 Extend `test/transport/opendsc_tls_spike_SUITE.erl` to prove completed authentication and actual leaf certificate/endpoints/protocol/cipher/group are bound to the exact capabilities-callback owner through supported interfaces; exercise simultaneous inbound owners, wrong SAN/CER and outbound CEA, TLS 1.3 `selected_group`, and actual TLS 1.2 `ecc` normalization before any application admission. Prove pending `verify_fun` evidence and SNI alone cannot authorize admission; record ordering/results in `specs/009-tls-identity/research.md`, and fail the gate for missing fields rather than logging defaults or `unknown`.
- [ ] T008 Extend `test/transport/opendsc_tls_spike_SUITE.erl` to prove public targeted listener/outbound replacement, retained inbound sessions, concurrent cause-2 DPR/DPA under the existing shared deadline, no overlapping peer connections or unrelated plaintext/SCTP disruption, retained-credential compensation after source overwrite, and explicit compensation failure. Prove new connections cannot resume pre-rotation trust/credentials; record APIs and fault evidence in `specs/009-tls-identity/research.md`.
- [ ] T009 Evaluate T006-T008 and record the exact supported design and pass/fail decision in `specs/009-tls-identity/plan.md`, `specs/009-tls-identity/research.md`, and `docs/adr/0010-f9-tls-identity.md`; if an upgrade is involved, require its separate review, exact pin adoption and complete baseline acceptance from `docs/development/testing.md` before feature implementation. Missing owner/session, lifecycle or approval evidence keeps STOP; passing absence-characterization tests, an unavailable candidate or hybrid backend are not acceptance.
- [ ] T010 Reconcile `specs/009-tls-identity/contracts/tls-configuration.md`, `specs/009-tls-identity/contracts/certificate-reload.md`, `specs/009-tls-identity/contracts/events-and-alarms.md`, and `specs/009-tls-identity/data-model.md` with the T009-proven APIs without silently changing their fixed decisions: TLS 1.2 opt-in, OTP default groups, exact SAN/CER/CEA binding, Windows per-entry rejection, disabled resumption, 5000/250/2000/30000-ms monitoring bounds, shared activation/compensation deadlines and 60000-ms expiry evaluation. Record any necessary reviewed design revision before code, not implementation-time guesses.
- [ ] T011 Add dependency/startup assertions in `test/governance/opendsc_release_tests.erl` before updating `src/opendsc.app.src` and startup ordering in `src/opendsc_app.erl` so `ssl` and `public_key` are available before TLS transports; preserve plaintext-only startup, approved exact pins and the existing application boundary, and run the focused release/startup checks without third-party dependencies.

**Blocking checkpoint**: No production TLS or story task starts before
T009 passes, T010 is reconciled, and T011 passes. T003 does not unblock
T004-T009. Any temporary spike adapter stays in test support and must use
the approved public interface, not a production or undocumented workaround.

## Phase 3: User Story 1 - Secure a Configured Peer Connection (P1)

**Goal**: Configure direct mutual TLS per peer, preserve plaintext peers,
and report real negotiated security parameters.

**Independent test**: IPv4/IPv6 inbound and outbound TLS on 5658 alongside
plaintext peers complete CER/CEA, watchdog and bounded shutdown; invalid
credentials fail before application traffic. Exercise default TLS 1.3 and
explicit TLS 1.2, exact local/remote SAN checks and available secure groups.

### Tests first

- [ ] T012 [P] [US1] Add TLS bootstrap/peer contract tests in `test/governance/opendsc_config_tests.erl` for the three required credential references, boolean `tls_allow_tls12=false`, per-peer TLS/default TCP, invalid TLS/SCTP combinations, outbound 5658, inbound port prohibition, listener deduplication/collisions, invalid local material and reason-bearing entry failures; verify Windows rejects only TLS entries while valid plaintext entries in the same file remain usable.
- [ ] T013 [P] [US1] Add credential/SAN tests in `test/transport/opendsc_tls_tests.erl` for unreadable/malformed files, certificate/key mismatch, local validity/local Origin-Host, exact case-insensitive DNS SAN success, CN-only/wildcard/wrong-SAN rejection, usable anchors and bounded malformed-input generation; assert payload/path-free errors and no partial validated snapshot.
- [ ] T014 [P] [US1] Add failing deployed-feature scenarios in `test/transport/opendsc_tls_SUITE.erl` for IPv4/IPv6 inbound/outbound mutual TLS before CER/CEA on 5658, invalid/missing/expired/untrusted certificates, pre-handshake Diameter bytes, default TLS 1.3 and opted-in TLS 1.2, earlier-version rejection, secure-group fallback with a classical-only synthetic peer, actual negotiated fields, unchanged plaintext/relay/watchdog lifecycle, and existing concurrent cause-2/DPA deadlines; use suite-start private fixtures from T003, not an external production peer.
- [ ] T015 [P] [US1] Add event/formatter privacy tests in `test/logging/opendsc_events_tests.erl` and `test/logging/opendsc_log_tests.erl` for `diameter.tls.handshake_failed` and `diameter.tls.established`, actual TLS 1.3/TLS 1.2 protocol/cipher/group normalization, full common peer context and bounded reasons; reject raw SSL terms, file paths, PEM/DER, keys, payload markers and configured-group substitutions.

### Implementation and integration

- [ ] T016 [US1] Extend schema/types/decoding in `src/opendsc_config.erl` and validation in `src/opendsc_app.erl`, preserving "Existing unique configured peer identifier", "Existing `inbound` or `outbound` direction", "`tls` selects direct TLS; existing `tcp` and `sctp` retain their behavior", "Expected Diameter identity and exact DNS SAN reference identity", "Existing Diameter admission identity", "Existing literal IP endpoint configuration", and "Outbound TLS uses the direct-TLS port 5658; inbound does not set a peer port"; add `tls_allow_tls12` with "Boolean, default `false`; `true` permits TLS 1.2 alongside preferred TLS 1.3", retain startup-only settings, and implement Windows mixed-file skip-and-log without disrupting valid plaintext peers.
- [ ] T017 [US1] Implement pure credential loading/validation and reusable exact DNS SAN matching in `src/transport/opendsc_tls.erl`, enforcing "Existing node identity; local certificate must have its exact DNS SAN, case-insensitively", "Path to the node certificate/chain; contents remain on disk", "Path to the matching private key; never logged or exported", and "Shared trusted-CA bundle for peer chain validation"; require all three references when TLS is retained and enforce "The private key matches the active certificate.", "The certificate is currently valid and its DNS SAN matches the local Origin-Host exactly, ignoring case only.", and "Trust anchors are parsed and usable for peer chain validation." with bounded errors and no partial snapshot.
- [ ] T018 [US1] Extend `src/transport/opendsc_transport.erl` and `src/transport/opendsc_socket.erl` only through the T009-proven public adapter for `{ssl_options, true}`, mutual `verify_peer`, listener-required client certificates, configured outbound DiameterIdentity SNI and an exact SAN-only hostname/verification guard; fail path/validity errors, do not trust inbound SNI as remote identity, retain OTP socket/framing/FSM ownership, disable TLS 1.2 reuse/TLS 1.3 tickets, and apply the contract's available ECDHE/AEAD compatibility suites with nonempty-version validation while leaving production TLS 1.3 group ordering at OTP defaults.
- [ ] T019 [US1] Extend listener/outbound creation in `src/diameter/opendsc_service.erl` to add deduplicated TLS listeners on 5658 for configured TCP addresses/devices, including outbound-only TLS configurations; preserve TCP/SCTP listeners, use the validated credential snapshot, retain scoped transport references, report bind/start failures explicitly, and keep raw private material out of Diameter options and crash diagnostics.
- [ ] T020 [US1] Extend `src/peer/opendsc_registry.erl` and transport call sites for "Existing Diameter transport/peer owner reference", "Existing configured peer identifier", "DNS SAN used to bind certificate and Diameter identity", "Actual negotiated TLS version", "Actual negotiated cipher suite", "Actual TLS 1.3 `selected_group` or normalized TLS 1.2 `ecc`; missing evidence blocks admission", and "The validated generation used for this handshake, not necessarily the latest active generation"; enforce "This evidence is kept only for the lifetime of the peer association, and only after its source and values are validated." and "The leaf certificate, private key, and raw TLS socket are not retained by the registry." with pending/complete/admitted transitions, bounded candidate configured IDs, owner cleanup and transport-aware closure.
- [ ] T021 [US1] Define and emit `diameter.tls.handshake_failed` and `diameter.tls.established` through `src/logging/opendsc_log_events.erl`, `src/transport/opendsc_transport.erl`, and `src/peer/opendsc_registry.erl`; use bounded actual protocol/cipher/group values and common peer context only after completed exact-owner authentication, never raw SSL errors, default groups, `unknown` success values or certificate contents.
- [ ] T022 [US1] Integrate local credential validation at startup in `src/diameter/opendsc_service.erl` and authenticated evidence before admission in `src/diameter/opendsc_diameter_cb.erl`/`src/peer/opendsc_registry.erl`; invalid local material must not start TLS and unvalidated/mismatched owners must not become routing-eligible, while existing source/realm/direction/duplicate and mandatory request-error behavior is preserved.
- [ ] T023 [US1] Update `docs/configuration.md` with bootstrap references, `tls_allow_tls12`, exact identity/platform/default-group policy and annotated synthetic examples, regenerate `docs/operations/log-events.md`, and run T012-T015 plus affected peer/routing/plaintext regressions; record exact commands/results and actual negotiated fields in `specs/009-tls-identity/quickstart.md`.

**Checkpoint**: US1 is testable, not deployable F9. The usable security MVP
requires US2's complete binding and negative-traffic proofs.

## Phase 4: User Story 2 - Reject a Mismatched Diameter Identity (P1)

**Goal**: Bind the certificate, configured identity and exchanged identity
to the same authenticated owner before admission.

**Independent test**: Reject wrong SAN, CN-only, wildcard, matching-cert/
wrong-CER, outbound wrong-CEA and cross-owner evidence; exact case-insensitive
identities succeed, rejected traffic never reaches a forbidden target, and
unrelated peers remain usable.

### Tests first

- [ ] T024 [P] [US2] Extend serialized admission tests in `test/peer/opendsc_registry_tests.erl` for absent/stale/pending/cross-owner TLS evidence, exact SAN/configured/CER-or-CEA agreement, case-insensitive success, multiple inbound candidate identities, generation/lifetime cleanup and preserved source/realm/direction/duplicate checks; use only the public module boundary, never registry ETS.
- [ ] T025 [P] [US2] Extend `test/transport/opendsc_tls_SUITE.erl` with valid-chain wrong-SAN, CN-only, wildcard, wrong-CER, wrong-CEA and simultaneous-owner cases; prove no rejected owner becomes connected/routing-eligible or delivers an application request to a forbidden target, mandatory Diameter errors stay correct, and unrelated plaintext/TLS watchdogs remain responsive.

### Implementation and integration

- [ ] T026 [US2] Strengthen `src/peer/opendsc_registry.erl` to enforce "A TLS session is admitted only when the certificate SAN, configured peer Origin-Host, and CER Origin-Host all match."; apply equivalent outbound CEA binding, reject incomplete/cross-owner evidence and arbitrary certificate-name identity selection, and preserve source/realm/direction/duplicate reservations and result codes.
- [ ] T027 [US2] Update `src/diameter/opendsc_diameter_cb.erl` to use only T009-proven completed TLS evidence for its exact capabilities owner before peer-up; reject missing/mismatched evidence and preserve OTP ownership of CER/CEA rejection and the existing request/relay callback path.
- [ ] T028 [US2] Add failing identity-event privacy assertions in `test/logging/opendsc_events_tests.erl` and `test/logging/opendsc_log_tests.erl`, then define/emit `diameter.tls.identity_mismatch` in `src/logging/opendsc_log_events.erl` and `src/peer/opendsc_registry.erl` with bounded `comparison`/`reason` and common peer context; failed comparisons must not expose raw SANs/certificates, paths or unbounded remote values.
- [ ] T029 [US2] Extend bounded fuzz/property cases in `test/governance/opendsc_fuzz_SUITE.erl` for malformed/mixed-case SAN inputs, configured/certificate/exchanged identity disagreement, stale owners and simultaneous isolation using synthetic fixtures; retain safe minimized replay evidence and assert rejected application traffic is blocked.
- [ ] T030 [US2] Document complete SAN/configured/CER/CEA binding and no-CN/no-wildcard behavior in `docs/configuration.md`, regenerate `docs/operations/log-events.md`, run T024-T025/T028-T029 and US1 regressions, and record evidence in `specs/009-tls-identity/quickstart.md`.

**Checkpoint**: US1 plus US2 is the usable transport/identity MVP, not full
F9 acceptance. Rotation, alarms, independent interop and repository gates
remain mandatory.

## Phase 5: User Story 3 - Rotate Certificates Without Stopping the Node (P2)

**Goal**: Monitor credential contents, atomically activate a valid set,
preserve inbound sessions, reconnect outbound peers gracefully and track
active-certificate expiry.

**Independent test**: Rotate certificate/key/trust files with inbound,
outbound and plaintext peers connected; verify bounded activation, new
handshake credentials, no resumed old generation, retained inbound sessions,
no overlap and correct events/alarms. Invalid/racing/failed activation retains
the active set; unrecoverable compensation is explicit.

### Tests first

- [ ] T031 [P] [US3] Add reload unit tests in `test/transport/opendsc_tls_tests.erl` for all three content fingerprints, unchanged/partial/racing replacements, unreadable/malformed/mismatched/invalid-local-SAN candidates, two matching reads 250 ms apart, 2000-ms worker timeout, 5000-ms idle polling, at-least-30000-ms unchanged-failure retry, retained in-memory credentials after source overwrite, and no secret-bearing public state or diagnostics.
- [ ] T032 [P] [US3] Add `test/alarms/core/opendsc_alarm_tls_tests.erl` for active-certificate UTC boundaries, skipped/repeated threshold observations, activation/60000-ms evaluation, replacement clear/immediate re-evaluation, near-expiry replacement and failed-candidate alarm retention; assert raise/change/clear through the existing alarm-manager boundary.
- [ ] T033 [P] [US3] Extend `test/transport/opendsc_tls_SUITE.erl` with automatic certificate/key and trust-bundle rotation, unchanged node/service identity, replacement on new handshakes, retained inbound sessions, bounded outbound cause-2 DPR/DPA, no overlap, no pre-rotation session resumption, unchanged plaintext/SCTP peers and invalid local/replacement credential rejection.

### Implementation and integration

- [ ] T034 [US3] Extend `src/transport/opendsc_tls.erl` with complete candidate fingerprints and retained in-memory active credentials, enforcing "A candidate replaces the current snapshot only after all validation and transport preparation succeeds.", "Candidate failure leaves the prior active snapshot and alarm identity unchanged.", "File paths, PEM contents, private-key data, and DER data are not included in events or exported runtime state.", "Any validation or activation failure transitions to `rejected`; the active credential set remains unchanged and a failure event is emitted.", and "No certificate or TLS session data is persisted."; never reread overwritten invalid files as rollback material.
- [ ] T035 [P] [US3] Add coordinated credential-content monitoring to `src/diameter/opendsc_service.erl` using 5000-ms idle checks, paired complete reads 250 ms apart, one 2000-ms validation worker and unchanged-failure retries no more often than every 30000 ms; serialize changes with reload/stop, cancel workers/timers on teardown, and report each failed retry with a bounded reason. Keep bootstrap/peer settings startup-only; do not implement F10's config manager, remote reload, durable history or network state in `persistent_term`.
- [ ] T036 [US3] Implement T009-proven targeted TLS listener/outbound activation and compensation in `src/diameter/opendsc_service.erl`, extending scoped registry/callback lifecycle support only as necessary; use one shared activation deadline of `opendsc_service:shutdown_budget(Config) + 2000` ms and a fresh compensation deadline of the same size, concurrent existing cause-2/DPA teardown, no overlap/global service stop/plaintext disruption, retained accepted inbound generations and explicit unrecoverable failures without claiming activation or restoration.
- [ ] T037 [P] [US3] Implement pure active-certificate expiry evaluation in `src/transport/opendsc_tls.erl` using "More than 30 days" = Clear, "30 days or less, but more than 7 days" = Warning, "7 days or less, but not expired" = Major, and "Expired" = Critical; use active UTC validity, evaluate skipped thresholds directly, and do not alarm on trust-anchor or unactivated candidate certificates.
- [ ] T038 [US3] Define `tls_certificate_expiring` and its stable local Origin-Host managed object in `src/alarms/opendsc_alarm_defs.erl`/`src/alarms/opendsc_alarm.erl`, integrate activation and at-least-every-60000-ms evaluation in `src/diameter/opendsc_service.erl`, and extend `src/alarms/opendsc_alarm_conditions.erl` only if its existing owner is reused; route every transition through the existing SASL/alarm manager, clearing old conditions only after activation and immediately evaluating replacement expiry.
- [ ] T039 [US3] Add failing reload-event assertions in `test/logging/opendsc_events_tests.erl` and `test/logging/opendsc_log_tests.erl`, then define/emit `diameter.tls.certificate_reloaded` in `src/logging/opendsc_log_events.erl` and `src/diameter/opendsc_service.erl` with bounded success/failure `result`/`reason`; invalid candidates or failed activation/compensation must never emit success or leak contents/paths.
- [ ] T040 [US3] Add and run fault-injection cases in `test/transport/opendsc_tls_SUITE.erl` for listener-rebind failure, outbound removal/add failure, missing DPA, files changing mid-rotation, compensation failure and shutdown racing reload; assert contract deadlines, retained valid credentials/new-handshake behavior on recoverable failures, explicit unrecoverable state, no resumed old trust and unaffected unrelated peers.
- [ ] T041 [US3] Update `docs/configuration.md` with atomic file-rotation instructions, fixed timing/retry/failure/resumption behavior, inbound/outbound semantics and the future F10 warm-change boundary; regenerate `docs/operations/alarms.md` and `docs/operations/log-events.md`, run T031-T033/T039-T040 and prior story regressions, and record results/threshold evidence in `specs/009-tls-identity/quickstart.md`.

**Checkpoint**: All stories pass their separate scenarios and regressions.
No independent interoperability, audit or full-coverage waiver is implied.

## Phase 6: Polish and Cross-Cutting Acceptance

- [ ] T042 [P] Update `docs/security/threat-model.md` and finalize `docs/adr/0010-f9-tls-identity.md` for the actually demonstrated public interface/build, exact SAN/CER/CEA binding, rotation/compensation failures, retained inbound trust, disabled resumption, privacy, Linux-only alarms and explicit absence of CRL/OCSP; record operator credential/trust-anchor controls without claiming individual-certificate revocation.
- [ ] T043 [P] Update actual F9 capabilities, defaults, platform limits, links and annotated synthetic examples in `README.md`, `CHANGELOG.md`, and `docs/increments/F9.md`; preserve the F1 T051 waiver and validated status/coverage wording, and leave F9 unaccepted until T045/T047 pass.
- [ ] T044 [P] Add F9 cases to `docs/interop/runbook.md` for independent inbound/outbound direct TLS, mutual authentication, SAN/exchanged-identity rejection, actual metadata, TLS 1.2 opt-in, default hybrid preference where available, classical-only fallback, rotation and plaintext regression; require the approved exact OTP build and a separately reviewed hybrid-capable backend, with implementation/version/topology and synthetic-only evidence.
- [ ] T045 Execute T044 against an independent Diameter implementation and record exact local/remote versions, crypto backend/default capability, 5658 topology, actual protocol/cipher/group, hybrid and classical-fallback outcomes, identity rejection, lifecycle/rotation, timestamp and evidence in `docs/interop/runbook.md` and `specs/009-tls-identity/quickstart.md`; the current OpenSSL 3.0.13 backend's classical handshake is not hybrid-fallback evidence, and unavailable lab access or project-owned peers keep FR-011/SC-006 open.
- [ ] T046 Align public API/configuration-reader documentation and annotated executable examples with `test/governance/opendsc_docs_SUITE.erl`, `test/fixtures/documentation-inventory.config`, and `rebar.config`; register any added guide, retain non-overlapping test roots, regenerate catalogues through `scripts/gen_catalogues.escript`, and run affected docs/governance checks.
- [ ] T047 Run the exact approved-pin acceptance sequence from `docs/development/testing.md`: OTP check, formatting, warnings-as-errors compile, xref, Dialyzer, fresh coverage marker, EUnit/CT in the same isolated `REBAR_BASE_DIR`, coverage freshness and at least 80% handwritten core, dependency check/audit, generated catalogue/README checks and strict ExDoc; record revision/build versions, commands/statuses/coverage in `specs/009-tls-identity/quickstart.md`, retaining failing/unavailable audits and unrelated formatting failures as explicit open gates.
- [ ] T048 Reconcile every FR-001-FR-014, SC-001-SC-009 and story acceptance scenario against actual test/independent evidence in `specs/009-tls-identity/quickstart.md`; update `specs/009-tls-identity/tasks.md`, `README.md`, and `docs/increments/F9.md` only for verified completion after T045/T047 pass, preserve the F1 T051 waiver, and never describe a failed spike, missing upgrade approval, unavailable lab/audit or inferred TLS metadata as accepted F9.

## Dependencies and Execution Order

The table gives every task's direct prerequisites. Transitive prerequisites
still apply; numerical order never permits skipping a blocked dependency.
T005's no-upgrade branch is valid only after T004 proves a supported current-
pin interface. Platform review approval must come from the separate review,
not from an LLM asserting it.

| Task | Direct prerequisites |
| --- | --- |
| T001 | None |
| T002 | T001 |
| T003 | T002 |
| T004 | T001 |
| T005 | T004 |
| T006 | T003, T005 |
| T007 | T006 |
| T008 | T007 |
| T009 | T006, T007, T008 |
| T010 | T009 |
| T011 | T010 |
| T012 | T011 |
| T013 | T011 |
| T014 | T011 |
| T015 | T011 |
| T016 | T012 |
| T017 | T013, T016 |
| T018 | T014, T017 |
| T019 | T016, T018 |
| T020 | T018, T019 |
| T021 | T015, T020 |
| T022 | T017, T020, T021 |
| T023 | T012, T013, T014, T015, T016, T017, T018, T019, T020, T021, T022 |
| T024 | T023 |
| T025 | T023 |
| T026 | T024, T025 |
| T027 | T026 |
| T028 | T027 |
| T029 | T028 |
| T030 | T024, T025, T028, T029 |
| T031 | T030 |
| T032 | T030 |
| T033 | T030 |
| T034 | T031 |
| T035 | T034 |
| T036 | T033, T035 |
| T037 | T032, T034 |
| T038 | T036, T037 |
| T039 | T038 |
| T040 | T036, T039 |
| T041 | T031, T032, T033, T039, T040 |
| T042 | T041 |
| T043 | T041 |
| T044 | T041 |
| T045 | T044 |
| T046 | T042, T043, T044 |
| T047 | T041, T046 |
| T048 | T042, T043, T045, T047 |

T035 and T037 can be authored in parallel after their tests and T034:
service monitoring and pure expiry evaluation touch different files.
T036/T038 both change the service and remain ordered. T045 and T047
can become ready independently but must not write `quickstart.md` or run
conflicting lab/loopback listeners concurrently. Serialize their evidence.

### Story completion graph

`Setup -> supported integration/review/spike gate -> US1 (P1) -> US2 (P1)
-> US3 (P2) -> independent interop and repository acceptance`

Stories are separately testable validation increments, not independent code
branches: they share transport, registry, service and callback modules.
US2 depends on US1's transport/evidence boundary; US3 depends on the admitted
transport. This necessary ordering overrides the template's generic suggestion
that every story can be implemented in parallel.

### Parallel execution examples

| Ready checkpoint | Independent authoring opportunities |
| --- | --- |
| T001-T002 complete | T003 test-fixture profiles; T004 supported-interface/candidate work, if concrete evidence becomes available |
| T011 complete | T012 config tests; T013 pure TLS tests; T014 deployed integration tests; T015 logging tests |
| T023 complete | T024 registry tests and T025 network identity cases |
| T030 complete | T031 reload unit tests, T032 alarm tests, T033 real rotation cases |
| T031-T032 and T034 complete | T035 service monitoring and T037 pure expiry evaluation |
| T041 complete | T042 threat-model/ADR, T043 feature docs, T044 interop runbook |

Do not overlap T003/T006-T008/T014/T025/T033/T040 suite writes or port 5658
network runs; T013/T031 also share a unit-test file. Each marked batch is
safe only after its prerequisites, not at generation time.

## Requirement and Contract Coverage

| Intent | Owning tasks |
| --- | --- |
| FR-001 / SC-003: per-peer TLS, plaintext preservation | T012, T014, T016, T018-T019, T023 |
| FR-002: TLS-before-CER/CEA, 5658, no fallback | T006, T012, T014, T018-T019 |
| FR-003 / SC-002: mutual trust/validity rejection | T003, T006, T013-T014, T017-T018, T022 |
| FR-004: exact DNS SAN, no CN/wildcard | T007, T013, T017-T018, T024-T030 |
| FR-005 / SC-001: certificate/configured/CER-or-CEA binding | T007, T020, T022, T024-T030 |
| FR-006: TLS 1.3 default, explicit secure TLS 1.2 | T003, T006, T010, T012, T014, T016, T018, T044-T045 |
| FR-007 / SC-004: atomic automatic rotation | T008-T010, T031, T033-T036, T039-T041 |
| FR-008 / SC-005: active-certificate expiry | T032, T037-T038, T041 |
| FR-009 / SC-007: private, bounded contextual TLS events | T015, T020-T021, T028, T039, T042 |
| FR-010: preserved lifecycle/relay | T006-T008, T014, T022-T023, T025, T030, T033, T040 |
| FR-011 / SC-006: independent interop | T044-T045, T048 |
| FR-012 / SC-008: real groups, secure classical fallback | T007, T014-T015, T018, T021, T044-T045 |
| FR-013 / SC-009: local exact SAN validation | T013, T017, T022, T031, T033-T034 |
| FR-014 / SC-009: Windows explicit TLS entry rejection | T012, T016, T023, T041 |
| US1/AC1-AC4 | T006-T007, T012-T023, T044-T045 |
| US2/AC1-AC3 | T007, T024-T030 |
| US3/AC1-AC3 | T008, T031-T041 |
| `contracts/tls-configuration.md` | T004-T011, T012-T023, T024-T030 |
| `contracts/certificate-reload.md` | T008, T010, T031, T033-T041 |
| `contracts/events-and-alarms.md` | T007, T010, T015, T020-T021, T028, T032, T037-T039 |
| Approved-upgrade constraint / Constitution XIV/XIX | T004-T005, T009, T042, T047-T048 |

Model field constraints are quoted directly in T016-T017/T020/T037.
Credential invariants, lifetime/storage and rejection constraints are quoted
in T017/T020/T026/T034. No application session persistence, remote management,
CRL/OCSP, runtime peer changes, new config manager or custom Diameter protocol
implementation is introduced.

## Legacy Task Reference Map

Only current tasks above are executable checkboxes. References in dated
pre-regeneration spike/convergence evidence use the former 61-task inventory.
The map preserves their meaning without retaining duplicate work items or
transferring unverified completion to regenerated tasks.

| Legacy tasks | Current owning tasks |
| --- | --- |
| T001-T002 | T001-T002, unchanged and verified |
| T003 | T003, T006 |
| T004 | T007 |
| T005 | T008 |
| T006 | T009 |
| T007 | T010 |
| T008 | T011 |
| T009-T020 | T012-T023, respectively |
| T021-T027 | T024-T030, respectively |
| T028-T038 | T031-T041, respectively |
| T039-T045 | T042-T048, respectively |
| T046 / T054 | T011-T023 |
| T047 / T055 | T020, T022, T024-T030 |
| T048 / T056 | T004-T009 |
| T049 / T057 | T010 |
| T050 / T058 | T015, T021, T028, T039 |
| T051 / T059 | T008, T031-T041 |
| T052 / T060 | T044-T045 |
| T053 / T061 | T023, T030, T041-T043, T046-T048 |

T004-T005 make the accepted supported-integration/platform-review path
explicit; T003 covers newly requested suite-start/profile fixture changes.
No current T048 reference should be confused with the legacy T048 unblock
aggregate. F9 task IDs also do not alter the separate F1 T051 waiver.

## Implementation Strategy

1. Preserve verified setup. Complete safe test-only fixture task T003 without
   describing it as a supported integration or enabling production TLS.
2. Resolve T004's concrete supported interface and T005's exact-build approval.
   No newer released candidate is currently evidenced; no unsupported hook,
   implicit upgrade or repeated negative characterization bypasses this.
3. Pass T006-T009, reconcile the fixed contracts in T010 and pass T011.
   Then implement US1 tests-first and validate its independent scenario.
4. Complete US2 before describing the transport/identity MVP as usable.
   US1 alone is not a secure deployable slice.
5. Add US3 with retained inbound sessions, bounded outbound rotation and expiry
   alarms, rerunning previous story regressions.
6. Require independent hybrid/classical and TLS 1.2 interop, full approved-pin
   acceptance and evidence reconciliation before declaring F9 accepted.

No task in this generation approves a platform change, completes the failed
public-API gate or changes production behavior.
