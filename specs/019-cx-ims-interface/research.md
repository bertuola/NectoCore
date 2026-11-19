# F19 Research: Cx IMS Interface

**Status:** In progress. Findings below do not establish full dictionary or
protocol conformance. Open items block the corresponding design gate.

## Cx application and dictionary baseline

**Decision:** Select 3GPP TS 29.229 Release 19 version 19.1.0, published as
[ETSI TS 129 229 V19.1.0](https://www.etsi.org/deliver/etsi_ts/129200_129299/129229/19.01.00_60/ts_129229v190100p.pdf),
as the F19 Cx dictionary baseline. This is a fixed baseline, not a claim that
no later 3GPP edition exists. Version and release are on the cover;
clause 6 specifies Application-Id 16777216 and Vendor-Id 10415.
The [3GPP source archive](https://www.3gpp.org/ftp/Specs/archive/29_series/29.229/29229-j10.zip)
used for the exploratory Word-XML comparisons has SHA-256
`376b8793234f2f952a9f52a37771c56e51677e160160e5d48b1bf29585ac3b1e`.

**Rationale:** An exact edition makes reviews and generated evidence
reproducible. The [ETSI edition listing](https://www.etsi.org/deliver/etsi_ts/129200_129299/129229/)
includes this release.

**Alternatives considered:** An unpinned latest version would permit silent
grammar drift; the existing draft dictionary is not an authoritative source.

Table 6.1.1 and clauses 6.1.1-6.1.12 identify the command pairs:

| Pair | Command code | Request clause | Answer clause |
|---|---:|---|---|
| UAR/UAA | 300 | 6.1.1 | 6.1.2 |
| SAR/SAA | 301 | 6.1.3 | 6.1.4 |
| LIR/LIA | 302 | 6.1.5 | 6.1.6 |
| MAR/MAA | 303 | 6.1.7 | 6.1.8 |
| RTR/RTA | 304 | 6.1.9 | 6.1.10 |
| PPR/PPA | 305 | 6.1.11 | 6.1.12 |

Review all message grammar, AVP definitions, flags, vendors, types,
cardinalities, conditionals, enumerations and referenced external AVPs
against the pinned source before treating the dictionary as verified. In
particular, the source contains apparent RTR/RTA grammar issues that require
careful resolution; Destination-Host is required by clause 5.5 even though
it is absent from the RTR grammar in clause 6.1.9.

The existing [`ts29229_cx.dia`](../../dia/ts29229_cx.dia) is an unreviewed
comparison aid. A preliminary comparison found omitted Release 19 material,
including DRMP in message grammars, Load in several answers, Failed-PCSCF
in SAR, and several AVPs numbered 660-667. This comparison is not a
complete line-by-line review and must not be used as evidence that the
remaining entries are correct. In particular, RTR-Flags in the RTR grammar
requires visual source review; extraction of both publications yields the
malformed token `RTR-Flags ]`.

### Exploratory inventory and remaining work

An in-memory extraction of the 3GPP V19.1.0 Word XML identified 74 AVP
definition rows in table 6.3.0.1, excluding two header rows and the notes,
and command grammars in sections 6.1.1-6.1.12. This corrects the earlier
reported count of 76, which included non-definition rows. This is a research
lead, not a reviewed traceability matrix. A name-only comparison
identified missing or not located definitions in the existing draft,
including Load, Failed-PCSCF, PCSCF-FQDN, PCSCF-IP-Address,
P-CSCF-Subscription-Info, Registration-Time-Out, Alternate-Digest-Algorithm
and Alternate-Digest-HA1. A name scan does not verify whether a definition
is reachable, inherited or correctly implemented.

An exploratory comparison of all 12 command grammar paragraphs in the
3GPP Word XML against the draft found:

- The source lists optional DRMP in all 12 messages; the draft lists none.
- Four answers, UAA/SAA/LIA/MAA, list repeated Load in the source but not
  the draft. SAR lists optional Failed-PCSCF in the source but not the draft.
- All six source answers list one optional Failed-AVP; the comparison
  dictionary now declares it once rather than with a repetition marker.
  The source RTA also repeats Session-Id, an apparent grammar anomaly, and
  the source RTR contains the malformed token `RTR-Flags ]`.
- The draft already explicitly requires Destination-Host in RTR, consistent
  with the selected section-5.5 reconciliation but differing from the
  published section-6.1.9 grammar.

The comparison matched field names and simple occurrence markers, not field
conditions, extension semantics, AVP definitions or legal wire ordering.
Neither it nor the malformed-token inference replaces visual source review.

| Command | TS 29.229 clause | F19 handling of differences found in the grammar comparison |
|---|---|---|
| UAR | 6.1.1 | Postpone optional DRMP. |
| UAA | 6.1.2 | Postpone DRMP and Load; declare one optional Failed-AVP. |
| SAR | 6.1.3 | Postpone DRMP and optional Failed-PCSCF. |
| SAA | 6.1.4 | Postpone DRMP and Load; declare one optional Failed-AVP. |
| LIR | 6.1.5 | Postpone optional DRMP. |
| LIA | 6.1.6 | Postpone DRMP and Load; declare one optional Failed-AVP. |
| MAR | 6.1.7 | Postpone optional DRMP; check authentication-item constraints separately under TS 29.228 §6.3. |
| MAA | 6.1.8 | Postpone DRMP and Load; declare one optional Failed-AVP. |
| RTR | 6.1.9 | Postpone DRMP; require Destination-Host and allow one optional RTR-Flags per TS 29.228 Table 6.1.3.1. |
| RTA | 6.1.10 | Postpone DRMP; declare one optional Failed-AVP and one echoed Session-Id per FR-002. |
| PPR | 6.1.11 | Postpone optional DRMP; check the minimum update payload separately under TS 29.228 §6.2.2.1. |
| PPA | 6.1.12 | Postpone DRMP; declare one optional Failed-AVP. |

This table tracks observed differences, not approval of every other field
or of unknown-extension forwarding. Postponement does not permit stripping
an AVP received on a relay/proxy path.

### Source-text normalizations and unresolved discrepancy

A follow-up comparison against the republished Release 19 command pages
confirms the answer grammars in clauses 6.1.2, 6.1.4, 6.1.6, 6.1.8,
6.1.10 and 6.1.12 each show a single optional Failed-AVP. The comparison
dictionary now reflects that explicit cardinality. This agrees with
[RFC 6733 section 7.5](https://www.rfc-editor.org/rfc/rfc6733#section-7.5),
which says an answer SHOULD contain one Failed-AVP for the relevant error.
The generic AVP extension slot remains, so the declaration alone does not
prove that a decoder rejects repeated Failed-AVP; runtime validation and
error-answer inspection are still required.

The published RTR grammar contains `RTR-Flags ]`, while clause 6.3.69
defines RTR-Flags as an Unsigned32 AVP. The comparison dictionary treats
the unmatched closing bracket as an omitted opening bracket and records
`[ RTR-Flags ]`. This is a documented editorial normalization, not an
official corrigendum or proof of a formal interpretation. The defined flag
indicates a Reference Location Information change; undefined bits are
cleared by the sender and discarded by the receiving I-CSCF. Verify those
semantics and the effective AVP flags in the reviewed dictionary and tests.

The published RTA grammar in
[clause 6.1.10](https://itecspec.com/3gpp/29.229/s/6.1.10) lists two
mandatory Session-Id AVPs. [RFC 6733 section 6.2](https://www.rfc-editor.org/rfc/rfc6733#section-6.2)
requires the answer to include Session-Id when it is present in the request,
but does not settle this Cx-specific multiplicity. No formal Release 19
erratum or correction has been located. The comparison dictionary retains
one Session-Id, consistent with ordinary request/answer correlation, as a
provisional interpretation only. The user selected exactly one echoed
Session-Id as the F19 behavior, based on RFC 6733 answer semantics and the
earlier dictionary reference. This resolves the project behavior but not
the Release 19 source discrepancy; it must not be represented as verified
conformance or a formal correction.
An earlier, non-normative
[Cx dictionary reference](https://dstest.info/DiaDict/Index.htm?context=1037)
lists one Session-Id (1..1), which supports but does not settle the
Release 19 discrepancy.

TS 29.229 table 6.3.0.1 Note 1 says a receiver that understands an AVP
shall ignore an M-bit value that differs from the table. The isolated OTP
probe instead rejected an M-bit-set Destination-Host in a generic extension
slot under `strict_mbit`. The Cx dictionary must declare the AVP in the
command grammar where required and the pinned OTP behavior must be tested;
do not disable strict M-bit checking globally.

The receiver rule does not permit an AVP in a context that prohibits it,
or suppress errors for unknown mandatory AVPs at a role that must
understand them. Test the same supported AVP with the M bit set and
clear, a known AVP in the wrong context, and an unknown mandatory AVP
at both a transparent relay and a validating endpoint. For forwarded
messages, don't rewrite the original M bit simply to satisfy the codec.

The same exploratory name-and-occurrence comparison found 17 explicit
grouped grammars in the Word XML. Fourteen were defined directly in the
draft; three of those omitted source members: SIP-Digest-Authenticate lacks
Alternate-Digest-Algorithm and Alternate-Digest-HA1,
SCSCF-Restoration-Info lacks Registration-Time-Out, and Restoration-Info
lacks P-CSCF-Subscription-Info. The remaining three group names were not
defined directly: OC-OLR is inherited, while P-CSCF-Subscription-Info and
Failed-PCSCF need definitions. This comparison does not establish that the
inherited OC-OLR grammar, external groups or conditional rules match Cx.

| Grouped AVP | TS 29.229 clause | Follow-up check and scope |
|---|---|---|
| SIP-Auth-Data-Item | 6.3.13 | The source shows both repeated Line-Identifier and a generic extension slot. Line-Identifier feature support is postponed; both paths remain within the authentication redaction boundary. |
| SIP-Digest-Authenticate | 6.3.36 | The supported subset requires Digest-Realm, Digest-QoP and Digest-HA1 and permits Digest-Algorithm; the two alternate-digest children are postponed. |
| SCSCF-Restoration-Info | 6.3.46 | The group retains required User-Name and one or more Restoration-Info members. Only the listed optional Registration-Time-Out extension is removed from the supported subset here. |
| Restoration-Info | 6.3.52 | Path and Contact remain mandatory members. The optional P-CSCF-Subscription-Info child is postponed; Subscription-Info is distinct and remains in the review. |
| OC-Supported-Features / OC-OLR | 6.3.60-6.3.61 | Import the RFC 7683 children explicitly for OTP. OC-Reg-Timer-Ext is postponed; successful encoding does not imply support for its overload algorithm or F25 overload policy. |

### Supported grouped-AVP syntax cross-check

The Release 19 clause renderings corroborate the following named-child
arities in the comparison dictionary. Required means exactly one unless
otherwise noted; optional means zero or one; repeated means zero or more.
This cross-check does not approve M-bit handling, runtime placement of
extensions, feature negotiation, or a leaf's external wire definition.

| Group and source | Required children | Optional or repeated named children |
|---|---|---|
| Server-Capabilities, TS 29.229 §6.3.4 | None | Repeated Mandatory-Capability, Optional-Capability, Server-Name |
| SIP-Auth-Data-Item, §6.3.13 | None structurally; see TS 29.228 §6.3 for procedures | Optional SIP-Item-Number, SIP-Authentication-Scheme, SIP-Authenticate, SIP-Authorization, SIP-Authentication-Context, Confidentiality-Key, Integrity-Key, SIP-Digest-Authenticate, Framed-IP-Address, Framed-IPv6-Prefix, Framed-Interface-Id; repeated Line-Identifier is deferred |
| Deregistration-Reason, §6.3.16 | Reason-Code | Optional Reason-Info |
| Charging-Information, §6.3.19 | None | Each primary/secondary charging function name is optional |
| Supported-Features, §6.3.29 | Vendor-Id, Feature-List-ID, Feature-List | None; do not constrain every feature group to 3GPP Vendor-Id |
| Supported-Applications, §6.3.32 | None | Repeated Auth-Application-Id, Acct-Application-Id, Vendor-Specific-Application-Id; not a named child in the 12 command grammars |
| Associated-Identities, §6.3.33; Associated-Registered-Identities, §6.3.50 | None | Repeated User-Name in either distinct group |
| SIP-Digest-Authenticate, §6.3.36 | Digest-Realm, Digest-QoP, Digest-HA1 | Optional Digest-Algorithm; both alternate digest children deferred |
| SCSCF-Restoration-Info, §6.3.46 | User-Name; one or more Restoration-Info | Optional SIP-Authentication-Scheme; Registration-Time-Out deferred |
| Subscription-Info, §6.3.49 | Call-ID-SIP-Header, From-SIP-Header, To-SIP-Header, Record-Route, Contact | None |
| Restoration-Info, §6.3.52 | Path, Contact | Optional Initial-CSeq-Sequence-Number, Call-ID-SIP-Header, Subscription-Info; P-CSCF-Subscription-Info deferred |
| Identity-with-Emergency-Registration, §6.3.57 | User-Name, Public-Identity | None |
| OC-Supported-Features, §6.3.60 / RFC 7683 §7.1 | None | Optional OC-Feature-Vector |
| OC-OLR, §6.3.61 / RFC 7683 §7.3 | OC-Sequence-Number, OC-Report-Type (fixed-position) | Optional OC-Reduction-Percentage, OC-Validity-Duration; Cx OC-Reg-Timer-Ext deferred |
| Allowed-WAF-WWSF-Identities, §6.3.64 | None | Repeated WebRTC-Authentication-Function-Name, WebRTC-Web-Server-Function-Name |
| Experimental-Result, RFC 6733 §7.6 / TS 29.229 §6.2 | Vendor-Id, Experimental-Result-Code | None |
| Vendor-Specific-Application-Id, RFC 6733 §6.11 | Vendor-Id | Structurally optional Auth-Application-Id or Acct-Application-Id; enforce RFC exclusivity and use the matching Cx Auth-Application-Id in Cx messages |
| Proxy-Info, RFC 6733 §6.7.2 | Proxy-Host, Proxy-State | None named; extensions may occur |
| Failed-AVP, RFC 6733 §7.5 | One or more enclosed AVPs | Contents are error examples, not ordinary application data to validate as if the request contained them |

The TS 29.229 Cx-defined rows above and the overload groups have a generic
extension slot. Do not equate omission of a deferred named child in the
comparison profile with permission to remove it from forwarded bytes.
TS 29.229 §6.3.0 identifies vendor and flag metadata separately from
these group grammars. The unverified leaf-level external definitions and
per-command conditional validation still block the full dictionary gate.

On OTP 29.1.2, a follow-up in-memory probe compiled and loaded
`rfc7683_oc`, `rfc7944` and `etsi`, then compiled the unmodified Cx draft
with `indirect_inherits`. It compared the compiled `avp_header/1` and
`avp_name/2` metadata with the 74 extracted rows. Of those, 65 names
resolved; for those entries the probe found no discrepancies in numeric
codes, types, mandatory/prohibited M and V bits, or Vendor-Id where the V
bit is set. Nine names did not resolve: Load, P-CSCF-Subscription-Info,
Registration-Time-Out, Alternate-Digest-Algorithm, Alternate-Digest-HA1,
Failed-PCSCF, PCSCF-FQDN, PCSCF-IP-Address and OC-Reg-Timer-Ext.

This is a useful draft comparison, not a standards review: it does not
establish command or grouped-AVP reachability, cardinality, conditional
rules, enum domains, optional flag choices, extension behavior or the
referenced specifications' definitions. An earlier failed probe reported
`not_loaded` because it did not compile and load the inherited modules;
the successful follow-up supersedes that failure only for this compile
exercise.

The extraction identifies nested review paths including
SIP-Auth-Data-Item to SIP-Digest-Authenticate, and
SCSCF-Restoration-Info to Restoration-Info to Subscription-Info and
P-CSCF-Subscription-Info. Generic extension slots, inherited grouped AVPs
and Failed-AVP also require explicit handling. A direct re-examination of
the Word XML found a `*[AVP]` extension slot in SIP-Auth-Data-Item
section 6.3.13; the earlier extraction incorrectly missed it. All nested
extension content in that authentication group remains subject to
same-length zeroing when safely classifiable, or fail-closed capture.

To close the F19 dictionary gate, compare each command and reachable grouped
grammar with the pinned standards, identify which optional fields are
deferred, and verify the codes, types, effective Vendor-Ids, M/V flags,
cardinalities, conditional rules and enum/flag values needed by the supported
profile. Include referenced RFC and ETSI definitions. Resolve the apparent
RTR-Flags and OC-OLR grammar anomalies against the visual sources, verify
transitive inheritance and compiler output on pinned OTP, and record a
reviewed sensitivity classification for every AVP the implementation can
process or persist. Unknown extensions remain fail-closed in captures. This
work has not been done; neither the extraction nor the synthetic RTR probe
is conformance evidence.

### F19 disposition for optional extensions

**Decision:** The user postponed implementation support for the optional
extensions listed in the [feature specification](./spec.md#deferred-cx-avp-extensions).
The missing definitions and grammar entries identified above are therefore
not F19 feature deliverables or acceptance requirements. This changes their
scope disposition; it does not establish their standards conformance or
remove the need to review the in-scope Cx command and grouped grammars.

Relay and proxy must not silently strip a received extension. Forwarding is
limited to behavior permitted for the role by the base protocol; unsupported
mandatory AVPs receive the required protocol outcome. Middleware must not
claim support for a feature that depends on a deferred AVP. Deferred AVPs
that can appear in F19 traffic remain within the privacy boundary: unknown
or unclassifiable data is not logged or persisted in captures, and known
authentication material is never captured in clear. `Failed-AVP` remains
in scope in application answers and generic protocol-error answers.
Its application-answer cardinality is now reflected in the comparison
dictionary; validation and wire-level construction remain open.

### Relationship to IMS restoration procedures

The restoration-data row is related to
[Release 19 TS 23.380 V19.1.0](https://www.etsi.org/deliver/etsi_ts/123300_123399/123380/19.01.00_60/ts_123380v190100p.pdf),
not a description of every deferred AVP. TS 23.380 sections 4.6.2-4.6.4
cover S-CSCF restoration information, registration-expiration time and
UE/P-CSCF subscription information backed up through SAR. The corresponding
TS 29.229 definitions include `P-CSCF-Subscription-Info` (§6.3.70),
`Registration-Time-Out` (§6.3.71) and the failed-P-CSCF group and address
AVPs (§§6.3.74-6.3.76). Those listed optional fields are postponed in F19.
This does not postpone the entire `SCSCF-Restoration-Info` group or assert
that all of its current F19 members are out of scope.

The other deferred rows have different purposes: DRMP and Load are priority
and load/overload extensions, while Alternate-Digest AVPs and
Line-Identifier carry authentication or access-line data. F19 does not
implement or claim complete TS 23.380 restoration-procedure support.

## Dictionary inheritance

**Decision:** Use OTP `indirect_inherits` for shared AVPs where the reviewed
inheritance graph requires recursive inheritance, and test the compiled
dictionary's effective vendor, flags, types, enum and group behavior.

**Rationale:** The
[OTP dictionary documentation](https://www.erlang.org/doc/apps/diameter/diameter_dict.html)
and [compiler documentation](https://www.erlang.org/doc/apps/diameter/diameter_make.html)
describe recursive inheritance and warn that vendor overrides on
intermediate dictionaries do not propagate as a simple inherited override.
The defining dictionary's vendor and the current dictionary's overrides
must be checked. Compiler tests on the pinned OTP version remain required.

**Alternatives considered:** Blindly copying the comparison dictionary or
assuming every intermediate vendor override propagates risks incorrect
wire identities. Duplicate AVP definitions also risk drift.

The successful draft compile described above loads the named inherited
modules before compiling. It is not verification of the full reviewed
dependency graph or its effective grouped, extension and enum behavior.

On OTP 29.1.2, a follow-up compile of the updated comparison dictionary
loaded `rfc7683_oc`, `rfc7944` and `etsi` before compiling
`ts29229_cx` with `indirect_inherits`. It confirmed Application-Id 16777216,
Vendor-Id 10415, all six zero-or-one `Failed-AVP` declarations, zero-or-one
`RTR-Flags` in RTR, required `Destination-Host` in RTR and one `Session-Id`
in RTA. These are generated `avp_arity/2` assertions, not a wire test.

Before the explicit child imports, the Cx module returned generic `AVP`
for `OC-Sequence-Number` (624, no Vendor-Id) and named `OC-OLR` children
failed to encode on OTP 29.1.2. The comparison dictionary now explicitly
imports `OC-Feature-Vector`, `OC-Sequence-Number`, `OC-Report-Type`,
`OC-Reduction-Percentage` and `OC-Validity-Duration` from `rfc7683_oc`.
With the same `indirect_inherits` setting, a synthetic MAA then
round-tripped both overload groups and nested `SIP-Digest-Authenticate`
inside `SIP-Auth-Data-Item`. Keep grouping context in the capture classifier:
recognizing a child by its code and vendor is not enough to determine
its treatment in an authentication group or `Failed-AVP`.

The [Release 19 rendering of clause 6.3.61](https://itecspec.com/3gpp/29.229/s/6.3.61)
lists the RFC 7683 members with the same occurrence markers and adds
optional `OC-Reg-Timer-Ext`. F19 deliberately postpones that child, not
the entire group. This supports using the RFC grammar for the supported
subset but does not prove that the imported group safely accepts or
preserves a received occurrence of the deferred child.

### Referenced dictionary definitions

The following source checks reduce the external-inheritance unknowns, but
do not establish the complete Cx dictionary review:

| Definition | Source and checked facts | Remaining Cx work |
|---|---|---|
| Overload control | [RFC 7683 sections 7.1-7.8](https://www.rfc-editor.org/rfc/rfc7683#section-7.1): OC-Supported-Features 621, OC-OLR 623 and their child AVPs 622 and 624-627 use no Vendor-Id. RFC 7683 forbids V and leaves M to the application. | TS 29.229 sections 6.3.60-6.3.61 include Cx-specific OC-OLR grammar, including OC-Reg-Timer-Ext. Verify the effective group and its flags rather than inheriting the base RFC grammar unchanged. |
| Load | [RFC 8583 section 7](https://www.rfc-editor.org/rfc/rfc8583#section-7.1): Load 650 groups optional Load-Type 651, Load-Value 652, SourceID 649 and extension AVPs; V is prohibited. [RFC 8581 section 7.3](https://www.rfc-editor.org/rfc/rfc8581#section-7.3) defines SourceID 649 as a DiameterIdentity identifying the inserting node. | Confirm the applicable SourceID and Cx flag rules, nested privacy treatment and the actual inherited grammar. The current Cx draft does not load the Load dictionary. |
| DRMP | [RFC 7944 sections 9.1-9.2](https://www.rfc-editor.org/rfc/rfc7944#section-9.1): code 301, Enumerated, values 0-15; V is prohibited. | The draft's RFC 7944 dictionary declares a nonzero default vendor, but the compiled DRMP header in the earlier probe has no V bit or Vendor-Id. Verify the reviewed inheritance graph and Cx-specific flags. |
| Framed AVPs | [RFC 4005 section 6.11](https://www.rfc-editor.org/rfc/rfc4005#section-6.11): Framed-IP-Address 8 and Framed-IPv6-Prefix 97 are OctetString; Framed-Interface-Id 96 is Unsigned64; M is required and V prohibited. | Verify the full [RFC 3162 section 3.3](https://www.rfc-editor.org/rfc/rfc3162#section-3.3) prefix encoding and nested capture behavior. |
| Digest AVPs | [RFC 4740 section 9.5.6](https://www.rfc-editor.org/rfc/rfc4740#section-9.5.6) imports the RFC 4590 digest attributes; TS 29.229 table 6.3.0.1 gives the Cx types and flags. Digest-HA1 is authentication-sensitive. | The Diameter type treatment in the external specifications and the OTP example's different type and QoP spelling need further review. Do not silently substitute the example dictionary. |
| Line-Identifier | TS 29.229 section 6.3.42 identifies code 500, OctetString and ETSI Vendor-Id 13019; section 6.3.13 permits repeated instances inside SIP-Auth-Data-Item. The [ETSI allocation registry](https://portal.etsi.org/pnns/Protocol-Specification-Allocation/diameteravpcodeallocation) corroborates the code and vendor namespace. [ETSI ES 283 035 V1.1.1](https://www.etsi.org/deliver/etsi_es/283000_283099/283035/01.01.01_60/es_283035v010101p.pdf) identifies TS 183 033 as the definition source, but describes a different interface. | Determine the Cx-specific M/V flag rules from the applicable source and verify them in OTP; do not assume the rules of another interface apply. |

### Pinned table and value-domain verification

The public ETSI PDF for TS 29.229 V19.1.0 was read directly. A comparison of
Table 6.3.0.1 (printed pages 22–23) with the local definitions in the
comparison dictionary matched all **62** 3GPP and Digest rows on AVP code,
type and selected outgoing M/V bits. Table 6.3.0 supplies Vendor-Id 10415
for V-set Cx definitions; Digest rows prohibit V. `Supported-Features`
requires V and permits M; the comparison dictionary sends it with M
clear. Confirmed separately in the table: the two vendorless overload
groups prohibit both M and V. Do not match them by AVP code alone: codes
621 and 623 also identify distinct V-set Cx AVPs. Table Note 1a's
receiver M-bit rule remains separate from these outgoing metadata checks.

| Value field | Pinned clause | Supported numerical domain or bit |
|---|---|---|
| Server-Assignment-Type | 6.3.15 | 0–11 on Cx; the shared enum's 12–14 are not used on Cx. |
| Reason-Code | 6.3.17 | 0 permanent termination; 1 new server assigned; 2 server change; 3 remove S-CSCF. |
| User-Authorization-Type | 6.3.24 | 0 registration (default), 1 deregistration, 2 registration and capabilities. Individual procedures constrain which values apply. |
| User-Data-Already-Available | 6.3.26 | 0 not available, 1 already available. |
| Originating-Request | 6.3.34 | 0 originating; absence is distinct from the present value. |
| Loose-Route-Indication | 6.3.45 | 0 not required, 1 required. |
| Multiple-Registration-Indication | 6.3.51 | 0 no, 1 yes. |
| Session-Priority | 6.3.56 | 0–4; 0 is highest. |
| Priviledged-Sender-Indication | 6.3.58 | 0 not privileged, 1 privileged. |
| UAR-Flags / LIA-Flags | 6.3.44 / 6.3.59 | Bit 0: emergency registration / PSI direct routing. |
| SAR-Flags / RTR-Flags | 6.3.63 / 6.3.69 | Bit 0: P-CSCF restoration indication / reference location information change. SAR-Flags is only applicable to assignment type 3 or 8. |

For these four flag AVPs, local senders clear undefined bits; receiving
endpoints discard undefined bits, which does not authorize an agent to
rewrite a transparently forwarded AVP. Apply the Cx procedure's AVP
conditions separately from enum decoding. The Framed AVPs' codes and
types are corroborated by RFC 4005, but TS 29.229 §6.3.54 explicitly
requires the inner IPv6 prefix encoding from RFC 3162. Matching the
`OctetString` type is not evidence that the inner encoding was reviewed.

#### Independent Framed-IPv6-Prefix wire check

TShark 4.6.9 decoded five synthetic Diameter AVP 97 values nested inside
Cx `SIP-Auth-Data-Item` (vendor 10415, code 612). It identified the first
value octet as reserved (`00` in every vector), the second as the prefix
length in bits, and the remaining octets as the IPv6 prefix in network
byte order. It decoded `/0` (`00 00`), `/64` (`00 40 20 01 0d b8 00 00
00 00`), `/65` with either nine prefix octets or 16 zero-extended prefix
octets, and `/128` with 16 prefix octets. The `/65` vectors both decoded
to `2001:db8:0:0:8000::`; the low seven bits of their ninth prefix octet
were zero. These are **AVP value** octets: no RADIUS attribute header is
included, and Diameter alignment padding sits outside the AVP Length.

This independently checks the layout and sample lengths; it does not
establish which malformed encodings must be rejected. TS 29.228 V19.2.0
§7.9.11 refers to TS 29.229 rather than restating the value format. Direct
normative verification of RFC 3162 §3.3 remains open. This offline probe
does not establish live SCTP or F17 capture behavior.

## Transit classification and configuration ownership

**Decision:** Model the proposed Cx transit designation as peer
configuration, defaulting to false, rather than as an independent
authorization or live-state store. Peer admission and partner authorization
remain mandatory even when the designation is true.

**Rationale:** The existing F10 schema classifies peer fields as warm, and
`opendsc_config:peer_revisions/2` retains a revision only when the complete
peer value is unchanged. Extending the validated peer value therefore gives
the designation a natural place in the existing snapshot, change and
revision boundary. This observation does not prove that the new field is
already propagated or that an in-flight retry sees a retired authorization.
Implement and test publication, rollback, persistence and revocation using
the F10 and F12 contracts before acceptance.

**Alternatives considered:** Inferring transit eligibility from a route or
application capability would permit unclassified peers; using a separate
store or treating the flag as authorization would bypass existing ownership
and screening boundaries.

## Privacy classification

**Decision:** Apply the project privacy policy to the reviewed Cx message
and AVP inventory; the standards define contents and wire properties, not
the project's capture sensitivity labels.

**Rationale:** TS 29.229 clauses 6.3.7, 6.3.10-6.3.13, 6.3.27-6.3.28,
6.3.36 and 6.3.41 describe profile or authentication-bearing fields,
including nested authentication structures. They do not themselves define
the local masking and export policy.

**Alternatives considered:** Treating `May Encr.` or AVP flags as a privacy
classification is not sufficient. Treating an unknown extension as safe
would violate fail-closed capture requirements.

| Field | Initial project classification | Capture treatment |
|---|---|---|
| User-Name, Public-Identity | Subscriber identifier | Mask by default; only the F17 authorized, audited, bounded subscriber exception can unmask |
| User-Data and other verified subscriber profiles | Subscriber profile | Mask in both modes |
| SIP-Auth-Data-Item | Grouped authentication material | Recursively zero all safely parsed leaf values at original length, preserving headers and group structure, in both modes |
| SIP-Authenticate, SIP-Authorization, Confidentiality-Key, Integrity-Key | Authentication material | Same-length zero replacement in both modes |
| SIP-Authentication-Context, SIP-Digest-Authenticate, Digest-HA1, Alternate-Digest-HA1 | Authentication material, conservatively classified by project policy | Zero values in both modes; recursively zero all leaves of grouped fields |
| Framed-IP-Address, Framed-IPv6-Prefix, Framed-Interface-Id | Subscriber network addressing | Mask in both modes; inside SIP-Auth-Data-Item, apply the stricter recursive same-length zeroing rule |
| Call-ID-SIP-Header, From-SIP-Header, To-SIP-Header, Contact, Path, Record-Route | Subscriber signaling and topology | Protect in both modes, including when nested in restoration/subscription AVPs; the subscriber exception does not expose these values |
| Reason-Info | Free text that may contain sensitive data | Mask in both modes if safely parsed; otherwise fail closed |
| Proxy-Info / Proxy-State; Error-Message | Opaque peer state or untrusted free text (RFC 6733 §§6.7, 7.3) | Treat as confidential in both modes; do not infer safety from base-protocol ownership |
| OC-Supported-Features / OC-Feature-Vector; OC-OLR / OC-Sequence-Number, OC-Report-Type, OC-Reduction-Percentage, OC-Validity-Duration | Typed overload-control metadata (RFC 7683 §7) | No subscriber exception needed for these recognized scalar fields outside stricter contexts; recurse into each group, and fail closed for an unclassified child |
| Failed-AVP | Error wrapper; inherits the contained value's sensitivity | Recurse with enclosing group context; if malformed contents cannot be classified or safely redacted, omit the capture record |
| Unknown, malformed or unclassifiable content | Unknown | Do not persist the offending content; report capture failure |

The base-protocol `Session-Id` is also security-sensitive under
[RFC 6733 section 13.3](https://www.rfc-editor.org/rfc/rfc6733#section-13.3);
mask it in diagnostic values and captures even though it is not itself an
IMS public or private identity.

Additional privacy review identifies `Wildcarded-Public-Identity` and
`Wildcarded-IMPU` (sections 6.3.35 and 6.3.43), grouped associated and
emergency identities (sections 6.3.33, 6.3.50 and 6.3.57), and
`Line-Identifier` (section 6.3.42) as identity-bearing. Treat
`Contact`, `Path`, SIP dialog headers, subscription and restoration groups,
and their nested content as sensitive (sections 6.3.46-6.3.49, 6.3.52
and 6.3.70); `Reason-Info` is free text and is not presumed safe
(section 6.3.18). `Failed-AVP` and OTP decode-error structures can contain
copies of offending AVPs: neither may bypass classification or be logged
as raw terms. A complete review must classify every reachable member, not
just these examples.

The planned capture classifier must resolve effective wire identities by
`{Vendor-Id, AVP-Code}` after inheritance, account for the sensitivity of
each containing group and nested extension, and fail closed for absent or
unsafe classifications. Authentication groups retain the stricter
requirement to zero every leaf at its original length. Do not equate an
AVP being known to the dictionary with approval to log its value: the
existing event allowlist remains the logging boundary.

### Capture policy for the comparison profile

The following inventory assigns a capture action to the named command
fields, reachable group members and base error fields. It is a project
policy against the current comparison dictionary, not approval of that
dictionary's wire metadata. Bind the eventual allowlist to reviewed wire
identities and group paths, not to names supplied at runtime.

| Class | Fields | Default / audited subscriber mode |
|---|---|---|
| Subscriber identity | `User-Name`, `Public-Identity`, `Wildcarded-Public-Identity` | Mask / may expose only at approved identity paths; never exempt under authentication or `Failed-AVP`. |
| Authentication | `SIP-Auth-Data-Item`, `SIP-Digest-Authenticate`, `SIP-Item-Number`, `SIP-Authentication-Scheme`, `SIP-Authenticate`, `SIP-Authorization`, `SIP-Authentication-Context`, `Confidentiality-Key`, `Integrity-Key`, `Digest-Realm`, `Digest-QoP`, `Digest-Algorithm`, `Digest-HA1` | Same-length zeroing / same-length zeroing, recursively for groups including typed children that would otherwise be allowed. |
| Protected data | `Session-Id`, `User-Data`, `Visited-Network-Identifier`, `Framed-IP-Address`, `Framed-IPv6-Prefix`, `Framed-Interface-Id`, `Path`, `Contact`, `Call-ID-SIP-Header`, `From-SIP-Header`, `To-SIP-Header`, `Record-Route`, `Initial-CSeq-Sequence-Number`, `Reason-Info`, `Proxy-State`, `Error-Message` | Mask / mask, with authentication context taking priority. Do not copy opaque values into diagnostics. |
| Network or subscription identifiers | `Origin-Host`, `Origin-Realm`, `Destination-Host`, `Destination-Realm`, `Route-Record`, `Proxy-Host`, `Error-Reporting-Host`, `Server-Name`, `Primary-Event-Charging-Function-Name`, `Secondary-Event-Charging-Function-Name`, `Primary-Charging-Collection-Function-Name`, `Secondary-Charging-Collection-Function-Name`, `WebRTC-Authentication-Function-Name`, `WebRTC-Web-Server-Function-Name` | Mask / mask. Capture policy does not alter wire routing or the existing allowlist for configured operational metadata. |
| Typed protocol metadata | `Auth-Application-Id`, `Acct-Application-Id`, `Vendor-Id`, `Auth-Session-State`, `Origin-State-Id`, `Result-Code`, `Experimental-Result-Code`, `Mandatory-Capability`, `Optional-Capability`, `SIP-Number-Auth-Items`, `Server-Assignment-Type`, `Reason-Code`, `User-Authorization-Type`, `User-Data-Already-Available`, `Feature-List-ID`, `Feature-List`, `Originating-Request`, `UAR-Flags`, `Loose-Route-Indication`, `Multiple-Registration-Indication`, `Session-Priority`, `Priviledged-Sender-Indication`, `LIA-Flags`, `SAR-Flags`, `RTR-Flags`, `OC-Feature-Vector`, `OC-Sequence-Number`, `OC-Report-Type`, `OC-Reduction-Percentage`, `OC-Validity-Duration` | Retain / retain only after validating identity, path and encoding, except in stricter group contexts. This is not a log or metrics allowlist. |
| Structural containers | `Vendor-Specific-Application-Id`, `Experimental-Result`, `Proxy-Info`, `Server-Capabilities`, `Deregistration-Reason`, `Charging-Information`, `Supported-Features`, `Supported-Applications`, `Associated-Identities`, `Associated-Registered-Identities`, `Identity-with-Emergency-Registration`, `SCSCF-Restoration-Info`, `Restoration-Info`, `Subscription-Info`, `Allowed-WAF-WWSF-Identities`, `OC-Supported-Features`, `OC-OLR`, `Failed-AVP` | Recurse / recurse. Under `Failed-AVP` never apply the subscriber exception or assume copied bytes are valid. |
| Deferred fields | `DRMP`, `Load`, `Load-Type`, `Load-Value`, `SourceID`, `OC-Reg-Timer-Ext`, `Alternate-Digest-Algorithm`, `Alternate-Digest-HA1`, `Line-Identifier`, `Failed-PCSCF`, `PCSCF-FQDN`, `PCSCF-IP-Address`, `P-CSCF-Subscription-Info`, `Registration-Time-Out` | Omit record / omit record unless independently classified and safely redacted by F17. At recognized paths alternate digest values must be zeroed; `Line-Identifier` must not be exposed and is zeroed within the auth group. This does not add feature-specific extension processing. |
| Other extensions or unsafe encodings | Generic `AVP` slots and any unexpected AVP, bad child boundary, unvalidated wire identity or ambiguous type | Omit record / omit record; emit a bounded failure reason. Never persist a partially redacted record or use the parse failure to change wire forwarding. |

Use the strictest applicable enclosing rule; no child can override an
authentication ancestor. For a structural group, including an error
wrapper, failure to parse or classify any child drops the entire capture
record. Preserve decoded AVP boundaries when masking; if the format cannot
be masked safely, drop instead. The subscriber exception never bypasses
profile, restoration payload, opaque-state or authentication rules. Assert
both modes using synthetic markers in direct leaves, nested groups,
`Failed-AVP` and generic slots, and compare the emitted and received wire
messages to prove the capture path does not modify delivery. Actual F17
persistence, expiry and trace tests remain acceptance evidence.

## Stage-2 and Cx procedures

**Decision:** Pin TS 29.228 version 19.2.0 and TS 23.228 version 19.8.0,
both Release 19, alongside TS 29.229 version 19.1.0.

**Rationale:** The official 3GPP sources are
[TS 29.228 V19.2.0](https://www.3gpp.org/ftp/Specs/archive/29_series/29.228/29228-j20.zip)
and [TS 23.228 V19.8.0](https://www.3gpp.org/ftp/Specs/archive/23_series/23.228/23228-j80.zip).
Their exact versions make test evidence reproducible.

**Alternatives considered:** Assuming that a newer revision has the same
procedures, or describing synthetic flows as independent interoperability.

TS 23.228 sections 5.2.2.3 and 5.2.2.4 describe registration with an
I-CSCF Cx query/selection and an S-CSCF Cx put/pull; the re-registration
procedure permits an optimization that omits the latter. These sections
do not themselves show MAR. TS 29.228 section 6.3 describes the S-CSCF's
authentication-data request. Do not claim that TS 23.228 alone specifies
the connected sequence or that every registration requires SAR.
TS 29.228 section 6.1.4 describes LIR location queries; sections 6.1.3
and 6.2.2 describe HSS-initiated deregistration and profile updates.

For authentication research, select
[TS 33.203 V19.1.0](https://www.3gpp.org/ftp/Specs/archive/33_series/33.203/33203-j10.zip).
Its section 6.1.1 describes an initial IMS-AKA registration, including
authentication-vector retrieval and a second I-CSCF query after the
challenge. TS 29.228 table A.2.1 maps Cx-AV-Req to MAR, Cx-Query to UAR
and Cx-Put/Cx-Pull to SAR; section 6.3.1 describes authentication-pending
state during MAR. Extracted labels in
[TS 29.228 V19.2.0 Figure A.4.1.1](https://www.etsi.org/deliver/etsi_ts/129200_129299/129228/19.02.00_60/ts_129228v190200p.pdf)
show an example initial registration with UAR/UAA at steps 3-4, MAR/MAA at
6-7, a second UAR/UAA at 13-14, and SAR/SAA at 18-19. Use this sequence
for the connected synthetic example, not as a rule for every registration.
Figure A.4.2.1 shows a re-registration example without MAR.

TS 33.203 section 6.1.1 also describes a pending-state Cx-Put before
authentication-vector retrieval. Mapping that operation to the MAR's
authentication-pending state in TS 29.228 section 6.3.1 is an inference,
not an explicit cross-standard equivalence. TS 29.228 section 6.3.1 says
MAR sets an authentication-pending flag for applicable schemes, section
6.1.2.1 says SAR clears it on success, and section 6.1.1.1 describes UAR
behavior while it is set. These facts do not establish that the TS 33.203
registration flag is the same operation. F19's Stage-2 verification is
limited to the pinned TS 29.228 Figure A.4.1.1 connected Cx example and the
TS 23.228 registration context; it does not implement or claim conformance
to the TS 33.203 IMS-AKA pending-state procedure. That cross-standard
mapping is not a planning gate unless F19 scope is expanded. Do not assert
that the selected example exhaustively resolves every authentication
variant or forbids an earlier SAR. The test requires the stated exchanges
in order but need not forbid an additional pre-MAR SAR.

TS 29.229 sections 5.3-5.4 specify no maintained application session state,
exclude Authorization-Lifetime and Session-Timeout, and require SCTP.
Conformance acceptance therefore requires SCTP-capable Linux tests;
TCP-only evidence is supplementary. Generic protocol-error answers must
be evaluated against the applicable base-protocol grammar.

### Procedure constraints beyond the command grammar

The [pinned TS 29.228 V19.2.0](https://www.etsi.org/deliver/etsi_ts/129200_129299/129228/19.02.00_60/ts_129228v190200p.pdf)
clause 6 introduction makes the procedural tables more restrictive than
the ABNF where applicable: the endpoint reports a missing mandatory or
applicable conditional field with `DIAMETER_MISSING_AVP` and `Failed-AVP`.
A conditional field present outside its condition is not automatically
an error; the procedure must explicitly specify that outcome. Each Cx
application-answer table requires a result even though the TS 29.229
command grammar marks each result carrier optional individually. Use
base `Result-Code` for base outcomes and `Experimental-Result` with
3GPP Vendor-Id for Cx experimental outcomes, including the experimental
success outcomes defined for UAA and LIA. Do not apply this Cx result
envelope to generic E-bit answers.

| Pair | TS 29.228 source | Checked rule and test boundary |
|---|---|---|
| UAR/UAA | 6.1.1 and Tables 6.1.1.1-2 | Test registration with absent or explicit `REGISTRATION` type, and subsequent registration with the assigned `Server-Name`. The HSS owns identity association and registration state; a relay or proxy cannot infer either. |
| SAR/SAA | 6.1.2 and Tables 6.1.2.1-2 | `REGISTRATION` requires one `Public-Identity`; do not apply that limit to all deregistration variants. Exercise successful profile transfer and a negative registration case with excessive identities. Model profile availability and S-CSCF assignment as backend decisions. |
| LIR/LIA | 6.1.4 and Tables 6.1.4.1-2 | `Public-Identity` is required. Test a registered subscriber's success with assigned `Server-Name` and no `Server-Capabilities`. The HSS determines whether a lookup matches a wildcard or requires unregistered service. |
| MAR/MAA | 6.3 and Tables 6.3.1-2, 6.3.4-5, 6.3.7 | MAR's `SIP-Auth-Data-Item` requires a scheme; AKA synchronization failure is a condition for request `SIP-Authorization`. A successful MAA requires subscriber identities and the item count; a zero or absent count excludes auth-data items. Verify scheme-specific fields without putting authentication decisions or vector generation in the node. |
| RTR/RTA | 6.1.3 and Tables 6.1.3.1-2 | The procedural table explicitly requires `Destination-Host` and lists `RTR-Flags` as optional, independently supporting the chosen grammar. `NEW_SERVER_ASSIGNED` requires `Public-Identity`; emergency deregistration exceptions and their returned identities belong to the S-CSCF endpoint. |
| PPR/PPA | 6.2.2.1-2 and Tables 6.2.2.1-2 | PPR requires the named `Destination-Host` and at least one update group or payload. See the table/prose discrepancy below. Only the HSS knows which data changed, and the S-CSCF owns applying the update. |

The pinned TS 29.228 V19.2.0 PDF was checked directly for all six pairs
(printed pages 14–39). Table 6.2.2.1 includes
`Allowed-WAF-WWSF-Identities` among the four PPR payload choices, whereas
§6.2.2.1 lists only the other three. §6.5.2.5 explicitly describes
pushing changed WAF/WWSF identities. For F19, preserve the table-based
presence rule on the receiving/forwarding path: do not reject a push
solely because WAF/WWSF is its only update group. Reject a push with
none of the four according to the missing-AVP policy. Use a synthetic
HSS backend PPR with `User-Data` for the required positive acceptance
exchange, satisfying both readings without adding unrelated data to a
real update. This is a project resolution, not an official correction.

For UAA, distinguish returning an assigned `Server-Name` from capability
information for selection. In LIA, the name can be an AS for PSI direct
routing, not necessarily an S-CSCF; wildcard matching and target choice
are HSS decisions. The endpoint knowledge which makes `Destination-Host`
conditional on UAR/SAR/LIR/MAR cannot be inferred by an intermediary.
Apply only observable rules at the edge, including the MAR scheme and
MAA item count and scheme-dependent shape. Do not infer AKA
resynchronization from opaque data or generate vectors in the node.

| Authentication path | Pinned TS 29.228 condition | Boundary |
|---|---|---|
| MAR `SIP-Auth-Data-Item` | Table 6.3.2 requires the scheme, excludes `SIP-Authentication-Context` for IMS-AKA, and permits `SIP-Authorization` only for IMS-AKA synchronization failure. | Check scheme and incompatible fields; only the endpoint knows why the request was formed. |
| Successful MAA | Table 6.3.4 requires public/private identity and the item count; absent or zero count excludes items. TS 29.229 §6.3.8 defines the count as the actual number in the answer. | Compare the explicit count with decoded occurrences without examining secret values. |
| MAA IMS-AKA item | Table 6.3.5 requires the scheme and confidentiality key, restricts authenticate/authorization/integrity fields to IMS-AKA, and restricts item numbers to IMS-AKA. Item numbers are required when multiple items have significant processing order. | Do not infer ordering significance or add a new ordering to forwarded items. |
| MAA Digest item | Tables 6.3.5 and 6.3.7 restrict `SIP-Digest-Authenticate` to SIP Digest and define required realm, QoP and HA1, with optional algorithm. Alternate fields remain deferred. | Verify known group structure and zero every leaf in both capture modes. |
| MAA bundled authentication | Table 6.3.5 restricts Line-Identifier to NASS bundled and Framed fields to GPRS-IMS bundled. IPv4 uses the IPv4 field; IPv6 uses the prefix; interface ID applies only when IPv6 prefix alone is not unique. | Address availability and prefix uniqueness are endpoint facts. The referenced inner prefix encoding remains unverified. Keep all nested values protected. |

For capture, bind class lookup to the Cx application/header kind, command
and full enclosing path of effective `{Vendor-Id, AVP-Code}` keys.
Select the typed base error grammar for E-bit answers, not the Cx answer
with the same command code. A known deferred or unexpected path does
not become an allowlist entry because its code resolves in a dictionary.
For a `Failed-AVP` child classify from the enclosed wire identity and
the preserved containing-group path; if that does not establish a safe
action, omit the record. An approved subscriber-identifier path in the
normal grammar is not an unmasking approval for copies in `Failed-AVP`.

#### SAR/SAA assignment and profile rules

TS 29.228 Table 6.1.2.1 requires exactly one `Public-Identity` except
for Cx assignment types 4, 5, 6, 7, 8 and 11. For those six types accept
multiple public identities, and require at least one if `User-Name` is
absent. For an exact-one violation use 5005 for an absent public identity
and 5009 for an excess, identifying the first excess in `Failed-AVP`
(§6.1.2.1 step 3 and RFC 6733 §7.5); test registration with two public
identities and deregistration with two. TS 29.229 §6.3.15 defines 0–11
for Cx. Values 12–14 exist in the shared enumeration but are explicitly
not used on Cx; dictionary decoding alone is insufficient to validate
the Cx domain. Do not infer identity association, whether a private
identity was available when the request was formed, or HSS assignment
from the AVP count.

TS 29.228 §6.6 governs successful profile delivery for assignment types
0–3. With data not available the HSS supplies the applicable profile and
charging information plus subscribed and supported WAF/WWSF identities;
with data already available it may omit or resend the data. Other
assignment types must not use that availability flag for processing.
The backend fixture should exercise both availability branches; the
edge must not reject an allowed refresh, require a profile on failure,
or infer subscription and registration state. Assignment conflicts,
public user versus service identity eligibility, implicit identity sets,
and feature-negotiated restoration belong to the endpoints. TS 29.228
§6.1.2.1 describes decisions using Cx result names even where prose
says “Result-Code”; TS 29.229 §6.2 governs the wire carrier.

TS 29.229 §§6.2, 6.2.1 and 6.2.2 put their defined 2xxx successes and
5xxx failures inside `Experimental-Result` with Vendor-Id 10415 and
without `Result-Code`. For example, Cx 2001 is first registration and
base 2001 is `DIAMETER_SUCCESS`; Cx 5009 is unsupported user data and
base 5009 is excessive AVP occurrences; Cx 5012 is serving-node feature
unsupported (§6.2.2.12) and base 5012 is unable to comply. Compare
namespace plus code, not the integer alone. Require one result carrier
on Cx application answers; a generic E-bit answer uses the RFC 6733
§7.2 grammar instead. Do not use the draft `@define Result-Code`
heading as a result-code namespace.

## Routing and failure constraints

**Decision:** Apply the F6 model only where it is consistent with the Cx
and base-protocol rules. A configured authorized transit agent may carry
RTR/PPR with the named destination unchanged, but is not a license to
retry after every direct-destination failure.

**Rationale:** TS 29.229 section 5.5 requires HSS-originated requests to
include Destination-Host and Destination-Realm. RFC 6733 section 5.5.4
calls for failover to an alternate agent when possible; when it is not
possible, it requires an E-bit answer with base Result-Code 3002. The RFC
gives an unavailable final destination as an example of an impossible
alternate. Section 6.1.9 governs forwarding changes and section 6.2.2
limits modifying failure answers.

**Alternatives considered:** Unconditional F6 fallback without proving a
path to the fixed destination would conflict with the cited rule. Trusting
an unclassified peer as a transit agent would weaken the requested target
restriction.

Distinguish base Result-Code 5012 (`DIAMETER_UNABLE_TO_COMPLY`) from the
Cx Experimental-Result-Code 5012, which has a different application-specific
meaning. The F13 crash/invalid-result and timeout decisions need explicit
standards and OTP checks, especially whether base 3004 is permitted for a
particular deadline case. F6's 3003 no-route behavior must also be compared
with RFC 6733 section 7.1.3's realm-not-served definition; do not assume
every application-route miss is an unrecognized realm.

In particular, the existing F6 specification returns 3003 for every
no-route match, and `opendsc_routing:attempt_plan/4` explicitly uses 3003
even for its `no_application_route` outcome in a known realm. RFC 6733
section 7.1.3 defines 3003 as an unrecognized realm; section 6.1's routing
overview describes 3002 when routing cannot deliver. Applying 3002 to a
recognized-realm Cx miss and 3003 to an unrecognized realm is a
standards-grounded interpretation, not a verified change to F6. The F19
specification selects this mapping for Cx only; tests must distinguish the
two cases and verify any additional applicable protocol rules. Both are
protocol-error answers with the E bit.

RFC 6733 section 7.1.3 says 3004 MUST be used only when a specific server
was requested and cannot provide the service; a 3004 answer MUST have the
E bit set and use the section 7.2 protocol-error grammar. F13 currently
specifies 3004 for backend deadlines and duplicate-store saturation, including
locally dispatched requests without Destination-Host. Section 6.1 describes
a realm-only request as not directed to a specific server. Whether dispatch
to a local backend is sufficient to satisfy section 7.1.3 was not established;
it must not be assumed. The user selected the conservative Cx-specific
policy: 5012 for realm-only deadline or full-store rejection, and 3004 when
the request names the local server, when the applicable answer can be formed.
Other applications retain their F13 mapping. Implement and test this explicit
exception to F13, including generic protocol-error and application-answer
construction on pinned OTP.

For base 5012, section 7.1.5 says permanent errors SHOULD use an application
answer with the E bit clear, but MAY use an E-bit-set section 7.2 answer
when composing the application-specific grammar is impossible or inefficient.
This does not establish that every attempted local Cx answer can be formed.
For 5005, Failed-AVP SHOULD be included and, if included, its missing AVP
example MUST meet the RFC's zero-filled minimum-length requirements; for
5009, Failed-AVP MUST contain the first excess occurrence. The published
RTR grammar does not itself specify Destination-Host cardinality, so these
rules do not by themselves establish the exact hostless or duplicate RTR
outcome; PPR explicitly requires Destination-Host.

The design must distinguish local F19 validation policy from RFC
requirements. RFC 6733 section 6.2.1 says an unmatched answer SHOULD be
ignored; section 6.2.2 prohibits a relay or proxy from modifying a received
failure Result-Code. F19 and F12 additionally require discarding a malformed
correlated answer without retry and completing its original request once
with a permitted local error when possible. Base 5012 is a candidate local
policy, not an RFC-mandated mapping for malformed answers. The explicit
required RTR Destination-Host in the planned dictionary implements the
user-selected local resolution of the published grammar conflict. A
synthetic OTP decoder returned 5005 for its absence and 5009 for an extra
instance, but an actual error answer, including any Failed-AVP payload,
still needs node-level verification. The local codec probe constructed
synthetic RTA bytes for base 5005 and 5009 and decoded back exactly one
`Failed-AVP` with the expected base `Destination-Host` child (zero-length
placeholder for 5005; the copied excess value for 5009). It also
round-tripped an E-bit 3002 with the RTR command code and Cx application
ID using the RFC 6733 generic answer grammar. This proves the selected
forms are representable by the pinned codec, not that the edge generates
them, delivers them over SCTP or redacts them before persistence.

### Selected local outcome and failover matrix

Use the [F12 local error precedent](../012-s6a-proxy-screening/research.md#r3-validation-local-errors-and-preservation)
without importing S6a-specific grammar or screening. A local response
uses the original transaction identifiers, one Session-Id when safely
available, ordered original Proxy-Info and the local origin fields
(RFC 6733 §6.2). Never fabricate missing correlation fields to force
an application-format answer.

| Case | Cx decision | Required assertion |
|---|---|---|
| Hostless or duplicate RTR (also required singleton host in PPR) | No dispatch. Base 5005 for absence; base 5009 for excess. Prefer the E-clear Cx answer when valid; §7.1.5 allows an E-bit §7.2 answer if the application answer cannot be composed. Use one `Failed-AVP`: zero-filled minimum example for absence, first excess AVP for duplication. | Assert zero downstream deliveries and inspect the correlated result, E bit, and `Failed-AVP` child. |
| Other validated request AVP failures | Apply the established RFC 6733 §§7.1.5 and 7.5 error, including 5001 (unsupported mandatory at a role that must understand it), 5004 (invalid value), 5005 (missing), 5008 (prohibited), 5009 (excess) or 5014 (invalid length). Retain containing group context for an offending child where needed. If no permissible answer can be formed, discard and report safely. | Assert the specific result and applicable error detail, with no forbidden delivery or exposed copied data. |
| Matched malformed downstream answer or invalid post-screening output | Discard, no retry. Complete the original request once with **base 5012** if possible, following F12 and RFC §§6.2.2 and 7.1.5. No `Failed-AVP` copied from the answer. | Exactly one completion, no answer to the answer, no new attempt. A valid peer failure is not rewritten into 5012. |
| Unmatched or late answer | Ignore for transaction purposes (§6.2.1); bounded diagnostic only. | No completion of another transaction, retry or answer. |
| Invalid backend response or crash | Return base 5012 if a valid response can be formed; no invented application result or `Failed-AVP`. | A payload-free backend failure event and at most one completion; no success or invalid answer forwarded. |
| Backend deadline or full in-flight store | Named local server: E-bit base 3004 (§§7.1.3, 7.2). Realm-only: base 5012, normally E clear. | Check both address forms and ensure late or duplicate backend results do not complete the request again. |
| Recognized realm without a route, or unrecognized realm without a route | E-bit base 3002 and 3003 respectively (§7.1.3). | Distinguish outcomes; neither delivers to a peer. |
| Fixed-host transport failure without an eligible alternate | E-bit base 3002 (§5.5.4); never replace the final host. | No attempt to a different S-CSCF, unclassified peer, or a peer without current authorization. |
| Pending request with a permissible transport alternate | Require an F6 candidate with a usable connection and current independent admission/authorization. For a non-final hop additionally require explicit Cx transit designation and configured onward routing for the unchanged final host; designation alone is insufficient. OTP owns transport retransmission and marks T (§§3, 5.5.4). | Observe T on the unacknowledged retransmission, unchanged end-to-end ID and `Destination-Host`, bounded attempts, and re-check live eligibility before each attempt. |
| Retry allowed by F6 after a valid peer error answer | Preserve the first triggering peer error on exhaustion under FR-004. Do not newly set T just because this is another attempt; RFC 6733 §3 forbids setting it in response to an error answer. Preserve any T already present on a forwarded incoming request as required by the same clause. This is a Cx exception to the F6 research note that marks answer-triggered retries. | With incoming T clear, a valid retry-triggering answer is followed only by an eligible attempt with T clear. Exercise this separately from transport failover and malformed-answer discard. |

The matrix selects planning behavior; the codec round-trips above do not
test any of these live routing, screening, backend or capture paths.

### Specification review evidence

| Requirements | Observable evidence |
|---|---|
| FR-001–004 | SC-001 and SC-002: both wire directions, correct command/transaction correlation and single echoed RTA Session-Id, target preservation, route outcomes and separate transport/error-triggered retry flags. |
| FR-005–006 | SC-002 and SC-007 plus the outcome matrix: inspect the error and permitted `Failed-AVP`, deny delivery, and prove that malformed or unmatched answers never trigger an answer or unrelated completion. A correlated malformed answer causes one base 5012 where safe. |
| FR-007–008 | SC-003: all middleware command directions, named and realm-only failure forms, invalid/crashed provider and duplicate/late completion. |
| FR-009–011 | SC-004 and SC-005: seed markers in the named and inherited paths, compare capture bytes in both modes, test authorization and expiry, and assert fail-closed persistence. |
| FR-012–013 | SC-006 and SC-008: compare whole generations after rejected apply and rollback; compare bounded events and alarms with the existing catalogue contracts. |
| FR-014–016 | Source-to-dictionary review and the Linux evidence required by SC-001–009, plus check that no Dx-only capability or procedure is configured or advertised. A packet classifier cannot distinguish Cx and Dx solely by their shared application ID. |

This maps the intended assertions; it does not mark the specification
quality checklist complete. The testability of the full F19 AVP profile
still depends on the pinned-source review below.

## Remaining research and acceptance gates

- **Planning:** The pinned 3GPP/Digest table metadata, Cx enum/flag
  domains and six procedural tables have been reviewed. The referenced
  RFC 3162 §3.3 inner prefix encoding was not verified; direct access
  to that reference was not authorized. The authentication table
  conditions and capture path policy are recorded above. Final approval
  of the wire-key/path inventory for a production dictionary and capture
  allowlist depends on verifying that inner encoding. Successful ETSI
  PDF reads supersede the earlier HTTP 403 from the first HTTP client;
  they do not supply the RFC definition.
- **Acceptance:** Verify live SCTP request/error/answer paths, alternate
  transit and failover flags, backend deadlines and once-only completion,
  configuration retirement, and F12/F13/F17 integration. F17 is not
  implemented; mock captures or traces cannot satisfy F19.

## RTR Destination-Host investigation

The pinned TS 29.229 clause 6.1.9 does not list Destination-Host in the
RTR command grammar, but does contain an extension AVP slot. Text
extraction of the ETSI publication and the XML of the corresponding
[3GPP TS 29.229 V19.1.0 source](https://www.3gpp.org/ftp/Specs/archive/29_series/29.229/29229-j10.zip)
agree on that omission; these are two publications of the same version,
not independent normative specifications. Both also show apparent grammar
typographical errors in RTR and RTA. A visual and clause-by-clause review
remains necessary.

[RFC 6733 section 3.2](https://www.rfc-editor.org/rfc/rfc6733#section-3.2)
describes the generic AVP grammar slot as covering an AVP not otherwise
listed in the command definition. This supports investigating
Destination-Host as an extension, but does not by itself establish the
complete cardinality, error or routing contract. The named destination is
required by TS 29.229 section 5.5, not explicitly listed in clause 6.1.9.
Verify applicable RFC rules, pinned OTP dictionary encoding/decoding and
safe handling of absent or repeated values before accepting this design.

The pinned OTP compiler source contains an `@define` dictionary section,
but the public dictionary reference does not document it. The comparison
dictionary's use of that section is not proof that the complete file
compiles on the pinned runtime; avoid depending on undocumented behavior
without a targeted compiler check and a documented justification.

An isolated OTP 29.1.2 / diameter 2.7.2 probe with a minimal RTR grammar
ending in `*[ AVP ]` found an important integration constraint. When a
raw `Destination-Host` was supplied in the extension slot, decoding with
`strict_mbit` enabled produced 5001 for an M-bit-set occurrence rather
than delivering it in the extension slot. With `strict_mbit` disabled it
decoded; M-bit-clear duplicate occurrences also decoded without an arity
error. The probe also found that the compiler rejects a required AVP
placed after an optional AVP in the literal dictionary grammar. These
results are from a throwaway synthetic dictionary, not the Cx dictionary
or a complete interoperability test. They rule out assuming that the
generic extension slot alone implements the desired strict receiver.
Do not disable strict M-bit validation globally as an unverified shortcut.

A second minimal-dictionary probe explicitly declared
`{ Destination-Host }` in RTR, implementing section 5.5's prose despite
the omission from section 6.1.9. On OTP 29.1.2 with `strict_mbit` enabled,
a standard M-bit-set occurrence round-tripped, a missing occurrence produced
5005, and a duplicate produced 5009 with the second occurrence in the
decoder error. OTP accepted an M-bit-clear occurrence, so that probe does
not prove flag conformance enforcement. The required declaration is a
user-selected reconciliation of conflicting text, not a faithful
transcription of the published RTR ABNF or proof that the omission is an
acknowledged erratum. The probe did not build and inspect the final Failed-AVP answer,
exercise a running service, or verify the production dictionary. Those
checks remain required before implementation acceptance.
