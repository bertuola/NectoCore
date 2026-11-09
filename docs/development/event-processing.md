# Event and request processing

This page describes F1 peer handling, F3/F6 relay routing, F4 structured
logging and the locally implemented F5 alarm subsystem. F1/F2, F5 Linux, F6
feature, Linux and release acceptance remain separate.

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
3. Apply F6 precedence: eligible Destination-Host peer, exact
   realm/Application-Id route with the first matching typed AVP expression,
   wildcard realm route, then default route. A matched pool without eligible
   peers stops with 3002; it does not fall through. An exact expression miss
   may proceed to wildcard/default.
   Exclude source and Route-Record-visited peers; require admitted ownership,
   public Diameter connection `watchdog=okay` and exchanged AppId support
   (Auth/Acct/Vendor-Specific or Relay). Prefer the highest priority and use
   configured weights among ties. An explicit peer candidate is not sufficient
   proof of usability.
4. Invoke public `diameter:call/4` using the existing base alias and tagged
   request context. Append the immediate exchanged sender Origin-Host as
   Route-Record; request an OTP-generated outgoing hop. OTP owns encoding,
   correlation and a separate per-attempt timer. Route `timeout_ms` defaults to
   1000 ms (100..5000), including legacy routes; no total deadline is imposed.
   The callback issues a separate public call per distinct peer, tracking
   attempts in immutable request-local context. Connection failure always
   permits retry; timeout requires `failover.on_timeout`, and answer retry
   requires E plus an exact listed base Result-Code in 3000..5999.
   Experimental-Result/vendor-specific lookalikes never trigger retries.
   Direct-host attempts use the matching realm/default timeout but retry only
   on connection failure into that pool, whose policy then applies. Every
   alternate sets T; OTP assigns a new hop while original AVPs and End-to-End
   remain unchanged.
5. Return the target raw header/AVPs, restoring the incoming hop. Preserve
   End-to-End, original AVPs/order, Proxy-Info, flags and application errors.
   Non-trigger answers stop retry unchanged. Exhaustion follows the initial
   trigger: preserve its first error answer for Result-Code retry, otherwise
   return 3002. Local early/late errors use the explicit error builder to preserve ordered
   Proxy-Info, Session-Id and required Failed-AVP.

`diameter.request.invalid` remains the protocol-validation event.
`diameter.routing.rejected` is emitted once per local routing failure, including
timeout/delivery failures. `diameter.routing.forwarded` is debug send intent,
not proof that the peer received or answered a request.
`diameter.routing.selected` is debug-level selection evidence, while
`diameter.routing.failover` is info-level evidence that an alternate attempt
started, with a bounded trigger and optional numeric Result-Code, not a retry
proposal or proof of delivery.
Default info logging filters send-intent and selection events. No unrelated
runtime log-level setting is introduced.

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
authentication, profile, location, unknown AVP, configured predicate literal
or packet bytes enter event maps. Dictionary/path/regex failures report bounded
categories, never decoded values. F6 adds no alarms or telemetry exporters.

The registry owns configured route availability in its existing private ETS
table. An admitted peer becoming usable arms each realm for which it is a
candidate; a realm remains usable while any configured candidate is available.
Watchdog-down or terminal loss emits one `diameter.realm.unreachable` event
when the final usable candidate is lost. Duplicate terminal observations do
not repeat it; peer recovery rearms the next outage. F5's realm alarm condition
uses the same multi-peer availability rule.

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

Proxy/local actions, runtime configuration reload, session affinity, overload
exclusion, exporters/tracing and packet capture remain deferred to later
features. The F3 telemetry hook still does not implement those interfaces.
