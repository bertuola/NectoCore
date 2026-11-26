# Module boundaries and public API

The supported application-level lifecycle API is `opendsc:start/0` and
`opendsc:stop/0`. Other exported functions exist to implement OTP callbacks or
coordinate the F1/F3 service; an Erlang export alone does not make an internal
helper a supported operator API.

| Module | Responsibility | Boundary |
| --- | --- | --- |
| `opendsc` | Start/stop the application and its service | Supported application-level API |
| `opendsc_app` | OTP application callbacks, configuration acquisition, logger setup/restoration | OTP lifecycle integration |
| `opendsc_config` | Bootstrap validation, exact schema, one-read peer/route decoding; peer-only wrappers | Pure validation and input boundary |
| `opendsc_sup` | Ordered supervision of registry and service | OTP supervision |
| `opendsc_service` | Diameter service, listener/transports, subscription, bounded stop | Service lifecycle |
| `opendsc_registry` | Serialized peer association/admission state and lifecycle observations | Internal process API; private ETS state |
| `opendsc_transport` | Diameter transport callback and base disconnect observation | OTP adapter |
| `opendsc_socket` | Delegation to TCP with endpoint observation | OTP socket adapter |
| `opendsc_diameter_cb` | Admission/disconnect, base-path rejection, relay eligibility and public call adapter | Diameter application callbacks; request-local context |
| `opendsc_routing` | Minimum envelope validation, immutable realm routes, safe hashed context | Pure helper; no live connectivity or application-payload decoding |
| `opendsc_log` | Event normalization, field allowlisting, and OTP logger emission | Internal logging boundary |
| `opendsc_log_events` | F1 lifecycle and F3 routing metadata and level/field policy | Code-owned event catalogue source |
| `opendsc_json_formatter` | Payload-free JSON rendering | OTP logger formatter |

Configuration is validated once before service startup. The schema and full
reader map are documented in the [configuration reference](../installation.md#configuration-reference);
modules that do not read configuration state that explicitly in their inline
documentation.

## Design rules

- Keep Diameter FSM and protocol state inside OTP Diameter; do not duplicate
  framing, watchdog, or retry machinery in application processes.
- Keep peer association/admission serialization in the registry. Do not expose
  its private ETS table or create a second unsynchronized peer-state cache.
- Pass observed socket endpoints and exchanged identities as distinct facts.
  Do not substitute configured values for observations or log missing values
  as though they were known.
- Keep application payload out of event maps. Reuse the event registry and
  logger allowlist rather than adding ad-hoc event names or fields.
- Preserve F1 base callback rejection behavior separately from tagged relay
  callbacks. The public call adapter uses the base alias because OTP refuses
  the relay alias; do not infer ordinary base requests can initiate routing.
- Let OTP own encoding, hop generation, matching and timeout. The adapter
  appends the immediate sender Route-Record, restores the incoming answer hop
  and constructs local errors to preserve ordered Proxy-Info. Return raw
  header/AVPs, not binary-only answers that break OTP message counters.
- Check registry admission, public connection `watchdog=okay`, exchanged
  Auth/Acct/Vendor-Specific AppIds or Relay support, source and visited-peer
  exclusions even with explicit `{peer, Owner}` candidates. Never retry an
  alternate target from `prepare_retransmit`.

OTP callbacks and transport helpers are implementation contracts. Management,
backend, alarm, and runtime-configuration APIs are deferred to their named
increments and must not be inferred from internal exports.
