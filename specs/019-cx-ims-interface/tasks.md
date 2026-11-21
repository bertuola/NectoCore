# Tasks: Cx IMS Interface

**Input**: [spec.md](spec.md), [plan.md](plan.md), and [research.md](research.md).
The Full-lane data model, protocol contract and quickstart record the planned
boundaries; implementation and acceptance evidence remain open.

**Format**: `[P]` marks tasks that can run concurrently once their stated
prerequisites are complete and that do not edit the same files. `[USn]`
identifies the user story. Tests are required by the specification and
constitution: write the relevant failing test before the implementation.
Existing comparison-dictionary and capture tests are preliminary work, not
proof that F19 is complete. Use synthetic data only. Do not enable F19 for
real traffic or claim acceptance before all privacy and acceptance gates pass.

PropEr and generated malformed-input tests below are product tests, not new
CI gates. Keep their execution in the Build-phase nightly/report-only tier,
investigate their failures, and do not promote them to blocking checks.
For every task, new gen_server/gen_statem state and ETS records carry a
version. If an existing state or ETS-record shape changes, implement its
`code_change/3` conversion and focused conversion tests in the same change;
never store funs in ETS or `persistent_term`.

## Phase 1: Setup

- [X] T001 Check Linux, SCTP support, OTP 29.1.2 and rebar3 3.28.0, and record the actual F6/F10/F12/F13/F17 dependency and capture/trace availability in `specs/019-cx-ims-interface/research.md`; unavailable required facilities are blockers, not passes. Evidence: pinned toolchain and Linux verified; SCTP relay passed; F17 capture/S13 privacy CT passed 13 tests; Cx capture/trace EUnit passed 17 tests. F10/F12/F13/F17 acceptance and Cx-specific evidence remain open; direct kernel association inspection was denied.

## Phase 2: Foundational prerequisites

**Purpose**: Establish reviewed protocol and privacy boundaries, a compiled
dictionary, and reusable synthetic peers. Complete this phase before the
story phases; do not treat successful compilation as standards approval.

- [X] T002 Complete a clause-traceable matrix in `specs/019-cx-ims-interface/cx-avp-traceability.csv` for all 12 command grammars and reachable named grouped/inherited AVPs: source edition and clause, code, effective vendor, type, M/V flags, cardinality, enumerations, conditional rules and capture class; identify generic slots and deferred extensions explicitly rather than claiming they are exhaustively enumerated. Evidence: 332 source-compared paths, including generic slots and deferred extensions; the deferred Line-Identifier Cx M-bit rule remains explicitly unresolved. This matrix is not production dictionary approval.
- [X] T003 Resolve the supported-profile conditions against TS 29.229 V19.1.0, TS 29.228 V19.2.0 and referenced RFCs in `specs/019-cx-ims-interface/research.md`, including M-bit receiver behavior, nested overload and Digest inheritance, IPv6 prefix encoding, MAR/MAA scheme and count rules, SAR identity cardinality, PPR's four update choices, and the RTR/RTA source discrepancies; record unresolved conflicts without presenting project choices as official corrections. Evidence: source-linked decisions and unresolved Line-Identifier flag rule recorded; runtime and acceptance tests remain open.
- [X] T004 Define peer transit designation, immutable request configuration, message/answer envelopes, backend binding and privacy classifications in `specs/019-cx-ims-interface/data-model.md`, including Boolean default `false`, warm publication, version and upgrade implications, and no new subscriber/session state owner.
- [X] T005 Define role-specific protocol, routing, validation, F13 failure and F17 privacy contracts in `specs/019-cx-ims-interface/contracts/protocol-and-operations.md`, using FR-001–FR-016 and the selected outcome matrix in `specs/019-cx-ims-interface/research.md`; distinguish base and 3GPP result namespaces, generic E-bit answers, and deferred-extension forwarding.
- [X] T006 Define reproducible pinned-toolchain, Linux SCTP, synthetic-peer, backend, capture and trace checks in `specs/019-cx-ims-interface/quickstart.md`; update the post-design constitution and Build gates in `specs/019-cx-ims-interface/plan.md` without calling pending evidence accepted.
- [X] T007 Write failing decoded-wire and dictionary tests in `test/diameter/opendsc_cx_dictionary_tests.erl` for Application-Id 16777216, Vendor-Id 10415, all six command pairs, effective inherited AVP keys/flags/arities, nested Proxy-Info and overload groups, required RTR Destination-Host, one echoed RTA Session-Id, and error-answer grammar; include S6a/S13 regressions. Initial execution failed on the missing production dictionary, as expected.
- [X] T008 Review and implement the production Cx dictionary in `dia/ts29229_cx.dia` against T002–T003, including `indirect_inherits` and explicit inherited children where needed; preserve the documented RTR/RTA decisions and do not silently strip deferred extensions. Evidence: the full production and source-comparison dictionary profiles match, the 332-path matrix and 112 source-table references were cross-checked, known top-level and nested M-bit variants pass, and codec round trips preserve representative deferred top-level and grouped extensions. Deferred Line-Identifier M-bit provenance and real role-dependent forwarding remain explicitly open in the acceptance tasks; this is not F19 production acceptance.
- [X] T009 Extend the existing generation path in `scripts/gen_s6a_s13_r19.escript` and `rebar.config` to compile the reviewed Cx dictionary and its inherited modules deterministically for production, retain the separate comparison fixture as appropriate, and justify generated-module exclusions without changing S6a/S13 wire behavior. Register `test/cx_property` as a separate test-profile source directory, outside the fast-tier EUnit directories, for the report-only property and malformed-input tests. Evidence: production generation was deterministic across repeated runs; comparison profile, focused S6a/S13 regressions and separately selected report-only properties passed.
- [X] T010 Write failing Cx validation tests in `test/diameter/opendsc_cx_validation_tests.erl` for application versus E-bit answer grammars, result namespaces, NO_STATE_MAINTAINED, prohibited lifetime AVPs, known M-bit variants, wrong-context and unknown mandatory AVPs, malformed grouped AVPs, conditional counts and first-excess Failed-AVP; test the SAA/PPR primary charging-name requirement and assert payload-free errors. Add PropEr validation properties and generated malformed Cx request, application-answer and E-bit-answer inputs in `test/cx_property/opendsc_cx_validation_prop_tests.erl`, covering headers, lengths, nested groups, flags and cardinalities without exposing payloads. Initial tests failed before the validator existed; focused unit and separately selected report-only properties now pass.
- [X] T011 Implement documented Cx request/answer validation in `src/diameter/opendsc_cx_validation.erl` using T002–T005 and OTP decoding; enforce observable protocol rules without inferring HSS subscription state or changing global strict M-bit behavior. Evidence: codec grammar, application and generic-error result envelopes, all SAR identity cardinality cases and selected authentication, charging and error rules pass; packets without wire bytes are rejected. Payload-free errors carry occurrence paths to reconstruct original Failed-AVPs or minimum missing-AVP examples. Callback integration and role-specific wire acceptance remain in T016–T021.
- [X] T012 Create reusable OTP Diameter synthetic I-CSCF, S-CSCF and HSS peers in `test/diameter/opendsc_cx_peer.erl`, supporting SCTP, unique synthetic markers, controlled answers/failures and per-target counters; stop peers and restore fixtures after tests. Evidence: direct synthetic SCTP peer test exercised all six pairs, all three peer roles, failure/delay and malformed-answer controls, and separate counters; this is not OpenDSC relay acceptance.
- [X] T013 Run the new dictionary and validation tests and the existing S6a/S13 dictionary and validation regressions using `specs/019-cx-ims-interface/quickstart.md`; resolve failures before proceeding and retain the production dictionary review as a separate gate. Run and record the targeted `test/cx_property/opendsc_cx_validation_prop_tests.erl` results separately as report-only evidence. Evidence on pinned OTP 29.1.2: 116 focused Cx/S6a/S13 tests passed; the report-only property directory passed 4 tests separately. Real relay/proxy acceptance remains open.

## Phase 3: User Story 1 - Exchange CSCF-originated Cx requests (P1, MVP)

**Goal**: Exchange UAR/UAA, MAR/MAA, SAR/SAA and LIR/LIA through relay and
proxy under existing edge and F6 ownership.

**Independent test**: Synthetic CSCFs and HSS exchange each pair over SCTP
in both roles; the connected UAR, MAR, UAR, SAR registration example uses
one subscriber, and denied or malformed requests reach no forbidden HSS.

### Tests first

- [X] T014 [P] [US1] Write failing SCTP loopback scenarios in `test/diameter/opendsc_cx_SUITE.erl` for all four pairs in relay and proxy, correlated answers, permitted role changes, one connected UAR/MAR/UAR/SAR sequence, and zero forbidden-target deliveries for denied or malformed requests. Evidence: both roles and a live role transition pass; denied and malformed requests reach no HSS; the initial proxy setup and malformed-request tests failed before integration.
- [X] T015 [P] [US1] Write failing role and routing cases in `test/diameter/opendsc_cx_routing_tests.erl` for Cx proxy selection, F6 precedence and eligibility, recognized-realm miss 3002 versus unrecognized-realm miss 3003, bounded retry, and unchanged S6a/S13 outcomes. Add PropEr properties in `test/cx_property/opendsc_cx_routing_prop_tests.erl` generating routes and peer eligibility to verify precedence, bounded attempts and no forbidden next hop. Evidence: route misses and bounded retry additionally run over SCTP in `opendsc_cx_SUITE`; shared-Application-Id and S13 regressions retain non-Cx outcomes.
- [X] T016 [P] [US1] Write failing request/answer edge tests in `test/diameter/opendsc_cx_edge_tests.erl` for screening/protocol precedence, malformed correlated answer producing at most one base 5012 without retry or copied Failed-AVP, and ignored late or unmatched answers. Add PropEr screening properties in `test/cx_property/opendsc_cx_screening_prop_tests.erl` generating peer, realm, application and command policies and checking denial before delivery. Evidence: SCTP wire scenarios are in `opendsc_cx_SUITE` rather than a separate edge module; malformed correlated and late/unmatched answers, mandatory error before discard, no forbidden deliveries and screening properties pass.

### Implementation

- [X] T017 [US1] Register the reviewed Cx application mapping and capability in `src/config/opendsc_config_schema.erl` and `src/diameter/opendsc_service.erl`, and allow its proxy role in `src/routing/opendsc_roles.erl` without changing S6a/S13 or advertising a separate Dx capability. Evidence: the existing cold application-binding mechanism accepts the explicit Cx dictionary and installs and advertises one Cx application alongside unchanged S6a/S13; Cx remains absent by default until privacy acceptance. Focused bootstrap and service-binding tests pass.
- [X] T018 [US1] Integrate Cx request/answer validation, admission and screening in `src/diameter/opendsc_diameter_cb.erl` and `src/diameter/opendsc_screening.erl`, preserving OTP correlation and existing role-specific forwarding and error handling. Evidence: the 33-case `opendsc_cx_SUITE` passes relay/proxy exchanges, protocol-error precedence over screening, request and correlated-answer validation, late/unmatched/malformed answers, and zero forbidden-target deliveries; focused Cx validation/routing/capture EUnit passes 36 tests. Focused formatting passes.
- [X] T019 [US1] Implement the Cx-only recognized-realm route-miss mapping and retain F6 precedence and eligibility in `src/routing/opendsc_routing.erl` and `src/diameter/opendsc_diameter_cb.erl`; leave non-Cx route outcomes unchanged. Evidence: known and unknown realm misses, a bounded two-peer timeout retry, route properties and shared-Application-Id non-Cx behavior pass.
- [X] T020 [US1] Enforce Cx SCTP acceptance and Cx application-format session restrictions in `src/diameter/opendsc_service.erl` and `src/diameter/opendsc_cx_validation.erl` without changing other applications' transports or imposing application grammar on generic protocol-error answers. Evidence: callback request and attempt eligibility query the registry's observed transport; TCP ingress/egress are rejected while SCTP, non-Cx TCP, generic errors and application session validation pass.
- [X] T021 [US1] Run the US1 SCTP loopback and focused route/edge tests plus F6, S6a and S13 regressions listed in `specs/019-cx-ims-interface/quickstart.md`; verify transaction correlation and forbidden-target counters. Run the routing and screening properties in `test/cx_property/` separately and record their report-only results. Evidence on pinned OTP 29.1.2: 125 focused EUnit tests, 7 separately selected report-only properties, and 30 Cx/S13 SCTP Common Tests passed. T017, T018 and privacy acceptance remain open.

## Phase 4: User Story 2 - Route HSS-initiated Cx requests (P1)

**Goal**: Deliver RTR and PPR only to the named S-CSCF or an explicitly
designated, independently authorized intermediate, preserving Destination-Host.

**Independent test**: Synthetic HSS sends RTR/PPR over SCTP to a named
S-CSCF; a different S-CSCF and unclassified, unauthorized or retired
intermediates receive nothing, including across retry and failure cases.

### Tests first

- [X] T022 [P] [US2] Write failing RTR/PPR SCTP cases in `test/diameter/opendsc_cx_push_SUITE.erl` for both roles, correlated RTA/PPA with one matching Session-Id, authorized transit and unchanged Destination-Host; assert hostless 5005 and duplicate-host 5009 with the applicable Failed-AVP and zero deliveries to forbidden targets. Evidence: authorized transit initially failed in relay and proxy; all 10 push cases now pass, including unauthorized and revoked authorization, no onward-route candidate, missing/duplicate hosts and zero forbidden-target deliveries.
- [X] T023 [P] [US2] Write failing failover cases in `test/diameter/opendsc_cx_push_routing_tests.erl` for direct-host failure with no alternate yielding E-bit 3002, transport retransmission setting T, valid-error-triggered retry not newly setting T, incoming T preservation, first triggering error on exhaustion, and live reauthorization before each attempt. Extend `test/cx_property/opendsc_cx_routing_prop_tests.erl` with generated named-host, transit, authorization and failover combinations that never select a forbidden peer. Evidence: equivalent live SCTP coverage is in `opendsc_cx_push_SUITE` (18 passing cases); incoming T preservation is asserted across a valid-error retry. The expanded property combines host, transit, authorization and retry settings; all three property tests pass.
- [X] T024 [P] [US2] Write failing designation schema and revision tests in `test/config/opendsc_cx_transit_tests.erl` for absent Boolean default `false`, invalid types, peer revision changes, and designation never substituting for admission or authorization. If T025 changes a process-state or ETS-record shape, first add conversion tests in `test/peer/opendsc_cx_upgrade_tests.erl` for existing state and retained peer behavior through the registry API. Evidence: schema default/type tests, `cx_transit_change_retires_peer_revision_test`, registry snapshot coverage and unauthorized-transit SCTP coverage pass (99 focused EUnit tests across schema/snapshot/registry).
- Partial evidence: schema, revision and legacy conversion cases are covered in `opendsc_cx_transit_tests`, `opendsc_config_snapshot_tests`, `opendsc_config_manager_tests` and `opendsc_registry_tests`; transit admission and authorization cases remain open.

### Implementation

- [X] T025 [US2] Add the per-peer Cx transit Boolean to `src/config/opendsc_config_schema.erl` and propagate it through `src/opendsc_config.erl` and `src/peer/opendsc_registry.erl` as needed, preserving F10 warm publication, peer revision and old-document default behavior. Version any changed process state or ETS records and implement their `code_change/3` conversion in this same change. Evidence: absent `cx_transit` defaults false, explicit values are validated, the property changes peer revision, and the registry management snapshot exposes the designation. No gen_server state or ETS record shape changed.
- Partial evidence: optional designation parsing, management peer view, revision changes and legacy manager/registry conversion are implemented. Atomic warm publication and rollback acceptance are not yet verified.
- [X] T026 [US2] Filter each RTR/PPR attempt in `src/diameter/opendsc_diameter_cb.erl` and `src/routing/opendsc_routing.erl` to the named S-CSCF or a designated agent with configured onward route and current admission/authorization; preserve the destination and fail closed for absent or duplicate hosts. Evidence: SCTP push cases cover direct named destination, authorized transit, unauthorized transit, absent/duplicate host and no onward route; forbidden peers receive no requests.
- Partial evidence: realm-route transit candidates require the explicit designation and per-attempt live peer revision and F12 authorization; direct and transit SCTP cases pass. Default-route transit, retirement races, hosted requests and all retry cases are not yet accepted.
- [X] T027 [US2] Apply FR-004's Cx retry and T-bit rules in `src/diameter/opendsc_diameter_cb.erl`, preserving OTP transport ownership, bounded attempts, first-trigger error semantics, and RFC 6733 §5.5.4's 3002 when no alternate path exists. Evidence: SCTP retry cases verify transport retry sets T, valid-error retry leaves clear T clear and preserves incoming T, exhaustion preserves first triggering error behavior, and no alternate returns 3002.
- Partial evidence: SCTP cases verify that error-triggered retry preserves a clear or incoming T bit and timeout-triggered retry sets T; remaining push failover and exhaustion combinations are open.
- [X] T028 [US2] Run the US2 push, failover and schema tests plus existing F6/F10/F12 regressions using `specs/019-cx-ims-interface/quickstart.md`; inspect correlated error flags and Failed-AVP contents without exposing their values. Run and record the extended `test/cx_property/opendsc_cx_routing_prop_tests.erl` separately as report-only evidence. Evidence: Cx push SCTP (18 passed), Cx/F12 screening and routing property EUnit (14 passed), F6 routing CT (52 passed), F10 config CT (46 passed), and peer CT (81 passed, one platform-gated skip) pass. Push tests assert correlated error flags/results and no delivery to denied targets.

## Phase 5: User Story 3 - Answer Cx through a local HSS backend (P1)

**Goal**: Dispatch authorized Cx requests to a synthetic in-node HSS and
allow that backend to originate RTR/PPR through the same controlled path.

**Independent test**: A local backend answers each CSCF-originated pair
and originates RTR/PPR; invalid answers, crash, deadline, saturation and
duplicates produce the specified result without extra completion or delivery.

### Tests first

- [X] T029 [P] [US3] Write failing dispatch tests for valid correlated UAA/SAA/LIA/MAA, invalid or uncorrelated answers, base versus experimental results, crash, and named-host 3004 versus realm-only base 5012 for deadline and full in-flight store. Evidence: focused backend EUnit covers Cx answer rejection, correlation and result construction; the Cx SCTP suite covers all four pairs, invalid answer, crash, named/realm deadline mapping and saturated in-flight store. No backend-store state shape changed.
- [X] T030 [P] [US3] Write failing SCTP middleware cases for authorization before invocation, all four local answers, duplicate join/replay and single completion, late answers, safe failure events, and backend-originated RTR/RTA and PPR/PPA with forbidden-target counters. Evidence: the 31-case `opendsc_cx_SUITE` covers authorization-before-invocation, all four local answers, duplicate join/replay with one backend invocation, late backend results, payload-free failure events, and RTR/PPR push delivery only to the named S-CSCF. It also verifies unauthorized target, missing Destination-Host and missing PPR User-Data are rejected before peer delivery.
- [X] T031 [P] [US3] Write failing hosted request tests in `test/diameter/opendsc_cx_origin_tests.erl` for Cx request/answer validation, missing Destination-Host, named-target filtering, invalid backend-generated messages and non-Cx regression through `src/opendsc.erl`. Evidence: hosted-request cases run in `opendsc_cx_SUITE` over SCTP; they cover missing Destination-Host, missing PPR User-Data, unauthorized named target with zero delivery, and successful correlated RTR/PPR. Cx answer validation is exercised in backend EUnit/SCTP cases, and F13 regression is covered by `opendsc_backend_SUITE`.

### Implementation

- [X] T032 [US3] Create a separate synthetic backend in `test_apps/opendsc_test_cx_hss/src/opendsc_test_cx_hss.erl` and its OTP application files under `test_apps/opendsc_test_cx_hss/src/`, implementing `opendsc_backend` with deterministic synthetic answers, RTR/PPR origination and injected invalid/crash/deadline cases; do not add a production subscriber store. Version any new process state and ETS records. Evidence: test-only HSS app provides all four synthetic answers, public RTR/PPR request wrappers and injectable invalid/crash/delay outcomes; its counter state is versioned and upgrades legacy integer state.
- [X] T033 [US3] Integrate the test-only backend build in `scripts/build_test_cx_hss.sh` and `rebar.config` following the existing test HSS/EIR fixtures; keep it out of the production release. Evidence: test-profile pre-hook compiles the separate app; test build completed successfully and the app is not in the release application list.
- [X] T034 [US3] Extend `src/diameter/opendsc_backend_dispatch.erl` and `src/diameter/opendsc_backend_store.erl` as necessary to validate Cx results: invalid answers and backend crashes produce base 5012, while deadlines and saturation produce E-bit 3004 for a named local server or base 5012 for realm-only requests, when valid answers can be formed. Retain bounded duplicate ownership and never evict an in-flight entry. Version any changed process state or ETS records and implement their `code_change/3` conversion in this same change. Evidence: Cx answers are wire-encoded/decoded and validated; SCTP tests verify invalid/crash 5012 and named/realm 3004/5012 for both backend deadlines and store saturation. Duplicate-store ownership and state were unchanged.
- [X] T035 [US3] Extend the hosted request path in `src/opendsc.erl` and Cx integration in `src/diameter/opendsc_diameter_cb.erl` to validate backend-originated RTR/PPR and apply the same named-host/transit filtering, screening and once-only correlation as inbound requests. Evidence: the public request path validates Destination-Host and required RTR/PPR fields before encoding, then validates decoded Cx requests. SCTP integration confirms invalid fields and unauthorized named targets are rejected without S-CSCF delivery, while valid RTR/PPR receive correlated answers from the configured named S-CSCF.
- [X] T036 [US3] Run Cx backend and hosted-request tests plus existing F13 backend, duplicate and health regressions using `specs/019-cx-ims-interface/quickstart.md`; verify invalid answers never produce success and diagnostics contain no payload. Evidence: Cx middleware SCTP (31 cases), focused backend/Cx-validation EUnit (39 tests), F13 backend CT (29 cases), xref, format and `git diff --check` pass. The Cx cases assert invalid backend answers do not produce success and captured failure events omit subscriber identifiers.

## Phase 6: User Story 4 - Protect IMS data (P1)

**Goal**: Bind the reviewed Cx wire-key/path inventory to F17 and protect
identities, profiles and authentication material in both capture modes
and all node-managed diagnostics.

**Independent test**: Inspect actual persisted, decoded captures, logs,
trace exports and metric labels for synthetic markers in both modes;
authentication leaves are same-length zeroed and unsafe records fail closed.

### Tests first

- [X] T037 [P] [US4] Extend `test/observability/opendsc_cx_capture_tests.erl` with any missing reviewed production-dictionary paths, effective vendor collisions, nested authentication, restoration, Failed-AVP, deferred and unknown content, malformed lengths and padding; retain existing passing comparison-profile regressions. Add generated malformed capture and redaction inputs in `test/cx_property/opendsc_cx_capture_fuzz_tests.erl` for Cx requests, application answers, E-bit answers and nested AVPs in both modes; assert fail-closed persistence and no sensitive bytes. Evidence: capture classification tests cover named dictionary paths, vendor collisions, nested authentication, restoration, Failed-AVP, deferred/unknown values and padding; 128 generated redaction cases across request/application-answer/E-bit/nested AVP forms and both modes pass. `opendsc_capture_SUITE` verifies persisted malformed-length and unclassifiable records fail closed (11 CT cases pass).
- [ ] T038 [P] [US4] Write failing real F17 integration cases in `test/diameter/opendsc_cx_privacy_SUITE.erl` for SCTP Cx flows in masked and authorized audited time-limited subscriber-unmasked modes, persisted pcapng and decoded structure, actual exported traces, logs and bounded metrics, unchanged live wire traffic, expiry and fail-closed persistence.
Partial evidence: The dedicated suite exercises real SCTP Cx flows through F17 in both modes. The unmasked case verifies live MAA/SAA still contain synthetic auth/profile data, persisted decoded pcapng exposes only subscriber IDs, expires on schedule, and excludes auth/profile markers; exported spans, bounded metrics and logs also exclude sensitive markers. The management Router test now starts/stops the actual F17 provider and proves operator denial plus administrator audit admission. Both integration paths use test audit writers; the production durable audit owner is not exercised end-to-end with live Cx traffic, so T038 remains open.
- [X] T039 [P] [US4] Write failing diagnostic cases in `test/diameter/opendsc_cx_privacy_tests.erl` for synthetic identity, profile, authentication and copied Failed-AVP markers; extend `management/test/capture_resources_test.exs` as needed to verify denial or audit failure prevents an unmasking action. Evidence: Cx backend log tests assert synthetic subscriber/profile/authentication markers are absent, while the proxy test confirms the copied Failed-AVP marker is present only in the protocol answer and absent from captured logs. Cx redaction tests cover nested authentication and Failed-AVP bytes. Management capture resource tests pass all eight cases, including denial, audit-unavailable prevention of provider start, and live management-router calls to the actual F17 provider.

### Implementation

- [X] T040 [US4] Bind `src/capture/opendsc_capture_cx.erl` and `src/capture/opendsc_capture_redactor.erl` to T002's reviewed production wire identities and enclosing paths; recursively zero authentication leaves at original lengths, protect profile/restoration data, preserve safe subscriber exceptions and fail closed for unknown or unsafe values. Evidence: classification keys include effective vendor and dictionary-parent grammar; the shared redactor propagates profile/authentication masking through nested groups and Failed-AVP, preserves only the Cx subscriber exception in unmasked mode, zeroes unsafe padding, and returns errors for unknown/malformed paths. Focused Cx capture EUnit, generated mutations and persisted-capture CT pass.
- [X] T041 [US4] Integrate Cx-safe diagnostic and trace dimensions through `src/logging/opendsc_log_events.erl`, `src/observability/opendsc_trace.erl` and `src/capture/opendsc_capture.erl` as needed; reuse authorization, expiry and audit-before-action through `management/lib/opendsc_management/resources/captures.ex` rather than creating a second capture authority. Evidence: the live Cx SCTP capture case verifies privacy-safe exported spans and bounded metric labels; the Cx Failed-AVP diagnostic case confirms copied payload markers do not reach logs. Management capture resource tests pass all eight cases, including denial and unavailable-audit prevention of provider start, plus the live provider route.
- [X] T042 [US4] Run the Cx capture, privacy and actual F17 provider tests from `specs/019-cx-ims-interface/quickstart.md`; inspect saved bytes and exports in both modes and treat unavailable capture, collector, SCTP or decoder as a blocker. Run and record `test/cx_property/opendsc_cx_capture_fuzz_tests.erl` separately as report-only evidence. Evidence on pinned OTP 29.1.2: focused capture EUnit 30 passed; `opendsc_cx_privacy_SUITE` 2 passed; actual `opendsc_capture_SUITE` 11 passed; S13 privacy regression 3 passed; Cx capture property suite 1 passed separately as report-only. Live capture tests decode persisted packets and inspect trace exports, log bytes, metric labels, masking metadata and expiry in both modes. The durable management-to-provider audit integration remains open under T038.

## Phase 7: User Story 5 - Operate Cx safely (P2)

**Goal**: Apply and roll back Cx configuration atomically and reuse existing
bounded, payload-free events and alarms.

**Independent test**: Apply and roll back a valid configuration, reject an
invalid update without changing the generation, and inspect failure events
and alarm transitions for synthetic sensitive markers.

### Tests first

- [X] T043 [P] [US5] Write failing F10 configuration tests in `test/config/opendsc_cx_config_tests.erl` for invalid transit/role/backend changes, stale generations, old documents defaulting transit to false, atomic rejection and complete rollback. If T045 changes process-state or ETS-record shapes, first add conversion tests in `test/config/opendsc_cx_config_upgrade_tests.erl` for the previous generation and rollback state. Evidence: `opendsc_cx_transit_tests` and `opendsc_config_snapshot_tests` cover default/type, revision and atomic rejection; `opendsc_cx_SUITE:cx_transit_warm_apply_and_rollback` verifies live warm publication, stale-generation rejection and complete rollback against the active snapshot. Existing F10 tests cover invalid role/backend updates. No state or ETS shape changed.
- [X] T044 [P] [US5] Write failing live configuration and diagnostics cases in `test/diameter/opendsc_cx_config_SUITE.erl` for warm transit revocation across an in-flight retry, rollback restoration, denied next-hop counters, and payload-free route, screening and backend events and applicable alarm transitions. Evidence on pinned OTP 29.1.2: all four cases pass; live retry revocation yields 3002 with zero delivery to the revoked transit peer, rollback restores the complete prior snapshot, route/screening/backend diagnostics omit synthetic subscriber/profile/authentication markers, and the Cx backend alarm raises and clears under configured rolling-window thresholds.

### Implementation

- [X] T045 [US5] Complete atomic transit designation publication, revision retirement, rollback and old-configuration compatibility in `src/opendsc_config.erl`, `src/config/opendsc_config_schema.erl` and `src/peer/opendsc_registry.erl`; keep F10 the sole configuration authority. Version any changed process state or ETS records and implement their `code_change/3` conversion in this same change. Evidence: live warm apply changes the peer revision and publishes `cx_transit`; stale generations reject without publication; rollback restores the complete prior operational snapshot. Legacy documents default false and no process/ETS shape changed.
- [X] T046 [US5] Reuse bounded routing, screening and backend events and alarm contracts in `src/logging/opendsc_log_events.erl` and `src/alarms/opendsc_alarm_conditions.erl`; add definitions only if required and never emit AVP values or application payloads. Evidence: existing allowlisted routing, rejection, backend and configuration-failure events are reused; no Cx-specific alarm definition is needed. Cx failed-AVP/backend tests verify payload-free diagnostics, and existing F10/F13 alarm regressions pass.
- [X] T047 [US5] Document the transit Boolean, default, warm change class, authorization boundary and rollback behavior in `docs/configuration.md`; document any new public configuration readers with `-moduledoc` and `-doc` in their corresponding `src/config/` modules. Evidence: the configuration reference and reader tables document the optional false-default warm designation and no-authorization semantics; `opendsc_docs_SUITE` passes all nine documentation checks.
- [X] T048 [US5] Run Cx configuration and diagnostics tests plus the existing F10/F12/F13 configuration and alarm regressions in `specs/019-cx-ims-interface/quickstart.md`; verify rejected applies leave the complete generation unchanged. Evidence on pinned OTP 29.1.2: focused Cx/config EUnit 111 passed, F10 manager/alarm EUnit 35 passed, Cx relay/middleware and push SCTP suites 34 and 19 passed, F10 warm/rollback CT 3 passed, and F12/F13 screening/backend/alarm CT 3 passed. The invalid transit update test confirms the published snapshot and generation remain unchanged.

## Phase 8: Polish and cross-cutting acceptance

- [X] T049 Reconcile all six command pairs, conditional/error cases, SCTP and Stage-2 registration evidence with FR-001–FR-016 and SC-001–SC-009 in `specs/019-cx-ims-interface/quickstart.md`; explicitly record any missing F12/F13/F17 evidence as a blocker and do not claim independent interoperability. Evidence: the requirement matrix maps each FR/SC group to the passing synthetic SCTP, backend, privacy and configuration suites; it records the scoped TS 29.228 registration sequence, production-durable-audit gap, dictionary sign-off and release-build blockers without claiming independent interoperability.
- [X] T050 Document public Cx modules, functions and callbacks in `src/diameter/opendsc_cx_validation.erl` and any other changed public modules; retain clause references and add a Configuration section where required. Evidence: Cx validation and capture classification public APIs and all changed public call sites are documented; `rebar3 xref` passed on OTP 29.1.2.
- [X] T051 Record the actual F19 upgrade class, evidence of same-change version/conversion implementation or why no state shape changed, schema compatibility and rollout/rollback implications in `specs/019-cx-ims-interface/plan.md`; add an ADR under `docs/adr/` only if a new architectural element was introduced. Evidence: release/dictionary binding is a rolling restart; `cx_transit` is warm, false-default and rollbackable; no gen_server or ETS-record shape changed, and no new authority or dependency requires an ADR.
- [ ] T052 Update the F19 status in `README.md` and the implementation entry in `CHANGELOG.md` only after all feature-specific acceptance evidence passes; preserve existing status and waiver conventions.
- [ ] T053 Run the pinned Build-phase fast tier in `.github/workflows/fast.yml`: formatting, compile with warnings as errors, xref, product EUnit and Common Test, and management format/compile/test; record exact commands and failures in `specs/019-cx-ims-interface/quickstart.md` without adding new CI or later-phase gates.
Partial evidence: On OTP 29.1.2/rebar3 3.28.0, dependency validation, formatting, compile and xref passed; all three fast CT groups passed (454 passed, 3 platform/host acceptance skips). Product EUnit ran 1167 tests and failed the existing F1–F25 versus README F26 roadmap assertion. Management formatting/compile passed; 408/409 tests passed, with the OpenAPI schema test blocked by unavailable `openapi_spec_validator`. Exact selectors and outcomes are recorded in `quickstart.md`; T053 remains open because the fast tier is not green.

## Dependencies and execution order

- T001 precedes Phase 2. T002–T003 establish the reviewed profile; T004–T006
  establish the Full-lane design and contract. T007 precedes T008–T009;
  T010 precedes T011. T012 follows the reviewed dictionary and may proceed
  independently of validation implementation. T013 closes the foundation.
- US1 depends on Phase 2. US2 depends on US1's working edge and route path.
  US3 depends on US2's fixed-destination protection for backend-originated
  RTR/PPR. US4 depends on the reviewed dictionary and F17; its end-to-end
  tests additionally require the relevant US1–US3 flows. US5 depends on US2's
  designation and uses US3/US4 integration for full diagnostics.
- Write each story's tests before its implementation. Tasks sharing a file,
  such as the callback and configuration owners, are sequential even when
  their stories could otherwise be developed independently.
- Phase 8 follows all five stories. No production enablement or F19 acceptance
  occurs before real F17 capture/trace evidence and SCTP acceptance pass.

## Parallel examples

- **US1**: After T013, T014, T015 and T016 can be authored in parallel;
  integrate their shared callback changes sequentially.
- **US2**: After US1, T022, T023 and T024 can be authored in parallel;
  serialize T025–T027 where their implementation touches shared owners.
- **US3**: After US2, T029, T030 and T031 can be authored in parallel;
  build the backend before running its integrated SCTP cases.
- **US4**: After T013, T037 and T039 can be authored independently;
  T038 additionally needs the corresponding live flows and real F17 provider.
- **US5**: After US2, T043 and T044 can be authored in parallel; the live
  diagnostic assertions need the applicable US3/US4 integrations.

## Implementation strategy

Deliver the reviewed foundation and US1 as the MVP, then add named-target
push routing, middleware, privacy integration and operational controls.
Each story has its own synthetic acceptance checkpoint, but the MVP is not
deployable or accepted for real traffic until the P1 privacy and dependency
gates and the final fast tier pass.
