# F21 Research: SLg Location Services

**Status**: Planning research complete, 2026-11-20. It pins the standards
baseline and design constraints; it does not certify a dictionary or
implementation.

## Standards baseline

**Decision**: Use 3GPP TS 29.172 V19.0.0 and TS 23.271 Release 19 for stage-2
and stage-3 location flows.

**Rationale**: V19.0.0 is the latest ETSI Release 19 edition found for
TS 29.172 and explicitly identifies the SLg ELP application and procedures.

**Normative sources**:

- TS 29.172 V19.0.0, §7.2: vendor-specific application and command codes.
- TS 29.172 V19.0.0, §7.3.1–7.3.4: PLR/PLA/LRR/LRA command definitions.
- TS 29.172 V19.0.0, §7.4: SLg AVP definitions.
- TS 29.172 V19.0.0, §7.5: Result-Code and Experimental-Result handling.
- TS 23.271 Release 19: location-services stage-2 flows.
- RFC 6733: Diameter base protocol, correlation and proxy behavior.

Official source:
[TS 29.172 V19.0.0](https://www.etsi.org/deliver/etsi_ts/129100_129199/129172/19.00.00_60/ts_129172v190000p.pdf).

## Command and AVP traceability

The command profiles below were reconciled against the Release 19 §7.3
command definitions and their indexed AVP definitions in §7.4. Cardinality
notation is `1` for mandatory singleton, `0..1` for optional singleton,
`0..n` for repeated extensions, and the explicit range shown for bounded
group members. The Release 19 section index identifies the SLg profile and
the later additions through §7.4.65. The official TS is normative; the
indexed Release 19 clause pages and a machine-readable command profile were
used to cross-check the transcription.

| Command | Header | Required singleton AVPs, in addition to the common set | Optional singleton AVPs | Repeated AVPs |
|---|---|---|---|---|
| PLR | 8388620, R=1, P=1, App-Id 16777255 | Destination-Host(293), Destination-Realm(283), SLg-Location-Type(2500), LCS-EPS-Client-Name(2501), LCS-Client-Type(1241) | DRMP(301), Vendor-Specific-Application-Id(260), User-Name(1), MSISDN(701), IMEI(1402), LCS-Requestor-Name(2502), LCS-Priority(2503), LCS-QoS(2504), Velocity-Requested(2508), Supported-GAD-Shapes(2510), LCS-Service-Type-ID(2520), LCS-Codeword(2511), LCS-Privacy-Check-Non-Session(2521), LCS-Privacy-Check-Session(2522), Service-Selection(493), Deferred-Location-Type(2532), LCS-Reference-Number(2531), Area-Event-Info(2533), GMLC-Address(2405), PLR-Flags(2545), Periodic-LDR-Information(2540), Reporting-PLMN-List(2543), Motion-Event-Info(2559) | Supported-Features(628), extension AVP, Proxy-Info(284), Route-Record(282) |
| PLA | 8388620, R=0, P=1, App-Id 16777255 | Common set only | DRMP(301), Vendor-Specific-Application-Id(260), Result-Code(268), Experimental-Result(297), Location-Estimate(1242), Accuracy-Fulfilment-Indicator(2513), Age-Of-Location-Estimate(2514), Velocity-Estimate(2515), EUTRAN-Positioning-Data(2516), ECGI(2517), GERAN-Positioning-Info(2524), Cell-Global-Identity(1604), UTRAN-Positioning-Info(2527), Service-Area-Identity(1607), Serving-Node(2401), PLA-Flags(2546), ESMLC-Cell-Info(2552), Civic-Address(2556), Barometric-Pressure(2557), Failed-AVP(279) | Supported-Features(628), extension AVP, Proxy-Info(284), Route-Record(282) |
| LRR | 8388621, R=1, P=1, App-Id 16777255 | Destination-Host(293), Destination-Realm(283), Location-Event(2518) | DRMP(301), Vendor-Specific-Application-Id(260), LCS-EPS-Client-Name(2501), User-Name(1), MSISDN(701), IMEI(1402), Location-Estimate(1242), Accuracy-Fulfilment-Indicator(2513), Age-Of-Location-Estimate(2514), Velocity-Estimate(2515), EUTRAN-Positioning-Data(2516), ECGI(2517), GERAN-Positioning-Info(2524), Cell-Global-Identity(1604), UTRAN-Positioning-Info(2527), Service-Area-Identity(1607), LCS-Service-Type-ID(2520), Pseudonym-Indicator(2519), LCS-QoS-Class(2523), Serving-Node(2401), LRR-Flags(2530), LCS-Reference-Number(2531), Deferred-MT-LR-Data(2547), GMLC-Address(2405), Reporting-Amount(2541), Periodic-LDR-Information(2540), ESMLC-Cell-Info(2552), 1xRTT-RCID(2554), Delayed-Location-Reporting-Data(2555), Civic-Address(2556), Barometric-Pressure(2557) | Supported-Features(628), extension AVP, Proxy-Info(284), Route-Record(282) |
| LRA | 8388621, R=0, P=1, App-Id 16777255 | Common set only | DRMP(301), Vendor-Specific-Application-Id(260), Result-Code(268), Experimental-Result(297), GMLC-Address(2405), LRA-Flags(2549), Reporting-PLMN-List(2543), LCS-Reference-Number(2531), Failed-AVP(279) | Supported-Features(628), extension AVP, Proxy-Info(284), Route-Record(282) |

The common required singleton set is Session-Id(263), Auth-Session-State(277),
Origin-Host(264), and Origin-Realm(296). Vendor-Specific-Application-Id is
syntactically recognized for compatibility, but compliant SLg nodes do not
send it and receivers ignore it (§7.2). The command grammar allows at most
one instance of each bracketed optional AVP; `*` denotes zero or more.
Answers use the same command code as their request with R cleared. Their
Result-Code and Experimental-Result alternatives are mutually exclusive
(RFC 6733 §7.1.1 and TS 29.172 §7.5); failed answers use Failed-AVP where
required by RFC 6733 §7.5.

The command AVPs with Vendor-Id 10415 have V=1. The M bit is shown here as
`set` or `-` (clear); AVPs omitted from this table are base/IETF AVPs with
Vendor-Id 0 and V=0. This catalog covers every named 3GPP AVP in the four
command envelopes and their grouped closure.

| Code | AVPs | Vendor-Id | M |
|---:|---|---:|:---:|
| 318 | 3GPP-AAA-Server-Name | 10415 | set |
| 628-630 | Supported-Features, Feature-List-ID, Feature-List | 10415 | - |
| 701, 1241, 1242, 1402 | MSISDN, LCS-Client-Type, Location-Estimate, IMEI | 10415 | set |
| 1237, 1238, 1240 | LCS-Format-Indicator, LCS-Name-String, LCS-Requestor-Id-String | 10415 | set |
| 1407, 1489 | Visited-PLMN-Id, SGSN-Number | 10415 | set |
| 1604, 1607 | Cell-Global-Identity, Service-Area-Identity | 10415 | - |
| 2401-2405 | Serving-Node, MME-Name, MSC-Number, LCS-Capabilities-Sets, GMLC-Address | 10415 | set, except 2405 |
| 2408-2410 | MME-Realm, SGSN-Name, SGSN-Realm | 10415 | - |
| 2405 | GMLC-Address | 10415 | - |
| 2500-2505 | SLg-Location-Type, LCS-EPS-Client-Name, LCS-Requestor-Name, LCS-Priority, LCS-QoS, Horizontal-Accuracy | 10415 | set |
| 2506-2511 | Vertical-Accuracy, Vertical-Requested, Velocity-Requested, Response-Time, Supported-GAD-Shapes, LCS-Codeword | 10415 | set |
| 2512-2519 | LCS-Privacy-Check, Accuracy-Fulfilment-Indicator, Age-Of-Location-Estimate, Velocity-Estimate, EUTRAN-Positioning-Data, ECGI, Location-Event, Pseudonym-Indicator | 10415 | set |
| 2520-2523 | LCS-Service-Type-ID, LCS-Privacy-Check-Non-Session, LCS-Privacy-Check-Session, LCS-QoS-Class | 10415 | set |
| 2524-2529 | GERAN-Positioning-Info, GERAN-Positioning-Data, GERAN-GANSS-Positioning-Data, UTRAN-Positioning-Info, UTRAN-Positioning-Data, UTRAN-GANSS-Positioning-Data | 10415 | - |
| 2530-2548 | LRR-Flags, LCS-Reference-Number, Deferred-Location-Type, Area-Event-Info, Area-Definition, Area, Area-Type, Area-Identification, Occurrence-Info, Interval-Time, Periodic-LDR-Information, Reporting-Amount, Reporting-Interval, Reporting-PLMN-List, PLMN-ID-List, PLR-Flags, PLA-Flags, Deferred-MT-LR-Data, Termination-Cause | 10415 | - |
| 2549-2565 | LRA-Flags, Periodic-Location-Support-Indicator, Prioritized-List-Indicator, ESMLC-Cell-Info, Cell-Portion-ID, 1xRTT-RCID, Delayed-Location-Reporting-Data, Civic-Address, Barometric-Pressure, UTRAN-Additional-Positioning-Data, Motion-Event-Info, Linear-Distance, Maximum-Interval, Sampling-Interval, Reporting-Duration, Reporting-Location-Requirements, Additional-Area | 10415 | - |

DRMP (301) is defined by RFC 7944 with Vendor-Id 0, V=0, M=0. Base AVPs
named in the command grammar use Vendor-Id 0 and V=0; their M bit is defined
by the respective RFC (including Service-Selection(493), whose M bit is
set). The AVP code/flag table in TS 29.172 §7.4.1 is the normative source
for the SLg-specific rows above.

Grouped closure and conditional structure are traced to the corresponding
§7.4 definitions: LCS-EPS-Client-Name (7.4.3) and LCS-Requestor-Name
(7.4.4) contain their name/id string and format indicator; LCS-QoS (7.4.6)
contains QoS class, accuracy, vertical-requested, and response-time fields;
the two privacy-check groups (7.4.23-24) each contain one
LCS-Privacy-Check; GERAN/UTRAN positioning groups are defined in 7.4.29
and 7.4.32; Serving-Node is defined in 7.4.28; Area-Event-Info contains a
required Area-Definition and optional event timing/reporting members, with
1..10 Area and up to 240 Additional-Area members; Periodic-LDR-Information
contains Reporting-Amount and Reporting-Interval; Reporting-PLMN-List
contains 1..20 PLMN-ID-List entries; Deferred-MT-LR-Data contains
Deferred-Location-Type; ESMLC-Cell-Info contains optional ECGI and
Cell-Portion-ID; Delayed-Location-Reporting-Data contains optional
Termination-Cause and Serving-Node; Motion-Event-Info contains
Linear-Distance and optional event timing/reporting members. The conditional
semantics are procedure-scoped: PLR/PLA behavior is in §7.3.1-2, LRR/LRA
behavior in §7.3.3-4, QoS fields in §7.4.6-12, and privacy-check values in
§7.4.23-24. Area-Definition has 1..10 Area members and up to 240
Additional-Area members; Area contains required Area-Type and
Area-Identification; PLMN-ID-List contains required Visited-PLMN-Id and an
optional Periodic-Location-Support-Indicator. Serving-Node contains optional
SGSN/MME identities, MSC number, 3GPP AAA server name, LCS capabilities and
GMLC address. The grouped closure also includes
UTRAN-Additional-Positioning-Data(2558) and the grouped AVPs' explicitly
listed children in §7.4.3-6, §7.4.28-34, §7.4.38-49, and §7.4.54-65.
TS §7.4.39 excludes Additional-Area for PS-MT-LR
over Lgd, outside F21's SLg profile. The dictionary records wire grammar;
authorization, privacy decisions and procedure behavior remain owned by
existing policy/runtime layers.

The following protocol conditions are distinct from the syntactic
cardinalities above and must not be inferred solely from AVP presence:

| Exchange | Conditional rule | Source |
|---|---|---|
| PLR | `SLg-Location-Type` distinguishes current, current-or-last-known, initial, activate-deferred, and cancel-deferred procedures. The deferred procedure AVPs are meaningful only for the corresponding deferred operation; a relay does not reinterpret or synthesize them. | TS 29.172 §7.3.1, §7.4.2, §7.4.35-45 |
| PLR QoS | `LCS-QoS` is a request profile: QoS class, horizontal/vertical accuracy, vertical-requested, and response-time fields have their own semantics; `Velocity-Requested` separately requests velocity. Omitted optional QoS members use the defaults defined by their AVP clauses. | TS 29.172 §7.4.6-11 |
| PLA | `Result-Code` and `Experimental-Result` are alternatives, not co-present results. Location and positioning AVPs describe returned results and are not fabricated by the relay; `Failed-AVP` is used with the corresponding protocol error handling. | RFC 6733 §7.1.1, §7.5; TS 29.172 §7.3.2, §7.5 |
| LRR | `Location-Event` gives the report's procedure meaning; location, positioning, serving-node, deferred, delayed-reporting, and periodic-reporting AVPs are included only when applicable to that event and the initiating procedure. | TS 29.172 §7.3.3, §7.4.20, §7.4.35-65 |
| LRA | `Result-Code` and `Experimental-Result` are alternatives. `LRA-Flags`, `Reporting-PLMN-List`, and `LCS-Reference-Number` are response context when applicable to the report; they are not unconditional success fields. | RFC 6733 §7.1.1; TS 29.172 §7.3.4, §7.4.48-51 |

The dictionary records the Release 19 enum values for the reviewed shared
profiles: `SLg-Location-Type` 0–5 (§7.4.2), `Vertical-Requested` and
`Velocity-Requested` 0–1 (§7.4.9–10), `Response-Time` 0–1 (§7.4.11),
`LCS-Privacy-Check` 0–4 (§7.4.14), `Accuracy-Fulfilment-Indicator` 0–1
(§7.4.15), `Location-Event` 0–7 (§7.4.20), `Pseudonym-Indicator` 0–1
(§7.4.21), `LCS-QoS-Class` 0–1 (§7.4.12), `Occurrence-Info` 0–1
(§7.4.41), `Periodic-Location-Support-Indicator` 0–1 (§7.4.50),
`Prioritized-List-Indicator` 0–1 (§7.4.51), and `LCS-Client-Type` 0–3
(TS 32.299). These mappings do not imply that every optional procedure or
grouped AVP is semantically implemented by F21.

## Stage-2 flow traceability

| TS 23.271 clause | Flow relevance to F21 |
|---|---|
| §6.3.13 | MME role and access to the GMLC over SLg |
| §7.1.2 | Location reporting carries the applicable location estimate, service area, achieved quality, and optional velocity; this identifies the payloads requiring location-data protection. |
| §7.7 | SLg interface procedures connect the GMLC and MME for the corresponding location-service operations. |
| §9.1.1 | Common MT-LR flow validates the LCS client/request, resolves the target identity and serving node, and invokes the location procedure through the GMLC/MME path. |

These are stage-2 flow references, not permission for an intermediary route:
F21's fixed Destination-Host constraint remains an explicit project
clarification. Location estimates, velocity, and cell/area identities are
location-sensitive regardless of which stage-2 procedure produced them.

## Procedure and application identifiers

The SLg Application-Id is `16777255` and the 3GPP Vendor-Id is `10415`.
The command headers and grammar are captured in the traceability table above.
TS 29.172 §7.2 states that Vendor-Specific-Application-Id is not included in
commands by compliant nodes and received instances are ignored; F21 does not
emit it and accepts/ignores it if received.

## Dictionary design

**Decision**: Generate `opendsc_slg_r19` from a dedicated
`dia/ts29172_slg_r19.dia`. Build it with OTP 29.1.2 `diameter_make`,
`indirect_inherits` and a public explicit shared-AVP allowlist.

**Rationale**: SLg shares base and 3GPP AVPs with other applications.
Selective inheritance avoids copying metadata and drift. It does not prove
conformance; compile and runtime round-trip assertions remain required.

**Alternatives considered**:

- Copy every shared AVP locally: rejected because it duplicates source
  metadata and can cause code/vendor/type mismatches.
- Inherit all dictionaries recursively: rejected because unreviewed names
  can enter the SLg profile.
- A hand-written OTP module: rejected because it bypasses the repository's
  deterministic dictionary generation pattern.

## Remaining implementation verification

1. Extend generated-metadata and wire assertions as newly supported
   procedure-specific AVPs are added (T002-T005).
2. Verify `indirect_inherits` and reject missing, duplicate or incompatible
   inherited AVPs at generation/test time (T003-T005).
3. Keep the RFC 6733 direct-destination and error behavior tests distinct from
   TS 29.172 application result values (T007-T009 and T013-T024).

## Routing and middleware

**Decision**: Reuse F6, F12 and F13. Never forward fixed-destination PLR/LRR
through an intermediate peer. In middleware, F13 delivers requests and
correlates valid peer answers back to a backend.

**Rationale**: The clarification establishes direct named-peer delivery.
No session/affinity state is needed for stateless location exchanges.
Backend originations use the existing F13 request path.

## Privacy classification

**Decision**: Classify location values as `location`, subscriber identifiers
as `subscriber_identifier`, and authentication material as
`authentication`. Location values are always zeroed or omitted in
node-managed capture and never emitted in logs, traces or metrics.

| Content | Class | Handling |
|---|---|---|
| Location-Estimate | `location` | Never clear in logs, traces, metrics, exports or captures |
| Velocity-Estimate | `location` | Never clear in logs, traces, metrics, exports or captures |
| ECGI and reviewed cell/area AVPs | `location` | Never clear in logs, traces, metrics, exports or captures |
| IMSI, MSISDN, IMEI | `subscriber_identifier` | Mask or omit; audited capture exception may apply only to identifiers |
| Authentication material | `authentication` | Never clear |

The AVP names and codes are inventory inputs, not complete verified wire
metadata. Unknown or unclassifiable location content follows F17
fail-closed capture behavior.

## Alternatives considered

- Allowing intermediaries for fixed destinations: rejected by clarification.
- Adding SLg state to OpenDSC: rejected because OTP transactions and F13
  request handling provide the needed lifetime.
- Adding F21 events/alarms: rejected because existing routing, screening,
  backend and validation contracts cover the outcomes.
