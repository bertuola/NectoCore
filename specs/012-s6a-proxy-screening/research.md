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
wrapped field names. The draft declares the `IDR-Flags` AVP type but keeps
`IDR-Flags` commented out in the IDR command grammar, matching the Release 19
CCF. This comparison is not a reviewed traceability matrix: it does not
establish AVP flags, nested definitions, conditions, enum values or inherited
AVPs.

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
conditionality remains open: the standalone-MME and standalone-SGSN rules
depend on the sender's node type, which is not represented in partner
configuration, and the requirement for Immediate-Response-Preferred depends
on whether vectors are needed for immediate use. The proxy must not infer
either predicate from the AVPs alone.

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
realm/application role mappings and partner policies (schema 3), preserving
version-1/2 migration, history, rollback, LKG and F11 backup/restore. Old
configurations retain routes and peers but acquire no implicit authorization.
Compile the policies and immutable proof metadata before commit. Capture
one snapshot for an entire request and all its attempts; enforce egress
authorization again when selecting each live, revision-bound peer.

Accept an AVP-removal rule only when its entire declared message scope and
interacting rules are statically proven safe against the reviewed grammar and
documented cross-field conditions. A conservative, explicitly reviewed
allowlist is acceptable; unknown contexts or extensions fail compilation.
Runtime revalidation is a second barrier, not a substitute for proof.

**Implementation evidence (foundation only):** Schema decoding now accepts
schema 3 and migrates schema 1/2 into schema 3 with empty `partners` and
`roles`. The managed store writes schema 3 and preserves the bytes and digests
of retained legacy history/LKG documents. `opendsc_config` validates the
normalized policies and publishes compiled roles and partner policies in the
same immutable snapshot as routes and peer revisions. Focused schema, store,
snapshot and backup tests cover this foundation.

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
standards-valid. The schema migration Common Test case remains unverified
because its alarm sampler was not ready.

**Validation implementation status:** The production Release 19 application
dictionary is registered with the service and callback. The current validator
re-decodes available packet bytes with that dictionary, checks supported
command/header direction and proxiable-bit requirements, translates OTP
decode errors, requires answer result information, and checks integer
width/ranges. It is not a complete implementation of Release 19 conditional
AVP semantics or all enumerated value domains. In particular, the complete
RAT-Type domain remains incomplete; no claim of
complete T024 validation is made.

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

1. Verify the complete RAT-Type value domain from the applicable TS 29.212
   version before completing its semantic validation in T024. No complete
   RAT-Type inventory is claimed; the QCI/pre-emption follow-up below closes
   only the domains verified there.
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
Nested ULA wire regressions cover standard/operator-specific QCIs and both
pre-emption states, including rejected reserved/spare and invalid values.
The focused suites pass (15 tests), and genuine independent TCP/SCTP relay
reruns return AIR/ULR 2001 with zero-drop seals; see the F7 report.
This supersedes earlier QCI-unverified notes only. Full RAT-Type semantics,
other conditional validation and F12 acceptance remain open.
