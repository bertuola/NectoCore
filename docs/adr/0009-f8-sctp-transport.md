# ADR-0009: F8 SCTP transport and path observation by polling

## Status

Accepted implementation direction; local implementation is in progress. See
the [F8 specification](https://github.com/bertuola/OpenDSC/blob/main/specs/008-sctp-transport/spec.md).

## Context

F8 adds single-homed and multihomed SCTP (RFC 9260) beside TCP. Erlang/OTP's
`diameter_sctp` owns the association, but OTP does not deliver
`sctp_paddr_change` notifications to the Diameter transport callback, so path
state changes cannot be observed by event.

## Decision

- Delegate the association to `diameter_sctp` through `opendsc_sctp_transport`,
  which registers the owner like the TCP transport and records the actual
  local and remote address sets before the first Diameter message.
- Observe path state by polling `inet:getopts(Socket, [{sctp_get_peer_addr_info, ...}])`
  once per second per association. The poller monitors the transport process,
  emits `diameter.sctp.path_down` and `diameter.sctp.path_up`, and raises or
  clears the `sctp_path_down` alarm on `active` to `inactive` transitions.
  A path flap shorter than one second can be missed; the interval is documented.
  The two-second event/alarm bound starts at the kernel-reported path state
  change, not the physical fault or repair (owner clarification, 2026-11-12).
  Physical-to-kernel detection depends on SCTP timers and is measured separately.
- Every peer carries explicit local and remote addresses (one address for TCP,
  one or two for SCTP) and an optional Linux `bind_device` for interface or VRF
  binding. This is a breaking change from F1 peer files.
- A named parameter set maps to `sctp_rtoinfo`, `sctp_associnfo` and
  `sctp_peer_addr_params`. When association maximum retransmissions exceed the
  sum of path maximum retransmissions the `sctp_parameters_inconsistent` alarm
  and event are emitted at startup.

## Consequences

- Operators must run OTP built with SCTP support; the pinned patch release
  29.1.2 already contains the fix for CVE-2026-49759.
- Network-namespace and VRF tests need root and are excluded from CI.
