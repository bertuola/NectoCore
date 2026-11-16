# Tasks: F8 SCTP Transport

**Input:** [spec](spec.md), [plan](plan.md), [research](research.md),
[data model](data-model.md), [contracts](contracts/config-and-events.md),
[quickstart](quickstart.md).

**Environment:** OTP 29.1.2 (rebuilt with SCTP, kerl) at `/home/opendsc/otp/29.1.2/bin`
on `PATH`; kernel `sctp` module loaded. Tests are included (Principle XI).

F7 independent-peer references below describe optional external evidence only;
they are not prerequisites for F8 local acceptance.
`[P]` = parallelizable (different files, no unfinished dependency).

## Phase 1: Setup

- [X] T001 Create `docs/increments/F8.md` from the spec (Principle XIII) and link it from `docs/project-plan.md`.
- [X] T002 [P] Add the SCTP availability probe `opendsc_sctp_params:available/0` (`gen_sctp:open/0`; `eprotonosupport`/`esocktnosupport` means unusable) in `src/transport/opendsc_sctp_params.erl`.
- [X] T003 [P] Create test scaffolding `test/transport/opendsc_sctp_SUITE.erl` with groups `tcp`, `sctp` (skip with reason when unavailable) and on-demand `netns`.

## Phase 2: Foundational (blocks all stories)

- [X] T004 Make both address sides mandatory for every peer in `src/opendsc_config.erl`: `address`|`addresses` and `local_address`|`local_addresses`; array forms SCTP only; counts match (1..2); one IP family per peer; inbound local addresses equal a configured listener's addresses (FR-005a). Update the schema table text.
- [X] T005 Add `transport` (`tcp`|`sctp`, default `tcp`) and `bind_device` (binary) to peer validation in `src/opendsc_config.erl` (FR-005b).
- [X] T006 Add bootstrap `listen_device`, `tcp_listeners`, `sctp_listeners` (`{addresses 1..2, port default 3868, device}`) validation in `src/opendsc_config.erl` (FR-005c).
- [X] T007 Update `peer_options/1` and listener construction in `src/diameter/opendsc_service.erl`: always emit `ip`/`raddr` for every address, `bind_to_device` when set, per-peer `transport_module`.
- [X] T008 Migrate F1–F6 fixtures and tests to mandatory local addresses: `test/fixtures/**`, `test/peer/*`, `test/routing/*`, `test/diameter/opendsc_compat_SUITE.erl`, `test/governance/opendsc_config_tests.erl`; add a test that a pre-F8 peer file is skipped entry by entry with a logged reason.
- [X] T009 Extend admission in `src/peer/opendsc_registry.erl`: require every remote address in the peer's set, arrival at an address of its local set, and listener device equality (FR-006).
- [X] T010 [P] Register events `diameter.sctp.association_up|association_down|path_down|path_up|parameters_inconsistent` in `src/logging/opendsc_log_events.erl`; regenerate the catalogue.
- [X] T011 [P] Register alarms `sctp_path_down` (minor, communications, object peer id + remote address) and `sctp_parameters_inconsistent` (warning, processing error, object peer id) in `src/alarms/opendsc_alarm_defs.erl` and `docs/operations/alarms.md`.

## Phase 3: User Story 1 - Single-homed SCTP peer (P1)

**Independent test:** inbound and outbound SCTP peers complete CER/CEA, watchdog and DPR/DPA; TCP unaffected.

- [X] T012 [P] [US1] Common Test cases in `test/transport/opendsc_sctp_SUITE.erl` for connect/accept, CER/CEA, DWR, DPR, admission rejection (unknown or extra remote address, wrong local address, wrong device), parameterised over tcp and sctp.
- [X] T013 [US1] Implement `src/transport/opendsc_sctp_transport.erl` delegating to `diameter_sctp` with `{unordered, true}` and endpoint registration like `opendsc_transport`.
- [X] T014 [US1] Start SCTP listeners from `sctp_listeners`; fail startup when a listener is configured but SCTP is unusable; skip and log SCTP peers when unusable (FR-018).
- [X] T015 [US1] Emit `association_up`/`association_down` events including the bound device.

## Phase 4: User Story 2 - Multihoming survives path loss (P1)

**Independent test:** a two-address association stays up when one path fails and recovers.

- [X] T016 [P] [US2] CT cases for 127.0.0.1/127.0.0.2 multihoming: connect with two addresses, drop one path, association remains, traffic flows.
- [X] T017 [US2] Support two local and two remote addresses in `opendsc_sctp_transport` for outbound and inbound (FR-011).
- [X] T018 [P] [US2] Add the opt-in root-only `netns` group (two veth pairs, two VRF devices) to `test/transport/opendsc_sctp_SUITE.erl`, excluded from the default run and coverage gate; record privileged execution separately in T037.

## Phase 5: User Story 3 - Observe association and path state (P1)

**Independent test:** a path failure raises and later clears `sctp_path_down`.

- [X] T019 [US3] Implement the 1 s path poller in `opendsc_sctp_transport` using `inet:getopts(Sock, [{sctp_get_peer_addr_info, ...}])` (research R2); emit `path_down`/`path_up`; alarm and event must appear within 2 s of the failure (asserted in T021).
- [X] T020 [US3] Raise `sctp_path_down` on `active -> inactive`, also for a path unreachable at connect time; no debounce or grace; clear on path-up or association down.
- [X] T021 [P] [US3] CT cases for path-down/up events and alarm raise/clear.

## Phase 6: User Story 4 - Named parameter sets (P2)

**Independent test:** a peer with a named set applies and reports its values; invalid sets skip peers.

- [X] T022 [US4] Implement set validation in `opendsc_sctp_params` with ranges from research R4 (heartbeat 1..3 600 000 ms, path max retrans 1..20, association max retrans 1..40, RTO min<=initial<=max<=3 600 000, SACK delay 1..500 ms); built-in `default` (30000, 5, 5, 3000, 1000, 60000, 200); reject user name `default`.
- [X] T023 [US4] Parse `sctp_parameter_sets` and `sctp_parameters` in `src/opendsc_config.erl`; `sctp_parameters` on a TCP peer or unknown name invalidates only that entry.
- [X] T024 [US4] Map the set to `sctp_rtoinfo`, `sctp_associnfo`, `sctp_peer_addr_params`, `sctp_delayed_ack_time` and apply to each association; include applied values in `association_up`.
- [X] T025 [US4] At startup raise `sctp_parameters_inconsistent` and emit the event when association max retransmissions exceed path max retransmissions times the peer's path count.
- [X] T026 [P] [US4] CT/EUnit tests: values read back via `inet:getopts`, range rejection, `default` name rejection, consistency alarm.

## Phase 7: User Story 5 - Relay parity (P2)

**Independent test:** F3/F5/F6 relay scenarios pass over SCTP.

- [X] T027 [US5] Run the routing, failover and timeout scenarios of `opendsc_routing_SUITE` over the `sctp` group; fix divergences. (Covered by `sctp_relay` in `opendsc_sctp_SUITE`: relay and unreachable-peer error answer over real SCTP.)

## Phase 8: User Story 6 - Independent interop (P2, open gate)

- [X] T028 [US6] Record "interop verification pending" in `docs/increments/F8.md` and `README.md`; the F7 SCTP runbook is executed when F7 resumes.

## Phase 9: Polish

- [X] T029 Update `docs/configuration.md` (peer and bootstrap schema, F1 breaking-change migration note, device/VRF notes and `CAP_NET_RAW` requirement) and regenerate module/option catalogues.
- [X] T030 Add the OTP 29.0.2 minimum-patch note (CVE-2026-49759) to the spec and `docs/`; correct the spec's "OTP 28.5.0.2" wording.
- [X] T031 Run `rebar3 eunit`, `rebar3 ct`, coverage gate (>= 80%), dialyzer and the docs/governance tests; record results in `quickstart.md`.
- [X] T032 Update `README.md` and `docs/project-plan.md` F8 status.
- [X] T033 [P] Write the architecture decision record for path observation by polling (FR-031, FR-034) in `docs/adr/` (follow the existing ADR numbering) and update the threat model for SCTP and device binding.
- [X] T034 [P] Add the CHANGELOG entry (including the breaking mandatory-local-address change) and README prerequisites (`sctp` kernel module, `lksctp-tools`, OTP built with SCTP) in `CHANGELOG.md` and `README.md`.
- [X] T035 [P] Add property and fuzz tests for the new peer-file fields in `test/governance/opendsc_fuzz_SUITE.erl` (FR-035).
- [X] T036 Document every explicitly set `diameter_sctp`/`gen_sctp` option with its value, checked against OTP 29.1.2 docs, in `docs/configuration.md` (FR-038).
- [X] T037 Record the netns/VRF root run (date and counts) in `specs/008-sctp-transport/quickstart.md` (FR-036).

## Dependencies

- Phase 1 -> Phase 2 -> Phases 3-6; US2 and US3 depend on US1 (T013); US4 depends on T013; US5 depends on US1–US3.
- T008 follows T004–T007; T009 follows T004.
- Parallel: T002/T003, T010/T011, tests marked `[P]` within a story.

## Implementation strategy

MVP = Phases 1–3 (single-homed SCTP with mandatory addresses). Then US2/US3
(multihoming and path observation), US4, US5; polish last.

## Phase 10: Convergence

- [X] T038 Add explicit `tcp` and `sctp` test groups, scope SCTP availability skips to the SCTP group, and exercise the peer cases over both transports per T003, T012 and FR-035 (missing).
- [X] T039 Extend relay integration coverage to include F3/F5/F6 routing, failover and timeout scenarios over SCTP, plus mixed TCP/SCTP directions per FR-016, US5/AC1-2, SC-001 and T027 (partial).
- [X] T040 Extend the netns group to cover connect-time unreachable paths, association loss/alarm cleanup, and TCP/SCTP device binding across two VRFs with overlapping addresses, correct-listener admission and missing-device behavior per FR-036 and US2/US3 (partial).
- [X] T041 After T040, run the finalized root-only netns group and record the date and case counts in quickstart, closing existing T037 and SC-008 per FR-036 (partial).

## Phase 11: Convergence

- [X] T042 CRITICAL Restore full available peer context for SCTP parameter-inconsistency events and add allowlisted parameter-set name, resolved values and path count to the relevant SCTP events in `src/peer/opendsc_registry.erl`, `src/opendsc_config.erl` and `src/logging/`; align association-down severity with the spec, add event-contract regressions and regenerate the catalogue per Constitution VIII, FR-022, FR-023, FR-024 and FR-026 (partial).
- [X] T043 CRITICAL Document SCTP address spoofing/injection, multihoming address-set confusion, ABORT/ERROR parsing provenance, association exhaustion, unprotected transport and device-binding trust boundaries with current controls, test references and residual risks in `docs/security/threat-model.md` per Constitution XII/XV, FR-032 and T033 (missing).
- [X] T044 Rebuild inactive-path alarms after alarm-store restart and retain failed association-down clears for retry in `src/transport/opendsc_sctp_transport.erl`; add failure/recovery regressions proving alarms follow live association state and do not survive closed associations per FR-029 and US3/AC4 (partial).
- [X] T045 Separate path-transition event emission from alarm-submission retries in `src/transport/opendsc_sctp_transport.erl`; assert exactly one path-down/up event per transition even while alarm delivery fails and recovers per SC-003, FR-025 and T021 (contradicts).
- [X] T046 Change `sctp_parameters_inconsistent` to processing-error classification in `src/alarms/opendsc_alarm_defs.erl`, document connect-time inactive paths and association-down clearing in the path-alarm catalogue definitions, add definition/history regressions and regenerate `docs/operations/alarms.md` per FR-027, FR-029, FR-030 and T011 (contradicts).
- [X] T047 Add real-association SCTP parameter readback tests in `test/transport/opendsc_sctp_SUITE.erl` using association-specific `inet:getopts` for default and named sets, including heartbeat, retransmission limits, RTO and SACK delay; verify accepted/outbound inheritance and reported applied values per FR-022, US4/AC1-2 and T026 (missing).
- [X] T048 Complete real-SCTP lifecycle/admission parity regressions in `test/transport/opendsc_sctp_SUITE.erl`, including duplicate inbound association preservation and alarm, rejected CER/CEA identity and wrong-local-address cases, and bounded concurrent cause-2 DPR/DPA shutdown; preserve existing F1 assertions per US1/AC4, FR-012, FR-016, T012 and T039 (partial).
- [X] T049 Extend `netns_path_down_up` and its peer fixture to relay application requests during single-path loss, assert every submitted request is answered with preserved identifiers, the original association remains usable, and no peer-down/realm-unreachable alarm or reconnect event is caused by that path loss per US2/AC1-2, FR-014, SC-002 and T040 (partial).
- [X] T050 Replace independently extended path-alarm/event waits in `test/transport/opendsc_sctp_SUITE.erl` with shared monotonic two-second acceptance deadlines for forced failure and recovery; measure stack failure-detection delay explicitly and surface any conflict with the specified bound rather than silently relaxing it per FR-031, SC-004, T019 and T021 (partial).
- [X] T051 Add real TCP/SCTP wrong-VRF/wrong-listener admission negatives to the opt-in netns group, holding configured identity/address matches constant and proving the forbidden listener cannot admit or displace the valid connection; assert reason-bearing device context per FR-005b, FR-036 and T040 (partial).
- [X] T052 Reject Linux-only peer/listener device bindings explicitly on Windows at the configuration/platform boundary, with bounded unsupported-platform diagnostics and focused tests; preserve normal unbound TCP startup and explicit SCTP-unavailable behavior per FR-005c and FR-018 (missing).
- [ ] T053 After T042-T052 and T055, run the full ordered pinned-runtime acceptance sequence from `docs/development/testing.md`, including fresh combined EUnit/CT coverage >=80% in one isolated build directory, strict documentation/catalogue checks and the revised privileged netns group; record exact counts and blockers in `specs/008-sctp-transport/quickstart.md` without claiming unrelated F11 failures passed or requiring T054 for local acceptance per SC-010, T031 and T041 (partial).
- [ ] T054 (optional external evidence) If an independent F7 lab is available, record single-homed SCTP capabilities/watchdog/relay/disconnect observations and dual-path failover when supported, explicitly noting unverified multihoming. This evidence supplements, but does not gate, required local synthetic F8 acceptance per FR-037, SC-009 and US6/AC1-2 (not run).
- [X] T055 Complete `docs/configuration.md` with every explicitly set SCTP option/value, fixed delivery/stream behavior, default-set rationale, polling limitations and device privileges; correct minimum-patch versus exact-pin wording and annotate the superseded F1 local-address rules/migration in the relevant F8/F1 documentation, updating executed examples and their inventory per FR-005a, FR-034, FR-038, T029, T030 and T036 (partial).

## Phase 12: Convergence

- [X] T056 Add a runtime SCTP eligibility check in `src/transport/opendsc_sctp_params.erl` and its startup callers that verifies the running OTP patch before opening SCTP sockets, rejects unpatched or unverifiable runtimes with a reason-bearing prerequisite diagnostic, and preserves TCP and current F10 document semantics; add focused version-boundary/startup tests without installing or running an unpinned OTP and without relaxing the exact toolchain pin per FR-017, SC-007 and T030 (missing).
- [X] T057 Gate path observations at the registry/transport boundary in `src/peer/opendsc_registry.erl` and `src/transport/opendsc_sctp_transport.erl` so unregistered, rejected, closed or not-up peers cannot emit normal path-transition events or raise path alarms; ignored observations must have bounded debug diagnostics, and connect-time unavailable paths must still be reported once the peer is live. Add pre-admission, post-termination and unknown-owner regressions while preserving event deduplication and alarm-store recovery per FR-025, FR-029, SC-003, SC-004 and spec: path-lifecycle edge cases (contradicts).
- [X] T058 Replace the silent abandonment in `start_poller/3` and silent query-failure retention in `getopt/2`/`observe/5` in `src/transport/opendsc_sctp_transport.erl` with explicit payload-free diagnostics and retry/recovery handling; do not invent active/inactive state or clear alarms on failed observations, retain transport-owned monitor cleanup and the one-second polling contract, and add initialization/per-address failure-and-recovery tests per FR-031, SC-004, T019 and plan: path-observation decision (partial).
- [X] T059 Map the existing F1-F6 protocol scenarios to real TCP/SCTP execution and complete the missing transport parameterization or shared-fixture equivalents in `test/peer/opendsc_peer_SUITE.erl`, `test/diameter/opendsc_compat_SUITE.erl`, `test/routing/opendsc_routing_SUITE.erl` and `test/transport/opendsc_sctp_SUITE.erl`, including capabilities timeouts, watchdog failure/suspect/recovery, remote DPR/reconnect and IPv6 SCTP; preserve existing protocol/log/alarm assertions, explicitly distinguish F10-superseded configuration rules, and record the scenario-to-test parity evidence in quickstart per FR-012, FR-016, FR-035, SC-001, T012, T027, T039 and T048 (partial).
- [ ] T060 After T056-T059 and T062, repeat T053's full ordered pinned acceptance with fresh combined coverage and complete dependency check/audit, rerun privileged SCTP tests affected by the changes, and record exact results without requiring the independent F7 gate per SC-010, T053 and Constitution XIX (partial). The 2026-11-15 F8 rerun passed fresh combined coverage and the privileged group after the fixture fix, but dependency inventory stopped at the dirty-source precondition and strict ExDoc failed. F2 records complete inventory checks on a synthetic clean source revision, but its all-group audit remains vulnerable.
- [ ] T061 (optional external evidence) If an independent F7 lab is available, record single-homed SCTP capabilities/watchdog/relay/disconnect and dual-path failover when supported; otherwise note multihoming as externally unverified. Project-owned synthetic tests remain the required acceptance basis, and this item is not a prerequisite for T060's local acceptance per FR-037, SC-009, US6/AC1-2 and T054 (not run).
- [X] T062 After T056-T059, synchronize F8 evidence and enforcement statements in `docs/security/threat-model.md`, `docs/increments/F8.md` and `specs/008-sctp-transport/quickstart.md`: correct the stale claim that the recorded six-case wrong-listener privileged validation is outstanding, distinguish build-time/runtime patch checks and new path/parity regression evidence, retain actual inventory/acceptance blockers, and describe independent-interoperability gaps as optional evidence rather than gates; update documentation example inventory only if affected per FR-034, T043, T055 and Constitution XII (partial).

## Phase 13: Convergence

- [X] T063 CRITICAL Correct inbound SCTP association event attribution and peer context in `src/peer/opendsc_registry.erl` and the transport boundary: an association-up currently emits the listener generation's peer ID before CER admission while peer identities and their source are null. Preserve truthful pre-admission and failure diagnostics without attributing an unauthenticated association to a configured peer, provide full available context for admitted peers, and retain exactly-once association transitions; add accepted, rejected and pre-CER timeout regressions per Constitution VIII, FR-024, FR-026 and SC-003 (contradicts).
- [ ] T064 CRITICAL Restore a warning-free strict ExDoc build for the F9 README reference, including the appropriate documentation extras or link and any required inventory updates; run the strict documentation and catalogue checks and record their results per Constitution XII, SC-010 and T053 (partial).
- [ ] T065 (optional external evidence) If an independent F7 implementation is available, record single-homed SCTP capabilities, watchdog, relay and disconnect plus dual-path failover when supported; otherwise identify multihoming as externally unverified. This evidence is not a gate for local F8 acceptance per Constitution XVII, FR-037, SC-009 and T054/T061 (not run).
- [ ] T066 CRITICAL Obtain complete default/test dependency inventory and truthful all-group audit results for the actual accepted F8 source and release, coordinating the unresolved F2 advisory findings without suppressing them or substituting a synthetic revision; retain the gate open until evidence meets policy and record the results per Constitution XIX, SC-010 and T060 (partial).
- [X] T067 Superseded by the T077 owner decision: unassigned SCTP listeners remain inactive spares. The former requirement to activate them was not implemented; focused SCTP-spare regression coverage is recorded under T084.
- [ ] T068 Complete an assertion-level mapping of F1-F6 transport-sensitive integration scenarios to TCP, SCTP and mixed-transport executions, and parameterize or add equivalent cases for remaining gaps without weakening existing assertions; include concurrent duplicate admission and failed capabilities-exchange cleanup, distinguish later-feature configuration behavior, and record the results per FR-012, FR-016, FR-035, SC-001 and T059 (partial).
- [ ] T069 Identify and log each offending SCTP remote address with a reason that distinguishes address-set mismatch from identity mismatch when admission rejects an association containing an unconfigured address; retain strict rejection and add real-association event assertions for known-plus-foreign and wholly foreign addresses per FR-010 and spec: inbound address-set edge case (partial).

## Phase 14: Convergence

- [ ] T070 CRITICAL Investigate and close the short-lived SCTP association observation race between the 20 ms initial endpoint observer, message callback and transport termination in `src/transport/opendsc_sctp_transport.erl` and `src/peer/opendsc_registry.erl`: preserve exactly one truthful anonymous up/down pair for an established inbound association that closes before CER and before endpoint registration, without inventing endpoint data or attributing it to a peer; add a deterministic race regression and a real SCTP immediate-close case per Constitution VIII, FR-024, SC-003 and T063 (partial).
- [ ] T071 (optional external evidence) If an independent F7 SCTP run is available, record capabilities, watchdog, relay and disconnect plus dual-path failover when supported; otherwise identify multihoming as externally unverified. This evidence remains separate from and does not gate local acceptance per Constitution XVII, FR-037, SC-009 and T054/T061/T065 (not run).
- [ ] T072 CRITICAL Complete default and test dependency inventories and an honest all-group audit for the actual accepted F8 source and release, addressing outstanding F2 findings without suppressing advisories or substituting synthetic evidence per Constitution XIX, SC-010 and T060/T066 (partial).
- [ ] T073 CRITICAL After the remaining code changes, complete the ordered pinned acceptance sequence, fresh combined coverage, documentation governance suite and appropriate privileged SCTP rerun; record exact results and blockers, including T064's previously denied documentation-suite validation, without treating historical evidence as current per Constitution XI/XII/XIX, SC-010 and T053/T060/T064 (partial).
- [X] T074 Superseded by the T077 owner decision: unassigned SCTP listeners remain inactive spares. The former requirement to activate them was not implemented; focused SCTP-spare regression coverage is recorded under T084.
- [ ] T075 Complete the assertion-level F1-F6 TCP, SCTP and mixed-transport scenario mapping and implement remaining equivalent tests, including concurrent duplicate admission and failed capabilities-exchange cleanup, without weakening existing assertions per FR-012, FR-016, FR-035, SC-001 and T068 (partial).
- [ ] T076 Distinguish SCTP remote address-set rejection from identity mismatch and report every offending address; add real-association assertions for known-plus-foreign and wholly foreign sets per FR-010 and T069 (partial).

## Phase 15: Convergence

- [X] T077 CRITICAL Reconcile F8 with F10 dedicated listeners: on 2026-11-16 the owner chose inactive unassigned SCTP spares. F8 spec, plan, data model, research and contracts now reflect that decision; T067/T074's opposite requirement is superseded, not implemented. T084 records focused regression coverage.
- [ ] T078 CRITICAL Verify and resolve the short-lived inbound SCTP association observation race without fabricating endpoint data or peer attribution; add deterministic and real immediate-close regressions per Constitution VIII, FR-024, SC-003 and T063/T070 (partial).
- [ ] T079 (optional external evidence) If an independent SCTP implementation is available, record capabilities, watchdog, relay and disconnect observations plus dual-path failover when supported; otherwise identify multihoming as externally unverified. This evidence does not gate local acceptance per Constitution XVII, FR-037, SC-009 and T065/T071 (not run).
- [ ] T080 CRITICAL Obtain complete default/test dependency inventory and truthful all-group audit results for the actual accepted F8 source and release, addressing outstanding findings without suppression or synthetic evidence per Constitution XIX, SC-010 and T066/T072 (partial).
- [ ] T081 CRITICAL Complete the ordered pinned acceptance sequence, documentation governance validation, fresh combined coverage and required privileged SCTP rerun after remaining changes; record exact results and blockers per Constitution XI/XII/XIX, SC-010 and T053/T060/T064/T073 (partial).
- [ ] T082 Complete assertion-level TCP, SCTP and mixed-transport parity mapping and missing equivalent cases, including concurrent duplicate admission and capabilities-exchange cleanup, without weakening existing assertions per FR-012, FR-016, FR-035, SC-001 and T068/T075 (partial).
- [ ] T083 Report offending SCTP remote addresses separately from identity mismatch and verify known-plus-foreign and wholly foreign address cases over real associations per FR-010 and T069/T076 (partial).
- [X] T084 Verify inactive unassigned SCTP spares for empty and TCP-only peer sets, including unavailable SCTP, and warm assignment to an existing spare with exclusive admission and atomic failure behavior per the T077 owner decision, FR-008 and FR-017. The listener suite and focused warm-configuration cases passed on OTP 29.1.2; the latter includes a real loopback SCTP association and an injected unavailable-transport rollback.
