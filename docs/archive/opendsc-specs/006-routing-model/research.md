# F6 Routing Research

## Repository evidence

- F3 has a pure route helper and a relay adapter using public
  `diameter:call/4`; OTP owns peer state, transaction correlation and the
  existing forwarding timeout.
- F5 registry and realm alarms previously assumed one `peer_id` per route.
  The current attempted F6 changes aggregate route candidates for availability.
- The repository configures `diameter_gen_base_rfc6733` and
  `diameter_gen_relay`; no 3GPP application dictionary is configured.
- The specification therefore adds a generic AVP rule engine but no new
  3GPP dictionary files. Synthetic application dictionaries are required for
  tests; later deployment features add dictionaries for production
  Application-Ids.

## Environment and runtime gate

Erlang/OTP 29.1.2 and rebar3 3.28.0 are pinned. The earlier shell did not have
the toolchain on `PATH`, but the complete pinned installation was subsequently
found at `/home/opendsc/otp/29.1.2`. The repository's strict OTP guard now
passes when that installation is prepended to `PATH`. No compile or test
result is claimed yet for the revised implementation.

The pinned OTP 29.1.2 source has been inspected for the Diameter callback and
call contracts (`diameter_app.erl`, `diameter.erl`, `diameter_traffic.erl`,
`diameter_service.erl`, and `diameter_codec.erl`). These findings guide the
implementation; loopback tests on the pinned runtime remain required.

## Verified OTP contracts

- `pick_peer/4`, `prepare_request/3`, `prepare_retransmit/3`,
  `handle_answer/4`, and `handle_error/4` are the relevant immutable callback
  arities; call-specific `{extra, ...}` arguments append to those callbacks.
- OTP failover callbacks apply to pending transport failures, not Result-Code
  answers. `handle_answer` runs for any decoded answer, and its return is the
  `diameter:call/4` result. Application-level retries must issue a new call.
- `{timeout, Ms}` is per transmission and starts again on retransmission; it
  does not impose an overall request deadline. A received answer does not
  trigger OTP failover.
- `prepare_retransmit` receives a request already marked with the T flag.
  Answer-triggered retries must mark their new request as retransmitted
  themselves. Hop-by-hop and end-to-end identifiers are retained on OTP
  transport retransmission.
- The `{peer, PeerRef}` call option can constrain each new call to explicit
  peer references. Retry/exhaustion logic can therefore be application-owned
  without adding transaction state.
- `handle_answer` can return an alternate answer or preserve the original
  answer. OTP returns that callback result verbatim.

## Remaining verification before implementation acceptance

- Verify application-dictionary association and typed resolution of named or
  numeric nested AVP paths, without changing opaque forwarding.
- Verify pinned-OTP `re` support for match-work limits and the specified
  256-byte pattern, 4096-byte input, 100000 match and 1000 recursion bounds.
- Verify that Diameter decode errors remain on OTP's protocol-error path and
  that malformed/unavailable predicate values safely become non-matches.
- Test actual per-peer connection, timeout and Result-Code failover,
  exhaustion answer selection, route-context lifetime and T-flag behavior
  using pinned-runtime loopback scenarios.

## Decisions

- Retain F3 wire behavior except for the user-approved change from a 5000 ms
  to 1000 ms per-peer timeout default.
- Use exact peer IDs and case-insensitive realm/dictionary-name lookup.
- Keep live eligibility in OTP and the registry; do not duplicate liveness in
  compiled route state.
- Keep the feature relay-only, startup-configured and free of new runtime
  processes, ETS tables, transaction stores, alarms or telemetry exporters.
- Implement received-Result-Code retry in the ingress call flow, as OTP's
  built-in retransmission callbacks are transport-failure-only.
- Do not mark F6 accepted until pinned-runtime tests pass.
