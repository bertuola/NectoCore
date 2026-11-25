# F12 Standards Review: Open Conditional-Validation Points

**Status:** Open
**Review checkpoint:** 2026-11-25
**Scope:** TS 29.272 Release 19 S6a/S6d conditional and value-rule validation,
with related TS 29.336, TS 32.422 and RFC 6733 behavior where cited.

The canonical verification register remains in
`specs/012-s6a-proxy-screening/research.md`.

This note supports future standards analysis; it is not a protocol
specification or an acceptance claim. Standards applicability for V001–V010
remains open. Reviewer identity is intentionally not recorded.
Existing implementation and test evidence is partial and does not close an
open predicate. Do not infer request intent, RAT selection, sender node type,
or subscriber history from adjacent peers or plausible AVPs.

## Review method

For each predicate, record the exact source release and clause, command and
request/answer direction, AVP group path, required observable or trusted
input, permitted and prohibited alternatives, and the behavior when context
is unavailable. Where the specification defines an error, record its
Result-Code and Failed-AVP requirements. Where it does not resolve
applicability, retain the question as open rather than adding a guessed rule
or error.

Closure evidence should include focused decoded-message tests and local
synthetic wire tests for the affected command and role. Strict-mode invalid
requests must not reach initial or failover peers; malformed correlated
answers must not be retried or answered. Non-strict mode may tolerate only
safely decoded application-validator findings and must retain screening,
admission, routing and correlation guards. Evidence and logs must contain no
application payload or AVP values.

## Open points

### V001 — AIR sender node type

**Sources:** TS 29.272 V19.6.0 §§5.2.3.1.2–5.2.3.1.3.

**Question:** For an AIR from a relayed origin whose Origin-Host has no
trusted node-type mapping, do these clauses require a specific way to
determine whether the sender is an MME, SGSN or combined node? What is the
standards-backed handling when that type is unavailable?

**Current evidence:** The implementation can use a directly configured
`s6a_node_type` or a partner-scoped Origin-Host mapping. Unknown relayed
origins are not assigned the adjacent connection's type. AIR group
exclusivity, known node-type cases and multiple-vector Item-Number behavior
have focused tests; they do not settle unknown-type applicability.

**Illustrative test shape:** Send otherwise equivalent AIRs with a mapped
Origin-Host and an unmapped Origin-Host. Verify the mapped case against the
cited rule and verify the unknown case does not silently inherit the
connection peer's node type. Expected disposition for type-dependent rules
remains open.

### V002 — AIR immediate-use intent

**Source:** TS 29.272 V19.6.0 §5.2.3.1.2.

**Question:** What precise request-local condition makes
`Immediate-Response-Preferred` mandatory for
`Requested-EUTRAN-Authentication-Info` and/or
`Requested-UTRAN-GERAN-Authentication-Info`? Does the clause define that
intent from the AIR itself, or does it require another authoritative input?

**Current evidence:** The available review notes distinguish standalone-node
recommendations from the combined-node immediate-use condition. The relay has
no authoritative request-local immediate-use input; presence of an
authentication-information group alone does not establish intent.

**Illustrative test shape:** Exercise the affected request group with
immediate-use intent true, false and unavailable, including the flag present
and absent. Do not choose an expected rejection or invent a missing-AVP error
until the applicability and input are established.

### V003 — RAT-specific ULR/PUR/MDT conditions

**Sources:** TS 29.272 V19.6.0 §§7.3.7, 7.3.13 and 7.3.149; TS 32.422
V19.7.0 §§5.10.3–5.10.7.

**Question:** Which exact field or trusted context selects LTE, UMTS or NR
for each affected ULR/PUR flag and MDT conditional rule? What is the required
handling when the selector is absent or ambiguous?

**Current evidence:** Known node-type flag rules and RAT-Type value
membership are separate from RAT-specific applicability. Do not assume the
ULR's RAT-Type selects every PUR or MDT condition, or apply a union of
incompatible RAT rules.

**Illustrative test shape:** For each affected command/group, vary the
authoritative RAT selector across applicable values, then test absent and
conflicting context. Assert only the rules supported by the reviewer-cited
mapping; unresolved cases remain open.

### V004 — NR MDT uplink M4/M5 bits

**Sources:** TS 29.272 V19.6.0 §§7.3.139–7.3.140; TS 32.422 V19.7.0
§§5.10.3 and 5.10.30.

**Question:** Does the cited Immediate-MDT RRM-period condition apply only to
the NR measurement-list bits identified by the source, or also to separate
uplink M4/M5 bits? What AVP presence behavior follows for each applicable
bit?

**Current evidence:** The local review found support for existing downlink
bit checks, but did not establish that the rule extends to the separate
uplink bits.

**Illustrative test shape:** Toggle each cited downlink and uplink bit
independently and in combination, with the corresponding RRM-period AVPs
present and absent. Keep expected outcomes for uplink cases open until the
source establishes applicability.

### V005 — RSR inherited conditions

**Sources:** TS 29.272 Table 5.2.4.1.1/1 and §5.2.4.1.2.

**Question:** Which IDR- or DSR-specific conditions, if any, also apply to
RSR subscription or deletion groups? For every inherited condition, what
group path and present/absent behavior are required?

**Current evidence:** Reset-ID and RSR mutual-exclusion cases have focused
evidence. The inheritance of other IDR/DSR conditions has not been
established.

**Illustrative test shape:** Construct RSRs with each candidate inherited
group absent and present, including combinations with Reset-ID. Do not reuse
an IDR/DSR rule in RSR solely because the AVP names overlap.

### V006 — ULA/IDR subscriber-history dependencies

**Sources:** TS 29.272 V19.6.0 §§5.2.1.1.3, 5.2.2.1.3 and 7.3.35–7.3.36.

**Question:** Which remaining APN or barring conditions depend on prior
subscriber state or default-change intent rather than the current ULA/IDR
fields? Does the standard define a request-local input that allows a
stateless relay to determine those conditions?

**Current evidence:** Selected presence, value and APN-profile conditions
have tests. Prior subscriber state and intent are not available to the
current relay path; do not introduce a subscriber-state store to infer them.

**Illustrative test shape:** Compare identical on-wire messages under
different hypothetical prior subscriber states. If validity would differ,
identify the required authoritative input and owner; absent that input, leave
the condition open rather than classifying from the message alone.

### V007 — IDA response fields

**Sources:** TS 29.272 V19.6.0 Table 5.2.2.1.1/2 and §5.2.2.1.2.

**Question:** Which IDA fields can be validated using only the correlated
IDR, and which depend on prior subscriber state or another unavailable
input? What is the required behavior for each field when that input is
unavailable?

**Current evidence:** IDR flag and status-reference correlation has focused
tests. Remaining state-dependent IDA conditions have not been inventoried
per field.

**Illustrative test shape:** Pair each candidate IDA field with correlated
IDRs that request, omit or vary the associated data. Include missing and
unexpected fields. Record the expected answer behavior only after its
request-local or external dependency is established.

### V008 — PDN, monitoring and PDP conditions

**Sources:** TS 29.336 V19.1.0 §§8.4.2, 8.4.24 and 8.4.77; TS 29.272
V19.6.0 §§7.3.74–7.3.75A and 7.3.195–7.3.196.

**Question A — address versus prefix:** Do the applicable address fields
represent host addresses or prefixes? If prefix semantics apply, which
context or AVP signals them and what bit constraints are required?

**Question B — remaining conditions:** Which additional conditional/value
rules apply to the supported PDN report, monitoring and PDP groups? For each,
identify the AVP/group path, valid alternatives and Result-Code/Failed-AVP
behavior.

**Current evidence:** Selected monitoring dependencies, value domains, PDN
status and address-family cases are implemented and tested. The local review
notes that an `Address` encoding alone does not distinguish an IPv6 address
from a prefix; it does not support an unconditional lower-bit check.
Existing tests cover selected, not exhaustive, report/PDP conditions.

**Illustrative test shape:** Cover zero, one and two served-party addresses,
the cited dual-family case, and the Non-IP indicator/delivery-mechanism
relationship. Add prefix-bit assertions only if a cited rule establishes
prefix semantics in that context. Separately enumerate remaining report/PDP
alternatives and test each applicable branch.

### V009 — E-bit answers and extensions

**Sources:** RFC 6733 §7.2 and the application-specific definitions in
research R1.

**Question:** Which error-answer and Failed-AVP rules must the application
validator enforce, and how should it treat known scalar/grouped extensions
and unknown optional or mandatory AVPs? What behavior is required for a
malformed correlated answer?

**Current evidence:** Base error-answer projection and selected grouped
extension cases have evidence, but the complete reachable extension
inventory has not been established. Existing malformed-answer/no-retry
tests do not establish coverage of every extension case.

**Illustrative test shape:** Compare a valid E-bit answer with known error
AVPs, a malformed grouped error AVP, and unknown optional/mandatory
extensions. For correlated and uncorrelated answers, verify the documented
disposition, no answer to an answer, and no retry. Exact acceptance rules
remain open until cited.

### V010 — Complete reachable-rule inventory

**Sources:** All eight command pairs and clause matrix in research R1, with
the applicable standards cited by V001–V009.

**Question:** Does the clause matrix enumerate every reachable
conditional/value rule for each supported request/answer pair, including
nested groups and standard extensions? If not, which command, group or source
areas are missing?

**Current evidence:** The implementation has substantial command, group,
range and conditional checks, but the research register explicitly says
there is no complete reachable-closure audit. Unenumerated “other
conditions” do not count as closure.

**Illustrative audit row:** For each rule, record command and direction,
source clause/release, AVP/group path, required input, allowed/prohibited
alternatives, expected Result-Code/Failed-AVP, decoded and live-wire test
references, and disposition (`implemented`, `not applicable` with citation,
or `open` with owner and required context).

## Current disposition

### Reviewer-directed handling when context is unavailable (2026-11-25)

For V001–V010, when the request and trusted captured configuration do not
establish whether an open conditional rule applies, accept the request through
the normal relay path and emit a payload-free, allowlisted exception diagnostic
identifying the bounded validation stage and unavailable context. Do not infer
intent, node type, RAT or subscriber history. Keep independent admission,
screening, routing, decode and correlation guards in force.

V001 is explicitly dispositioned: when the AIR sender node type has no trusted
mapping, accept and log the unresolved type-dependent validation exception;
never inherit the adjacent connection's node type. No standards-mandated error
mapping for an unknown sender-type mapping has been established. If a
standards-backed rule or independently known invalid condition would require a
new rejection for any open point, obtain reviewer direction first and provide
the exact clause, request context, and Result-Code/Failed-AVP rationale.

This operational disposition does not close the underlying standards audit.
V008 remains split into address/prefix and remaining report/PDP questions.
T088/T100 remain incomplete until the register contains the applicable
predicate evidence and the accepted-exception logging behavior is verified.
