# F12 Research Decisions

**Baseline:** OTP 29.1.2 / Diameter 2.7.2, rebar3 3.28.0,
[F12 specification](spec.md), and the F10 configuration authority.
The decisions below do not claim that F10, F7, or F12 is accepted.

## R1. Dictionary provenance and completeness

**Decision:** Target 3GPP TS 29.272 Release 19, ETSI TS 129 272 V19.6.0,
for Application-Id 16777251. Build a production dictionary covering all
S6a/S6d commands and their request and answer grammars, grouped AVPs, types,
flags, vendor IDs, cardinalities and standards-permitted extensions.
Produce and review a line-by-line traceability matrix against the selected
standard and every inherited dictionary before enabling F12. Verify the
complete command inventory against the standard, not from the unreviewed
`dia/` draft.

**Evidence:** The official PDF's SHA-256 matches
`test/fixtures/s6a/README.md`. Table 7.2.2/1 identifies eight S6a/S6d
request/answer pairs with Application-Id 16777251:

| Command | Code | Request / answer clauses |
|---|---:|---|
| Update-Location | 316 | 7.2.3 / 7.2.4 |
| Cancel-Location | 317 | 7.2.7 / 7.2.8 |
| Authentication-Information | 318 | 7.2.5 / 7.2.6 |
| Insert-Subscriber-Data | 319 | 7.2.9 / 7.2.10 |
| Delete-Subscriber-Data | 320 | 7.2.11 / 7.2.12 |
| Purge-UE | 321 | 7.2.13 / 7.2.14 |
| Reset | 322 | 7.2.15 / 7.2.16 |
| Notify | 323 | 7.2.17 / 7.2.18 |

This verifies the command inventory, not the command grammars or AVP
definitions. The fixture covers only ULR/ULA and AIR/AIA;
`dia/ts29272_s6_s13.dia` is a broader draft that has not been verified line by
line. The scoped source at `dia/ts29272_s6a_s13_r19.dia` has passed the
line-by-line review recorded below and in
[`s6a-avp-traceability.csv`](s6a-avp-traceability.csv). The command table was
extracted from the matching PDF using only the Python standard library.
The draft's earlier gaps included IAB-Operation-Permission (1709,
§7.3.234), MDT-Configuration-NR (1720, §7.3.245), and the optional ULR
fields SF-ULR-Timestamp (1729, §7.3.254) and SF-Provisional-Indication
(1730, §7.3.255). The table spans more interfaces than S6a/S6d, so table
membership alone is not proof of applicability. The ULA grammar (§7.2.4)
permits Subscription-Data (§7.3.2), which permits IAB-Operation-Permission
and Trace-Data (§7.3.63); Trace-Data in turn permits MDT-Configuration-NR.
These reachable definitions and the two ULR fields have since been added to
the working draft. A name-only comparison found all 16 command definitions
but is not a review of AVP flags, cardinalities, values, conditional
requirements or inherited dictionary definitions.

An exploratory comparison of all 16 command CCFs also found no direct
field-name or bracket/repetition-marker differences after the two optional
ULR fields were added. It separates S6a/S6d from alternate S7a/S7d command
grammars, includes fields after `*[AVP]`, and normalizes whitespace in
wrapped field names. **Correction:** TS 29.272 V19.6.0 §7.2.9 includes
`[ IDR- Flags ]` in the IDR grammar; the earlier comparison missed this
spacing and incorrectly treated the commented-out dictionary entry as
matching. The entry is now enabled. This comparison is not a reviewed
traceability matrix: it does not establish AVP flags, nested definitions,
conditions, enum values or inherited AVPs.

The grouped-AVP comparison also identified reachable definitions that were
subsequently added to the working draft. In §7.3.2, Subscription-Data permits
PLMN-RAT-Usage-Control and V2X-Subscription-Data-Nr as well as
IAB-Operation-Permission. In §7.3.63, Trace-Data permits
Trace-Reporting-Consumer-Uri and MDT-Configuration-NR. These are reachable
through ULA or IDR and cannot be dismissed as unrelated interface
extensions. The comparison is preliminary and does not establish that it
found every nested definition.

A targeted check of TS 29.272 §7.3.34 found that the scoped
APN-Configuration-Profile grammar declared AVP 1719
Third-Context-Identifier but omitted it as a member. The grammar now includes
it as an optional member, matching the Release 19 clause; the dictionary test
asserts `{0, 1}` cardinality for that relationship. This is a fixed grammar
gap, not evidence that the full nested-grammar audit is complete.

A normalized member/cardinality comparison covers the scoped dictionary's
79 grouped definitions, including 61 with a corresponding TS 29.272 CCF;
the other definitions come from explicitly referenced dictionaries or
specifications. After the Third-Context-Identifier correction, the remaining
comparison differences are explained: the TS text wraps
Collection-Period-RRM-LTE across a line, and the scoped
ProSe-Subscription-Data explicitly includes ProSe-Allowed-PLMN from its
original TS 29.344 §6.3.2 definition (TS 29.272 §7.3.180 identifies that
provenance and permits other AVPs). This compares member names and
cardinalities, not conditional rules or the full set of referenced-spec
clauses.

A `pdftotext -layout` name scan of all 16 S6a/S6d command grammars and their
reachable TS 29.272 grouped-AVP grammars found 76 command-level names and 257
names including nested members. It initially found 26 candidate names not
declared or listed as inherited in the draft; the draft's
`Re-Synchronization-Info` entry is present and is not counted as a gap. The
candidates are:
Battery-Indicator,
Collection-Period-M6-NR, Collection-Period-M7-NR,
Collection-Period-RRM-NR, Event-Threshold-SINR, IAB-Operation-Permission,
MDT-Configuration-NR, NR-Cell-Global-Identity, PC5-Link-AMBR,
PDN-Connectivity-Status-Configuration, PDN-Connectivity-Status-Report,
PLMN-RAT-Usage-Control, ProSe-Permission, ProSe-Subscription-Data,
Reachability-Cause, SCEF-Reference-ID-Ext,
SCEF-Reference-ID-for-Deletion-Ext, SF-Provisional-Indication,
SF-ULR-Timestamp, Sensor-Measurement, Subscribed-ARPI,
Third-Context-Identifier, Trace-Reporting-Consumer-Uri, Traffic-Profile,
UE-PC5-QoS, and V2X-Subscription-Data-Nr. A name-level check of the current
draft finds all 26 candidates declared or inherited. This remains an
exploratory scan only; it does not prove complete grammar closure or compare
codes, types, flags, cardinalities, or conditions.

The Release 19 text explicitly points some reachable AVPs to other
specifications instead of defining their code/type here: TS 29.336 covers
Traffic-Profile, PDN-Connectivity-Status-Configuration/Report,
Battery-Indicator, and the extended SCEF reference IDs; TS 29.128 defines
Reachability-Cause; TS 29.344 defines ProSe-Subscription-Data and
ProSe-Permission; and TS 32.422 defines the MDT value/grammar semantics.
The referenced documents are available in `docs/ref_specs` in this checkout
(the supplied path was `docs/refs`). Their applicable clauses and definitions
must be checked against every reachable use. The draft's inherited list also
needs a reference-by-reference closure review, including the nested members
of inherited grouped AVPs. The name scan is not a basis for enabling the
production dictionary.

**Cross-spec definition review:** The supplied Release 19 references confirm
the following definitions reachable from the S6a/S6d command and grouped-AVP
grammars. For the TS 29.272, TS 29.336, and TS 29.128 rows below, the source
tables require the Vendor bit and require the M bit not to be set. TS 29.344's
ProSe table requires both M and V for its ProSe AVPs; TS 29.272 table 7.3.1/2
overrides the M-bit rule for ProSe-Subscription-Data on S6a/S6d to "must not
set". Do not infer the nested members' S6a/S6d flag rules from either parent.

| Definition | AVP-Code | Type | Source |
|---|---:|---|---|
| Subscribed-ARPI | 1708 | Unsigned32 | TS 29.272 §7.3.233, table 7.3.1/1 |
| IAB-Operation-Permission | 1709 | Enumerated | TS 29.272 §7.3.234, table 7.3.1/1 |
| V2X-Subscription-Data-Nr | 1710 | Grouped | TS 29.272 §7.3.235, table 7.3.1/1 |
| UE-PC5-QoS | 1711 | Grouped | TS 29.272 §7.3.236, table 7.3.1/1 |
| PC5-QoS-Flow | 1712 | Grouped | TS 29.272 §7.3.237, table 7.3.1/1 |
| 5QI | 1713 | Integer32 | TS 29.272 §7.3.238, table 7.3.1/1 |
| PC5-Flow-Bitrates | 1714 | Grouped | TS 29.272 §7.3.239, table 7.3.1/1 |
| Guaranteed-Flow-Bitrates | 1715 | Integer32 | TS 29.272 §7.3.240, table 7.3.1/1 |
| Maximum-Flow-Bitrates | 1716 | Integer32 | TS 29.272 §7.3.241, table 7.3.1/1 |
| PC5-Range | 1717 | Integer32 | TS 29.272 §7.3.242, table 7.3.1/1 |
| PC5-Link-AMBR | 1718 | Integer32 | TS 29.272 §7.3.243, table 7.3.1/1 |
| Third-Context-Identifier | 1719 | Unsigned32 | TS 29.272 §7.3.244, table 7.3.1/1 |
| MDT-Configuration-NR | 1720 | Grouped | TS 29.272 §7.3.245, table 7.3.1/1 |
| Event-Threshold-SINR | 1721 | Unsigned32 | TS 29.272 §7.3.246, table 7.3.1/1 |
| Collection-Period-RRM-NR | 1722 | Enumerated | TS 29.272 §7.3.247, table 7.3.1/1 |
| Collection-Period-M6-NR | 1723 | Enumerated | TS 29.272 §7.3.248, table 7.3.1/1 |
| Collection-Period-M7-NR | 1724 | Unsigned32 | TS 29.272 §7.3.249, table 7.3.1/1 |
| Sensor-Measurement | 1725 | Enumerated | TS 29.272 §7.3.250, table 7.3.1/1 |
| NR-Cell-Global-Identity | 1726 | OctetString | TS 29.272 §7.3.251, table 7.3.1/1 |
| Trace-Reporting-Consumer-Uri | 1727 | DiameterURI | TS 29.272 §7.3.252, table 7.3.1/1 |
| PLMN-RAT-Usage-Control | 1728 | Unsigned32 | TS 29.272 §7.3.253, table 7.3.1/1 |
| SF-ULR-Timestamp | 1729 | Time | TS 29.272 §7.3.254, table 7.3.1/1 |
| SF-Provisional-Indication | 1730 | Enumerated | TS 29.272 §7.3.255, table 7.3.1/1 |
| PDN-Connectivity-Status-Configuration | 3180 | Grouped | TS 29.336 §8.4.76, table 8.4.1-1 |
| PDN-Connectivity-Status-Report | 3181 | Grouped | TS 29.336 §8.4.77, table 8.4.1-1 |
| PDN-Connectivity-Status-Type | 3182 | Unsigned32 | TS 29.336 §8.4.78, table 8.4.1-1 |
| Traffic-Profile | 3183 | Unsigned32 | TS 29.336 §8.4.79, table 8.4.1-1 |
| Battery-Indicator | 3185 | Unsigned32 | TS 29.336 §8.4.81, table 8.4.1-1 |
| SCEF-Reference-ID-Ext | 3186 | Unsigned64 | TS 29.336 §8.4.82, table 8.4.1-1 |
| SCEF-Reference-ID-for-Deletion-Ext | 3187 | Unsigned64 | TS 29.336 §8.4.83, table 8.4.1-1 |
| Reachability-Cause | 4325 | Unsigned32 | TS 29.128 §6.4.35, AVP table |
| ProSe-Subscription-Data | 3701 | Grouped | TS 29.344 §6.3.2, table 6.3.1-1 |
| ProSe-Permission | 3702 | Unsigned32 | TS 29.344 §6.3.3, table 6.3.1-1 |
| ProSe-Allowed-PLMN | 3703 | Grouped | TS 29.344 §6.3.4, table 6.3.1-1 |
| ProSe-Direct-Allowed | 3704 | Unsigned32 | TS 29.344 §6.3.5, table 6.3.1-1 |
| Authorized-Discovery-Range | 3708 | Unsigned32 | User-supplied mapping; Vendor-Id 10415; MUST set M and V |

A name-normalized comparison of the 221 AVP rows in TS 29.272 table
7.3.1/1 against the scoped source found one absent reachable definition:
Ethernet-PDN-Type-Indicator (1707, Enumerated, V with M clear), now added to
APN-Configuration. The rerun found no remaining code, type, or flag
mismatches in those rows. The complete 221-row code, name, clause, type and
M/V traceability matrix is retained in
[`s6a-avp-traceability.csv`](s6a-avp-traceability.csv). Reused-AVP M-bit
overrides from table 7.3.1/2 are audited separately below. The PDF text
extractor's `Enumerate` spelling is normalized to `Enumerated`, and its
lowercase `v` flag is normalized to `V`; the matrix records the canonical
type and flag forms used by the dictionary.

The grouped closure adds members beyond the original 26-name scan:
`PDN-Connectivity-Status-Report` requires Service-Selection and
PDN-Connectivity-Status-Type; `UE-PC5-QoS` contains PC5-QoS-Flow, whose
closure includes 5QI, PC5-Flow-Bitrates, PC5-Range, Guaranteed-Flow-Bitrates
and Maximum-Flow-Bitrates; `ProSe-Subscription-Data` contains
ProSe-Allowed-PLMN, whose grammar includes ProSe-Direct-Allowed and
Authorized-Discovery-Range. TS 29.344 §6.3.13 gives the latter's type as
Unsigned32, and the project owner supplied its mapping as code 3708,
Vendor-Id 10415, with M,V flags. This resolves the identifier, type and flag
rule for this AVP.

The supplied TS 32.422 V19.7.0 also closes value-definition gaps: §5.9a
defines Job-Type values 0–12; the draft was extended from 0–6 to include
7–12 using these definitions;
§5.10.29 defines Sensor-Measurement values 0–2; §5.10.30 defines
Collection-Period-RRM-NR values 0–4; and §5.10.34 defines
Collection-Period-M6-NR values 0–13. §5.10.35 constrains
Collection-Period-M7-NR to 1–60 minutes. These values and conditional
requirements must be represented or validated in the production dictionary
and validator, not inferred from AVP names.

TS 29.272 V19.6.0 §7.3.67 references TS 32.422 V19.7.0 §5.3 for
Trace-Depth; the latter defines values 0–8. The production dictionary now
includes all nine values, fixing decoding of valid Trace-Data. TS 29.272
§7.3.249 and TS 32.422 §5.10.35 specify Collection-Period-M7-NR values of
1–60 minutes; recursive validation rejects values outside that range.
Nested decoded-wire tests exercise both bounds and invalid values. The
validator also enforces the measurement-list requirement for immediate MDT
and the M6/M7 collection-period requirements for NR DL or UL measurements
(TS 32.422 §§5.9a, 5.10.3 and 5.10.34–35). TS 29.272 §7.3.139 defines the
most significant bit as bit 8 of the first octet; NR M6 DL/UL map to integer
bits 28/19 and M7 DL/UL to bits 29/20. Decoded-wire cases cover the job types,
both directions and simultaneous requirements; live IDRs missing either
period receive 5005 and are not forwarded. Other TS 32.422 conditional
requirements remain open.

For immediate NR MDT, TS 32.422 §§5.10.3–6 and 5.10.30 require
Collection-Period-RRM-NR for the M4 or M5 bits numbered 3 and 4 in the
first measurement octet. M1 requires Reporting-Trigger; its periodic,
event-A2 and event-A2-periodic bits are mutually exclusive. Periodic M1
also requires Report-Interval and Report-Amount. TS 29.272 §§7.3.139–140
define the most significant bit as bit 8 of the first octet; these rules
therefore use integer bits 26/27 for M4/M5, bit 24 for M1, and bits
24/25/28 for the respective trigger modes. Section 5.10.7 requires an A2
threshold for either A2 trigger and defines NR RSRP, RSRQ and SINR values
from 0 to 127. The validator accepts any of the three threshold AVPs and
uses RSRP as the representative missing AVP when none is present; it
checks each present NR threshold's range. Decoded-wire tests cover these
conditions and combinations, while live IDRs with missing RRM periods,
triggers or thresholds, or invalid thresholds, are rejected and not
forwarded. Section 5.10.30 names bits 3 and 4 but does not expressly
mention the separate UL M4/M5 bits in the measurement table; their
treatment remains an open standards question.
Other MDT conditional requirements remain open.

For the separate `MDT-Configuration` AVP, TS 29.272 §7.3.136 references
TS 32.422. Its §§5.9a and 5.10.8–9 require Logging-Interval and
Logging-Duration for logged-only and logged-MBSFN jobs. For immediate MDT,
§§5.10.3–6 require a measurement list, a reporting trigger for M1, and
Report-Interval and Report-Amount for periodic M1. Those M1 and periodic
bits occupy bit 1 of the first octet in both LTE and UMTS, corresponding to
integer bit 24 under TS 29.272 §§7.3.139–140. Decoded-wire cases cover the
logged and immediate job variants, and live malformed IDRs are rejected
without forwarding. The validator does not infer a radio-access type from
the shared MDT group; RAT-specific measurement, trigger and threshold
conditions still require further treatment. TS 32.422 V19.7.0 §5.10.4
defines LTE/NR mutual exclusion among Reporting-Trigger bits 1, 2 and 5, and
prohibits combining UMTS bit 1 with bits 3 or 4. The shared MDT group does not
provide an unambiguous RAT selector to this validator, so these checks are
deferred rather than applying a union that could reject traffic based on an
assumed RAT. Revisit when reliable RAT context is available.

TS 29.212 Release 19 is now available as ETSI TS 129 212 V19.1.0 (2026-02):
<https://www.etsi.org/deliver/etsi_ts/129200_129299/129212/19.01.00_60/ts_129212v190100p.pdf>.
Clause 5.3.31 defines RAT-Type as Enumerated and includes UTRAN (1000) and
EUTRAN (1004), the values used by the S6a loopback requests. The production
dictionary includes those two values, and codec coverage decodes both
without an error. This is not a complete RAT-Type inventory: present values
outside the local enum list produce 5004. T024 must verify the complete
TS 29.212 value domain before claiming broader enum coverage. The
QoS-Class-Identifier list remains omitted pending authoritative TS 23.203
evidence. An unlisted Enumerated value is retained in raw AVP data, but is
not exposed as a decoded integer unless represented in the enum table.

The local ETSI TS 129 272 V19.6.0 copy provides useful command syntax but does
not close those semantic gates. Table 5.2.3.1.1 (printed page 47) labels both
requested authentication-information AVPs in AIR as conditional; §7.2.5
(printed page 75) places each in square brackets. This is not enough to derive
their condition predicates, so validation must not assume either is always
required or that either can always be omitted. Likewise, the local S6a/S6d
text does not replace the missing referenced value-domain evidence for
RAT-Type or QoS-Class-Identifier. T024 remains open for those constraints and
any other conditional predicates not represented by the dictionary grammar.

A synthetic production-dictionary ULR probe found that absent mandatory
RAT-Type could raise `badarg` in generated `enumerated_avp/3` while OTP built
the missing-AVP detail, rather than returning a normal packet error. Adding
the RAT-Type enum entries makes this case return 5005. Values outside its
local enum list produce 5004; T024 remains responsible for verifying and
validating the full domain, plus request/answer decode-error translation.
The same probe found
5004 for Proxy-Info: the production source inherited
the grouped AVP but omitted its base-dictionary Proxy-Host and Proxy-State
members. Inheriting those members fixes grouped decoding. The production
dictionary is registered only with focused ULR/AIR decode coverage for these
paths; this does not claim complete dictionary validation.

**AIR constraints now enforced:** The local ETSI TS 129 272 V19.6.0
§5.2.3.1.2 (printed page 48) explicitly prohibits
Re-Synchronization-Info in both requested authentication groups and prohibits
Immediate-Response-Preferred in both groups. The validator rejects either
conflicting pair with 5004 and identifies the second group in Failed-AVP;
focused valid/invalid AIR cases exercise both constraints. Other AIR
conditionality remains open: the standalone-MME and standalone-SGSN rules depend on the sender's node type.
The optional peer `s6a_node_type` field supplies this context only when the
admitted peer's configured Origin-Host matches the request's Origin-Host.
For a directly originating standalone MME, Requested-EUTRAN-Authentication-Info
is required and Requested-UTRAN-GERAN-Authentication-Info prohibited; a
standalone SGSN has the inverse constraints. Relayed origins use an optional
partner-scoped exact Origin-Host to node-type mapping, rather than inheriting
the adjacent peer's type; unmapped origins remain unknown. The mapping is not
an authentication mechanism. The requirement for Immediate-Response-Preferred
depends on whether vectors are needed for immediate use; that predicate is
not configured and remains open. The proxy must not infer it from AVPs alone.

**Authentication-vector ordering:** TS 29.272 V19.6.0 §5.2.3.1.3
requires Item-Number in each vector when an Authentication-Info group
contains more than one E-UTRAN, UTRAN or GERAN vector. The validator
checks the combined vector count and reports a missing Item-Number as 5005.
Decoded-wire tests cover single, multiple and mixed vector types; live
relay and proxy cases discard malformed correlated answers and do not retry.

**Direct-origin node flags:** TS 29.272 V19.6.0 table 7.3.7/1 prohibits
the GPRS-Subscription-Data-Indicator bit in a standalone MME's ULR; table
7.3.149/1 prohibits an MME from setting the SGSN purge bit and an SGSN from
setting the MME purge bit. With a trusted configured direct-origin node type,
the validator rejects these flags with 5004. Relayed origins use the
partner-scoped node-type mapping when present; undefined flag bits remain for
the recipient to discard, as those tables specify.

On 2026-11-16, wire-level regressions exposed that the AIR checks above lost
decoded grouped children before inspecting them. They now inspect the decoded
group and retain its original bytes in Failed-AVP; live loopback cases receive
5004 without forwarding. TS 29.272 V19.6.0 §5.2.1.1.3 also requires
Subscriber-Status whenever Subscription-Data is sent in a ULA. A missing
Subscriber-Status now causes answer validation to fail with 5005; the
correlated request receives the existing local 5012 without retry. This does
not make Subscriber-Status mandatory in IDR, where its presence depends on
subscriber state (§5.2.2.1.3). Both clauses require either
Operator-Determined-Barring or HPLMN-ODB when Subscriber-Status is
OPERATOR_DETERMINED_BARRING. In ULA the converse also applies: either
barring AVP requires the barred status. The validator returns 5005 with an
Operator-Determined-Barring example when neither alternative is present, and
5004 for a barring AVP with SERVICE_GRANTED in ULA. IDR may contain barring
data without Subscriber-Status because the current status is not observable.
Decoded-wire tests cover both alternatives and the ULA/IDR distinction; live
tests reject an invalid IDR without forwarding and discard an invalid ULA
without retry. The same clauses require
EPS-Subscribed-QoS-Profile and AMBR in each APN-Configuration under an
APN-Configuration-Profile in both ULA and IDR, and AMBR in the enclosing
ULA Subscription-Data when a profile is present. Validation checks these
conditions and supplies minimally encoded grouped Failed-AVP examples for
missing groups. Section 5.2.1.1.3 requires a ULA's APN profile to include
the configuration identified by its default Context-Identifier; section
7.3.35 prohibits zero and requires a unique Context-Identifier for each APN
configuration in a subscription. The validator checks these conditions within
the profile, but does not require the default
configuration in every IDR: section 5.2.2.1.3 makes that requirement
dependent on whether the default was changed, which is not observable from
the message alone. Decoded-wire tests cover a default later in the list,
missing default, zero or duplicate identifiers and partial IDR. Live tests
verify no forwarding for zero and duplicate IDR identifiers and no retry for
a malformed ULA. Section 7.3.35 also requires distinct Service-Selection
values. TS 29.272 §7.3.36 and TS 23.003 Release 19 §9.1 specify APN
labels and make their alphabetic case insignificant. The validator rejects
case-equivalent duplicates with 5004 without changing the forwarded value.
Decoded ULA and IDR tests cover exact and mixed-case duplicates; a live IDR
with mixed-case duplicates is rejected without forwarding. Sections 5.2.1.1.3
and 5.2.2.1.3 prohibit a wildcard default APN,
and §7.3.82 permits Specific-APN-Info only in a wildcard APN configuration.
Section 7.3.36 represents the wildcard as the single ASCII character `*`.
The validator rejects a present default wildcard and Specific-APN-Info in an
explicit APN; an IDR may still omit the default configuration when its
context was not changed. Decoded ULA and IDR tests exercise both restrictions
and partial IDR behavior. Live IDRs violating either rule are rejected without
forwarding. Other APN conditions remain open.
TS 29.272 §7.3.36 and TS 23.003 §§9.1–9.2.1 specify the text-form
Service-Selection: the single wildcard `*`, or ASCII labels of letters,
digits and internal hyphens, with a maximum encoded network-identifier
length of 63 octets and the specified reserved prefixes and final label.
Because text dots replace all but the first label-length octet, this limits
the text form to 62 octets. Recursive validation checks these rules and
preserves the contents of Failed-AVP, where an invalid value is expected.
Decoded ULA, IDR and PDP-context tests cover syntax and boundaries; a live
IDR with an invalid label is rejected without forwarding.
Section 7.3.35 allows a static Served-Party-IP-Address to contain IPv4,
IPv6, or both; two addresses therefore must have different families. The
validator checks this for ULA and IDR APN configurations, reusing the
address-family checks used for monitoring reports. Decoded-wire tests
cover single and mixed-family addresses and duplicate-family rejection;
a live IDR with two IPv4 addresses is rejected without forwarding. An
IPv6 address is not distinguishable from a prefix in the Address AVP, so
nonzero lower bits are not rejected without additional context.
Tables 5.2.1.1.1/2 and 5.2.1.3.1/2 permit ULA-Flags and
PUA-Flags respectively only when Result-Code is DIAMETER_SUCCESS; validation
rejects them with a non-success or experimental result while retaining the
missing-result error when neither result is present. Section 7.3.35 also
prohibits PDN-GW-Allocation-Type without MIP6-Agent-Info, Non-IP-Data-Delivery-
Mechanism without a true Non-IP-PDN-Type-Indicator, and SCEF-ID or SCEF-Realm
unless that indicator and the SCEF-based delivery mechanism are both set.
These APN-Configuration dependencies are checked in both ULA and IDR;
decoded-wire cases cover the permitted and prohibited combinations, and a
live IDR case verifies a 5004 response and no forwarding. Other
subscription-data conditions remain open.

**Monitoring configuration:** TS 29.272 V19.6.0 §7.3.193 requires at least
one normal or deletion reference ID in AESE-Communication-Pattern. Section
7.3.195 and TS 29.336 V19.1.0 §8.4.2 require a normal or deletion reference
ID in Monitoring-Event-Configuration as well, including extended IDs.
Decoded IDR and ULA cases cover all four alternatives and the missing-ID
error; a live IDR without any reference is rejected without forwarding.
Section 7.3.195 requires SCEF-Realm in Monitoring-Event-Configuration, prohibits
Maximum-Number-of-Reports for active monitoring type 6, and limits it to one
for active type 2 with last-known location. TS 29.336 V19.1.0 §8.4.16 defines
last-known as the default when MONTE-Location-Type is absent. Monitoring-Type
is ignored for deletion-only groups. The validator checks these cases,
including all four AESE reference alternatives. Section 7.3.197 requires
an included Reachability-Type to clear bit 0 and set bit 1; invalid values
are rejected. The local dictionary had
incorrectly declared Monitoring-Type and MONTE-Location-Type Enumerated;
it also declared the nested Accuracy AVP Enumerated. TS 29.272 refers to
TS 29.336 §§8.4.7, 8.4.16 and 8.4.17, which define all three as Unsigned32.
Their dictionary types are corrected without changing their wire width or
vendor flags. Decoded-wire and live IDR cases cover the missing
realm/reference, invalid report counts, no forwarding, deletion-only behavior,
and location default. Additional monitoring value domains remain open. TS 29.336 V19.1.0 §8.4.7 defines
Monitoring-Type values 0–11; active configurations reject undefined values
with 5004. Deletion-only configurations continue to ignore Monitoring-Type.
Decoded-wire tests cover both cases, and a live IDR confirms that an invalid
active type is not forwarded.
TS 29.336 V19.1.0 table 8.4.1-1 also defines Periodic-Communication-Indicator
(3115), Stationary-Indication (3119), Roaming-Information (3139),
Reachability-Information (3140), Node-Type (3153),
Loss-Of-Connectivity-Reason (3162) and Type-Of-External-Identifier (3168)
as Unsigned32. The production dictionary now uses that type for all seven;
the incompatible Node-Type enum declaration was removed. Decoded-wire tests
exercise the unsigned representation of each AVP, but do not assert that
every representable integer is a valid monitoring value. The validator
independently checks the defined domains in §§8.4.19–20, 8.4.27, 8.4.31,
8.4.48, 8.4.58 and 8.4.64: 0–1 for periodic, stationary, roaming,
reachability and external-identifier type; 0–2 for Node-Type; and 0–5 for
loss-of-connectivity reason. A live IDR with an undefined periodic indicator
is rejected without forwarding. Other monitoring-report conditions require
separate validation.

TS 29.336 V19.1.0 §8.4.26 permits Communication-Duration-Time and
Periodic-Time only when Periodic-Communication-Indicator is PERIODICALLY
(0). The validator returns 5008 with the offending AVP when either is sent
without that indicator value. Decoded-wire tests cover both fields with
periodic, on-demand and absent indicators; a live IDR test confirms
rejection without forwarding.

TS 29.336 V19.1.0 §§8.4.16–17 define MONTE-Location-Type values 0–1
and Accuracy values 0–4. The validator rejects other values with 5004,
before applying the default last-known-location report-count condition.
Decoded-wire tests cover the full defined domains and invalid boundaries;
live IDRs with either invalid field are rejected without forwarding.

TS 29.272 V19.6.0 §7.3.196 requires data reachability (1) in a
UE_REACHABILITY monitoring report and CREATED (0) for each PDN report when
Monitoring-Type is PDN_CONNECTIVITY_STATUS (10). The validator rejects
missing or invalid reachability and non-CREATED PDN entries; an empty PDN
list remains valid because TS 29.336 V19.1.0 §8.4.77 permits it when no
requested APN is active. Decoded IDA tests cover valid and invalid cases;
live malformed optional NOR extensions are not forwarded, and an invalid
correlated IDA is discarded without retry.
When present in a report, Monitoring-Type is checked against the 0–11
domain in TS 29.336 §8.4.7. PDN-Connectivity-Status-Type and
Traffic-Profile are checked against the respective 0–1 and 0–4 domains in
§§8.4.78–79. Decoded IDA and IDR tests cover valid and invalid values;
live IDR and optional NOR-extension cases reject undefined values without
forwarding. A predecoded APN lacking Service-Selection returns a 5005
Failed-AVP instead of crashing while constructing its UTF8String example.
TS 29.336 §8.4.81 requires the replaceable and rechargeable bits to be
clear when the no-battery bit is set. Conflicting Battery-Indicator values
are rejected with 5004; undefined bits remain accepted for the recipient to
discard. Decoded-wire and live IDR cases cover the constraint.

RFC 6733 §7.2 requires Result-Code in an E-bit answer and permits an
Experimental-Result alongside it. The validator accepts that combination
for generic protocol errors, while a predecoded E-bit answer missing
Result-Code receives 5005. It also checks the required Origin-Host and
Origin-Realm on relay-decoded E-bit answers while retaining vendor-specific
extensions. Ordinary S6a answers retain their Result-Code/Experimental-Result
alternative. Complete generic error-answer grammar validation remains open;
the base-only dictionary rejects known S6a mandatory extensions, so it
cannot simply replace the relay decoding path. Instead the validator decodes
an RFC 6733 §7.2 base-AVP projection with OTP's base dictionary, retaining
the original answer and its extensions. Tests cover malformed nested
Experimental-Result and Proxy-Info, valid repeatable Proxy-Info and Failed-AVP
with a vendor AVP, and a live malformed grouped answer discarded without
retry. Proxy-Info projections are validated separately with the application
dictionary: a known, decoded scalar extension no longer fails solely because
the inherited base group reports it as unsupported. Each extension is checked
separately so one error cannot mask another. A live answer preserves two
Proxy-Info groups with known mandatory scalar and grouped S6a extensions.
Unknown mandatory extensions and malformed known extensions remain errors.
Decoded-wire tests cover missing and malformed grouped members, unknown
nested mandatory AVPs, and semantic checks for both optional and mandatory
groups. A live malformed grouped extension is discarded without retry.
Known top-level extensions are also projected individually through the
application dictionary and checked for decoded value and grouped conditions.
Tests cover malformed scalar and grouped extensions, an invalid battery
indicator and preservation of unknown extensions; a live malformed scalar
extension is discarded without retry. Other extension cases need further
verification; this does not establish validation of every possible extension.

For PDN-Connectivity-Status-Report, TS 29.336 V19.1.0 §8.4.77 prohibits
IPv4_OR_IPv6 PDN-Type, requires an included Non-IP indicator to be TRUE
with a delivery mechanism, and prohibits the Non-IP fields when PDN-Type is
present. Decoded-wire tests cover valid and invalid combinations; a live
optional NOR extension with the prohibited PDN type is not forwarded.
An IP address requires PDN-Type; two addresses must be one IPv4 and one
IPv6 with PDN-Type IPv4v6. Decoded IDA tests exercise both address orders
and invalid combinations. Section 8.4.77 permits either an IPv6 address or
a prefix, and requires zero lower 64 bits for a prefix; the Address AVP
does not identify which interpretation applies. The validator therefore
does not reject nonzero lower bits without additional context. Other report
details remain open.

**GPRS PDP contexts:** TS 29.272 V19.6.0 §§7.3.74–75 require PDP-Type
to be IPv4 (0x21), IPv6 (0x57), or Non-IP (0x02); restrict an extended
address to a context with a base address of the other address family;
prohibit Ext-PDP-Type for Non-IP; and restrict the Non-IP delivery and
SCEF-ID fields to their stated conditions. The validator checks these rules
recursively in ULA and IDR. Prohibited AVPs produce 5008 with Failed-AVP;
invalid types and equal address families produce 5004. Decoded-wire tests
cover both address-family orders and invalid cases; a live IDR with an
extended address but no base address receives 5008 and is not forwarded.
Section 7.3.75A requires Ext-PDP-Type to contain IPv4v6, whose PDP Type
Number is hexadecimal 8D in TS 29.060 Release 19 §7.7.27. The validator
rejects other encodings with 5004, after applying the Non-IP prohibition.
Decoded ULA and IDR tests cover valid and invalid encodings, and a live IDR
with an invalid value is not forwarded. Other PDP conditions remain open.

**CSG identifier:** TS 29.272 V19.6.0 §7.3.79 requires unused
least-significant bits of CSG-Id to be zero. TS 23.003 Release 19 §4.7
defines the identifier as 27 bits, leaving five padding bits in the
Unsigned32 AVP. The validator rejects nonzero padding with 5004. Decoded
ULA and IDR tests cover valid and invalid boundaries; a live IDR with invalid
padding is rejected without forwarding. A valid grouped extension still
forwards.

**ULA and ULR correlation:** Table 5.2.1.1.1/2 requires Subscription-Data
in a successful ULA unless the ULR explicitly requested skipping it; §7.3.7
identifies that request as ULR-Flags bit 2 and allows the HSS to send updated
data even when the bit is set. Answer validation now uses the corresponding
forwarded request to enforce this condition. Focused tests cover success with
and without the skip flag, permitted subscription data, error results, and
missing-result precedence; the live path discards a violating answer without
retry and terminates the original request locally.

**IDA and IDR correlation:** TS 29.272 V19.6.0 table 5.2.2.1.1/2 and
§§5.2.2.1.2 and 7.3.103 require EPS-User-State or
EPS-Location-Information when the corresponding IDR-Flags bit is set and
the operation succeeds. The validator checks successful correlated answers;
error answers remain valid without these fields. Decoded-wire tests cover
both bits and their combination; a live missing-state answer is discarded
without retry. Section 5.2.2.1.2 requires DIAMETER_UNABLE_TO_COMPLY when
Current Location Request is set without EPS Location Information Request.
The validator rejects DIAMETER_SUCCESS in that case, while leaving other
failure answers to their own validation; a live case confirms no retry.
Table 5.2.2.1.1/2 also requires Monitoring-Event-Config-Status when the IDR
includes a monitoring configuration. For successful IDAs, the validator
checks the requested normal and deletion reference IDs against returned
statuses, including when the forwarded request has raw relay AVPs; error
answers are not required to contain them. TS 29.336 V19.1.0 §8.4.24
defines the extended status reference and requires its 32-bit placeholder to
be ignored when present; the dictionary and matching follow that rule.
Decoded and relay-form tests cover multiple IDs and extended references, and
a live partial-status answer is discarded without retry. Section 5.2.2.1.2
identifies each monitoring event by the SCEF-ID and reference pair. The
validator matches explicit status SCEF-IDs case-insensitively and counts
distinct requested pairs. Because §8.4.24 makes status SCEF-ID optional,
an anonymous status can cover one otherwise unmatched pair with the same
reference; its actual SCEF cannot be established from the answer alone.
Repeated requests for the same pair are treated as one event. Decoded and
relay-form tests cover missing, mismatched, repeated and anonymous statuses.
Other conditional IDA fields remain open, including
conditions depending on information not observable in the request.

**Session state:** TS 29.272 V19.6.0 §7.1.4 requires S6a/S6d requests
and application answers to use Auth-Session-State NO_STATE_MAINTAINED (1).
The validator rejects STATE_MAINTAINED (0), with a live ULR no-forward test.
Protocol-error answers retain their RFC 6733 error grammar. Section 7.1.4
also prohibits the base Authorization-Lifetime and Session-Timeout AVPs in
requests and responses. The validator rejects either with
DIAMETER_AVP_NOT_ALLOWED (5008) and the offending Failed-AVP, as required by
RFC 6733 §7.1.5. Decoded-wire tests cover all eight command pairs and generic
protocol-error answers; live ULR and ULA tests verify no forwarding or retry.
Vendor-specific AVPs with the same codes are not mistaken for these base AVPs.
Both M-bit forms are covered: the application dictionary reports a
mandatory-form AVP as 5001, which is translated to 5008 for these two known,
prohibited base AVPs.
This does not claim that all remaining conditional requirements are complete.

**Monitoring deletion:** TS 29.272 V19.6.0 §§7.2.11 and 7.3.25 require
SCEF-ID when DSR-Flags bit 21 requests deletion of monitoring events.
The validator returns 5005 with a missing SCEF-ID example; decoded-wire and
live no-forward tests cover the condition. SCEF-ID is not rejected when that
bit is clear because the cited requirement does not prohibit its presence.
Table 5.2.2.2.1/1 and table 7.3.25/1 also constrain Trace-Reference,
Context-Identifier, TS-Code, SS-Code, eDRX-Related-RAT and
External-Identifier to their respective withdrawal flags, prohibit context
identifier zero, and prohibit setting both context withdrawal bits. Focused
decoded-wire cases exercise these rules;
live testing confirms rejection and no forwarding of an eDRX group without
its withdrawal flag and an External-Identifier without bit 26. Subscriber
state and other contextual conditions cannot be inferred from the message
alone.

**Reset subscription conditions:** TS 29.272 V19.6.0 table 5.2.4.1.1/1
permits Subscription-Data or Subscription-Data-Deletion only when Reset-ID
is present and prohibits sending both. The validator returns 5008 with the
offending group; decoded-wire and live no-forward tests cover these cases.
Section 5.2.4.1.2 describes processing the data as if an IDR or DSR were
received, but whether every command-specific IDR and DSR presence condition
also applies to the groups carried in RSR remains an open standards question.
Those additional conditions are not assumed here.

The draft's inherited closure is identifiable from local dictionary sources:
RFC 6733 base AVPs (including Proxy-Info's Proxy-Host/Proxy-State members),
RFC 7683 OC-Supported-Features/OC-OLR and their locally defined members,
RFC 8583 Load and its Load-Type/Load-Value/SourceID members, and RFC 4004
MIP-Home-Agent-Address/MIP-Home-Agent-Host (used by the local MIP6-Agent-Info
group). The initial draft also inherited ETSI Line-Identifier, but it does
not occur in the Release 19 S6a/S6d command or reachable grouped-AVP
grammars. It has been removed from the scoped production source and
generator; unknown optional AVPs remain subject to normal preservation rules.
Code/vendor/flag comparisons and reachable grouped-member checks are recorded
below. Conditional and value constraints remain separate validation
requirements; they are not established by dictionary generation alone.

**Inherited overload AVP correction:** Source-level review found that
`dia/rfc7683_oc.dia` and `dia/rfc8583.dia` incorrectly declared IETF AVPs
under Vendor-Id 13019 (ETSI), which also caused the generated headers to set
the Vendor bit. RFC 7683 §7.8 requires its AVPs not to set V; RFC 8583 §7.5
likewise requires V clear for Load, Load-Type, Load-Value, and SourceID.
RFC 8581 §§7.3-7.4 defines SourceID and requires V clear for SourceID and
OC-Peer-Algo. The S6a/S6d flag table, TS 29.272 table 7.3.1/2, additionally
requires M clear for OC-Supported-Features, OC-OLR, and Load. The inherited
dictionaries now declare Vendor-Id 0, and these AVPs use clear M/V flags.
Dictionary tests assert generated headers for the OC-Supported-Features and
OC-OLR groups, all local RFC 7683 members, and all RFC 8583 members:
OC-Supported-Features `(621, 0, undefined)`, OC-OLR `(623, 0, undefined)`,
Load `(650, 0, undefined)`, Load-Type `(651, 0, undefined)`,
Load-Value `(652, 0, undefined)` and SourceID `(649, 0, undefined)`. OTP
represents the IETF Vendor-Id 0 with no explicit V bit or Vendor-Id field in
the AVP header tuple. This resolves these specific inherited-source errors.
The MIP members are reviewed below, and the RFC 6733 common AVPs are supplied
by OTP's base dictionary; the S6a/S6d reachable closure is summarized in the
subsequent inventory and grammar comparisons.

**MIPv6/MIP inherited members:** TS 29.272 §§7.3.42-7.3.45 reuses
MIP-Home-Agent-Address and MIP-Home-Agent-Host from RFC 4004 and defines
MIP6-Agent-Info from RFC 5447. RFC 5447 §4.2.3 defines MIP-Home-Agent-Host
as Grouped, overriding RFC 4004's original AVP type while retaining code
348. RFC 4004 §7 requires M for MIP-Home-Agent-Address and
MIP-Home-Agent-Host and forbids V; the scoped dictionary emits `{334, 64,
undefined}` and `{348, 64, undefined}`, and its tests assert the latter
remains Grouped. The S6a MIP6-Agent-Info group (code 486) and
MIP6-Home-Link-Prefix (code 125) are IETF AVPs with V clear; the scoped
dictionary tests assert `{486, 0, undefined}` and `{125, 0, undefined}`.
The grammar and the explicit S6a note that MIP6-Home-Link-Prefix is not used
are recorded at TS 29.272 §7.3.45. This closes the identifier, type and flag
checks for these specific MIP members. Their request-level behavior and
conditional protocol requirements remain part of validation work.

On OTP 29.1.2, a scoped copy with the out-of-scope S13 ECR/ECA commands
removed compiles with `diameter_make:codec/2` after correcting OTP's
`invalid_avp_order` failures by placing required grouped members before
optional members. The complete draft still fails parsing at line 739 because
the S13 ECR header's Application-Id 16777252 is not valid in this dictionary
syntax. The S13 commands are outside the S6a/S6d scope. A scoped source and
deterministic generator now exist and compile successfully. The mixed-scope
draft failure is limited to the excluded S13 commands and is not the scoped
dictionary's compile result.

TS 29.344 table 6.3.1-1 confirms M,V for its ProSe AVPs;
Authorized-Discovery-Range (3708) is recorded with the user-supplied M,V
mapping. The command/member comparisons and the S6a-specific reused-AVP
overrides are recorded below. Conditional prose and enum/value constraints
remain separate validator requirements; they are not established by a CCF
name/cardinality comparison.

**Reused-AVP M-bit audit:** TS 29.272 table 7.3.1/2 (printed pages 93-96)
requires M set for RAT-Type and M clear for the listed S6a/S6d reused AVPs.
The source previously had RAT-Type V-only, DRMP M+V, and M set on several
entries required to clear M, including Visited-Network-Identifier,
Charged-Party, User-CSG-Information, the SCEF/monitoring AVPs,
Reachability-Type, Maximum-Response-Time, and eNodeB-ID. The scoped source
now uses M+V for RAT-Type; V-only for every table row marked "Must not set";
and no flags for IETF DRMP. `assert_reused_avp_headers/1` checks the affected
headers, including `{1032, 192, 10415}` for RAT-Type, `{301, 0, undefined}`
for DRMP, and V-only headers for the 3GPP rows. The pre-existing test checks
also cover the M-clear OC and Load headers. This closes the table 7.3.1/2
M-bit comparison for these scoped entries. Type, nested-grammar, cardinality,
and inherited-source comparisons are recorded in the traceability review;
conditional and semantic value requirements remain validation work.

**Area-Scope implementation decision:** Encode and decode the 3GPP AVP
`(Vendor-Id 10415, AVP-Code 1624)` as `Area-Scope`, and reserve
`(10415, 1623)` exclusively for `Job-Type`. This follows the §7.3.1 AVP
table and the project owner's explicit decision. The hash-verified Release 19
PDF's §7.3.138 grammar (printed page 151) prints 1623 for the Area-Scope
header, conflicting with that table and colliding with Job-Type. Retain the
source inconsistency in this research record; do not define 1623 as an
Area-Scope alias or decode it as Area-Scope. The draft already uses 1624 for
Area-Scope and 1623 for Job-Type. This resolves the implementation choice;
the completed broader dictionary audit is recorded below.

**Source discrepancy evidence:** Direct extraction from the hash-verified
Release 19 PDF confirms that the §7.3.1 AVP table (printed page 77) assigns
Area-Scope code 1624 and Job-Type code 1623, while the Area-Scope grammar in
§7.3.138 (printed page 151) prints `<AVP Header: 1623, 10415>`. This is an
internal contradiction in the authoritative copy; the grammar's code also
collides with Job-Type. This evidence is retained so the chosen encoding is
traceable; it is not treated as an unresolved implementation ambiguity.
A [third-party Diameter dictionary](https://dstest.info/DiaDict/Dictionary/Area-Scope.html)
also lists 1624, but references an earlier TS 29.272 release and is
corroboration rather than authoritative Release 19 evidence.

**Rationale:** An incomplete decoder can mistake a valid extension or unknown
mandatory AVP for an authorized message or reject legitimate traffic.
Generated sources may be excluded from coverage only with the repository's
justification; generation, compile and source provenance must be reproducible.

**T001/T008 review result:** All 16 S6a/S6d request/answer CCFs, all 221 rows
of table 7.3.1/1, the 79 reachable grouped definitions, the inherited
RFC 6733/RFC 7683/RFC 8583/RFC 4004 sources, the S6a/S6d reused-AVP flag
overrides, and the Area-Scope/Job-Type code discrepancy have been reviewed.
The matrix records zero code, name, type, or M/V mismatches after the
Ethernet-PDN-Type-Indicator omission was corrected. The scoped generator was
run twice with identical generated artifacts; the focused production
dictionary and optional-AVP codec tests pass. This completes these two
dictionary tasks only; it is not F12 acceptance.

**Alternatives considered:** Reusing the test fixture, assuming the F3 draft
is authoritative, or implementing only ULR/AIR violate the agreed full
Release 19 scope.

**Sources:** [ETSI TS 129 272 V19.6.0](https://www.etsi.org/deliver/etsi_ts/129200_129299/129272/19.06.00_60/ts_129272v190600p.pdf);
[3GPP specification record](https://www.3gpp.org/dynareport/29272.htm);
[fixture provenance](../../test/fixtures/s6a/README.md).

## R2. OTP callback and forwarding integration

**Decision:** Keep the explicit public `diameter:call/4` path, with
request-local F10 snapshot and bounded per-peer retry policy, for the current
production integration. `{proxy, Opts}` is for a non-relay application,
`{relay, Opts}` only for the relay application, and `{resend, Opts}` is
available to either. OTP owns transport, transaction correlation and
per-attempt timers, but the callback modes do not by themselves preserve F6's
configured retry decisions or F11's silent-peer drain deadline.

OTP documents that the forwarded answer callback must return its packet;
other results become 3002 for the original request. OTP does not document
automatic Proxy-Info insertion or wire-level preservation under proxy/resend.
Do not assume the callback forms alone satisfy those requirements: prove
modification, Proxy-Info ordering, unknown AVP preservation, direct-host
precedence, per-attempt policy and no-retry behavior in a pinned-OTP loopback
spike. If any cannot be achieved via those public options, this is a design
gate, not permission to silently weaken the spec or bypass OTP.

Use `answer_errors=callback` so OTP sends decode failures to `handle_answer/4`;
the default discards them without that callback. The documented proxy/resend
contract maps a non-packet callback result to 3002 for the original request.
`pick_peer/4` and `prepare_retransmit/3` participate in failover but the
documentation does not prove F6's exact attempt bounds or peer exclusion.
The spike must prove those details and preserve any F6 outcomes rather than
equating OTP failover with the existing controller's retry policy.

**Pinned-runtime spike, 2026-11-13:** In the synthetic loopback test
`test/diameter/opendsc_otp_proxy_spike_SUITE.erl`, both callback forms
preserved original request AVPs, two ordered Proxy-Info AVPs and an unknown
optional AVP for a ULR, and returned the valid answer unchanged. For an
answer missing Origin-Host, explicit dictionary decoding detected the error;
returning `discard` from `handle_answer/4` made OTP send the original
request a 3002 retaining both Proxy-Info AVPs in order.

An earlier spike incorrectly reported that OTP omitted the Proxy-Info AVPs:
the test dictionary had not imported the grouped Proxy-Host and Proxy-State
members, so the incoming request itself failed decoding. After correcting the
fixture, OTP represented both entries as grouped lists and preserved them.
This correction invalidates the earlier claimed incompatibility. The observed
malformed-answer no-retry period is only 250 ms with a single selected
target.

Additional loopback cases expose two eligible peers and a syntactically valid
E-bit 3002 answer simulating a downstream delivery failure. When
`handle_answer/4` returns that packet, both proxy and resend
immediately return 3002 upstream and do not send a request to the alternate
during the next 250 ms. Thus the default handoff is not equivalent to F6's
configured Result-Code retry. This observation does not rule out an explicit
integration that implements the policy. The callback receives the answer
with no decode errors, and the returned Origin-Host is the downstream
peer's, not a locally generated error.

With the same eligible peers and a 500 ms call timeout, neither mode
automatically tries the alternate: OTP returns a locally generated 3002.
This does not implement F6's `on_timeout` policy when enabled.

The spike explicitly registers `diameter_gen_base_rfc6733` as the common
application, matching the existing production service. Without that
registration OTP falls back to its RFC 3588 common dictionary: in an
earlier run it reported 5009 for the second Proxy-Info in the same valid
RFC 6733 error answer. Validation must use the actual transport's common
dictionary rather than assuming an S6a application dictionary alone selects
RFC 6733 error-answer grammar.

On connection loss, both modes retransmit to the second of two statically
filtered peers, setting T and preserving the End-to-End identifier and the
original AVPs apart from routing AVPs. When both peers disconnect, OTP returns
3002; a third, excluded peer receives no request. These cases demonstrate
only that specific two-peer behavior. A separate case has `pick_peer/4`
decline the remaining alternate on the retry: the alternate receives no
request and OTP returns 3002. This establishes a callback mechanism for
denial, not integration with partner policy or peer revisions. The spike
does not prove F6's configured limits,
revision-bound per-attempt authorization, direct-host precedence or F11
drain races. The standards-valid result for malformed downstream answers
remains an open gate. These spike cases are not a full F12 conformance test.

For both callback forms, a T bit already set on the incoming request is
preserved. In separate success and timeout cases, nested `eval_packet` and
`eval` hooks each ran once after the outgoing attempt, not while it was
pending. Duplicate or late downstream answers produced no additional
upstream answer or completion hook in the test window. The return value
`discard` from `eval_packet` did not suppress the encoded answer, consistent
with OTP's documented ignored return value. These hooks alone therefore do
not prove that F11 can replace a pending success with its deadline error:
the existing lifecycle requires a completion decision before the response
is committed, and the drain/deadline races still need integration tests.

Additional pinned-OTP cases show that `handle_answer` or `handle_error` can
make a second public `diameter:call/4` to a specifically filtered alternate
and return its packet to proxy/resend. In the tested 3002 and timeout cases,
both modes preserved the original AVPs, ordered Proxy-Info and End-to-End
identifier, set T on the second attempt, and emitted only one answer even
after a duplicate or late answer. These cases do not establish revision-bound
authorization, arbitrary retry pools or all F6 failure classifications.

With the real F11 lifecycle, a callback receiving an answer after the drain
deadline can replace it with a fully encoded local error packet before OTP
sends it; the test preserved Proxy-Info and emitted only one answer. A
silent-peer case exposes a remaining incompatibility: when the proxy/resend
call timeout is 2000 ms and the drain deadline is 1000 ms, no answer is sent
at the drain deadline; the callback runs only when the call times out. The
current F6 path monitors its own public call and cancels it at a newly
introduced drain deadline. The proxy/resend path has not demonstrated an
equivalent public cancellation mechanism, so it must not replace that path
until the deadline guarantee is resolved.

**Rationale:** The pinned spike found that the callback modes do not
automatically perform configured Result-Code or timeout retries, and a silent
peer can exceed the F11 drain deadline because the callback runs only after
the call timeout. Explicit calls allow the controller to filter each peer,
bound distinct-peer attempts, and cancel a pending call at the lifecycle
deadline. Existing `opendsc_diameter_cb` explicitly calls
`diameter:call/4` once per selected peer using the base alias, captures peer
revisions once and manages F6 retries and F11 request accounting. Changing
to OTP's helper without preserving those behaviors could allow an unauthorized
alternate or lose a valid answer. OTP documents `resend` as the neutral
alternative but not its detailed AVP effects.

**Alternatives considered:** Blindly returning `{proxy, Opts}`, relying on
private Diameter internals, or treating the test-only S6a alias as a
production codec are not acceptable. Proxy/resend may be reconsidered only
after a public-API design proves F6 retries, per-attempt authorization, answer
preservation, and the F11 deadline contract.

**Sources:** [OTP 29.1.2 `diameter_app`](https://www.erlang.org/doc/apps/diameter/diameter_app.html);
[RFC 6733 §6.1.9 and §6.2.2](https://www.rfc-editor.org/rfc/rfc6733.html#section-6.1.9).

## R3. Validation, local errors and preservation

**Decision:** Use OTP's packet error list as input to a strict
dictionary-aware validation layer for S6a/S6d requests and answers in both
roles. Preserve the original ordered raw AVPs alongside the decoded view
and apply only vetted proxy removals. For local request errors, preserve the
original Hop-by-Hop and End-to-End IDs, Session-Id and ordered Proxy-Info;
construct Failed-AVP and E-bit according to RFC 6733 and the concrete result
class. An uncorrelated answer is ignored; never send an answer to an answer.
On a correlated malformed answer, terminate the original request without
retry and return a standards-compliant locally generated error when possible.
On invalid post-modification output, fail the original request without retry.

OTP reports decode errors as result codes or result-code/AVP pairs;
`answer_message` supports 3xxx and 5xxx (not arbitrary integers) and may
populate Failed-AVP from matching error details. A relay dictionary does not
decode application payload and its error list is empty; it is not sufficient
for this validation contract. Never assume OTP decodes all TS-specific value
constraints or derives every conditional requirement: the verified S6a/S6d
validator must cover those separately.

**Resolution:** RFC 6733 does not prescribe a result code specifically for a
malformed correlated downstream answer. Adopt DIAMETER_UNABLE_TO_COMPLY
(5012) as the local policy: §7.1.5 defines it for a request rejected for
unspecified reasons, which is the closest base-protocol permanent-failure
semantics when no valid application answer can be derived from the invalid
peer answer. This is a reasoned mapping, not an RFC-mandated mapping. Do not
use 3002, which §7.1.3 defines for failure to deliver to the destination; the
request was delivered. Return a command-specific answer with E clear when it
can be formed; permanent failures SHOULD have E clear. If an
application-specific error answer cannot be composed or is not efficient,
§7.1.5 permits the generic §7.2 error grammar for permanent errors, with E
set. This is a local failure, not a response to the downstream answer; an
uncorrelated answer is still ignored. RFC §7.5 defines Failed-AVP for
erroneous request AVPs, so do not report bytes from the downstream answer
there or imply that the original request contained an invalid AVP.

For malformed requests, use the specific base-protocol result when the
failure is established: 5001 for an unsupported mandatory AVP, 5004 for an
invalid AVP value, and 5005 for a missing required AVP. Include Failed-AVP
as required by §§7.1.5 and 7.5 (for a missing AVP, an example with the
correct code/vendor and a zero-filled minimum-length value). These are
permanent failures and normally use E clear in the command-specific answer;
§7.1.5 permits the generic E-bit error grammar when an application-specific
answer cannot be composed or is not efficient. A configured screening
rejection uses 5003 with E clear when an answer can be formed; authorization
failure alone does not call for Failed-AVP. Protocol errors in the 3xxx
class MUST use E set, while transient 4xxx errors MUST use E clear.

**Rationale:** RFC 6733 §6.2 requires the locally generated answer to copy
request Proxy-Info in order; §6.2.1 calls for ignoring unmatched answers;
§7.2 prohibits sending an E-bit message as a response to an answer and defines
the generic error-answer grammar; §§7.1.3–7.1.5 define Result-Code class/E-bit
rules; §7.5 defines Failed-AVP. Relay must not modify non-routing AVPs
(§2.8.1), even though this feature inspects S6a/S6d in the common edge.
Update the single role table to record that distinction.

**Alternatives considered:** Returning unvalidated raw answers, treating
all errors as E-bit generic answers, or logging raw decoder errors can violate
standards or privacy. Unmatched answer handling must not invent correlation.

**Sources:** [RFC 6733 §6.2](https://www.rfc-editor.org/rfc/rfc6733.html#section-6.2),
[§7.1.3–7.1.5](https://www.rfc-editor.org/rfc/rfc6733.html#section-7.1),
[§7.2](https://www.rfc-editor.org/rfc/rfc6733.html#section-7.2),
[§7.5](https://www.rfc-editor.org/rfc/rfc6733.html#section-7.5),
[OTP `diameter_app`](https://www.erlang.org/doc/apps/diameter/diameter_app.html).

**Screening-answer verification:** TS 29.272 V19.6.0 §7.1.4 requires
`Auth-Session-State = NO_STATE_MAINTAINED (1)` in S6a/S6d application
answers. A live-wire 5003 rejection initially failed the production
dictionary check with 5005 for missing AVP 277; the generated answer now
includes the required AVP. The regression validates both an E-bit 3002
protocol-error answer and an E-clear 5003 authorization-rejection answer
with `opendsc_s6a_validation`. Schema checks accept those supported code
classes and reject 4000/4999, which OTP's `{answer_message, Code}` cannot
emit. RFC 6733 §§7.1.3–7.1.5 govern the Result-Code class and E-bit rules.

## R4. Transport hardening

**Decision:** Add a cold bootstrap `incoming_maxlen` whose proposed default is
4194304 bytes (4 MiB), with validated range 20..16777215, and pass it to the
pinned Diameter service/transport option at the documented boundary.
This is an explicit operator-adjustable deployment assumption, not a 3GPP
limit. Set `string_decode` to `false` and audit all affected callbacks and
codecs for binary inputs, including CER/CEA, TCP, SCTP, TLS when available,
and mixed existing test fixtures.

**Evidence:** OTP 29.1.2 documents `incoming_maxlen` 0..16777215, default
16777215, and discards larger messages; it documents `string_decode=false`
to avoid large character lists and potential memory exhaustion. OTP does not
promise a response, log or connection closure for discarded oversize input.
Do not invent one. Test the actual supported transport paths at the exact
boundary and document any unavailable transport as a blocker.

**Implementation evidence:** The service now configures binary decoding and
the validated bootstrap limit. A TCP loopback CER of 516 bytes was discarded
at a 512-byte limit, while a 512-byte CER and the same 516-byte CER with a
4096-byte limit succeeded. An SCTP relay test likewise discarded a 516-byte
request without reaching the destination and forwarded a 512-byte request.
TCP relay/compatibility and SCTP admission/relay tests passed with the service
options. Oversized TCP and SCTP CEAs did not admit their peers, while
boundary-sized CEAs did. CER and CEA capability values were observed as
binaries on SCTP and TCP, respectively. Existing callback, routing and
transport consumers were checked; the future S6a application callback still
requires its own binary-input tests when integrated.

**Rationale:** A finite lower limit bounds work per hostile message and
binaries avoid large character-list expansion. A configurable maximum
preserves an explicit path for deployments needing larger messages.

**Alternatives considered:** Leaving OTP's protocol-maximum default provides
less restrictive resource protection; a non-configurable 4 MiB ceiling can
silently block valid deployments.

**Source:** [OTP Diameter service options](https://www.erlang.org/doc/apps/diameter/diameter.html).

## R5. Configuration, proof and failure policy

**Decision:** Extend F10's single schema and versioned snapshot with exact
realm/application role mappings and partner policies in schema 1, the initial
fresh-install format required by Constitution VII. Do not migrate unsupported
pre-release development documents or rewrite them. Supported documents retain
F10's history, rollback, LKG and F11 backup/restore rules. Compile the policies
and immutable proof metadata before commit. Capture one snapshot for an
entire request and all its attempts; enforce egress authorization again when
selecting each live, revision-bound peer.

Accept an AVP-removal rule only when its entire declared message scope and
interacting rules are statically proven safe against the reviewed grammar and
documented cross-field conditions. A conservative, explicitly reviewed
allowlist is acceptable; unknown contexts or extensions fail compilation.
Runtime revalidation is a second barrier, not a substitute for proof.

**Historical implementation evidence (foundation only, 2026-11-14):** The
then-current implementation accepted schema 3 and migrated schema 1/2 into
schema 3 with empty `partners` and `roles`; the managed store preserved
retained legacy bytes/digests. This records prior development behavior, not
supported upgrade behavior. F10's later fresh-deployment decision supersedes
that migration path and requires the first supported release to use schema 1;
T128 remains open to reconcile code and fixtures with unsupported-format
rejection. Focused schema, store, snapshot and backup
results from that checkpoint do not establish current acceptance.

**Runtime authorization evidence:** The Diameter callback now reads partner
policies, routes and peer revisions from one captured configuration
generation. It screens the admitted ingress peer's Origin-Realm, application
and command before routing, filters every initial and retry candidate by its
outbound destination-realm/application/command policy, and retains the
existing live-admission and captured-revision checks at selection time.
Configured answer/discard behavior and missing-policy 5003 handling emit the
allowlisted screening rejection and spoofing events. Loopback tests cover
spoofed and non-S6a requests, answer/discard actions, and unauthorized
initial and failover peers.

The callback now selects the exact destination-realm/Application-Id role
from the request's captured generation and carries it in the request-local
attempt context. A loopback wire-audit case proves proxy selection for a
direct-host request and relay selection for a default-route request while
preserving all original AVPs, End-to-End IDs, the T bit and returned answers.
Destination precedence remains independent of the selected role.

The authorized ULR/AIR loopback audit also verifies ordered pre-existing
Proxy-Info, the appended Route-Record, permitted optional unknown AVPs in both
request and answer, End-to-End IDs, retransmission T flags and answer return.
The pinned OTP spike and lifecycle loopbacks cover F11 drain/late-answer
exactly-once behavior.

The removal proof profile is deliberately narrow. The only approved candidate
is root DRMP (vendor 0, code 301) on supported S6a/S6d request commands: the
Release 19 command grammar places it in an optional root position in each
request, and the generated dictionary represents that cardinality as
`{0,1}`. Rules are command-scoped and the validation compiler rejects
duplicate application/command/path scopes, unknown AVPs, protected/required
AVPs and all nested or otherwise unproven paths. Dictionary optionality alone
is not treated as a general semantic proof. The profile now has schema,
snapshot, rollback, apply-rejection, loopback audit, in-flight policy-change
and fail-closed post-removal tests; T029-T033 are complete for this narrow
profile only.

The production dictionary now lists DRMP values 0-15 from the local
RFC 7944-derived `dia/rfc7944.dia` source. The dictionary test decodes every
listed value, and the proxy loopback verifies value 0 is accepted before the
removal is applied. This closes only the DRMP enum gap; it does not close
T024's remaining value-domain or conditional-semantic gates.
The
accepted `on_reject.result_code` check only bounds values to the 3xxx/5xxx
classes and does not prove that a particular code or answer grammar is
standards-valid. The historical schema-migration Common Test case remains
unverified and is no longer an acceptance criterion; current acceptance must
prove rejection of unsupported formats without rewriting them.
because its alarm sampler was not ready.

**Validation implementation status:** The production Release 19 application
dictionary is registered with the service and callback. The current validator
re-decodes available packet bytes with that dictionary, checks supported
command/header direction and proxiable-bit requirements, translates OTP
decode errors, requires answer result information, and checks integer
width/ranges. It is not a complete implementation of Release 19 conditional
AVP semantics or all enumerated value domains. The later RAT-Type domain
verification below closes that specific gap, not all of T024.

**Rationale:** F10 requires whole-document validation and atomic publication;
reading routing, role and authorization from separate generations introduces
a security race. Proof fails closed for context-sensitive requirements.
Result-Code values for configured screening answers must be restricted to
codes whose semantics and answer grammar are valid; `answer_message` does
not support 4xxx. No unvalidated input becomes a success-shaped fallback.

**Alternatives considered:** Separate persistent terms or a live registry
policy lookup can mix generations; assuming missing old policies allow
traffic violates the constitution's default-deny rule.

**Source:** [F10 configuration API contract](../010-runtime-configuration/contracts/configuration-api.md).

## Outstanding verification gates

The following are technical evidence gates, not waivers or claims of
completion:

1. Complete remaining standards-backed conditional and enumerated-value
   validation under the convergence tasks. T045 closes the verified
   QCI/pre-emption and RAT-Type domains; T024's validator-core scope is complete.
2. Verify proxy/resend can satisfy the exact F6 retry, F11 completion,
   malformed-answer, Proxy-Info and wire-preservation contracts on OTP
   29.1.2; otherwise reconcile the API choice before implementation.
3. Determine standards-permitted local Result-Codes and E-bit/grammar for a
   malformed correlated answer and unexpected post-modification failure;
   verify configured rejection codes and Failed-AVP cases. No generic
   fallback may be called standards-compliant without evidence.
4. Verify the exact `incoming_maxlen` integration on all supported transports
   and effects of `string_decode=false` before acceptance.
5. Reconcile independently chosen role mappings with the route-action
   example in project-plan §9.5 without altering routing precedence.
6. Any removal vocabulary beyond the root-DRMP profile requires a separate
   standards-backed proof across all relevant conditional contexts; no AVP
   is safe merely because it is optional in one command grammar.

## F7 ULA enum interoperability correction (2026-11-15)

Independent Open5GS relay evaluation exposed valid ULA Subscription-Data
rejection caused by omitted QoS-Class-Identifier and pre-emption enum domains.
The authoritative source is
[ETSI TS 129 212 V19.1.0](https://www.etsi.org/deliver/etsi_ts/129200_129299/129212/19.01.00_60/ts_129212v190100p.pdf),
SHA-256 `fa28d29127f0f3694bc6141c6a8e6d25607d15feb81b44a15911ebf4458213a3`.
Clause 5.3.17 (pages 142-145) explicitly defines 26 standardized QCIs and
operator-specific values 128-254. Clauses 5.3.46/5.3.47 (pages 159-160)
define pre-emption enabled as 0 and disabled as 1.

The production dictionary now implements those domains. A direct inventory
comparison against the extracted official text verifies every standardized
and operator-specific QCI without accepting spare/reserved values. The
validator now checks the verified QCI domain instead of skipping it.
Nested ULA wire regressions cover all standardized QCIs (1-9, 65-67, 69-76,
79-80, and 82-85), every operator-specific QCI (128-254), and both
pre-emption states. Reserved/spare gaps and out-of-range values are rejected.
The focused suites pass (15 tests), and genuine independent TCP/SCTP relay
reruns return AIR/ULR 2001 with zero-drop seals; see the F7 report.
This supersedes earlier QCI-unverified notes only. Other conditional validation
and F12 acceptance remain open.

## RAT-Type domain verification (2026-11-16)

TS 29.272 V19.6.0 §7.3.13 refers to TS 29.212 for RAT-Type values.
The retained ETSI TS 129 212 V19.1.0 copy identified above, §5.3.31,
defines exactly 0–5, 1000–1008, 1011–1014, 1021–1024, 1031–1040
and 2000–2003. The production dictionary lists these 37 values and the
validator no longer exempts RAT-Type from enumeration membership checking.
Focused wire tests exercise every defined value and representative gaps and
boundaries; live loopback forwarding covers 1005, 1031 and 2003. The domain
defined by TS 29.212 does not establish that each RAT is applicable in every
S6a/S6d operational context; no context-dependent restriction is inferred.
T045 and the T024 validator-core task are complete; broader
conditional-validation tasks remain open.

The focused `ula_nested_qos_enum_domains_test` now exercises the complete QCI
domain above through decoded ULA wire packets, including every reserved gap
from 0 through 255 and integer values outside the defined QCI value range.
This closes the enumerated QCI membership test gap; broader conditional
requirements remain tracked by the convergence tasks.

## T024 validator core completion (2026-11-16)

The explicit T024 scope is implemented: request and answer wire bytes are
re-decoded with the production Release 19 dictionary (protocol-error answers
use the base RFC 6733 dictionary), OTP decode errors are translated to
protocol validation results, and integer widths/ranges are checked
recursively. The validation matrix exercises valid and missing-required
requests and answers for all eight supported command pairs. Focused cases
also cover invalid nested integer values, reserved enumerated values,
prohibited session-lifetime AVPs, and a malformed zero-length
Auth-Session-State AVP that returns 5014 with Failed-AVP rather than crashing.
`rebar3 eunit --module=opendsc_s6a_validation_tests` passes 56 tests on pinned
OTP 29.1.2. T024 is complete; the broader Release 19 conditional semantics
remain tracked by T039, T044, T051, T054, T058, T062 and T069.

## Recursive grouped AVP membership check (2026-11-16)

The predecoded-AVP validation path now walks recognized grouped AVPs using
their production-dictionary arity. It returns 5005 with the missing required
member as Failed-AVP and 5009 for a duplicate singleton member, recursively
including groups nested below another grouped AVP. Focused cases cover a
missing QoS-Class-Identifier and duplicate QoS-Class-Identifier in a nested
EPS-Subscribed-QoS-Profile; the existing missing Service-Selection case still
reports AVP 493. On pinned OTP 29.1.2,
`rebar3 eunit --module=opendsc_s6a_validation_tests` passes 57 tests and
`rebar3 fmt --check` passes. This closes only the predecoded required-member
gap; standards-backed conditional predicates and overall T039/T051 scope
remain open.

## Current verification register

**Requirements review, 2026-11-24.** This register distinguishes known
implementation evidence from remaining standards questions. It supersedes
earlier statements that QCI/RAT-Type membership, the public forwarding API
choice or the local error mapping are still undecided. It does not erase
historical results or claim full conditional validation.

The standards reviewer owns applicability; the implementation author owns
focused and wire tests. T088 is the canonical remaining semantic task; older
T039/T044/T051/T054/T058/T069/T076 refer to that same unfinished scope.
For every open row, closure requires the cited source to establish
applicability, a documented trusted/observable input, disposition for missing
context, and valid/invalid/no-forward evidence for each affected command and
role. If a source cannot establish applicability, keep the row open: neither
a nearby membership test nor a note about absent context closes FR-005.

| ID | Scope, source and inputs | Current distinction and closure requirement |
|---|---|---|
| V001 | AIR/AIA, TS 29.272 V19.6.0 §§5.2.3.1.2-3; sender type, requested groups, vectors | Group exclusivity, trusted direct/partner node type and multi-vector Item-Number have focused evidence. Unknown relayed sender type remains contextual: never inherit the adjacent peer's type. Reviewer disposition (2026-11-25): accept and log the unresolved type-dependent validation exception when no trusted mapping exists; do not infer the adjacent peer's type. Standards applicability and any mandated error mapping remain open. |
| V002 | AIR, §5.2.3.1.2; whether vectors are needed for immediate use | Immediate-Response-Preferred applicability remains open; intent is not implied by group presence. Define how authoritative request-local intent is supplied and which group requires the flag; test true/false/unavailable intent, missing flag and both groups. Do not add a guessed protocol error. |
| V003 | ULR/PUR and MDT groups; TS 29.272 §§7.3.7, 7.3.13, 7.3.149; TS 32.422 V19.7.0 §§5.10.3-7 | Known node flags and RAT membership are distinct from RAT-specific applicability. Establish trusted LTE/UMTS/NR selection before trigger/threshold exclusions; do not enforce a union of incompatible RAT rules. |
| V004 | NR MDT in ULA/IDR; TS 29.272 §§7.3.139-140; TS 32.422 §§5.10.3, 5.10.30 | M4/M5 RRM periods and selected NR rules have evidence. Applicability to separate UL M4/M5 bits remains open; require a cited rule and direction-specific/combined wire cases. |
| V005 | RSR subscription/deletion groups; TS 29.272 table 5.2.4.1.1/1 and §5.2.4.1.2 | Reset-ID and mutual exclusion have evidence. Resolve which IDR/DSR command-specific conditions carry into RSR; inventory each inherited condition, permitted context and required/error case. |
| V006 | ULA/IDR APN and barring data; TS 29.272 §§5.2.1.1.3, 5.2.2.1.3, 7.3.35-36 | Presence/value rules have evidence. Prior subscriber state/default-change intent is not observable in a partial IDR. Enumerate remaining state-dependent clauses and obtain authoritative context or a documented standards disposition; do not invent a session store. |
| V007 | IDA response fields; table 5.2.2.1.1/2 and §5.2.2.1.2 | IDR flag/status-reference correlation has evidence. Remaining fields depending on unavailable state need a per-field clause/input/condition entry and correlated request/answer cases. |
| V008 | PDN report, monitoring and PDP groups; TS 29.336 V19.1.0 §§8.4.2, 8.4.24, 8.4.77; TS 29.272 §§7.3.74-75A, 7.3.195-196 | Selected dependencies and domains have evidence, not exhaustive closure. Address-versus-prefix interpretation is not encoded by Address alone; establish context before enforcing prefix lower-bit restrictions. Inventory remaining report/PDP conditions with their alternatives and recursive scope. |
| V009 | Generic E-bit answers/extensions, RFC 6733 §7.2; application-specific reachable definitions in R1 | Base projection/grouped-extension evidence is not all-extension coverage. Inventory known scalar/grouped and unknown optional/mandatory cases and prove malformed correlated answers discard without retry in both roles. |
| V010 | All eight pairs and reachable groups, R1's clause matrix and referenced standards | Complete the residual conditional/value-rule audit. Every reachable rule is classified implemented, not applicable with citation, or open with context/owner/test criterion. Unenumerated “other conditions” cannot count as completion. |

### Resolved boundaries and decisions

Reviewer disposition (2026-11-25): for V001–V010, accept requests when an
open conditional rule's applicability cannot be established from the request
and trusted captured context, and emit a payload-free, allowlisted exception
diagnostic identifying the bounded validation stage and unavailable context.
Keep independent protocol and authorization guards in force. Before adding a
new rejection solely for an open point, obtain reviewer direction with the
exact standards clause and Result-Code/Failed-AVP rationale. This behavior
decision does not close the predicate audit or establish a standards-mandated
error mapping.

RAT-Type membership is TS 29.212 V19.1.0 §5.3.31:
0-5, 1000-1008, 1011-1014, 1021-1024, 1031-1040 and 2000-2003.
QCI is §5.3.17: 1-9, 65-67, 69-76, 79-80, 82-85 and 128-254;
pre-emption values are 0/1 under §§5.3.46-47. T045 and the dated reviews
record domain closure. Do not reopen these as membership exemptions under
T054/T058; operational context restrictions remain V003/V010.

R2 selects explicit public `diameter:call/4` to preserve F6 retry/F11 drain.
R3 defines request errors, Failed-AVP and 5012 for the original request after
a malformed correlated answer. V009 concerns remaining validation coverage,
not an unresolved result-code choice. Root DRMP is the only approved removal
profile; expanding it requires a new proof, not an assumption of optionality.

F12's symmetric default and `screening_mode` are operator requirements, not
claims from 3GPP. The maintainer confirmed on 2026-11-24 that route targets
qualify regardless of connection initiation direction. FR-012 and the
configuration contract define finite scopes, default-route denial, explicit
enforcement and no cross-partner fallback. T084-T086 are implemented with the
scoped evidence in the acceptance register; the requirements review itself
did not create a runtime permit.

The 4 MiB incoming bound remains an operator-adjustable assumption. No
throughput/latency target is specified. Constitution Part B governs Build
completion; nightly 80% coverage and audit errors remain separately visible.

### Selected conditional-source review, 2026-11-24

Copilot reviewed the supplied local Release 19 references while implementing
T087. This is an implementation-author review, not standards-reviewer
sign-off or completion of T088's whole reachable-closure audit.

- V002: TS 29.272 V19.6.0 §5.2.3.1.2 distinguishes standalone-node
  recommendations from the combined-node immediate-use condition. Group
  presence does not establish immediate-use intent when the flag is absent.
  The current relay has no authoritative request-local intent input; retain
  this question rather than invent a missing-AVP error or peer-wide intent.
- V004: TS 32.422 V19.7.0 §5.10.30 explicitly references the NR measurement
  list's bits 3/4 for the Immediate-MDT RRM-period condition. Together with
  §5.10.3 this supports the existing DL-bit checks, not an assumed extension
  to separate UL bits. Direction-specific applicability and wire proof stay
  open; no broader mask was implemented.
- V008: TS 29.336 V19.1.0 §8.4.77 permits zero, one or two served-party
  addresses and constrains a dual-family pair to IPv4v6. It also requires a
  delivery mechanism when the Non-IP indicator is true and excludes the
  Non-IP fields when PDN-Type is present. Existing
  `validate_pdn_report_type/1`, `pdn_status_report_conditions_test/0` and
  `pdn_status_report_addresses_test/0` cover selected observable constraints.
  The Address value itself does not distinguish an IPv6 address from a
  prefix; no unconditional lower-64-bit check or unsupported single-family
  pairing rule was added.

V001/V003/V005-V010 still need their specified per-predicate classification,
authoritative context or cited disposition, and affected command/role wire
evidence. The existing named-policy and generic validator tests do not close
those rows. T088 and its aliases remain unchecked.

## R5. Peer-level application-validation compatibility mode

The maintainer selected a per-peer `validation_mode` with `strict` and
`non_strict` values; omission in a supported configuration means `strict`.
Selection is an OpenDSC interoperability policy, not a behavior prescribed by
RFC 6733 or TS 29.272. Both modes run application validation on safely decoded
S6a/S6d messages. Strict mode retains validator-rejection behavior.
Non-strict mode may continue a safely decoded request or correlated answer
despite application-validator findings and emits a privacy-safe warning.

The mode is captured with the request's configuration generation and applies
to messages received from the configured peer, including correlated answers.
It does not relax framing/decoding, transaction correlation, admission,
partner screening, route eligibility, loop checks, exactly-once completion or
handling of uncorrelated/late answers. Other applications and local backend
delivery are outside its scope. The warning records only bounded peer and
validation context plus safe AVP code/vendor identifiers; it must not include
AVP values or application payloads.

The mode intentionally permits forwarding an application-validator-rejected
message and therefore is not a standards-compliance claim. The receiving
Diameter application may still reject it. The observed `PDN-GW-Allocation-Type`
case is one example of a validator finding that an operator may choose to
tolerate; this mode is general and does not add a one-AVP exception or a global
validation bypass. T090-T095 implement and verify the peer-scoped behavior and
its focused regressions. Those results do not close the conditional standards
audit or establish full F12 acceptance.
