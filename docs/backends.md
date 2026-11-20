# Backends

**Status:** In-node backend delivery is implemented in part under F13.
F13's acceptance gates remain open; this page describes the implemented
contract, not a production-readiness claim. Required protocol verification
uses local synthetic/loopback peers; independent-stack interoperability is
optional. F16 adds the REST adapter.

## In-node behavior

Each backend is a separate OTP application in the release and implements the
`opendsc_backend` behavior. The core resolves configured module names only to
existing atoms, loads each module, and validates its behavior callback before
starting the associated hosted service. Backend applications are not compile
dependencies of the core.

Services use OTP's map decode format. A request message is
`[MessageName | AvpMap]`; grouped AVPs use the same message-name-plus-map form.
Repeated AVPs are lists, while one occurrence is a bare value with strict
arity checking enabled. A backend returns a complete answer, a base
Result-Code, or an Experimental-Result. For example, 3GPP error 5001 uses
`{experimental_result, 10415, 5001}`.

The public synchronous API is `opendsc:request(LocalIdentity, Application,
Command, Message, Opts)`. Each backend Application-Id is mapped at bootstrap
to a unique OTP application alias and dictionary module through
`application_modules`; S6a defaults to alias `s6a` and dictionary
`opendsc_s6a_r19`, while S13 uses alias `s13` and dictionary
`opendsc_s13_r19` for Application-Id 16777252. An EIR backend binding may
host S13 through the same module contract; it does not create a separate
equipment store or bypass peer authorization, routing, validation or the
configured callback deadline. An EIR backend supplies a protocol-valid ECA
decision; OpenDSC does not invent an Equipment-Status. Malformed backend
answers and callback failures follow the existing F13 validation and error
mapping. The API uses the selected hosted identity's service, configured
routes, screening and peer eligibility; no eligible route or a timeout is
returned as an error. OTP Diameter retains transaction correlation, encoding
and per-attempt timers.

Inbound callbacks run in monitored workers with the configured deadline.
Crashes and invalid results are mapped to 5012; deadline expiry maps to
3004. Middleware duplicate handling is configurable per binding and uses a
volatile, globally bounded store. It coalesces in-flight requests and replays
completed answers until expiry; relay and proxy requests remain on their
forwarding paths. Backend delivery is limited to locally addressed requests:
an explicit Destination-Host must match the hosted identity, or, when absent,
the Destination-Realm must match that identity's realm. Other requests continue
through routing. Duplicate state is lost on restart.

Each backend binding also supplies hot alarm thresholds:
`alarm_raise_count` (default 5), `alarm_clear_count` (default 2), and
`alarm_window_ms` (default 60000). Failures and timeouts are counted
independently per backend; the major alarm raises at or above the raise count
and clears when the rolling count falls below the clear count.

## Development and operational status

The synthetic test HSS is a test-only OTP application and uses no real
subscriber or authentication data. F13 acceptance remains open pending
hosted validation-error wire coverage and the full ordered acceptance
sequence. Independent-stack interoperability is optional, not an F13 gate.
See [backend
development](development/backend-development.md) and the F13 specification at
`specs/013-edge-middleware/spec.md`.
S13/EIR support remains an F18 work in progress and does not change this
acceptance status.
