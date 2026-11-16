# Data Model: F8

## Peer (extended)
| Field | Type | Rule |
|---|---|---|
| transport | `tcp`\|`sctp` | default `tcp` |
| address / addresses | IP / list(1..2) | exactly one form; arrays SCTP only |
| local_address / local_addresses | IP / list(1..2) | mandatory; count equals remote count |
| bind_device | binary | optional |
| sctp_parameters | binary | SCTP only; unknown name invalidates entry |

All addresses of one peer share one IP family. Inbound local addresses must
equal a configured listener's addresses and device.

## SctpParameterSet
`heartbeat_ms`, `path_max_retrans`, `assoc_max_retrans`, `rto_initial_ms`,
`rto_min_ms`, `rto_max_ms`, `sack_delay_ms`. Ranges in research R4. Built-in
`default`: 30000, 5, 5, 3000, 1000, 60000, 200. The name `default` is reserved.

## Listener
`{addresses (1..2), port (default 3868), device (optional)}`, per transport.
F10 listener IDs identify dedicated endpoints: an unassigned endpoint is an
inactive spare, while a valid peer assignment activates it.

## Path state (runtime, per peer and remote address)
`active | inactive | unconfirmed`. `active -> inactive` raises `sctp_path_down`
and event `path_down`; `inactive -> active` or association down clears it and
emits `path_up` where applicable.

## Alarm
`sctp_parameters_inconsistent` raised when
`assoc_max_retrans > path_max_retrans * path_count`.
