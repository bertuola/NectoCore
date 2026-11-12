# Quickstart: F8 validation

Prerequisites: OTP at `/home/opendsc/otp/29.1.2/bin` on `PATH`, rebar3.

1. Enable SCTP (needs root): `sudo modprobe sctp`; check `/proc/net/sctp`.
2. Default run (loopback multihoming 127.0.0.1/127.0.0.2):
   `rebar3 ct --suite test/transport/opendsc_sctp_SUITE` — tcp and sctp groups
   pass; SCTP cases skip with a reason if the module is unavailable.
3. Full gate: `rebar3 eunit && rebar3 ct && rebar3 cover` (coverage >= 80%).
4. Root on-demand group (two veth pairs, two VRFs): run as root with
   `OPENDSC_RUN_NETNS=1 rebar3 ct --suite test/transport/opendsc_sctp_SUITE --group netns`;
   it is excluded from the default run and coverage gate. Record the result
   before F8 local acceptance.
5. Expected: a path unreachable at connection time raises `sctp_path_down`;
   a link-down on one path raises the alarm while the association stays up,
   traffic continues over the surviving path, and restoring the path clears it.
   Association loss clears outstanding path alarms.
6. Migration check: a pre-F8 peer file without local addresses logs each entry
   as skipped.

## Verification record (2026-11-10, OTP 29.1.2, Linux, non-root)

- `rebar3 eunit`: 465 tests, 0 failures.
- `rebar3 ct`: 129 passed, 0 failed, 1 skipped (Windows-only gate); `opendsc_sctp_SUITE` runs 5 cases over real loopback SCTP, including `sctp_relay` (relay, answer return and unreachable-peer error answer; T027).
- `rebar3 dialyzer`: no warnings.
- `rebar3 cover --min_coverage=80`: total 80% (`opendsc_sctp_params` 95%, `opendsc_sctp_transport` 75%).
- Not run (needs root, unavailable here): the opt-in netns/VRF group (T037).
- T018/T021: the netns group now creates two veth paths and VRFs, fails one
  interface, checks the path alarm/event, verifies Diameter watchdog traffic
  over the surviving path, and checks recovery. The group is compiled but its
  privileged run remains outstanding.
- T035 SCTP peer fields and named parameter-set shapes/ranges are fuzzed by the
  `sctp_peer_fields` property in `opendsc_fuzz_SUITE`.
- 2026-11-12 follow-up on pinned OTP 29.1.2: formatting passed,
  `opendsc_fuzz_SUITE` passed 6/6 and `opendsc_sctp_SUITE` passed 13/13.
  The root-only netns/VRF group was implemented afterward; this non-root host
  safely skips it, so the required root run remains outstanding.
- 2026-11-12 F8 convergence follow-up on pinned OTP 29.1.2: formatting passed;
  the transport groups passed 28/28 (4 TCP, 24 SCTP), including both mixed
  TCP/SCTP relay directions, SCTP timeout/connection/result-code failover,
  concurrent relay correlation, Application-Id and Destination-Host selection,
  hot-route apply, and retryable missing-device failures with structured
  device diagnostics over both transports.
  `opendsc_registry_tests` and `opendsc_sctp_transport_tests` passed 63/63
  combined, and xref and dialyzer passed. The opt-in netns group was selected and
  safely skipped (4 cases skipped) because this host is non-root. A noninteractive
  `sudo -n` retry reported that a password is required, so the privileged test
  command did not run. The netns group includes two-VRF TCP/SCTP binding with
  overlapping addresses, correct-listener inbound SCTP admission, and
  TCP/SCTP missing-device checks. These privileged cases compile but are not
  executed here. Registry tests cover simulated wrong-local and wrong-device
  rejection. T039/T040 coverage is implemented; full root-run evidence remains
  outstanding.
  T037/T041 and the privileged run remain open.
