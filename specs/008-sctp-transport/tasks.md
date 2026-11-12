# Tasks: F8 SCTP Transport

**Input:** [spec](spec.md), [plan](plan.md), [research](research.md),
[data model](data-model.md), [contracts](contracts/config-and-events.md),
[quickstart](quickstart.md).

**Environment:** OTP 29.1.2 (rebuilt with SCTP, kerl) at `/home/opendsc/otp/29.1.2/bin`
on `PATH`; kernel `sctp` module loaded. Tests are included (Principle XI).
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
- [ ] T037 Record the netns/VRF root run (date and counts) in `specs/008-sctp-transport/quickstart.md` (FR-036).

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
- [ ] T041 After T040, run the finalized root-only netns group and record the date and case counts in quickstart, closing existing T037 and SC-008 per FR-036 (partial).
