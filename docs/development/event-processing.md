# Event and request processing

This page describes F1 peer handling, F3 realm relaying and the isolated F4
logging implementation. F1/F2 and Linux/release acceptance remain separate;
no alarm manager is implemented.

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

The original F1 callback arities still decline routing and return 3002.
Tagged relay callbacks follow this order:

1. Keep OTP framing/protocol errors and validate the minimum base envelope,
   not S6a payload: missing required identity 5005, duplicate singleton 5009,
   invalid identity 5004. P-cleared requests give 3002.
2. Detect a case-insensitive own Route-Record loop (3005) before looking up an
   unknown realm (3003); reject local Destination-Host with 3002.
3. Match exactly one configured realm peer. Exclude source and visited peers,
   require admitted ownership, public Diameter connection `watchdog=okay` and
   exchanged AppId support (Auth/Acct/Vendor-Specific or Relay). An explicit
   peer candidate is not sufficient proof of usability.
4. Invoke public `diameter:call/4` using the existing base alias and tagged
   request context. Append the immediate exchanged sender Origin-Host as
   Route-Record; request an OTP-generated outgoing hop. OTP owns encoding,
   correlation and the 5000ms answer deadline. Do not retry an alternate peer.
5. Return the target raw header/AVPs, restoring the incoming hop. Preserve
   End-to-End, original AVPs/order, Proxy-Info, flags and application errors.
   Local early/late errors use the explicit error builder to preserve ordered
   Proxy-Info, Session-Id and required Failed-AVP.

`diameter.request.invalid` remains the protocol-validation event.
`diameter.routing.rejected` is emitted once per local routing failure, including
timeout/delivery failures. `diameter.routing.forwarded` is debug send intent,
not proof that the peer received or answered a request. Default info logging
filters it. No unrelated runtime log-level setting is introduced.

## Event ownership and privacy

`opendsc_log_events` defines event names/triggers/levels and every nested
field's JSON path, meaning and sensitivity. `opendsc_log` allowlists and
normalizes context, partially masks IMSI/MSISDN/IP values, and suppresses
never-log fields before OTP Logger receives the event. The application adds a
fail-closed Logger filter and restores the previous formatter/filter state on
stop or startup failure. `opendsc_json_formatter` emits one nested JSON object
with a six-digit UTC RFC 3339 `ts`; a missing or invalid logger time falls back
to current UTC. Unavailable fields are explicit `null`, not populated from a
different provenance source. The generated catalogue is authoritative.

F3 context includes the ingress peer separately from `route_peer_id`, incoming
hop/End-to-End ids, numeric command/application, validated message Origin-Host/
Destination-Realm and lowercase SHA-256 Session-Id hash. Missing/malformed
identities are null; valid identities are bounded to 255 bytes. Hashing provides
correlation, not anonymity or authorization. No raw Session-Id, subscriber,
authentication, profile, location, unknown AVP or packet bytes enter event maps.

The registry owns configured route availability in its existing private ETS
table. An admitted route peer becoming usable arms each configured realm;
watchdog-down or terminal loss emits one `diameter.realm.unreachable` event
per usable-to-unavailable transition. Duplicate terminal observations do not
repeat it; peer recovery rearms the next outage. The event includes the
unavailable realm and peer lifecycle context. F4 does not add F6 failover or
F5 alarms.

Only safe OTP report maps are retained as generic `runtime.sasl`,
`runtime.os_mon` or `runtime.report` events; arbitrary report content,
authentication/profile keys and non-report strings are not serialized.
Retention is host-managed journald policy only: the application has no
rotating-file handler, retention duration, deletion timer or unmasked mode.
Every event consumer uses the nested schema and `ts`; there is no legacy flat
field/numeric timestamp compatibility mode.

At send intent, telemetry 1.4.2 emits `[opendsc, routing, forwarded]` with
`#{count => 1}` and exactly configured `peer_id`, `application` (`s6a|other`)
and `command` (`ulr|air|other`). S6a covers AppId 16777251 (including S6d);
ULR/AIR mean commands 316/318 only in that application. No raw ids, hashes,
hosts, realms, session labels or payload enter telemetry metadata.

See the [generated event catalogue](../operations/log-events.md) for
operator meanings and sensitivities and the [F4 increment](../increments/F4.md)
for the approved privacy and retention decisions.

## Deferred request processing

F6 owns full routing precedence, selection and failover; F3 has no
application-specific route or default. F5 adds alarms and F17 adds
exporters/tracing. The F3
telemetry hook does not implement these later interfaces.
