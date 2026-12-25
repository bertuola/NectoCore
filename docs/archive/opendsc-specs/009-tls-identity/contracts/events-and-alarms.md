# F9 TLS Events and Alarm Contract

## Events

All events are defined through `opendsc_log_events` and emitted by the
existing structured logger. Events involving a configured peer include the
full common peer context: local identity, peer identity and source, configured
peer id, transport, local/remote addresses and ports, and connection role.

| Event | Required event-specific fields | Behavior |
| --- | --- | --- |
| `diameter.tls.handshake_failed` | Bounded `reason` | A TLS handshake or chain validation failed; never include raw OTP/SSL error text |
| `diameter.tls.identity_mismatch` | Bounded `comparison` and `reason` | Certificate SAN, configured identity, or CER Origin-Host binding failed |
| `diameter.tls.established` | `protocol`, `cipher_suite`, `key_exchange_group` | Record actual negotiated values after successful authentication |
| `diameter.tls.certificate_reloaded` | `result`; bounded `reason` on failure | Distinguish candidate failure from successful activation |

The logger allowlist must bound all enumerated/metadata values. Never log
certificate or key contents, DER, file paths, subscriber data, Diameter
application payloads, or unbounded remote error strings.

## Negotiated metadata

`diameter.tls.established` requires completed authentication and the exact
live owner's actual SSL session, not a certificate-verification callback
alone. Read `protocol` and `selected_cipher_suite` through public
`ssl:connection_information/2`; normalize the group from TLS 1.3
`selected_group` or the observed TLS 1.2 `{ecc,{named_curve,Curve}}`.
The TLS 1.2 mapping and its owner association must be demonstrated by the
spike before implementation. Missing fields are a failed gate; never
substitute `unknown`, configured/default groups or another connection's data.

Bound normalized protocol/cipher/group values in the existing event
definitions, including the supported hybrid group and secure classical
groups. Record backend/default capability in test/lab evidence separately
from a negotiated-session event. An OpenSSL 3.0.13 classical handshake is not
evidence of fallback from a hybrid offer. Do not request or export keylog,
master secrets, certificate contents or raw SSL connection state.

## Alarm

| Property | Contract |
| --- | --- |
| Type | `tls_certificate_expiring` |
| Managed object | The node's local Origin-Host certificate |
| Raise/update | Warning at 30 days remaining; major at 7 days remaining; critical when expired |
| Clear | A valid replacement credential set is active |
| Invalid replacement | Does not clear or change the current certificate alarm |
| Operator action | Rotate the local certificate/key files and verify successful activation |

Use the existing X.733/3GPP alarm manager. Every raise, severity change, and
clear transition is also a structured alarm event. Evaluate the active
certificate's expiry at activation and at least every 60000 ms. After
replacement activation, clear the old certificate condition and immediately
evaluate the replacement; a near-expiry replacement may raise a new alarm.
Candidate file changes or failures never clear the active condition.
TLS remains Linux-only until the alarm manager is available on other platforms.
