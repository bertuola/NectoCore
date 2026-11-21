# Tasks: EPS AAA Interfaces

**Input**: [spec.md](./spec.md), [plan.md](./plan.md),
[research.md](./research.md), [data-model.md](./data-model.md),
[contracts/f24-diameter.md](./contracts/f24-diameter.md), and
[quickstart.md](./quickstart.md).

**Feature**: F24 - SWx, S6b, SWm and SWd.

**Tests**: Tests are required. Synthetic HSS, AAA server, AAA proxy, PGW,
ePDG and middleware backend peers exercise positive, negative and privacy
paths through relay, proxy and middleware roles.

**Organization**: Shared standards and dictionary gates precede the four P1
user-story phases, followed by documentation and fast-tier validation.

## Phase 1: Setup

- [ ] T001 Complete the TS 29.273 V19.2.0 traceability matrix in `specs/024-eps-aaa-interfaces/research.md` for SWx MAR/MAA 303, SWm DER/DEA 268 and S6b AAR/AAA 265, including conditional AVPs, M/V flags, result handling and SWd border rules.
- [ ] T002 [P] Inventory pinned OTP bundled dictionaries and repository dictionaries in `specs/024-eps-aaa-interfaces/research.md`, selecting reviewed base, RFC 4072 EAP/NAS, RFC 4005, RFC 7155 and TS 29.273 shared AVPs with exact code, Vendor-Id, type and flags.
- [ ] T003 [P] Update `rebar.config` to register SWx, SWm and S6b generated dictionaries, generation pre-hooks and generated-module coverage exclusions, with no overlap in test source directories.

## Phase 2: Foundational

**Purpose**: Establish standards-reviewed dictionaries, shared validation,
synthetic peers and authentication-material privacy before story work.

**CRITICAL**: No user-story implementation begins until this phase passes.

- [ ] T004 Add `dia/ts29273_swx_r19.dia` with SWx Application-Id `16777265`, MAR/MAA command `303`, required Vendor-Specific-Application-Id and only reviewed 3GPP/shared AVPs.
- [ ] T005 Add `dia/ts29273_swm_r19.dia` with SWm Application-Id `16777264`, DER/DEA command `268`, and explicit allowlisted inheritance from base, RFC 4072 EAP and RFC 4005 NAS definitions.
- [ ] T006 Add `dia/ts29273_s6b_r19.dia` with S6b Application-Id `16777272`, AAR/AAA command `265`, and only reviewed shared RFC 7155/NAS and TS 29.273 AVPs.
- [ ] T007 Add `scripts/gen_f24_escripts.escript` to generate and load all F24 dictionaries and fail clearly on missing, duplicate or incompatible inherited AVP metadata.
- [ ] T008 [P] Add failing SWx, SWm and S6b dictionary round-trip tests in `test/diameter/opendsc_f24_dictionary_tests.erl` for IDs, commands, Vendor-Id `10415`, inherited metadata, grouped AVPs and Vendor-Specific-Application-Id handling.
- [ ] T009 [P] Add synthetic OTP HSS and 3GPP AAA server peer fixtures in `test/diameter/opendsc_f24_peer.erl` with distinctive vector, EAP, subscriber and location markers.
- [ ] T010 [P] Add synthetic OTP PGW, ePDG and 3GPP AAA proxy peer fixtures in `test/diameter/opendsc_f24_swd_peer.erl`, including the existing-proxy topology and direct peer counters.
- [ ] T011 [P] Add failing privacy inventory tests in `test/observability/opendsc_f24_capture_redactor_tests.erl` for `EAP-Payload`, `EAP-Reissued-Payload`, `EAP-Master-Session-Key`, `EAP-Key-Name`, SWx vectors and nested unknown/grouped content.
- [ ] T012 Implement `src/capture/opendsc_capture_redactor.erl` classification for `authentication_material`, preserving existing subscriber-identifier masking and fail-closed unknown-content behavior.
- [ ] T013 Implement and document `src/diameter/opendsc_f24_validation.erl` for reviewed SWx, S6b and SWm request/answer grammars, conditional AVPs and base versus experimental-result failures.
- [ ] T014 Add failing fixed-destination and SWd border routing tests in `test/routing/opendsc_f24_routing_tests.erl` asserting zero delivery to unlisted or forbidden peers.
- [ ] T015 Document public F24 validation and routing module APIs with `-moduledoc`/`-doc` attributes and add no F24-specific event or alarm outside the existing allowlist.

**Checkpoint**: Standards-reviewed dictionaries, peer fixtures, validation,
privacy classification and forbidden-target assertions are ready.

## Phase 3: User Story 1 - Exchange authentication vectors (Priority: P1) 🎯 MVP

**Goal**: Carry authorized SWx MAR/MAA exchanges between AAA and HSS peers
and through middleware backends without exposing authentication vectors.

**Independent Test**: Synthetic AAA and HSS peers complete a MAR/MAA exchange
and the answer reaches the requester with requested/delivered vector counts;
backend originations and privacy failure paths are visible.

### Tests first

- [ ] T016 [P] [US1] Add failing SWx relay/proxy loopback cases in `test/diameter/opendsc_f24_swx_SUITE.erl` for MAR/MAA 303, application ID `16777265`, Vendor-Specific-Application-Id, vector counts and zero-vector answers.
- [ ] T017 [P] [US1] Add SWx negative and privacy cases in `test/diameter/opendsc_f24_swx_SUITE.erl` for unauthorized targets, base and experimental errors, missing vectors and unmasked-capture authentication-material markers.
- [ ] T018 [P] [US1] Add failing middleware SWx originations in `test/diameter/opendsc_f24_backend_SUITE.erl` for valid backend answers, timeouts, invalid answers and unavailable bindings.

### Implementation

- [ ] T019 [US1] Register SWx application and relay/proxy capabilities in `src/diameter/opendsc_service.erl` and existing F10 application mappings in `src/config/opendsc_config_schema.erl`.
- [ ] T020 [US1] Dispatch SWx MAR/MAA through `src/diameter/opendsc_diameter_cb.erl` and `src/diameter/opendsc_f24_validation.erl`, preserving requested/delivered vector counts and distinct result types.
- [ ] T021 [US1] Integrate authorized middleware SWx answering and originations through `src/diameter/opendsc_backend_dispatch.erl` and the existing F13 correlation/deadline model.

**Checkpoint**: US1 is independently functional when the synthetic HSS and
AAA peers exchange vectors and all forbidden or privacy-negative cases deliver
zero forbidden messages.

## Phase 4: User Story 2 - Register a PDN gateway (Priority: P1)

**Goal**: Carry S6b PMIPv6/GTPv2 authorization through direct and protected
roaming paths and preserve valid answers or return visible failures.

**Independent Test**: Synthetic PGW, AAA proxy/server and HSS complete PMIPv6
and GTPv2 AAR/AAA flows, including ordered redirects and protected SWd routes.

### Tests first

- [ ] T022 [P] [US2] Add failing S6b relay/proxy loopback cases in `test/diameter/opendsc_f24_s6b_SUITE.erl` for AAR/AAA 265, application ID `16777272`, PMIPv6/GTPv2 modes, APN and visited-network identity.
- [ ] T023 [P] [US2] Add S6b negative cases in `test/diameter/opendsc_f24_s6b_SUITE.erl` for authorization rejection, ordered redirect targets, QoS preconditions, malformed profiles and forbidden targets.
- [ ] T024 [P] [US2] Add protected SWd PGW/AAA-proxy/AAA-server cases in `test/diameter/opendsc_f24_swd_SUITE.erl`, verifying zero unprotected forwarding and role-level route unavailability.

### Implementation

- [ ] T025 [US2] Dispatch and correlate S6b AAR/AAA in `src/diameter/opendsc_diameter_cb.erl` and `src/diameter/opendsc_f24_validation.erl`, preserving authorization mode, APN, session timeout and conditional profiles.
- [ ] T026 [US2] Implement reviewed ordered S6b redirect selection in `src/routing/opendsc_routing.erl`, selecting only authorized listed targets and exposing no generic fallback.
- [ ] T027 [US2] Apply protected-SWd route rejection and bounded payload-free events in `src/routing/opendsc_routing.erl` and `src/logging/opendsc_log_events.erl`, reusing existing screening/routing events where applicable.

**Checkpoint**: US2 is independently functional when PMIPv6/GTPv2 positive
flows correlate and every unauthorized, redirect or SWd failure has zero
forbidden delivery.

## Phase 5: User Story 3 - Relay a multi-round EAP exchange (Priority: P1)

**Goal**: Carry at least two SWm EAP rounds, redirects and roaming across
direct and protected paths without claiming server affinity or endpoint recovery.

**Independent Test**: Synthetic ePDG and AAA peers complete scripted DER/DEA
rounds and return correlated answers with original EAP markers, State and
master-session key.

### Tests first

- [ ] T028 [P] [US3] Add failing SWm DER/DEA loopback cases in `test/diameter/opendsc_f24_swm_SUITE.erl` for command `268`, application ID `16777264`, AUTHORIZE_AUTHENTICATE, EAP payload, State and master-session key.
- [ ] T029 [P] [US3] Add SWm retry, T-flag, duplicate and destination-preservation cases in `test/diameter/opendsc_f24_swm_SUITE.erl`, including error answers versus unanswered connection failures.
- [ ] T030 [P] [US3] Add SWm roaming, reissued-payload and AAA-Failure-Indication cases in `test/diameter/opendsc_f24_swm_SUITE.erl`, preserving endpoint-owned recovery boundaries.
- [ ] T031 [P] [US3] Add bounded redirect-cache and capacity cases in `test/routing/opendsc_f24_redirect_cache_tests.erl` for live entries, reservations, capacity limit `1..1000000`, expiry and host unreachability.

### Implementation

- [ ] T032 [US3] Dispatch and correlate SWm DER/DEA in `src/diameter/opendsc_diameter_cb.erl` and `src/diameter/opendsc_f24_validation.erl` without creating general EAP server affinity.
- [ ] T033 [US3] Correct selected-application retry T-flag behavior in `src/diameter/opendsc_diameter_cb.erl`, preserving incoming T and setting T only for unanswered connection-failure retries.
- [ ] T034 [US3] Implement versioned bounded SWm session-keyed redirect state in `src/routing/opendsc_f24_redirect_cache.erl`, with live-entry/reservation counting and `code_change/3`.
- [ ] T035 [US3] Integrate pre-send reservation, atomic conversion/release and `diameter.routing.rejected` reason `redirect_cache_full` in `src/routing/opendsc_routing.erl` and `src/routing/opendsc_f24_redirect_cache.erl`.
- [ ] T036 [US3] Preserve SWm State, EAP-Reissued-Payload, AAA-Failure-Indication and explicit Destination-Host in `src/diameter/opendsc_diameter_cb.erl` without endpoint session takeover.

**Checkpoint**: US3 is independently functional when at least two EAP rounds
correlate, no unlisted redirect host receives traffic and redirect capacity
fails visibly before send.

## Phase 6: User Story 4 - Protect the roaming border (Priority: P1)

**Goal**: Reject incompatible or unprotected SWd paths and protect identities,
infrastructure addresses and diagnostics across the AAA border.

**Independent Test**: Synthetic roaming exchanges exercise relay, proxy and
middleware policies, unsafe identities, infrastructure addresses and
fail-closed capture behavior.

### Tests first

- [ ] T037 [P] [US4] Add protected-SWd relay/proxy/middleware loopback cases in `test/diameter/opendsc_f24_swd_SUITE.erl` for route-level unavailability and zero unprotected delivery.
- [ ] T038 [P] [US4] Add Session-Id, newly appended Route-Record and infrastructure-address rejection cases in `test/routing/opendsc_f24_swd_policy_tests.erl`, including nested APN/trace/agent data.
- [ ] T039 [P] [US4] Add real persisted-capture and diagnostic cases in `test/observability/opendsc_f24_privacy_SUITE.erl` for vectors, EAP payloads, keys, reissued payload and subscriber identifiers in both capture modes.

### Implementation

- [ ] T040 [US4] Integrate F14 hiding evidence and F12 screening policy in `src/routing/opendsc_f24_swd_policy.erl`, keeping the whole protected route unavailable until compatibility is established.
- [ ] T041 [US4] Implement F24 Session-Id, Route-Record and infrastructure-address rejection in `src/routing/opendsc_f24_swd_policy.erl` without rewriting or translating addresses.
- [ ] T042 [US4] Add `diameter.topology.rejected` and reuse existing bounded peer, realm, backend, screening and capture events in `src/logging/opendsc_log_events.erl` with no session, host, address or payload values.
- [ ] T043 [US4] Run real F17 capture suites and fail closed for unavailable or unclassifiable captures, traces or redaction evidence; do not substitute synthetic capture providers for acceptance.

**Checkpoint**: US4 is independently functional when every protected-border
failure produces no unprotected delivery and no authentication or subscriber
marker appears in cleared diagnostics or persisted captures.

## Phase 7: Polish and Cross-Cutting Delivery

- [ ] T044 [P] Update public F24 module documentation and `-moduledoc` Configuration sections in `src/diameter/`, `src/routing/` and `src/capture/` for every setting read.
- [ ] T045 [P] Update `docs/configuration.md` for F24 redirect-cache capacity only if a new existing-layer setting is accepted; do not add a speculative F24 setting.
- [ ] T046 [P] Update `docs/operations/log-events.md` and `docs/operations/alarms.md` only from allowlist/alarm definitions, with no payload values.
- [ ] T047 [P] Update `docs/threat-model.md`, `docs/increments/F24.md`, `specs/024-eps-aaa-interfaces/quickstart.md`, `README.md` and `CHANGELOG.md` only after implementation and standards evidence pass.
- [ ] T048 [P] Run F24 EUnit and CT suites plus existing F6/F12/F13/F14/F17 regressions on pinned OTP 29.1.2.
- [ ] T049 Run the supported Linux fast-tier sequence and record SWx, S6b, SWm and SWd evidence; do not mark F24 accepted while dependency gates remain open.

## Dependencies and Execution Order

### Phase Dependencies

- Setup and Foundational (Phases 1-2): dictionary and standards gates must pass before any user story.
- User Stories (Phases 3-6): depend on the Foundational phase and may proceed independently after it passes.
- Polish (Phase 7): depends on selected story evidence and fast-tier validation.

### User Story Dependencies

- US1: MVP; depends only on the foundational SWx/validation/privacy work.
- US2: depends on foundational S6b/SWd work; independent of US1.
- US3: depends on foundational SWm/privacy work; independent of US1/US2.
- US4: depends on F12, F14 and F17 evidence plus foundational SWd/privacy work.

### External Prerequisites

- F10 application/route configuration acceptance.
- F12 screening and authorization acceptance.
- F13 backend answer/origination and duplicate handling acceptance.
- F14 role-compatible topology-hiding evidence.
- F17 real capture and fail-closed redaction acceptance.
- Pinned TS 29.273/RFC/OTP dictionary verification.

## Parallel Opportunities

- T002-T003 and T008-T011 can run independently after dictionary/setup decisions.
- US1-US3 test and implementation phases can proceed in parallel after Phase 2.
- US4 remains gated on F12/F14/F17 evidence.
- Phase 7 documentation files can be updated in parallel after implementation evidence.

## Implementation Strategy

### MVP First

1. Complete Phases 1-2.
2. Implement and validate US1 SWx.
3. Stop and validate the SWx story independently.
4. Add US2 S6b/SWd, US3 SWm and US4 roaming/privacy evidence incrementally.

### Incremental Delivery

1. Complete standards, dictionaries and privacy foundation.
2. Deliver SWx authentication vectors.
3. Deliver S6b direct and roaming authorization.
4. Deliver SWm EAP and redirect-cache behavior.
5. Deliver protected-SWd policy and privacy acceptance.

## Format Validation

Every implementation task starts with `- [ ]`, has a sequential task ID,
uses `[P]` only for different-file parallelizable work and labels every
user-story task with `[US1]` through `[US4]`. Every protocol task includes
a test or verification task and all exact file paths are implementation
paths or verification artifacts.
