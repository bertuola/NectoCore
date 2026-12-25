# F18 Protocol and Operations Contract

## Diameter and role contract

| Aspect | Contract |
|---|---|
| Application | 3GPP S13/S13', Application-Id 16777252, Vendor-Id 10415 |
| Exchange | ME Identity Check, ECR/ECA, Command-Code 324; request/answer and proxyable flags per TS 29.272 V19.6.0 clauses 7.2.19-7.2.20 |
| Request | Valid correlated session and origin/destination fields, implicit-session state and Terminal-Information; the S13 procedure requires IMEI, permits Software-Version and limits group members |
| Success | Successful ECA includes one valid Equipment-Status: 0 permitted, 1 prohibited, 2 tracking |
| Unknown equipment | EIR may return 3GPP Experimental-Result 5422, Vendor-Id 10415; this is not a status |
| Relay/proxy | F12 authorization and validation precede F6 routing; preserve fields except standards-permitted role changes, and return correlated answer to origin |
| Middleware | Same edge precedes F13 local backend dispatch; no policy bypass or locally invented status |
| Sessions | Implicit termination; no new application affinity or durable decision store |

Use the reviewed standard and inherited dictionary closure for complete CCF,
AVP, flag, cardinality, conditional and error rules. Do not interpret the
summary above as an exhaustive protocol grammar. FR-007 requires that
Vendor-Specific-Application-Id not be sent in these commands and that a
receiver ignore it; do not confuse command handling with capability exchange
advertisement. Review both clauses and verify encoded packets before release.

### Verified TS 29.272 V19.6.0 rules

The source is the supplied TS 29.272 V19.6.0 (2026-10) PDF,
SHA-256 `f3b460c096ed2c7c91f4e878a4ce4c10163073532e208f48264d5b15b6667de2`.
Clause 6.2.1 requires Terminal-Information containing IMEI; only IMEI and
Software-Version are used within that group on S13/S13', and User-Name may
carry IMSI for operator purposes. IMEI should contain 14 digits and may
include a 15th; an EIR uses the first 14 and ignores a 15th (§§6.2.1.1,
6.2.1.2, 6.2.1.3, 7.3.4). Software-Version is the two-digit SVN (§7.3.5).
Although the generic Terminal-Information definition also lists 3GPP2-MEID
(§§7.3.3, 7.3.6), the S13 procedure restricts its members to IMEI and
Software-Version (§6.2.1.1); an MEID in S13 is therefore malformed, not a
valid additional request field. It remains sensitive and must be protected
in diagnostics and captures if found in malformed traffic.

Both command headers use Command-Code 324, Application-Id 16777252 and P;
ECR sets R and ECA clears R (§§7.2.2, 7.2.19-7.2.20). ECR requires
Session-Id, Auth-Session-State, Origin-Host, Origin-Realm, Destination-Realm
and Terminal-Information; ECA requires Session-Id, Auth-Session-State,
Origin-Host and Origin-Realm. Both require Auth-Session-State value
NO_STATE_MAINTAINED (1), and neither request nor answer contains
Authorization-Lifetime or Session-Timeout (§7.1.4). The successful ECA
contains Equipment-Status; unknown equipment uses Experimental-Result with
Vendor-Id 10415 and code 5422, not a success status (§§6.2.1.1, 6.2.1.3,
7.4.3.5). The allowed Equipment-Status values are 0, 1 and 2 (§7.3.51).

Clause 7.2.2 expressly prohibits Vendor-Specific-Application-Id in commands
for this specification and requires receivers to ignore it if received.
Although optional in the ECR/ECA CCFs (§§7.2.19-7.2.20), it is not emitted
in those commands. This does not prohibit the separate application
capability advertisement in CER/CEA: RFC 6733 §5.3.1 defines
Auth-Application-Id and §5.3.6 defines Vendor-Specific-Application-Id for
that purpose. Wire-level behavior is still an implementation verification
task.

Malformed or unauthorized ECRs must not reach an EIR or backend. Where
possible return a standards-valid failure. Discard a malformed correlated
ECA, resolve its outstanding request with an appropriate valid error when
possible and do not retry it; discard an uncorrelated answer without answering
it. Existing F6 eligibility, bounded failover and F13 duplicate rules remain.

## Backend

Use the existing
[F13 in-node callback](../../013-edge-middleware/contracts/backend-behaviour.md),
`handle_request/3`, and OTP map-format messages. An EIR backend receives the
validated ECR and returns a correlated valid ECA containing its decision, or
a supported protocol error. The core validates command, application,
correlation, successful status and conditional result semantics before
emitting an answer. Backend exception/invalid result => 5012; deadline =>
3004, when an answer is possible. Unknown equipment is not a middleware
failure or a made-up status. The backend, not OpenDSC, owns EIR policy.

## Configuration and diagnostics

Register a unique alias/dictionary mapping for 16777252 through the existing
cold `application_modules` bootstrap setting. Configure existing peer
admission, application/command/realm authorization, F6 routes and F13
backend binding through the F10 authority. The F13
[configuration contract](../../013-edge-middleware/contracts/configuration.md)
defines existing change classes and rollback; reject invalid or partial
updates. No new endpoint or configuration field is assumed.

Reuse `diameter.routing.selected`, `diameter.routing.forwarded`,
`diameter.routing.failover`, `diameter.routing.rejected`,
`diameter.validation.failed`, `backend.request.delivered`,
`backend.answered`, `backend.failed`, `backend.deadline_exceeded` and F13
duplicate events where applicable. Backend failures feed the existing
`backend_failing` condition, its configured rolling thresholds, and its
existing clear behavior. No F18-specific event or alarm is required. Event
fields stay on the existing allowlist and exclude AVP values and payloads.

## Capture, traces and privacy

Declare Terminal-Information, IMEI and Software-Version as
subscriber-identifier sensitivity; protect MEID and subscriber identity
values too. Recursively redact F18 ECR equipment and subscriber values in
both masked and generally unmasked F17 captures. Fail closed on unknown
classifications, malformed input or redaction/re-encoding errors: the
offending original packet must never be written. Traces and metric labels
contain no identifiers. The live Diameter packet remains unchanged by capture
sanitization. This strengthens, rather than replaces, the existing
[F17 capture contract](../../017-metrics-pcap-tracing/contracts/capture.md).
