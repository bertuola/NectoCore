# Quickstart: F8 validation

Prerequisites: OTP at `/home/opendsc/otp/29.1.2/bin` on `PATH`, rebar3.

1. Enable SCTP (needs root): `sudo modprobe sctp`; check `/proc/net/sctp`.
2. Default run (loopback multihoming 127.0.0.1/127.0.0.2):
   `rebar3 ct --suite test/transport/opendsc_sctp_SUITE` — tcp and sctp groups
   pass; SCTP cases skip with a reason if the module is unavailable.
3. Full gate: `rebar3 eunit && rebar3 ct && rebar3 cover` (coverage >= 80%).
4. Root on-demand group (two veth pairs, two VRFs): run as root
   `rebar3 ct --suite test/transport/opendsc_sctp_SUITE --group netns`;
   record the result before F8 local acceptance. Not part of CI.
5. Expected: a link-down on one path raises `sctp_path_down` within ~1 s while
   the association stays up; restoring it clears the alarm.
6. Migration check: a pre-F8 peer file without local addresses logs each entry
   as skipped.

## Verification record (2026-11-10, OTP 29.1.2, Linux, non-root)

- `rebar3 eunit`: 465 tests, 0 failures.
- `rebar3 ct`: 129 passed, 0 failed, 1 skipped (Windows-only gate); `opendsc_sctp_SUITE` runs 5 cases over real loopback SCTP, including `sctp_relay` (relay, answer return and unreachable-peer error answer; T027).
- `rebar3 dialyzer`: no warnings.
- `rebar3 cover --min_coverage=80`: total 80% (`opendsc_sctp_params` 95%, `opendsc_sctp_transport` 75%).
- Not run (needs root, unavailable here): the netns/VRF group (T018, T037).
- T021: path-down/up events and alarm object validity are covered by `opendsc_sctp_transport_tests`; a real link-failure CT case needs the netns group.
- T035 is covered by EUnit validation tests (`sctp_peer_fields_test`), not by the fuzz suite.
