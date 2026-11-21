# F19 Protocol and Operations Contract

This is the planned F19 contract, not evidence that the feature is already
implemented or conformant. The pinned source clauses, reconciliation choices
and explicit unknowns are in [research](../research.md) and the
[traceability matrix](../cx-avp-traceability.csv).

## Application and messages

Cx uses Application-Id `16777216` and Vendor-Id `10415`. The six request /
answer pairs are UAR/UAA (300), SAR/SAA (301), LIR/LIA (302), MAR/MAA
(303), RTR/RTA (304) and PPR/PPA (305), as specified in TS 29.229
V19.1.0 §6.1. Application-format messages use `NO_STATE_MAINTAINED` and
exclude Authorization-Lifetime and Session-Timeout (§5.3). F19 acceptance
uses SCTP (§5.4). Generic protocol errors use RFC 6733 §7.2, not the Cx
application-answer grammar.

Exactly one echoed Session-Id is used in RTA. RTR and PPR require the
named Destination-Host; the RTR and RTA source discrepancies are project
resolutions, not official corrections. Application answers use one base
Result-Code or one Experimental-Result; a 3GPP experimental result carries
Vendor-Id 10415. Base and 3GPP numeric codes are separate namespaces.

Validate the command grammar and applicable TS 29.228 V19.2.0 conditions,
including SAR identity cardinality, MAR/MAA scheme and item counts, and
PPR update choices. When a charging group occurs in SAA or PPR, require
at least one primary charging function name. Apply known M-bit variants
as required by TS 29.229 table 6.3.0.1 note 1a without weakening global
OTP decoding. Unknown mandatory and wrong-context AVPs must receive the
role-appropriate RFC outcome; a transparent relay retains the applicable
forwarding behavior. Deferred extensions must not be silently stripped.

## Routing and edge

Admission, authorization, protocol validation and F12 screening precede
delivery. F6 supplies the route precedence, candidate and attempt bounds.
For CSCF requests, a recognized realm without an application route or
default yields base 3002; an unrecognized realm yields base 3003. Invalid,
unauthorized or screened requests never reach a forbidden target.

RTR/PPR preserve Destination-Host and may select only the named S-CSCF or
an explicitly `cx_transit`-designated agent with a configured onward route
and current independent admission, authorization, revision and connection
eligibility. Recheck these before every attempt. A designation never grants
authorization. A missing host gets base 5005; the first excess host gets
base 5009 and the applicable Failed-AVP, provided a valid answer can be
formed. No eligible alternate after transport failure yields E-bit 3002.
OTP owns correlation, transport and per-attempt timers; the callback owns
the bounded distinct-peer attempt policy. A retransmission after transport
failure sets T; a valid-error-triggered retry does not newly set T and
preserves an incoming T. Malformed correlated answers are not retried:
discard them and complete the original request once with base 5012 where
possible, without copying their Failed-AVP.

## Middleware and configuration

Use the existing F13
[backend contract](../../013-edge-middleware/contracts/backend-behaviour.md)
and `opendsc:request/5`. Apply admission, screening, routing and validation
to both inbound CSCF requests and backend-originated RTR/PPR. Validate
backend answer command, application, correlation, result and Cx-specific
conditions. Invalid backend answers and crashes return base 5012 when a
valid answer is possible. Only deadline and full in-flight-store outcomes
vary by address: a named local server gets E-bit 3004; realm-only gets base
5012, where permitted. F13 owns bounded duplicate claim, join and replay;
never evict an in-flight request or complete it twice.

`cx_transit` is an optional Boolean peer field with default `false`. Its
F10 publication and rollback are warm and atomic, with peer revision
changes. Invalid configuration is rejected without changing the active
generation. Security-relevant changes use the existing management command
and audit path before taking effect. Adding the Cx capability/dictionary
is a rolling-restart upgrade; any changed process or ETS state requires a
version and same-change conversion and tests.

## Privacy and observability

Bind F17 capture classification to the configured Cx dictionary, command,
effective `{Vendor-Id, AVP-Code}`, type and enclosing path. Private and
public identities, including Line-Identifier, are subscriber identifiers;
User-Data and other profiles are protected. SIP authentication groups,
digest material and keys are authentication-sensitive. Authentication
groups recursively zero every leaf at the original length; profile data is
masked in both capture modes. Unmasking never applies inside authentication
or Failed-AVP groups. Unknown, deferred, malformed or unsafe content fails
closed before persistence; live wire payload is not modified for capture.

Reuse existing allowlisted routing, screening and backend events and alarms.
Logs, traces and metric labels never include subscriber identities, profile
data, authentication material or application payloads. SCTP flow tests
must inspect actual F17 captures and exported trace data with synthetic
markers; codec probes alone are not acceptance evidence.
