# Contracts: configuration, events, alarms

## Bootstrap settings
| Setting | Type | Default | Notes |
|---|---|---|---|
| listen_device | string | none | primary TCP listener |
| tcp_listeners | list of {addresses, port, device} | [] | extra TCP listeners |
| sctp_listeners | list of {addresses, port, device} | [] | SCTP off when empty |

F10 assigns each inbound peer one dedicated endpoint. Unassigned SCTP
endpoints remain inactive spares and do not require SCTP availability until
an SCTP peer is selected. Warm assignment must retain F10's admission and
all-or-nothing update guarantees.

## Peer file
```json
{
  "sctp_parameter_sets": {"fast": {"heartbeat_ms": 5000, "path_max_retrans": 3, "assoc_max_retrans": 6}},
  "peers": [{
    "id": "hss1", "transport": "sctp", "direction": "outbound", "port": 3868,
    "addresses": ["192.0.2.10", "198.51.100.10"],
    "local_addresses": ["192.0.2.1", "198.51.100.1"],
    "bind_device": "vrf-a", "sctp_parameters": "fast"
  }]
}
```
Every peer (TCP too) requires a remote and a local side.

## Events
`diameter.sctp.association_up` (includes applied parameters, device),
`diameter.sctp.association_down`, `diameter.sctp.path_down`,
`diameter.sctp.path_up`, `diameter.sctp.parameters_inconsistent`.

## Alarms
| Name | Severity | Class | Object |
|---|---|---|---|
| sctp_path_down | minor | communications | peer id + remote address |
| sctp_parameters_inconsistent | warning | processing error | peer id |
