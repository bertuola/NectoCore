# F18 Research Decisions

## R1. Protocol baseline and procedure

**Decision:** Pin 3GPP TS 29.272 V19.6.0 (Release 19); use the
corresponding ETSI TS 129 272 V19.6.0. S13 connects MME to EIR and S13'
connects SGSN to EIR; both use Application-Id 16777252, Command-Code 324 and
3GPP Vendor-Id 10415. Review the procedure and every reachable CCF/AVP
definition, conditional rule, type, cardinality, flags and origin against the
pinned sources before enabling the application.

**Evidence:** The [official 3GPP archive](https://www.3gpp.org/ftp/Specs/archive/29_series/29.272/)
lists `29272-j60.zip`, whose document is TS 29.272 V19.6.0 (2026-09). The
[ETSI PDF](https://www.etsi.org/deliver/etsi_ts/129200_129299/129272/19.06.00_60/ts_129272v190600p.pdf)
is the previously reviewed F12 source; its SHA-256 is recorded in
[`test/fixtures/s6a/README.md`](../../test/fixtures/s6a/README.md).
Clauses 6.1 and 6.2.1 define the interface and ME identity procedure;
7.1.3-7.1.4 cover accounting and session behavior; 7.2.2 and 7.2.19-7.2.20
identify the commands; 7.3.3-7.3.5 and 7.3.51 define terminal information
and equipment status; 7.4.3.5 defines unknown equipment. RFC 6733 sections
6 and 7 govern base routing and errors.

**Findings:** ECR carries Terminal-Information. Although its generic grouped
definition permits optional members, the S13 procedure requires IMEI and
allows Software-Version; the procedure restricts S13 members. Do not equate
generic dictionary optionality with valid S13 input. IMEI plus software
version can expose IMEISV; no standalone IMEISV AVP is assumed.
Equipment-Status values 0, 1, 2 represent permitted, prohibited and tracking
listed, respectively, and the procedure requires status on
DIAMETER_SUCCESS. Unknown equipment is Experimental-Result vendor 10415,
code 5422; a backend supplies it as an error, never a fabricated status.
IMEI should contain 14 digits and may include a 15th digit; the EIR uses the
first 14 digits and ignores a received 15th digit (§§6.2.1.3, 7.3.4). The
ECR and ECA use Command-Code 324, Application-Id 16777252, and the P flag;
ECR has R set and ECA has R cleared (§§7.2.2, 7.2.19-7.2.20). Both carry
mandatory Auth-Session-State set to NO_STATE_MAINTAINED (1); neither may
include Authorization-Lifetime or Session-Timeout (§7.1.4). An ECA must
carry one applicable result; a successful result requires Equipment-Status,
while unknown equipment is Experimental-Result (Vendor-Id 10415, code 5422)
(§§6.2.1.1, 6.2.1.3, 7.4.3.5).

TS 29.272 §7.2.2 prohibits Vendor-Specific-Application-Id in commands
defined by the specification and says a receiver ignores it if present.
The optional occurrence in the ECR/ECA CCFs (§§7.2.19-7.2.20) does not
override this rule. This is a command rule, not a capability-advertisement
rule: RFC 6733 §5.3.1 defines Auth-Application-Id and §5.3.6 defines
Vendor-Specific-Application-Id for application capability advertisement.
The versioned TS 29.272 V19.6.0 PDF supplied in `docs/ref_specs/` has
SHA-256
`f3b460c096ed2c7c91f4e878a4ce4c10163073532e208f48264d5b15b6667de2`.

**Alternatives:** Using the unreviewed mixed draft as a normative source, or
using the latest unspecified release, would hide grammar and flag errors.

## R2. Separate dictionary and inheritance

**Decision:** Extend the F3/F12 definition family with a distinct S13
dictionary, not a second application ID in the existing S6a dictionary.
Explicitly inherit the needed shared definitions from the compiled F12
dictionary; compile with OTP `diameter_make:codec/2`'s `indirect_inherits`
option so transitive inherited definitions resolve. Generate dependencies in
order and test wire encoding and decoding on OTP 29.1.2. The inherited source
must be checked for S13-specific reused-AVP flag overrides and group closure;
where a definition differs, factor or override it in a standards-correct
way and prove that S6a is unchanged. Record the full audit in a reviewed
traceability artifact; name matching and successful compilation are not
sufficient.

**Evidence:** [`ts29272_s6a_s13_r19.dia`](../../apps/stacks/necto_diameter/dia/ts29272_s6a_s13_r19.dia)
declares application 16777251 and contains shared Terminal-Information,
IMEI, Software-Version, MEID and Equipment-Status definitions.
[F12 research](../012-s6a-proxy-screening/research.md) records that the mixed
draft is rejected for the S13 header. OTP 29.1.2's
[`diameter_make:codec/2` documentation](https://www.erlang.org/doc/apps/diameter/diameter_make.html#codec/2)
describes `indirect_inherits` as recursive inheritance.
[`gen_s6a_s13_r19.escript`](../../apps/stacks/necto_diameter/scripts/gen_s6a_s13_r19.escript)
now generates S13 after loading the generated S6a dictionary. The S13
dictionary inherits the shared IMEI, Software-Version and DRMP definitions
from F12, while inheriting base RFC 6733 AVPs and applying local S13
Terminal-Information and Equipment-Status overrides.

**Alternatives:** Inserting ECR/ECA into the 16777251 source fails the
application-ID check. Duplicating the shared F12 vocabulary without a
traceable source creates drift; inherit or explicitly factor it instead.

## R3. Edge, configuration and backend

**Decision:** Use existing F10 `application_modules` and schema-4 backend
bindings with a unique S13 alias, configured application 16777252,
hosted identity, authorization and routes. S13 and S13' differ by configured
origin peer, not a second application identifier. Apply the common edge
before F6 route or F13 local delivery. Extend application-specific
validation and backend answer verification; retain F13's 5012 failure,
3004 deadline, bounded duplicate store and alarm behavior. Success requires
the backend's valid status; result-only success is not a substitute.

**Evidence:** [`opendsc_backend.erl`](../../src/diameter/opendsc_backend.erl)
defines `handle_request/3` and map-format answers.
[`opendsc_backend_dispatch.erl`](../../src/diameter/opendsc_backend_dispatch.erl)
special-cases S6a and uses a generic dictionary path for other applications;
the S13 path needs explicit conditional semantic checks.
[`opendsc_diameter_cb.erl`](../../src/diameter/opendsc_diameter_cb.erl)
currently gates request validation on 16777251. The F13
[backend](../013-edge-middleware/contracts/backend-behaviour.md) and
[configuration](../013-edge-middleware/contracts/configuration.md)
contracts describe the existing boundary. F12/F13 acceptance is pending.

**Alternatives:** An EIR-specific bypass would lose authorization, deadlines
and snapshot consistency. A new public management API or persistent policy
database is not needed by the proposed contract.

## R4. Privacy and F17 dependency

**Decision:** Classify Terminal-Information, IMEI and Software-Version as
subscriber identifiers as requested; classify other reachable equipment and
subscriber identifiers, including MEID and User-Name, conservatively.
Add an ECR-specific mandatory-redaction policy that applies in *both* F17
capture modes. Recursively sanitize grouped contents; fail closed for
unknown/unclassifiable fields or encoding errors, including fields carried by
malformed requests. Logs and events use the existing allowlist; traces omit
values and metrics use bounded configuration-derived labels. Protect
synthetic markers in logs, traces and persisted captures while leaving the
live forwarded payload intact.

**Evidence:** The [F17 capture contract](../017-metrics-pcap-tracing/contracts/capture.md)
normally relaxes subscriber-identifier masking in audited unmasked mode.
F18 FR-008 deliberately imposes a stricter per-ECR rule; classifying fields
alone is insufficient. F17 is not yet implemented, so complete acceptance
depends on its provider and actual persisted artifacts.

**Alternatives:** Inheriting F17's general unmasked exception violates F18;
disabling capture silently or writing raw data on a redaction failure is
unacceptable.

## R5. Verification and diagnostics

**Decision:** Use synthetic OTP MME, SGSN, EIR and an in-node EIR backend.
Cross both origin types and relay/proxy paths; test middleware results, unknown
equipment, failures, deadlines, duplicate races, invalid configuration,
unroutable and unauthorized requests and malformed messages. Assert forbidden
destinations receive nothing. Inspect captures and traces as well as logs
with distinctive synthetic markers in masked and otherwise-unmasked modes.
Reuse `diameter.routing.*`, `diameter.validation.failed` and the existing
`backend.*` events and `backend_failing` alarm; add no F18-specific alarm.

**Alternatives:** A mock-only codec test, a single MME exchange or log-only
inspection cannot prove routing, EIR delivery or capture privacy.

## Acceptance-blocking follow-through

The [S13 traceability matrix](s13-avp-traceability.csv) records both command
grammars, their named grouped-AVP closure, inherited RFC 6733 AVPs, relevant
flags, cardinalities, values and conditional rules. The generic `*[AVP]`
and Failed-AVP contents are intentionally open-ended under RFC 6733; they
cannot be enumerated as a finite standards matrix and are governed by its
unknown-AVP and error rules. The current shared S6a dictionary's generic
Terminal-Information group and Equipment-Status labels need S13-specific
overrides: S13 permits only IMEI and Software-Version in Terminal-Information
and uses the standard status names PERMITTEDLISTED, PROHIBITEDLISTED and
TRACKINGLISTED on the wire. A present MEID remains sensitive but makes the
S13 request invalid.

The matrix is a standards review artifact, not proof of generated-code or
on-wire behavior. The generated codec, focused decoded-wire tests and actual
capture-path tests remain implementation deliverables; F17 capture acceptance
is still open. In particular, prove the Vendor-Specific-Application-Id
command rule on the wire without confusing it with capabilities
advertisement, and verify malformed MEID-bearing request protection.

## Initial implementation readiness (2026-11-20)

Linux and the pinned toolchain were checked: `scripts/check_otp.escript`
accepted OTP 29.1.2 and installed rebar3 reports 3.28.0. F6 is implemented
locally and its acceptance gates are verified. F10, F12 and F13 remain
in-progress with acceptance gates open; F17 is in progress and its actual
capture/tracing provider remains a mandatory F18 privacy dependency. These
dependencies are not considered accepted by this readiness check.
