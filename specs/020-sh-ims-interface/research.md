# F20 Research: Sh IMS Application-Server Interface

**Status**: The pinned editions are available locally. Conditional access-key
handling is recorded below; complete protocol and external acceptance remain open.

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
and answer command flags and AVP order/cardinality were reviewed against the
selected TS 29.329 edition. All four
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
[`ts29329_sh.dia`](../../apps/stacks/necto_diameter/dia/ts29329_sh.dia) was reviewed against the
pinned edition; T030 and T031 record the dictionary and compiler evidence.

The local TS 29.329 §6.1 command grammars include the IETF DRMP and
overload AVPs, and repeated Load on UDA, PUA and SNA, but not PNA.
These AVPs use the IETF namespace rather than 3GPP Vendor-Id 10415.
Sections 6.3.24 and 6.3.29 require both members of Repository-Data-ID
and Call-Reference-Info respectively. Section 6.3.4 includes
Data-Reference values 34–36. TS 29.229 §6.3.2 and §6.3.3 confirm the
inherited Public-Identity and Server-Name definitions.

TS 29.328 Table 7.6.1 specifies data-reference-dependent access keys;
some additional conditions depend on HSS subscriber state or feature
negotiation, so a relay cannot safely infer them from an isolated packet.
For example, Table 6.1.1.1 requires Current-Location when location information
is requested, while Table 6.1.3.1 requires One-Time-Notification for UE
reachability for IP. Wire tests now cover these conditions and Requested-Domain for location
information and user state. Table 7.6.1 notes 6 and 10 also constrain
location selectors when active location retrieval is requested.

### Dictionary review matrix

The following inventory records the implemented wire definitions reviewed
against TS 29.329 V19.1.0 Tables 6.3.1 and 6.3/2. All entries in this
table use Vendor-Id 10415. `MV` means both bits are set by default; `V`
means only the vendor bit is set. Supported-Features permits the M bit
but does not require it. The command grammar and repeated/single arities
are recorded for all eight commands in the executable
`opendsc_sh_dictionary_tests:command_grammar_test/0`, against
TS 29.329 §§6.1.1–6.1.8.

| AVP | Code | Type | Flags |
|---|---:|---|---|
| Public-Identity | 601 | UTF8String | MV |
| Server-Name | 602 | UTF8String | MV |
| Supported-Features | 628 | Grouped | V |
| Feature-List-ID | 629 | Unsigned32 | V |
| Feature-List | 630 | Unsigned32 | V |
| Supported-Applications | 631 | Grouped | V |
| Wildcarded-Public-Identity | 634 | UTF8String | V |
| Wildcarded-IMPU | 636 | UTF8String | V |
| Session-Priority | 650 | Enumerated | V |
| User-Identity | 700 | Grouped | MV |
| MSISDN | 701 | OctetString | MV |
| User-Data | 702 | OctetString | MV |
| Data-Reference | 703 | Enumerated | MV |
| Service-Indication | 704 | OctetString | MV |
| Subs-Req-Type | 705 | Enumerated | MV |
| Requested-Domain | 706 | Enumerated | MV |
| Current-Location | 707 | Enumerated | MV |
| Identity-Set | 708 | Enumerated | V |
| Expiry-Time | 709 | Time | V |
| Send-Data-Indication | 710 | Enumerated | V |
| DSAI-Tag | 711 | OctetString | MV |
| One-Time-Notification | 712 | Enumerated | V |
| Requested-Nodes | 713 | Unsigned32 | V |
| Serving-Node-Indication | 714 | Enumerated | V |
| Repository-Data-ID | 715 | Grouped | V |
| Sequence-Number | 716 | Unsigned32 | V |
| Pre-paging-Supported | 717 | Enumerated | V |
| Local-Time-Zone-Indication | 718 | Enumerated | V |
| UDR-Flags | 719 | Unsigned32 | V |
| Call-Reference-Info | 720 | Grouped | V |
| Call-Reference-Number | 721 | OctetString | V |
| AS-Number | 722 | OctetString | V |
| External-Identifier | 3111 | UTF8String | MV |

The IETF AVPs use no vendor field or M bit: DRMP 301, OC-Supported-Features
621, OC-Feature-Vector 622, OC-OLR 623, OC-Sequence-Number 624,
OC-Validity-Duration 625, OC-Report-Type 626, OC-Reduction-Percentage 627,
Load 650, Load-Type 651, Load-Value 652, and SourceID 649. Their respective
types and inherited grammars are checked by the dictionary test suite.
IETF Load 650 is distinct from 3GPP Session-Priority 650.

| Group | Required members | Optional or repeated members | Source |
|---|---|---|---|
| User-Identity | Exactly one of the listed identity alternatives at the application layer | Public-Identity, MSISDN, External-Identifier; extensions | TS 29.329 §6.3.1 |
| Supported-Features | Vendor-Id, Feature-List-ID, Feature-List | Extensions | TS 29.329 §6.3.11; TS 29.229 §6.3.29 |
| Supported-Applications | None | Auth-Application-Id, Acct-Application-Id, Vendor-Specific-Application-Id and extensions, each repeatable | TS 29.329 §6.3.14; TS 29.229 §6.3.32 |
| Repository-Data-ID | Service-Indication, Sequence-Number | Extensions | TS 29.329 §6.3.24 |
| Call-Reference-Info | Call-Reference-Number, AS-Number | Extensions | TS 29.329 §6.3.29 |

For UDR/SNR, RepositoryData requires Service-Indication; references 13 and
19 require Server-Name, and reference 19 requires DSAI-Tag. SNR reference
10 additionally requires Identity-Set, and reference 25 requires
One-Time-Notification. UDR references 14 and 15 require Requested-Domain,
and 14 additionally requires Current-Location. The two wildcard identity
fields are mutually exclusive in requests. These request checks use only
information present in the packet. TS 29.328 Tables 6.1.1.1, 6.1.2.1,
6.1.3.1, 6.1.4.1 and 7.6.1 also contain requirements dependent on
subscriber state, feature negotiation, or opaque User-Data; those remain
the responsibility of the communicating endpoints.

| Data-Reference | Allowed operations | Identity access key | Other access keys or conditions |
|---|---|---|---|
| 0 RepositoryData | Pull, Update, Subscribe | Public identity or service identity | Service-Indication |
| 10 IMSPublicIdentity | Pull, Subscribe | Public identity, service identity, MSISDN or External-Identifier | Identity-Set optional for Pull, required for Subscribe |
| 11 IMSUserState | Pull, Subscribe | Public user identity | — |
| 12 S-CSCFName | Pull, Subscribe | Public identity or service identity | — |
| 13 InitialFilterCriteria | Pull, Subscribe | Public identity or service identity | Server-Name |
| 14 LocationInformation | Pull | Public user identity, MSISDN or External-Identifier | Requested-Domain and Current-Location; optional node/location selectors |
| 15 UserState | Pull | Public user identity, MSISDN or External-Identifier | Requested-Domain; optional Requested-Nodes |
| 16 ChargingInformation | Pull, Subscribe | Public identity, service identity, MSISDN or External-Identifier | — |
| 17 MSISDN | Pull | Public user identity, MSISDN or External-Identifier | Private identity may be required based on HSS subscriber state |
| 18 PSIActivation | Pull, Update, Subscribe | Public service identity | — |
| 19 DSAI | Pull, Update, Subscribe | Public identity or service identity | Server-Name and DSAI-Tag |
| 21 ServiceLevelTraceInfo | Pull, Subscribe | Public user identity, MSISDN or External-Identifier | — |
| 22 IPAddressSecureBindingInformation | Pull, Subscribe | Public user identity | — |
| 23 ServicePriorityLevel | Pull, Subscribe | Public user identity, MSISDN or External-Identifier | — |
| 24 SMSRegistrationInfo | Pull, Update | Public user identity, MSISDN or External-Identifier | — |
| 25 UEReachabilityForIP | Subscribe | Public user identity, MSISDN or External-Identifier | One-Time-Notification required; Send-Data-Indication not applicable |
| 26 TADSinformation | Pull | Public user identity or MSISDN | — |
| 27 STN-SR | Pull, Update | Public user identity or MSISDN | — |
| 28 UE-SRVCC-Capability | Pull, Subscribe | Public user identity or MSISDN | — |
| 29 ExtendedPriority | Pull, Subscribe | Public user identity, MSISDN or External-Identifier | — |
| 30 CSRN | Pull | Public user identity or MSISDN | Optional Call-Reference-Info |
| 31 ReferenceLocationInformation | Pull | Public user identity | — |
| 32 IMSI | Pull | Public user identity, MSISDN or External-Identifier | — |
| 33 IMSPrivateUserIdentity | Pull, Subscribe | Public user identity | — |
| 34 IMEISV | Pull, Subscribe | Public user identity, MSISDN or External-Identifier | — |
| 35 UE-5G-SRVCC-Capability | Pull, Subscribe | Public user identity or MSISDN | — |
| 36 ASRegistrationInfo | Update | Public user identity | — |

This table summarizes TS 29.328 Table 7.6.1 and Tables 6.1.1.1–6.1.4.1.
The detailed table notes and procedure clauses remain authoritative,
including feature-specific availability and private-identity conditions.
In an Update, access-key details can be carried inside opaque Sh-Data rather
than as top-level Diameter AVPs. The node does not parse that payload.

### Conditional-rule ownership

| Wire condition | Source | Node handling / boundary |
|---|---|---|
| Wildcarded-Public-Identity and Wildcarded-IMPU cannot both occur | Tables 6.1.1.1, 6.1.2.1, 6.1.3.1, 6.1.4.1 | Reject both together; all four requests have wire tests. Whether the identity actually matches a wildcard belongs to the endpoint. |
| UDR or SNR RepositoryData requires Service-Indication; InitialFilterCriteria and DSAI require Server-Name; DSAI also requires DSAI-Tag | Tables 6.1.1.1, 6.1.3.1 and 7.6.1 | Validate the visible request keys, with negative and valid wire cases. Update data and keys inside User-Data remain opaque. |
| UDR LocationInformation requires Requested-Domain and Current-Location; UDR UserState requires Requested-Domain | Tables 6.1.1.1 and 7.6.1 | Validate required visible keys and test both their absence and presence. |
| For LocationInformation with active Current-Location, Serving-Node-Indication must not be included and Local-Time-Zone-Indication must be absent or equal to 1 | Table 7.6.1 notes 6 and 10 | Reject the incompatible visible selectors; test active and passive cases and Failed-AVP recovery. |
| SNR IMSPublicIdentity requires Identity-Set; UEReachabilityForIP requires One-Time-Notification | Table 6.1.3.1 | Validate the visible keys and test their absence and presence. Send-Data-Indication is not applicable to one-time subscriptions; its interpretation remains at the endpoint. |
| Requested-Nodes applies to PS domain; Private Identity is not an additional access key with External-Identifier | Table 7.6.1 notes 7 and 9 | These describe applicability, not a specified relay rejection outcome. The HSS evaluates applicable access keys; the relay does not invent an error for an otherwise valid optional AVP. |
| Multiple private identities, permissions, identity type/association, feature negotiation, subscription history, and User-Data-dependent update keys | Table 7.6.1 notes 4, 5 and 8; §§6.1.1.1, 6.1.2.1, 6.1.3.1 and 6.1.4.1 | Endpoint-owned state or opaque payload is necessary. For example, §6.1.1.1 orders permission and user-existence checks before the HSS reports an unsupported identity/access-key combination. |
| UDA User-Data, SNA User-Data, PUA Repository-Data-ID/Data-Reference and PNR Private Identity | Tables 6.1.1.2, 6.1.2.2, 6.1.3.2 and 6.1.4.1 | Conditions depend on data availability, permissions, negotiated features, previous requests, or the HSS/AS state. The node does not infer them from an isolated packet. |

TS 29.329 §6.1 specifies PXY for each Sh request and application answer.
RFC 6733 §§6.2 and 7.2 require the answer P bit to match its request.
The ingress path rejects non-proxiable requests; Sh answer validation rejects
a cleared P bit, including protocol-error answers, before forwarding.

Repository prior art for selective Cx imports is
[`ts29214_rx.dia`](../../apps/stacks/necto_diameter/dia/ts29214_rx.dia), which inherits an explicit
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

The full AVP inventory still needs line-by-line review against TS 29.329
§6.3. User-Identity (AVP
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
