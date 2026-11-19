# F20 Data Model: Sh

F20 adds no persistent subscriber, subscription, recipient, or notification
state to OpenDSC. The HSS remains authoritative. The node holds only the
request-local information required by OTP Diameter, the existing router, and
the existing middleware backend path.

## Protocol identifiers

| Entity | Fields | Invariants |
|---|---|---|
| Sh application | Application-Id `16777217`; Vendor-Id `10415`; TS 29.328 V19.2.0; TS 29.329 V19.1.0 | Enabled only through the existing `application_modules` configuration; no Sh-specific configuration key |
| Procedure pair | UDR/UDA code 306; PUR/PUA code 307; SNR/SNA code 308; PNR/PNA code 309 | Request and answer share a command code; request/answer bit and proxy flag follow TS 29.329 |
| Sh transaction | Request, requester/responder, Diameter identifiers, command, application and correlated answer | OTP `diameter` owns transaction correlation and per-attempt timers; the node creates no parallel transaction store |

The command and AVP metadata listed here is a design inventory; the exact
grammar, flags and cardinalities are verified against the pinned standards
and OTP compiler in [research.md](./research.md) before implementation is
accepted.

The required User-Identity AVP (code 700, Grouped, Vendor-Id 10415) contains
one of Public-Identity, MSISDN, or External-Identifier. Whether an identity
type is valid for a particular Data-Reference is an HSS procedure decision
under TS 29.328 Table 7.6.1, not node-owned subscriber logic.
External-Identifier is defined in TS 29.336 V19.1.0 and is included in the
F20 privacy review when present.

## Message flows

| Procedure | Initiator | Responder | Node responsibility | State owner |
|---|---|---|---|---|
| UDR/UDA | Application server | HSS | Apply existing edge policy, route or deliver locally, return correlated answer | HSS owns subscriber data |
| PUR/PUA | Application server | HSS | Apply existing edge policy, route or deliver locally, return correlated answer | HSS owns updates |
| SNR/SNA | Application server | HSS | Apply existing edge policy, route or deliver locally, return correlated answer | HSS owns subscription decisions |
| PNR/PNA | HSS | Application server named by Destination-Host | Preserve Destination-Host, route only to the named authorized endpoint or permitted configured intermediate, return correlated answer | HSS owns notification/subscription state |

In middleware role, the local backend answers UDR/PUR/SNR and may originate
PNR through F13. OTP Diameter correlates PNA back to that backend request.
OpenDSC does not retain subscriber or subscription data once the request is
complete.

## AVP and sensitivity inventory

Sensitivity is diagnostic/capture metadata; it is not a Diameter wire field.
Use the existing project sensitivity policy rather than adding a Sh-specific
logging or capture mechanism. Add the generic `subscriber_identifier` class
to the shared sensitivity mapping if it is not already present.

| AVP | Wire identity (to verify against TS 29.329 §6.3) | Sensitivity class | Log/trace/metric/export | Node-managed capture |
|---|---|---|---|---|
| User-Data | Code 702, OctetString, Vendor-Id 10415 | `subscriber_profile` | Value never emitted | Redact in all modes, including audited identifier-unmasking mode |
| Public-Identity | Code 601, UTF8String, Vendor-Id 10415 | `subscriber_identifier` | Masked; never use as a metric label | Masked by default; may be unmasked only by F17's explicit, time-limited, audited exception |
| MSISDN | Code 701, OctetString, Vendor-Id 10415 | `subscriber_identifier` | Masked; never use as a metric label | Same identifier policy as Public-Identity |
| External-Identifier in User-Identity | Code 3111, UTF8String, Vendor-Id 10415 from TS 29.336 V19.1.0 | `subscriber_identifier` | Masked; never use as a metric label | Same identifier policy; fail closed if the active dictionary/classifier cannot identify it |
| Authentication material in any accepted content | Determined by the reviewed AVP/group inventory | `authentication_material` | Never emitted | Never clear in any mode |

User-Data is opaque to the node, including nested profile content. If capture
cannot classify and safely redact a message, the F17 fail-closed policy
prevents that packet from being persisted. The audited exception applies only
to subscriber identifiers; it never unmasks User-Data or authentication
material.

## Dictionary inheritance

The Sh dictionary uses OTP `indirect_inherits` for AVPs shared with Cx only
when the code, vendor, type, and flags are compatible. Public-Identity is a
known shared definition (code 601), defined by TS 29.229 and referenced by
TS 29.329. The Sh User-Data definition (code 702) must remain local; the Cx
dictionary's same-named User-Data is code 606 and must not be inherited.
MSISDN remains a Sh definition. External-Identifier is defined by TS 29.336
V19.1.0 and is a child of Sh User-Identity; classify it as a subscriber
identifier. Compile-time metadata tests enforce those boundaries.

TS 29.329 §8's Sh-ee event commands use a separate, unallocated application
identifier in V19.1.0 and are outside F20's UDR/PUR/SNR/PNR scope.

## Configuration and lifecycle

- `application_modules` maps Sh Application-Id to its existing application
  alias and loaded dictionary module. This is an existing cold bootstrap
  control, not a new F20 setting.
- F6 routes and F12 peer authorization determine eligible destinations.
- A local HSS backend is selected using existing F13 backend binding rules.
- No OpenDSC state transitions represent Sh subscribe/unsubscribe or HSS
  notification recipients.
- Request-local message and backend context end with OTP transaction
  completion; no AVP value is retained in event, alarm, metric, or export
  state.
