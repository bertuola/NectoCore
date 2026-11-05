# Event and request processing

This page describes current F1 peer/event handling. It does not describe the
future routed request pipeline or alarm manager.

## Connection and capabilities path

1. OTP Diameter starts a transport through `opendsc_transport:start/3`.
   The callback associates the peer FSM with its transport reference in the
   registry before delegating to `diameter_tcp`.
2. `opendsc_socket` delegates accept/connect to `gen_tcp` and reports the
   actual local and remote addresses and ports before returning the socket.
3. OTP performs CER/CEA encoding and exchange. The capabilities callback sends
   received peer identity and capability metadata to the registry.
4. The registry checks inbound Origin-Host, Origin-Realm, direction, and actual
   remote source address against startup peer entries. Outbound CEA identity is
   checked against its configured peer. Rejections are reported as CEA 3010;
   duplicate inbound connections do not displace the existing peer.
5. Peer-up/down, watchdog, retry, DPR/DPA, and timeout observations are
   normalized into the existing F1 event registry and emitted through
   `opendsc_log`.

The adapter observes protocol messages for lifecycle facts such as DPR/DPA;
OTP remains responsible for message decoding and transport delivery. Invalid
disconnect metadata produces an integration diagnostic rather than a guessed
cause.

## Application-request boundary

F1 does not select an outgoing peer or route application requests.
`pick_peer/4`, `prepare_request/3`, and `prepare_retransmit/3` decline routing.
An incoming valid application request is answered with DIAMETER_UNABLE_TO_DELIVER
(3002). Mandatory protocol errors retain their protocol result; valid requests
with or without the Proxyable bit are rejected without forwarding. The callback
preserves the required Proxy-Info and Failed-AVP response fields where
applicable.

The registry receives only the command code, application id, result code, and
allowlisted connection context for a request rejection. AVP values and
application payload are not added to the event. The event catalogue defines
the current request event fields and levels.

## Event ownership and privacy

`opendsc_log_events` defines the current event names, descriptions, field
meanings, allowlist, and level policy. `opendsc_log` normalizes context and
filters event-specific fields before sending the report to OTP Logger;
`opendsc_json_formatter` serializes the approved report. A field unavailable
at an event boundary is represented as null rather than populated from a
different provenance source.

See the [generated F1 event catalogue](../operations/log-events.md) for
operator meanings and the [logging/privacy contract](https://github.com/bertuola/OpenDSC/blob/main/docs/increments/F1.md) for
the preserved F1 event boundaries.

## Deferred request processing

F3 adds realm/application routing, Route-Record handling, and loop detection.
F4 completes routing log events and masking. F5 adds alarms. Until those
increments are delivered, the current 3002 boundary and F1 event set remain
authoritative.
