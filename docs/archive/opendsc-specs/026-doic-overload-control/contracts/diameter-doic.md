# F26 Diameter DOIC Contract

## Scope

This is the wire contract for Diameter requests and answers in supported
applications. OTP Diameter continues to own framing, peer FSMs, capabilities
exchange, transaction correlation, encoding and per-attempt timers. OpenDSC
adds no Diameter message command and does not decode application payloads for
overload control.

## Dictionary and service integration

Configure the Diameter service's documented `avp_dictionaries` option for
all configured application dictionaries:

- OTP `diameter_gen_doic_rfc7683` supplies RFC 7683 AVPs and grouped forms.
- A generated RFC 8581 supplement supplies only `OC-Peer-Algo` (code 648,
  Unsigned64) and `SourceID` (code 649, DiameterIdentity), which OTP 29.1.2's
  bundled dictionary does not define. RFC 8581 section 7.4 requires the V
  flag unset for both: no Vendor-Id is encoded for these IETF AVPs.
- The Peer-Report feature bit is `0x10`, the loss algorithm bit is `0x01`,
  and the RFC 8581 `PEER_REPORT` report type is numeric value 2.

Do not duplicate the bundled RFC 7683 AVPs or add a custom codec. The service
option keeps the application dictionary primary and makes the alternate
dictionaries available for DOIC AVPs piggybacked in any application's
messages. Tests must verify map decoding and encoding through more than one
application dictionary.

## Capability exchange

| Message | Contract |
|---|---|
| Outgoing request | Include `OC-Supported-Features` and advertise the RFC 7683 loss algorithm. For Peer-Report support, set the RFC 8581 feature bit, include OpenDSC's `SourceID`, and advertise the Peer-Report algorithm in `OC-Peer-Algo`. |
| Relayed request | Preserve DOIC fields according to RFC 7683/RFC 8581. A supporting Peer-Report agent replaces the received `SourceID` in `OC-Supported-Features` with its own identity. Do not copy capability support from an unrelated transaction. |
| Incoming answer | Process every supported `OC-OLR` independently. Require an authorized connected source. A Peer OLR is accepted only when its `SourceID` matches that peer; Host/Realm targets must match the corresponding transaction identity. Validate the selected algorithm and capability information before state changes. |
| Relayed answer | First process authorized supported downstream reports locally. If the original upstream request lacked `OC-Supported-Features`, remove recognized DOIC AVPs including `OC-Supported-Features`, `OC-OLR` and recognized extension AVPs. Otherwise strip downstream capability `SourceID` and Peer-Report OLRs; for an upstream peer supporting Peer-Report, advertise the feature, insert OpenDSC's own capability `SourceID` and `OC-Peer-Algo`, and include an eligible local Peer OLR. A base-DOIC peer without Peer-Report support may receive permitted base capability and Host/Realm reports. Preserve unrelated application AVPs and answer semantics (RFC 7683 §5.1.2; RFC 8581 §6.1.2). |
| Locally generated answer | If the original request lacked `OC-Supported-Features`, include no DOIC AVPs. When the requester's transaction capability supports Peer-Report, indicate support in `OC-Supported-Features`, set the Peer-Report feature bit, include OpenDSC's capability `SourceID` and `OC-Peer-Algo`, and include the active Peer OLR with OpenDSC's identity in the OLR `SourceID`. Refresh an active report in eligible answers and use zero validity to withdraw it. |

Capabilities are transaction-scoped; preserve whether the original upstream
request carried `OC-Supported-Features` before adapting the downstream request.
The absence of an OLR in a later answer
means no change to the active OCS. A malformed, unauthorized, stale,
duplicate, unsupported-algorithm or mismatched-identity report does not
replace valid active state.

Apply capability and local-report handling across relay, proxy and local
backend outcomes, including error answers when their Diameter grammar permits
the relevant AVPs. Preserve the underlying result or error and do not invent
an answer solely to send a report. Abatement of a received remote OCS applies
to matching outbound peer attempts, not to an unrelated local backend.

## OCS and routing behavior

- OCS is scoped by Application-ID and report type/target identity. Peer
  reports identify the peer by `SourceID`; Host and Realm reports use the
  matching transaction identity.
- For a received report, absent `OC-Validity-Duration` or a value above
  86,400 seconds means 30 seconds. Zero means withdrawal; 86,400 remains
  valid (RFC 7683 §7.5). These wire rules do not change validation of local
  bootstrap configuration.
- The local reporting OCS is keyed by Application-ID, report type and
  abatement algorithm, not by recipient peer. Transaction-local capability
  state gates which eligible answers carry the common active report.
- Apply Host/Realm abatement before Peer-Report abatement as RFC 8581
  section 5 specifies. For overlapping reports, account for requests already
  throttled before applying the peer reduction.
- Use the RFC 7683 stateless loss algorithm to decide which otherwise-routed
  requests receive abatement treatment. For a request selected for abatement,
  prefer an authorized, eligible route that excludes the overloaded target.
- Never send a request selected for abatement to a forbidden target. If
  diversion is unavailable, return the RFC 7683 error appropriate to whether
  retry on another path could succeed: `DIAMETER_TOO_BUSY` when it could,
  `DIAMETER_UNABLE_TO_COMPLY` when it could not.
- Expire OCS at its validity deadline and honor explicit zero-duration
  withdrawal. End the reported condition at expiry/withdrawal but retain the
  latest received sequence as an inactive tombstone while the peer
  association remains, so delayed stale reports cannot reactivate it.
  Active OCS is transient; reporting sequence high-water marks remain
  durable across restart as required by RFC 7683 section 5.2.3.
- When a 100% report expires, retain separate transient recovery state and
  sample a 1% probability of normal routing for otherwise-matching requests
  at expiry, rising linearly to 100% after 30 seconds. Use the same authorized
  diversion and error behavior for requests selected for recovery treatment,
  and continue applying other matching active OCS. A newer accepted report,
  including a zero-validity withdrawal, supersedes recovery; source-peer
  cleanup and restart remove it.
  The expired report and its alarm are not active during the ramp
  (RFC 7683 section 5.2.2).
- An unchanged-sequence retransmission does not extend validity. While
  local pressure remains active, after half the configured validity has
  elapsed from a generation's first emission, commit a higher sequence
  before the next eligible answer extends it. A peer can only maintain
  uninterrupted abatement if it receives the update before its prior expiry
  (RFC 7683 sections 5.2.1.3, 5.2.1.4 and 7.5).
- After local pressure clears, retain the shared zero-validity reporting
  OCS and include it in every eligible answer until all earlier advertised
  reports can have expired, including reports sent to different peers at
  different times (RFC 7683 section 5.2.1.4). A later active condition
  supersedes it only with a higher committed sequence.
- After restart, reconstruct only inactive withdrawals for previously
  allocated ledger keys for 86,400 seconds from restart, the maximum report
  lifetime. Commit a higher sequence before any reconstructed withdrawal is
  sent. Unset local capacity suppresses new active reports but not retained
  or reconstructed withdrawals in eligible answers (RFC 8581 §6.2.4).
- A missing or invalid ledger is not evidence of first use. Fail closed;
  explicit authorized, audited provisioning requires verified fresh-install
  evidence or trustworthy non-regressing recovery evidence. Verify
  independent non-regression evidence at startup and restoration, including
  for valid but stale ledgers.
- When a new reporting sequence is required at the Unsigned64 maximum, fail
  visibly and stop admitting Diameter application traffic; never wrap or reuse
  the value. Preserve bounded DPR/DPA exchanges when stopping connected peers.
  Resume admission only after safe resolution and revalidation.

## Diagnostics and alarms

Use the existing allowlisted structured-event and alarm APIs:

| Signal | Trigger |
|---|---|
| `overload_report_received` | Supported OLR accepted or rejected |
| `overload_report_sent` | Local Peer OLR inserted into an eligible answer |
| `abatement_applied` | Matching request diverted or throttled |
| `abatement_ended` | OCS expires, is withdrawn or is removed by peer lifecycle |
| `peer_overloaded` major alarm | Valid peer OCS active for the alarm's Application-ID and report target; clear when none remain |
| `local_overload` major alarm | Local occupancy crosses configured high threshold; clear at the low threshold or when reporting is disabled |

Peer-related events include local identity, peer Origin-Host and Origin-Realm
with their CER/CEA or configuration sources, configured peer ID, transport,
local and remote addresses and ports, and connection role. Other fields use
bounded classifications. Do not log AVP values, raw sequence numbers,
arbitrary protocol content, subscriber data or application payload.

## Normative references

- RFC 6733 sections 6.1, 6.2 and 7: routing and answer behavior.
- RFC 7683 sections 5.1-5.2, 6, 7 and 8: capability exchange, OCS, loss
  algorithm, AVPs and overload errors.
- RFC 8581 sections 5-7: interaction of report scopes, Peer-Report behavior,
  capability bits and extension AVPs.
