# Tasks: Topology Hiding

**Input**: Design documents from `specs/014-topology-hiding/`

**Prerequisites**: `plan.md`, `spec.md`; `research.md`, `data-model.md`,
`contracts/s6a-topology-hiding.md`, and `quickstart.md`.

**Tests**: Tests are required by the specification: focused EUnit coverage and
synthetic-loopback Common Test flows, including an automated leak assertion
over every forwarded message.

**Organization**: Tasks are ordered by dependency and grouped by the four user
stories in `spec.md`. Test tasks precede their implementation tasks.

## Phase 1: Setup

**Purpose**: Provide reusable synthetic-only fixtures for F14 tests.

- [ ] T001 [P] Create test-only partner, internal-host, key-file, and message fixture helpers in `test/diameter/opendsc_topology_hiding_fixtures.erl`; generate ephemeral test keys and never load production key files.

---

## Phase 2: Foundational

**Purpose**: Establish configuration, durable state, bootstrap key loading, and
event boundaries required by every user story.

- [ ] T002 [P] Add F14 schema validation tests in `test/config/opendsc_config_schema_tests.erl` for schema version 5, per-partner/application/direction policy, realm validation, retention, and alarm threshold constraints.
- [ ] T003 Extend `src/config/opendsc_config_schema.erl` and its fixtures to validate schema version 5 and publish policy atomically; enforce retention in the finite range `1–3650 days`, strictly longer than the enabled partner's declared maximum host-name retention, and alarm values `1 <= clear < raise` with a positive finite window.
- [ ] T004 [P] Add pseudonym-namespace persistence tests in `test/diameter/opendsc_state_store_tests.erl`; verify restart durability and prove F13 duplicate entries remain volatile.
- [ ] T005 Extend `src/state/opendsc_state_store.erl` and add `src/state/opendsc_pseudonym_store.erl` for the durable mapping namespace without changing volatile F13 storage behavior.
- [ ] T006 [P] Add key-ring bootstrap validation tests in `test/diameter/opendsc_pseudonym_keys_tests.erl` for missing files, duplicate/invalid key IDs, incorrect key length, and unsafe permissions.
- [ ] T007 Add bootstrap-referenced key-ring loading and validation in `src/diameter/opendsc_pseudonym_keys.erl` and `config/sys.config`; require exactly 32 key bytes, key files restricted to mode `0600`, parent directories restricted to `0700`, and fail visibly on unavailable or invalid material.
- [ ] T008 [P] Add F14 event schema assertions in `test/logging/opendsc_events_tests.erl` for required event names and forbidden key/payload fields.
- [ ] T009 Define allowlisted `identity_hidden`, `pseudonym_resolved`, `pseudonym_unresolvable`, and `key_rotated` events in `src/logging/opendsc_log_events.erl`; include only approved partner, application, AVP-category, internal-host/pseudonym, key-ID, and bounded-reason fields.

**Checkpoint**: Configuration, storage, key loading, and event boundaries
are ready for story implementation. No user-story work begins before this
phase passes its focused tests.

---

## Phase 3: User Story 1 - Hide internal host identities (Priority: P1)

**Goal**: Hide all covered internal host identities and selected URI hosts
before a partner-visible message is sent.

**Independent Test**: Synthetic attach, Update-Location, and Cancel-Location
flows reach the partner with no configured internal host name in any
forwarded AVP; realm AVPs and non-host Session-Id/URI components are unchanged.

### Tests for User Story 1

- [ ] T010 [P] [US1] Add EUnit tests in `test/diameter/opendsc_pseudonym_tests.erl` for deterministic, reversible, partner-scoped output; require a 26-character lowercase unpadded Base32 token in one DNS label and validate each label and complete identity against DNS and DiameterIdentity limits.
- [ ] T011 [P] [US1] Add synthetic-loopback leak tests in `test/diameter/opendsc_topology_hiding_SUITE.erl` for attach, Update-Location, and Cancel-Location; recursively scan every forwarded AVP and grouped value for internal-host fixtures and assert unchanged realm AVPs and non-host Session-Id/URI components.

### Implementation for User Story 1

- [ ] T012 [US1] Implement partner-scoped HMAC-SHA-256 pseudonym generation and mapping creation in `src/diameter/opendsc_pseudonym.erl`; use the first 16 HMAC bytes, persist mappings before sending, preserve exact original host bytes, and fail visibly on token collision.
- [ ] T013 [US1] Implement the egress AVP matrix in `src/diameter/opendsc_topology_hiding.erl` for Origin-Host, Route-Record, Proxy-Host, Error-Reporting-Host, Session-Id host prefix, Redirect-Host URI host, Failed-AVP leaves, and all listed S6a/S6d host AVPs; preserve realms and unrelated data.
- [ ] T014 [US1] Integrate egress transformation in `src/diameter/opendsc_diameter_cb.erl` after protocol-owned Route-Record construction and immediately before peer send; transform a fresh original message for each partner attempt and validate the full result before sending.
- [ ] T015 [US1] Run the User Story 1 EUnit and Common Test cases in `test/diameter/opendsc_pseudonym_tests.erl` and `test/diameter/opendsc_topology_hiding_SUITE.erl`; confirm zero fixture-host leaks across every forwarded message.

**Checkpoint**: User Story 1 is independently testable; no internal host
identity covered by enabled egress rules is exposed to the partner.

---

## Phase 4: User Story 2 - Route requests addressed to pseudonyms (Priority: P1)

**Goal**: Restore valid partner pseudonyms before routing or local delivery,
including after restart, and fail closed for unresolvable values.

**Independent Test**: A server-initiated Cancel-Location addressed to an
issued pseudonym reaches the correct internal MME after restart; unknown or
expired pseudonyms do not reach any internal target.

**Dependencies**: User Story 1 provides the pseudonym format and persisted
mapping creation used by ingress resolution.

### Tests for User Story 2

- [ ] T016 [P] [US2] Add resolution EUnit cases in `test/diameter/opendsc_pseudonym_tests.erl` for valid reverse lookup, exact-byte restoration, wrong partner/realm, unknown key, absent or expired map, malformed token, and failed HMAC verification.
- [ ] T017 [P] [US2] Add Common Test cases in `test/diameter/opendsc_topology_hiding_SUITE.erl` for HSS-originated Cancel-Location and Insert-Subscriber-Data, own Route-Record loop detection, unknown pseudonym rejection, and correlated/uncorrelated answer failure behavior.

### Implementation for User Story 2

- [ ] T018 [US2] Implement reverse mapping lookup and HMAC verification in `src/diameter/opendsc_pseudonym.erl`; restore an identity only after partner scope, expected realm, key ID, unexpired mapping, and token verification all match.
- [ ] T019 [US2] Integrate ingress restoration in `src/diameter/opendsc_topology_hiding.erl` and `src/diameter/opendsc_diameter_cb.erl` before Destination-Host routing, backend selection, local delivery, and F6 loop detection; restore only recognized locally issued Route-Record entries.
- [ ] T020 [US2] Implement fail-closed handling in `src/diameter/opendsc_diameter_cb.erl`: answer an unresolvable request with `DIAMETER_UNABLE_TO_DELIVER` (3002) when valid, discard an unresolvable answer, and return 3002 to a correlated requester when a valid answer can be formed.
- [ ] T021 [US2] Run the User Story 2 tests in `test/diameter/opendsc_pseudonym_tests.erl` and `test/diameter/opendsc_topology_hiding_SUITE.erl`; prove no unverified destination is routed and restart-persisted mappings resolve.

**Checkpoint**: Valid pseudonyms route to the intended internal host;
unresolvable identities are neither forwarded nor delivered.

---

## Phase 5: User Story 3 - Operate pseudonym keys safely (Priority: P1)

**Goal**: Rotate keys and recover mappings and keys together without losing
resolution for partner-retained identities.

**Independent Test**: After key rotation, restart, and protected backup/restore,
old retained pseudonyms and newly issued pseudonyms resolve to their correct
hosts; loss of all copies of a required key is reported as unresolvable.

**Dependencies**: User Stories 1 and 2 provide persisted mappings and inbound
resolution to exercise through restart and rotation.

### Tests for User Story 3

- [ ] T022 [P] [US3] Add key-generation, rotation, retention, and missing-key EUnit cases in `test/diameter/opendsc_pseudonym_keys_tests.erl`; verify old keys remain available while any unexpired mapping references them.
- [ ] T023 [P] [US3] Add backup/restore Common Test cases in `test/lifecycle/opendsc_backup_SUITE.erl` for mappings and referenced key files together, including corrupt, missing, partial, permission-invalid, and failed-restore inputs.

### Implementation for User Story 3

- [ ] T024 [US3] Implement key generation, atomic active-key rotation, and old-key retention in `src/diameter/opendsc_pseudonym_keys.erl`; keep existing mappings stable and retain each old key until all its mappings expire and the configured retention period is satisfied.
- [ ] T025 [US3] Integrate pseudonym mappings and referenced key files with staged, validated, atomic backup/restore in `src/lifecycle/opendsc_backup.erl`; protect the archive, reject partial publication, and do not persist F13 duplicate state.
- [ ] T026 [US3] Run the User Story 3 tests in `test/diameter/opendsc_pseudonym_keys_tests.erl` and `test/lifecycle/opendsc_backup_SUITE.erl`; confirm pre-rotation and post-rotation pseudonyms resolve after restart and restore.

**Checkpoint**: Key rotation and recovery preserve resolution within configured
retention; unrecoverable key loss is visible and fail-closed.

---

## Phase 6: User Story 4 - Control hiding and diagnose failures (Priority: P2)

**Goal**: Keep partner/application/direction policy isolated and provide
payload-safe events and a partner-level resolution-failure alarm.

**Independent Test**: One partner can have hiding disabled while another is
enabled; required events and the major alarm raise/clear at configured
thresholds with no key bytes or application payload in logs.

**Dependencies**: User Story 2 supplies unresolvable failures and the policy
paths exercised by this story.

### Tests for User Story 4

- [ ] T027 [P] [US4] Add alarm threshold and recovery EUnit cases in `test/alarms/core/opendsc_pseudonym_health_tests.erl`; assert the default raise at 5 failures, clear below 2, and 60-second window, plus configured threshold behavior.
- [ ] T028 [P] [US4] Add Common Test cases in `test/diameter/opendsc_topology_hiding_SUITE.erl` for partner isolation, required event payload fields, alarm transitions, and absence of key bytes or application payloads in logs.

### Implementation for User Story 4

- [ ] T029 [US4] Implement per-partner rolling resolution-failure tracking in `src/alarms/opendsc_pseudonym_health.erl` and register the major alarm in `src/alarms/opendsc_alarm_defs.erl`; clear only below the configured clear threshold within the configured observation window.
- [ ] T030 [US4] Emit the F14 allowlisted events from `src/diameter/opendsc_topology_hiding.erl`, `src/diameter/opendsc_pseudonym.erl`, and `src/diameter/opendsc_pseudonym_keys.erl`; feed unresolvable outcomes to the alarm manager without logging keys or message payloads.
- [ ] T031 [US4] Run the User Story 4 tests in `test/alarms/core/opendsc_pseudonym_health_tests.erl` and `test/diameter/opendsc_topology_hiding_SUITE.erl`; assert partner isolation and exact alarm/event behavior.

**Checkpoint**: Operators can distinguish hiding, resolution, key rotation,
and resolution failure without exposing secrets or application payload.

---

## Phase 7: Polish & Cross-Cutting Concerns

**Purpose**: Complete standards evidence, operator documentation, generated
catalogues, project status, and acceptance gates.

- [ ] T032 Verify the complete S6a/S6d AVP matrix against the production dictionary and TS 29.272/29.336/23.003, record the exact numbered GSMA IR.88 topology-hiding/path-validation locator, and update `specs/014-topology-hiding/research.md`, `specs/014-topology-hiding/contracts/s6a-topology-hiding.md`, and `docs/increments/F14.md`.
- [ ] T033 Document schema-5 configuration, key generation, restrictive file permissions, rotation, retention, backup/restore, and key-loss behavior in `docs/configuration.md`, `docs/operations/lifecycle.md`, and `docs/security/threat-model.md`.
- [ ] T034 Add `-moduledoc` and `-doc` coverage, including `## Configuration` sections where applicable, to new public modules in `src/diameter/opendsc_pseudonym.erl`, `src/diameter/opendsc_topology_hiding.erl`, `src/diameter/opendsc_pseudonym_keys.erl`, `src/alarms/opendsc_pseudonym_health.erl`, and `src/state/opendsc_pseudonym_store.erl`; verify with xref and strict ExDoc.
- [ ] T035 Regenerate and check the log-event and alarm catalogues from their definitions with `scripts/gen_catalogues.escript`; keep `docs/operations/log-events.md` and `docs/operations/alarms.md` generated and do not hand-edit them.
- [ ] T036 Update F14 status and implementation evidence in `docs/increments/F14.md`, `docs/project-plan.md`, `README.md`, and `CHANGELOG.md`; preserve validated README coverage/status wording and run `scripts/check_readme.escript --check`.
- [ ] T037 Execute the F14 scenarios in `specs/014-topology-hiding/quickstart.md`, capture only synthetic loopback traffic for the Wireshark check, and run the ordered acceptance sequence in `docs/development/testing.md`, including format, compile, xref, Dialyzer, EUnit, Common Test, combined coverage, dependency/catalogue checks, README validation, and strict ExDoc; record evidence in the PR and do not commit packet captures.

---

## Dependencies & Execution Order

### Phase dependencies

- **Setup (Phase 1)**: No dependencies.
- **Foundational (Phase 2)**: Depends on Setup; blocks all user stories.
- **User Story 1 (Phase 3)**: Depends on Foundational.
- **User Story 2 (Phase 4)**: Depends on User Story 1's pseudonym format and mapping creation.
- **User Story 3 (Phase 5)**: Depends on User Stories 1 and 2 so rotation and recovery exercise real issued pseudonyms and ingress resolution.
- **User Story 4 (Phase 6)**: Depends on User Story 2's unresolvable-pseudonym path; independent of User Story 3.
- **Polish (Phase 7)**: Depends on all four user stories.

### User story dependencies

- **US1 (P1)**: Can start after Foundational; no dependency on another story.
- **US2 (P1)**: Depends on US1 mapping creation and pseudonym format.
- **US3 (P1)**: Depends on US1 and US2 mapping/restore flows.
- **US4 (P2)**: Depends on US2 failure handling; does not depend on key rotation.

### Parallel opportunities

- Setup task T001 can run alongside the independent foundational test tasks
  T002, T004, T006, and T008.
- After their tests pass, foundational implementations T003, T005, T007, and
  T009 can proceed in parallel because they touch separate configuration,
  storage, key-loading, and logging files.
- US1 tests T010 and T011 can be authored in parallel; US2 tests T016 and T017,
  US3 tests T022 and T023, and US4 tests T027 and T028 can likewise proceed
  concurrently within their phase.
- The four user stories are not all parallelizable: US2 requires US1 mapping
  creation; US3 requires the real ingress resolution path; US4 requires
  unresolvable-pseudonym handling.

## Implementation Strategy

### MVP First (User Story 1)

1. Complete Setup and Foundational phases.
2. Complete US1 tests before implementing pseudonym generation and egress
   transformation.
3. Validate attach, Update-Location, and Cancel-Location at the peer send
   boundary; require zero internal-host leaks.
4. Continue with US2 before treating the pseudonyms as operationally useful
   for partner-initiated requests.

### Incremental delivery

1. Deliver US1 for partner-visible egress hiding.
2. Add US2 for safe inbound resolution and unresolvable-identity handling.
3. Add US3 for key rotation and recoverable restart/backup behavior.
4. Add US4 for operator diagnostics and alarms.
5. Finish standards citations, generated docs, release status, and the full
   acceptance sequence.

## Notes

- Every task uses the required checkbox, sequential ID, optional `[P]`, story
  label only in user-story phases, and an exact repository path.
- Tests are required because the specification explicitly requires EUnit,
  Common Test, a leak assertion on every forwarded message, restart/rotation
  coverage, and backup/restore coverage.
- Keep keys and captures out of source control; use only synthetic identities
  and ephemeral test keys.
