# Sh Diameter Contract

This contract describes F20's supported Sh command boundary. The canonical
wire grammar remains the pinned
[TS 29.329 V19.1.0](https://www.etsi.org/deliver/etsi_ts/129300_129399/129329/19.01.00_60/ts_129329v190100p.pdf)
and procedure behavior remains
[TS 29.328 V19.2.0](https://www.etsi.org/deliver/etsi_ts/129300_129399/129328/19.02.00_60/ts_129328v190200p.pdf).
Public-Identity is referenced from
[TS 29.229 V19.1.0](https://www.etsi.org/deliver/etsi_ts/129200_129299/129229/19.01.00_60/ts_129229v190100p.pdf);
External-Identifier is referenced from
[TS 29.336 V19.1.0](https://www.etsi.org/deliver/etsi_ts/129300_129399/129336/19.01.00_60/ts_129336v190100p.pdf).
The draft dictionary is not a substitute for those sources.

## Application and commands

| Request | Answer | Command-Code | Direction |
|---|---|---:|---|
| UDR | UDA | 306 | Application Server → HSS |
| PUR | PUA | 307 | Application Server → HSS |
| SNR | SNA | 308 | Application Server → HSS |
| PNR | PNA | 309 | HSS → Application Server in Destination-Host |

The Diameter Application-Id is `16777217`, and the 3GPP Vendor-Id is
`10415`. The Sh dictionary defines the command names, request/answer flags,
AVP order, cardinality, and vendor metadata from TS 29.329 §§6.1, 6.3, and
6.4. The table above is not a replacement for the complete grammar.

Only command codes 306-309 are in F20. TS 29.329 §8 Sh-ee event commands
use a separate application definition whose Application-Id remains
unallocated in V19.1.0; they are not part of this contract.

The required User-Identity AVP (code 700, Grouped, Vendor-Id 10415) carries
one of Public-Identity, MSISDN, or External-Identifier, subject to the
applicable procedure and Data-Reference constraints. The dictionary and
privacy inventory include all three.

## Role behavior

| Role | Required behavior |
|---|---|
| Relay | Forward admitted, authorized Sh requests/answers using existing F6/OTP behavior; do not strip optional AVPs where protocol rules permit forwarding |
| Proxy | Apply existing screening/validation and permitted proxy changes; route only to an eligible authorized peer and return the correlated answer |
| Middleware | Deliver locally addressed UDR/PUR/SNR to the configured F13 HSS backend; allow that backend to originate PNR through `opendsc:request/5`; return PNA to the originating backend transaction |

All roles use the existing admission, authorization, validation, routing,
and backend failure policy. Unsupported mandatory AVPs, malformed messages,
denied traffic, and invalid answers follow the applicable protocol and
existing edge contracts; none becomes a successful delivery.

## PNR routing

1. A received or backend-originated PNR must contain the protocol-required
   Destination-Host.
2. Select only the named, authorized application server, using existing
   routing and eligible configured peers.
3. A configured and authorized intermediate Diameter agent may be used if
   required to reach that host. Preserve the original Destination-Host.
4. Never substitute or deliver to a different application server.
5. If the named destination is unavailable or no eligible path exists,
   return the applicable protocol-defined failure outcome; do not report
   success or try another application server.
6. Correlate PNA to the HSS peer or middleware backend that originated PNR
   using OTP Diameter.

## Dictionary and AVP privacy contract

Use the OTP 29.1.2 `diameter_make` compiler and `indirect_inherits` for
compatible shared Cx AVPs, with an explicit inheritance list. Cx User-Data
(606) is not Sh User-Data (702); do not inherit or shadow that name. Verify
the generated Sh header, AVP lookup, message grammar, and round-trip behavior
against the pinned specifications.

| AVP | Sensitivity | Required handling |
|---|---|---|
| User-Data (Sh code 702) | `subscriber_profile` | Never log, trace, export, or expose as a metric; redact in every node-managed capture mode |
| Public-Identity (code 601) | `subscriber_identifier` | Mask in logs/traces and default captures; unmask only via F17's explicit, time-limited, audited capture exception |
| MSISDN (code 701) | `subscriber_identifier` | Same masking/exception policy as Public-Identity |
| External-Identifier in User-Identity (code 3111, TS 29.336) | `subscriber_identifier` | Same masking/exception policy; classify before capture |
| Authentication material | `authentication_material` | Never expose in clear in any diagnostic or capture mode |

Do not place AVP values or payloads in event fields, alarm details, trace
attributes, metric labels, capture comments, or exports. F17 must reject
capture of unclassifiable or unsafe content instead of persisting an
unredacted packet.

## Required conformance evidence

- Compile and load the Sh dictionary on OTP 29.1.2; verify application ID,
  command headers, all in-scope AVP metadata, inherited definitions, and
  request/answer encode-decode round trips.
- Exercise all four procedures in relay, proxy, and middleware roles using
  synthetic OTP Diameter peers; confirm correlated answers and no forbidden
  target delivery.
- Exercise backend-originated PNR and verify the PNA reaches the originating
  in-node HSS backend.
- Inspect real F17 logs/traces/metrics/exports and persisted captures using
  unique synthetic identifiers and profile markers. Confirm the policy above
  in default and audited identifier-capture modes.
