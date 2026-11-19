# F20 Research: Sh IMS Application-Server Interface

**Status**: Planning research complete, 2026-11-19. This research pins the
standards baseline and design constraints; it does not certify the current
draft dictionary or claim implementation acceptance.

## Standards baseline

**Decision**: Use 3GPP TS 29.328 V19.2.0 and TS 29.329 V19.1.0, both Release
19 editions. Use TS 29.229 V19.1.0 as the source for the compatible Cx
Public-Identity definition reused by the Sh dictionary, and TS 29.336 V19.1.0
for Sh's External-Identifier definition.

**Rationale**: ETSI's published directory lists TS 29.328 V19.2.0 (dated
2026-02-04) and TS 29.329 V19.1.0 (dated 2026-02-04) as the latest listed
Release 19 editions available at planning time. These exact versions provide
a reproducible basis without following later releases or silently changing
the protocol profile.

**Alternatives considered**:

- An unspecified "latest Release 19" edition could change the reviewed
  dictionary after planning; fixed ETSI editions are selected.
- Release 20 is outside the F20 scope.

### Normative traceability

| Behavior | Normative source |
|---|---|
| Sh data read (UDR/UDA) | TS 29.328 §6.1.1; TS 29.329 §§6.1.1-6.1.2 |
| Sh data update (PUR/PUA) | TS 29.328 §6.1.2; TS 29.329 §§6.1.3-6.1.4 |
| Subscription to notifications (SNR/SNA) | TS 29.328 §6.1.3; TS 29.329 §§6.1.5-6.1.6 |
| HSS notifications (PNR/PNA) | TS 29.328 §6.1.4; TS 29.329 §§6.1.7-6.1.8 |
| Detailed procedure behavior | TS 29.328 §§6.1.1.1, 6.1.2.1, 6.1.3.1, and 6.1.4.1 |
| Sh Application-Id, command codes, and vendor namespace | TS 29.329 §6.4.4 (Application-Id 16777217), §6.4.3 (command codes 306-309), and §6 introduction (3GPP Vendor-Id 10415) |
| Command grammar, flags, and AVP metadata | TS 29.329 §6.1 (commands) and §6.3 (AVPs), plus RFC 6733 where the 3GPP specification refers to the base protocol |
| Public-Identity definition | TS 29.329 §6.3.15 references TS 29.229 §6.3.2; TS 29.229 V19.1.0 defines the compatible Cx AVP |
| External-Identifier definition | TS 29.329 §6.3.1 and Table 6.3/2 reference TS 29.336 §6.4.11 |
| Sh data model carried in User-Data | TS 29.328 Annex C (data model) and Annex D (XML schema); TS 29.329 §6.3.3 defines User-Data as the Sh-Data carrier |

The official editions are available from the
[ETSI TS 29.328 directory](https://www.etsi.org/deliver/etsi_ts/129300_129399/129328/)
and [ETSI TS 29.329 directory](https://www.etsi.org/deliver/etsi_ts/129300_129399/129329/).
The selected PDFs are
[TS 29.328 V19.2.0](https://www.etsi.org/deliver/etsi_ts/129300_129399/129328/19.02.00_60/ts_129328v190200p.pdf)
and
[TS 29.329 V19.1.0](https://www.etsi.org/deliver/etsi_ts/129300_129399/129329/19.01.00_60/ts_129329v190100p.pdf).
The supporting Cx and identity definitions are in
[TS 29.229 V19.1.0](https://www.etsi.org/deliver/etsi_ts/129200_129299/129229/19.01.00_60/ts_129229v190100p.pdf)
and
[TS 29.336 V19.1.0](https://www.etsi.org/deliver/etsi_ts/129300_129399/129336/19.01.00_60/ts_129336v190100p.pdf).

## Procedure and application identifiers

| Request/answer | Command-Code | Direction |
|---|---:|---|
| UDR/UDA | 306 | Application Server → HSS |
| PUR/PUA | 307 | Application Server → HSS |
| SNR/SNA | 308 | Application Server → HSS |
| PNR/PNA | 309 | HSS → Application Server identified by Destination-Host |

TS 29.329 defines these as vendor-specific Diameter commands; Sh
Application-Id is `16777217` and the 3GPP Vendor-Id is `10415`. The request
and answer command flags and complete AVP order/cardinality must be verified
against the selected TS 29.329 edition during dictionary review. All four
commands require Vendor-Specific-Application-Id in their grammar. The table
above is a command identity and direction map, not a complete grammar.

TS 29.329 V19.1.0 clause 8 defines Sh-ee event commands (ESR/ESA and
ENR/ENA) as a separate application. Its Application-Id is still an
unallocated placeholder (`xx1`) in that edition; it is not Sh
Application-Id `16777217`. F20 explicitly supports only Sh UDR/PUR/SNR/PNR
and command codes 306-309. Sh-ee and other command groups are excluded.

`Destination-Host` in PNR is the required application-server destination.
F6 may use a configured and authorized intermediate to reach that host, but
the node preserves the original destination and does not choose another
application server. HSS subscription state remains at the HSS; the node does
not become a notification broker or recipient database.

## OTP dictionary design

**Decision**: Compile the Sh dictionary with OTP 29.1.2 `diameter_make` and
its `indirect_inherits` option. Use an explicit allowlist when inheriting
compatible AVP definitions from the Cx dictionary; use the RFC 6733 base
dictionary for base protocol AVPs.

**Rationale**: OTP 29.1.2's
[diameter_make documentation](https://www.erlang.org/doc/apps/diameter/diameter_make.html)
documents `indirect_inherits` as recursive dictionary inheritance.
[`diameter_dict`](https://www.erlang.org/doc/apps/diameter/diameter_dict.html)
documents that an inherited AVP must not also be locally defined and that
the same AVP cannot be inherited from multiple dictionaries. Cx definitions
provide a single source for compatible shared 3GPP AVPs and reduce drift.

**Important collision**: the existing Cx draft defines `User-Data` as AVP
606; the existing Sh draft defines Sh `User-Data` as AVP 702. They share a
name but are not the same wire AVP. Do not import Cx `User-Data` into the Sh
dictionary or rely on shadowing. Keep the Sh code/type/flags as a Sh-local
definition, and test that the generated dictionary resolves code 702 to Sh
User-Data. `Public-Identity` is a compatible shared definition (code 601);
other inherited AVPs are included only after comparing code, vendor, type,
and flags with both pinned specifications.

The OTP compiler option does not itself prove conformance. OTP's
`diameter_make` reference documents `indirect_inherits` in the option
description, while its `opt()` typespec omits the option and its BUGS note
warns that unknown options are silently ignored. F19's OTP 29.1.2 research
records a successful Cx compile using the option; F20 must still have a
focused Sh compiler test that detects an ignored option by checking the
expected inherited AVP metadata. The generation test must compile on pinned
OTP 29.1.2, load the dictionary, and compare
`avp_header/1`, `avp_name/2`, message header/grammar metadata, and encode /
decode behavior for the selected AVPs and all four command pairs. The
current [`dia/ts29329_sh.dia`](../../dia/ts29329_sh.dia) is an unreviewed
comparison aid; it is not acceptance evidence.

Repository prior art for selective Cx imports is
[`dia/ts29214_rx.dia`](../../dia/ts29214_rx.dia), which inherits an explicit
AVP list from `ts29229_cx`. Apply the same selective approach to Sh, while
excluding the colliding Cx User-Data definition.

**Alternatives considered**:

- Copying all Cx AVP definitions into Sh duplicates source and risks
  inconsistent wire metadata.
- Inheriting every Cx AVP without an allowlist is unsafe because of the
  `User-Data` code collision and because optional Cx extensions do not
  automatically enter F20's supported Sh profile.
- Generating code by editing OTP output would be nondeterministic and is not
  selected.

## Application and backend integration

**Decision**: Reuse the existing cold bootstrap `application_modules` map to
associate Application-Id `16777217` with the Sh alias and generated
dictionary. Reuse the F13 `opendsc_backend` callback for inbound local HSS
requests and `opendsc:request/5` for backend-originated PNR.

**Rationale**: F13 already models application-to-dictionary mapping,
separate in-node OTP backend applications, request deadlines, validation,
and Diameter calls through OTP. F20 does not need another backend protocol,
local service, configuration schema, or request-correlation mechanism.
The [F13 backend behavior contract](../013-edge-middleware/contracts/backend-behaviour.md)
defines the API and OTP map message format.

Application-server and HSS test peers use OTP `diameter`. Middleware
acceptance adds a local test HSS backend that answers UDR/PUR/SNR and
originates PNR, then verifies PNA returns to the originating backend request.
These are synthetic loopback peers, not evidence of independent
interoperability.

**Dependencies and verification boundary**:

- The generic F13 API and application dictionary map are the integration
  boundary. F13/F12/F10 behavior and acceptance remain owned by their
  respective increments; F20 tests must not imply their separate acceptance.
- F19 Cx work is the source for shared AVPs and application-aware handling.
  F20 must not import an unreviewed Cx definition or widen Cx behavior.
- F17 owns capture and trace storage/redaction. F20 requires real persisted
  artifact checks, not a mock or only a synthetic redaction snapshot.

## Privacy classification

The wire dictionary does not encode privacy sensitivity. Keep the privacy
classification in the existing F17/F4 sensitivity inventory used by
diagnostics and capture:

| Sh AVP | Sh wire definition to verify | Sensitivity class | Required handling |
|---|---|---|---|
| User-Data | Sh AVP 702, OctetString, Vendor-Id 10415 | `subscriber_profile` | Never log, trace, emit as a metric/export, or capture in clear; redact in every capture mode |
| Public-Identity | AVP 601, UTF8String, Vendor-Id 10415; compatible with Cx definition | `subscriber_identifier` | Mask in logs/traces and default captures; only F17's explicit, time-limited, audited capture may unmask |
| MSISDN | Sh AVP 701, OctetString, Vendor-Id 10415 | `subscriber_identifier` | Same identifier masking and capture exception as Public-Identity |
| External-Identifier in User-Identity | AVP 3111, UTF8String, M,V, Vendor-Id 10415; TS 29.336 §6.4.11 | `subscriber_identifier` | Mask as an identifier; never use as a metric label; permit unmasking only under the F17 audited exception |

The AVP types/codes/flags above must be checked line-by-line against TS
29.329 §6.3 and, for Public-Identity, TS 29.229 §6.3.2. User-Identity (AVP
700) includes Public-Identity, MSISDN, and External-Identifier alternatives;
TS 29.329 references TS 29.336 for External-Identifier. Its M,V flags require
the 3GPP Vendor-Id 10415. Treat the full User-Data value as opaque at the
node. Unknown or unclassifiable capture content follows F17's fail-closed
behavior.

The project currently has field-specific `imsi` and `msisdn` log
sensitivities and a `subscriber_profile` no-log class, but no generic
`subscriber_identifier` class. F20 must add that class to the existing
sensitivity mapping and capture classification, without adding a Sh event or
alarm.

TS 29.329 §6.3.3 refers to TS 29.328 Annex C for Sh-Data, while the
stage-2 specification places the XML schema in Annex D and the data model in
Annex C. Since F20 does not parse User-Data, this cross-reference discrepancy
does not change relay behavior; document both locations and keep User-Data
opaque.

## Open implementation verification gates

These are conformance and integration checks, not open scope decisions:

1. Complete a line-by-line traceability matrix for all in-scope command
   grammars and AVPs: code, Vendor-Id, type, M/V flags, cardinality,
   conditional rules, and grouped structure.
2. On OTP 29.1.2, prove the Cx inheritance allowlist can include compatible
   shared AVPs while excluding Cx User-Data 606; verify the generated Sh
   User-Data 702 and all command records round-trip.
3. Verify F13's generic backend validation accepts Sh request/answer names
   and PNR through its existing outgoing request API; reject malformed
   answers and surface backend failures without success-shaped fallback.
4. Verify User-Identity includes Public-Identity, MSISDN, and
   External-Identifier from TS 29.336; assign subscriber-identifier
   sensitivity to all three before accepting them in the capture path.
5. Verify F10, F12, and F6 can register/authorize/route Sh using existing
   controls; absent authorization continues to deny.
6. Verify mandatory Destination-Host behavior and all failure outcomes for
   invalid, denied, unavailable, and unroutable PNR against RFC 6733 and the
   selected 3GPP clauses.
7. Use actual F17 captures/traces to prove User-Data redaction in every mode,
   identifier masking by default and the audited identifier-only exception,
   with no clear authentication material.
