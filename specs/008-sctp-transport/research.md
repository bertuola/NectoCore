# Research: F8 SCTP Transport

Findings are from OTP 29.1.2 (`diameter-2.7.2`, `kernel`) on the pinned host.

## R1 Transport module

- **Decision**: Add `opendsc_sctp_transport`, which delegates to `diameter_sctp`
  and is selected through `{transport_module, ...}` per peer, mirroring
  `opendsc_transport` for TCP.
- **Rationale**: Principle II. `diameter_sctp` already implements multi-`raddr`
  connect, multi-`ip` bind, `accept` address matching (all peer addresses must
  match, which gives the strict admission of FR-006) and CER/DWR framing.
- **Alternatives**: Copying `diameter_sctp` (rejected: forks OTP code); a custom
  gen_sctp transport (rejected: reimplements framing).

## R2 Path-state observation

- **Decision**: Poll `inet:getopts(Sock, [{sctp_get_peer_addr_info, #{assoc_id, sctp_peer_addr}}])`
  per remote address from a monitor owned by the transport process, once per
  second, and emit `path_down`/`path_up` on state change. The socket is read
  from `diameter_sctp:info/1`.
- **Rationale**: `diameter_sctp:recv/2` consumes `#sctp_paddr_change{}` and
  discards it, and the reserved `sctp_events` option cannot be overridden, so a
  wrapper cannot see notifications. Polling needs no OTP change.
- **Alternatives**: Notifications (not reachable without forking); alarm
  debounce (rejected by FR spec: no debounce).
- **Risk**: A flap shorter than the poll interval is missed. Document the 1 s
  resolution as the bound; the interval is an internal constant.

## R3 SACK frequency

- **Decision**: Remove SACK frequency from the configurable set (spec amended).
  Only SACK delay is exposed (`sctp_peer_addr_params.sackdelay` /
  `sctp_delayed_ack_time`).
- **Rationale**: `gen_sctp`/`inet` expose no frequency option. Inventing one
  would need a NIF or sysctl.
- **Alternatives**: Kernel sysctl (rejected: host-global, not per peer).

## R4 Option mapping and ranges

| Parameter | OTP option | Range / unit |
|---|---|---|
| heartbeat interval | `sctp_peer_addr_params` `hbinterval`, flag `hb_enable` | ms, 1..3 600 000 |
| path max retransmissions | `sctp_peer_addr_params` `pathmaxrxt` | 1..20 |
| association max retransmissions | `sctp_associnfo` `asocmaxrxt` | 1..40 |
| RTO initial/min/max | `sctp_rtoinfo` | ms, min <= initial <= max, max <= 3 600 000 |
| SACK delay | `sctp_peer_addr_params` `sackdelay` | ms, 1..500 (RFC 9260 cap) |

Options are set after open/before connect or listen (inherited by accepted
associations) and verified with `inet:getopts` in tests. Ranges above are the
validation bounds; the kernel clamps further, so tests read the values back.

## R5 Device binding

- **Decision**: `{bind_to_device, binary()}` on `gen_tcp:listen/connect` and
  `gen_sctp:open`. Admission also compares the receiving listener's device.
- **Rationale**: Linux `SO_BINDTODEVICE`; the same option puts the socket in
  the VRF. Kernels before 5.7 need `CAP_NET_RAW`; the quickstart records the
  requirement. `tcp_l3mdev_accept=0` here, so TCP accept in a VRF is exercised
  only in the root netns group.
- **Alternatives**: Address-only binding (rejected by the user).

## R6 Unusable SCTP and minimum OTP

- **Decision**: Probe once at startup with `gen_sctp:open()`; on
  `eprotonosupport` or `esocktnosupport` mark SCTP unusable (FR-018). The OTP
  gate requires 29.0.2 or newer in the 29 line because CVE-2026-49759
  (SCTP ERROR/ABORT parsing) is fixed there. The pin 29.1.2 satisfies it;
  `check_otp.escript` already enforces the pin.
- **Alternatives**: Rely on error at first connect (rejected: late and noisy).

## R7 Listener setting shape

- **Decision**: Keep `listen_address`/`listen_port`, add `listen_device` for the
  primary TCP listener. Add `tcp_listeners` (extra) and `sctp_listeners`, each a
  list of `{addresses, port, device}` objects (`addresses` 1..2, `port`
  default 3868, `device` optional).
- **Rationale**: F1 settings keep working; several listeners per transport are
  possible; `ip` repeated per address matches `diameter_sctp`.
- **F10 reconciliation (2026-11-16)**: The owner chose inactive unassigned
  SCTP spares. A configured endpoint does not itself require an active
  listener or SCTP availability; a peer assignment requires availability
  and retains F10's exclusive endpoint and atomic warm-update guarantees.

## R8 Consistency event name

- **Decision**: `diameter.sctp.parameters_inconsistent`, with the
  `sctp_parameters_inconsistent` alarm (warning, processing error).

## R9 Delivery mode

- **Decision**: Pass `{unordered, true}`. Rationale: a lost chunk then does not
  block later requests; Diameter correlates by hop-by-hop id. Stream count is
  left at the OTP default.

## R10 Mandatory local address (breaking F1)

- **Decision**: Validation requires a local side for every peer; fixtures,
  tests and docs written for F1-F6 are migrated. `peer_options/1` always emits
  `ip`. Inbound admission additionally checks the arrival address.
