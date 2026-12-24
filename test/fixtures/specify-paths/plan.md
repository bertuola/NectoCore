# Implementation Plan: S6a/S6d Proxy, Screening and Validation

**Branch**: `main` | **Date**: 2026-11-13 | **Spec**: [spec.md](spec.md)

**Status**: Requirements reconciled 2026-11-24. Research records completed
dictionary/API decisions and separate remaining semantic questions; this plan
does not establish implementation or acceptance.

**Lane**: Full; F12 introduces an application validation and partner-policy
contract and changes the configuration trust boundary.

## Summary

Extend the common Diameter edge with default-deny partner screening for all
application requests, and a complete reviewed S6a/S6d validator and optional
proxy role selected independently by destination realm and Application-Id.
Each request captures one F10 configuration generation and follows
decode, validate, admit, screen, route and act stages. Prove permitted
removals before publication, revalidate modifications, preserve protocol
fields, and apply the configured peer's strict or non-strict validation
disposition to decoded S6a/S6d messages.
Use OTP's public proxy/resend facilities only after a pinned-runtime spike
proves they preserve the existing F6 and F11 contracts.

## Technical Context

**Language/Version**: Erlang/OTP 29.1.2; rebar3 3.28.0.

**Primary Dependencies**: OTP `diameter` 2.7.2, existing locked dependencies
and PropEr; a reviewed generated TS 29.272 Release 19 dictionary. Do not
silently replace the test-only S6a fixture with a production dependency.

**Storage**: F10 versioned JSON operational configuration, LKG and history;
one immutable `persistent_term` generation; registry-owned private ETS for
live peer state. F11 backup/restore preserves configuration artifacts.

**Testing**: EUnit, PropEr and Common Test on pinned OTP, synthetic loopback
peers, whole-message audits and local synthetic F7 tests. Combined
handwritten-core coverage of at least 80% is the nightly reporting target,
not a blocking Build gate.

**Target Platform**: Linux only, using the production TCP/SCTP transports.
Diameter TLS is not supported by the current production configuration;
the optional TLS spike is not production transport evidence.
Preserve defensive behavior for unsupported platforms and document any
unavailable Linux transport evidence rather than treating it as passing.

**Project Type**: Single Erlang/OTP Diameter controller.

**Performance Goals**: No throughput or latency goal; correctness and bounded
resource use take precedence. `incoming_maxlen` defaults to 4 MiB as a
configurable planning assumption, not a standards requirement.

**Constraints**: Preserve F6 routing precedence and retry semantics, F11
draining and exactly-once completion, peer revision checks, OTP ownership of
protocol/transaction mechanics, structured privacy-safe events, and the
existing alarm set. Never forward unauthorized traffic. Strict validation
remains the default. The peer-scoped `non_strict` mode may continue only
successfully decoded S6a/S6d messages rejected by the application validator;
it never overrides admission, authorization, routing, loop or answer-
correlation controls.

**Scale/Scope**: All Release 19 S6a/S6d request/answer commands and their
standard extensions; partner authorization applies to all application
requests. F14 topology hiding, policy-driven AVP additions/replacements and
other proxy applications are outside F12.

F12 also owns FR-013 input normalization and name presentation in the native
configuration export. Existing F15 configuration-version REST/CLI reads
consume that representation; F12 adds no management endpoint or writer.
F15 retains ownership of the read interfaces and their access-control and
audit behavior. The Erlang core does not depend on the Elixir management layer.

## Constitution Check

**Pre-research design assessment:** No intentional principle exception is
proposed. The following gates are requirements on implementation and
acceptance, not claims that the current project already meets them.

| Principles | Required evidence |
|---|---|
| I, II | Clause-traced and line-reviewed complete Release 19 dictionary; OTP owns codec, FSMs and correlation; unresolved standards questions recorded, never assumed. |
| III, IV, V, VI | Erlang core stays independent of management layers; one common edge screens every application request; F6 precedence and one role-behavior table remain authoritative; no session cache or duplicate suppression. |
| VII, XV | F10 single-authority, atomic schema-1 publication and fail-closed partner authorization in both directions and for each alternate peer. F12 adds its policy fields to the first supported fresh-provisioned schema; do not migrate or rewrite unsupported pre-release formats. |
| VIII, IX, XVI | Allowlisted structured events with peer context and no payload values, including exception paths; no new alarms; no sensitive captures. |
| X, XI, XII, XIII | Refined increment and specification; test-first unit, property, fuzz and loopback tests; combined coverage; documentation, threat model, ADR, catalogue and changelog updates. |
| XIV, XVII, XVIII | Pinned runtime/release, recorded local synthetic F7 tests, F11 drain/backup/restore/upgrade regression evidence. |

**Post-design evidence: PARTIAL.** The complete Release 19 dictionary
inventory and deterministic generation are reviewed in [research.md](research.md).
Research R2 selects explicit public `diameter:call/4`; R3 defines local errors,
and dated reviews close RAT-Type/QCI membership. The current verification
register retains remaining conditional applicability questions. F7/F10 local
regressions must pass where affected, but neither a blanket F10 acceptance
claim nor the nightly coverage/audit report is a Build merge prerequisite.
Constitution Part B takes precedence over the older full-pipeline wording.

## Project Structure

### Documentation (this feature)

```text
specs/012-s6a-proxy-screening/
├── spec.md
├── plan.md
├── research.md
├── s6a-avp-traceability.csv
├── data-model.md
├── contracts/
│   ├── configuration.md
│   └── protocol.md
├── quickstart.md
└── tasks.md                 # execution and convergence closure map
```

### Source and tests (repository root)

```text
src/
├── opendsc_config.erl                 # compile/publish coherent generation
├── config/                            # schema, proof, store and compatibility checks
├── diameter/                          # service, callbacks, staged pipeline
├── routing/                           # existing route selection/eligibility
├── peer/                              # existing admitted owner/revision boundary
└── logging/                           # allowlisted event definitions
dia/                                   # reviewed production dictionary source
scripts/                               # deterministic dictionary/catalogue generation
test/
├── config/                            # schema rejection, transaction and snapshot cases
├── diameter/                          # proxy/relay and wire-audit loopback suite
├── routing/                           # precedence, egress and failover regressions
├── peer/ and transport/               # admission and hardening regressions
├── governance/                        # generated malformed-input properties
├── fixtures/s6a/                      # independent test-only endpoint subset
└── lifecycle/                         # F11 drain and backup/restore regressions
docs/                                  # configuration, role table, ADR, threat model,
                                       # generated events and interop evidence
```

**Structure Decision**: Extend existing application and test directories;
add narrowly scoped pure pipeline, policy compiler and validation modules
where appropriate. Reuse F10, registry and F6 boundaries rather than
introducing a second config or peer authority. Register any new test
directories individually, and register new public docs in both ExDoc extras
and the documentation inventory.

## Phased Design

### 0. Verify standards and integration assumptions

1. Establish the reviewed Release 19 dictionary, including inherited AVPs,
   command cardinalities, flags, types, extension grammar and conditional
   constraints; cross-check every command and AVP against cited clauses.
   The existing F3 fixture covers only ULR/AIR and the `dia/` draft is not
   verified. Record source provenance and deterministic generation.
2. Retain the completed `{proxy, Opts}` / `{resend, Opts}` spike on OTP 29.1.2 with
   `answer_errors=callback`, before choosing the integration. Prove candidate
   policy enforcement, bounded distinct attempts, retained F6 failure
   semantics, F11 drain, E2E/T and ordered Proxy-Info, raw unknown AVPs,
   configurable modification, and malformed-answer no-retry behavior. Resolve
   any mismatch using documented public APIs and reconcile the requested
   callback architecture before proceeding. Research R2 resolves the choice
   to the existing explicit public `diameter:call/4` path; a new callback
   design must not reopen that decision without equivalent regression proof.
3. Apply the RFC 6733 local-error rules recorded in [research.md](research.md#r3-validation-local-errors-and-preservation):
   use specific 5001/5004/5005 failures with Failed-AVP as required, use 5003
   for authorization rejection, and use 5012 as the documented local policy
   for a malformed correlated downstream answer (not an RFC-mandated mapping).
   Preserve the E-bit rules and never answer a received answer. Because OTP's
   `{answer_message, Code}` supports only 3xxx/5xxx, configured answer actions
   must reject unsupported 4xxx values rather than imply they can be emitted.
4. Prove `incoming_maxlen` and binary `string_decode=false` integration for
   supported transports and capabilities exchange. The configurable 4 MiB
   default is a compatibility-sensitive assumption; operators can increase
   it up to 16777215 bytes.

### 1. Test-first configuration and pure pipeline

1. Add negative and generative tests first for partner associations, exact
   realm matching, both authorization directions, actions, role mapping,
   malformed messages and rule combination proofs. Include non-S6a/S6d
   relay requests in screening. Use OTP 29 `is_integer/3` guards for
   applicable AVP and result-code range checks.
   Add peer `validation_mode` tests: omitted and explicit `strict` reject
   validator failures; `non_strict` logs and forwards only safely decoded
   S6a/S6d validator failures from that peer. Exercise requests, correlated
   answers, uncorrelated answers, peer isolation and unaffected screening.
2. Extend F10's strict schema 1 with F12's current policy fields and
   compile roles, partner policies, validation modes and safe removal proofs
   in the single immutable generation. This is a fresh supported format, not
   a promise to migrate obsolete pre-release development documents; reject
   unsupported formats without rewriting them. Preserve all-or-nothing
   publication, request snapshot pinning, live peer revision checks, history
   and digest integrity for supported documents, rollback, LKG and F11 backup
   behavior. Keep the first supported F10 release at schema 1 as required by
   Constitution VII. Upgrade and rollback paths must not grant
   authorization beyond the precisely scoped defaults in FR-012. Compile
   topology defaults from the same peers/routes generation. Route targets
   qualify regardless of connection direction; live eligibility is checked
   separately.
3. Build testable decode/validate/admit/screen/route/act stages, with typed
   request-local metadata and ordered original AVPs. Distinguish invalid
   input and service failure from legitimate empty routing, and sanitize
   diagnostic metadata before logging. Emit distinct validation-rejected and
   validation-tolerated outcomes; do not make decoding failures or
   uncorrelated answers tolerable.

### 2. Edge integration and failure paths

1. Register the reviewed application alongside existing Diameter
   capabilities and the relay dictionary; verify CER/CEA negotiation,
   non-S6a relay behavior and both selected roles. Use the proven public
   callback approach, not private Diameter implementation internals.
2. Apply policy to ingress and to every actual egress candidate, preserving
   F6 direct-host/realm/default precedence and peer eligibility. Apply only
   provably safe proxy removals, log each at debug level, then validate again.
3. Implement ordered Proxy-Info handling and RFC error answers from original
   requests. Apply the inbound peer's captured validation mode to requests
   and answers in both roles. Strict mode rejects validator failures; non-
   strict mode logs and forwards only safely decoded, correlated S6a/S6d
   validator failures. Always discard undecodable, late or uncorrelated
   answers without answering them or completing more than once. Exercise
   peer churn and F11 drain races.
4. Configure size and binary handling, test oversized messages without
   assuming an error response, and verify TCP/SCTP/TLS and IPv4/IPv6 paths
   when available. Log safe structured failure categories, with configured
   peer context, and regenerate catalogues without adding alarms.

### 3. Documentation and acceptance

1. Reconcile project-plan §9.5 route examples with the separate role mapping
   and update §9.6's single behavior table to distinguish S6a inspection from
   relay modifications. Update configuration, architecture, threat model,
   ADR, event catalogue, README and changelog; keep public API docs strict.
2. Run the pinned fast-tier checks in `docs/development/testing.md`, including
   affected F7/F10 local regressions. Separately run/report the nightly
   sequence using a shared fresh coverage base. Record failures and unavailable
   scanner/transport evidence explicitly. Optional external evidence never
   replaces local synthetic evidence.

## Phase-scoped evidence contract

This section supersedes old references to an all-or-nothing full acceptance
gate, including duplicate historical convergence tasks. It changes no CI
enforcement and introduces no Harden/Operate gate.

| Evidence class | Required scope and outcome |
|---|---|
| Build completion | Pinned OTP 29.1.2/rebar3 3.28.0 fast tier: core fmt, warnings-as-errors compile, xref, product EUnit/CT, management format/compile/test. All pass; required synthetic cases do not silently skip. Use the pinned Elixir version from `management/mix.exs` for management checks. |
| Nightly report | Existing ordered sequence in `docs/development/testing.md`: Dialyzer, fresh EUnit/CT coverage and 80% combined target, release build, dependency default/test checks and audits, generated catalogues, README and strict ExDoc. Failures remain failures and are reviewed, but do not block Build merging. |
| Release tag | Existing release verification, locked runtime/dependency inventory and SBOM requirements; success must identify the actual Linux release artifact, not only a source compile. |
| Optional evidence | Independent peers and TLS prototype runs. Report separately; absence cannot replace/fail the mandatory local synthetic gate. |

For SCTP evidence, record OTP SCTP support, kernel availability, IPv4/IPv6
scope and test counts. A skipped/unavailable SCTP group is not a pass; an
environment unable to exercise an affected supported transport cannot claim
that transport verified. Missing external peers are optional absence.
Unsupported production Diameter TLS is `not_supported`, not passed; management
TLS and a TLS spike cannot substitute for it. Missing scanners/network access
are errors in the audit report, never clean findings.

Record checkpoints in `docs/interop/F12-acceptance.md` with an identifier
`F12-YYYYMMDD-<phase>-<scope>`, UTC time, runner identity, commit, scoped diff
identity if dirty, exact tool/runtime versions, commands/selectors, platform
and prerequisites. Include pass/fail/skip counts, failures, unavailable tools
and task/criterion links. Distinguish `pass`, `fail`, `blocked`, `not_run`,
`not_supported` and `optional_absent`. A partial run lists commands not reached;
it cannot be relabeled an ordered pass. Historical checkpoints remain dated.

Coverage requires one fresh resolved `REBAR_BASE_DIR`, marker begin before
EUnit and CT, both exports from that run, marker check and threshold result.
Record numerator/denominator, percentage and generated-dictionary exclusions
with their existing `rebar.config` justification. A subset percentage or an
earlier run cannot establish current combined coverage. Do not add exclusions
to hide handwritten code. No throughput target is introduced.

The release record identifies its path, app/ERTS versions, lock/inventory
identity and artifact digest. Dirty/untracked unrelated work is preserved.
If dependency tooling requires a clean source tree, use a reviewed isolated
snapshot/worktree of the candidate or report the clean-source prerequisite
blocked; do not reset, stash or remove someone else's work to manufacture
evidence. This prerequisite is distinct from functional correctness.

Each phase checkpoint names its standards, implementation and live-wire
criteria. Standards/predicate closure precedes claiming the corresponding
valid/invalid no-forward proof. Regression cases observe every initial and
alternate target for the configured attempt/deadline window, not just the
first target. Failed apply/stale versions preserve the complete prior
generation; rollback/LKG/history revalidate old contents as a new generation.
Current authorization is rechecked without mixing a request's captured
policy/role/removal state. Incompatible persistent/state changes state their
upgrade class and cannot claim a hot patch without conversion evidence.

The implementation author records tests/task results; the standards reviewer
records clause decisions; the acceptance runner records runs; the maintainer
reviews requirements and phase disposition. Completing a checkpoint does not
automatically close later phases or a wider historical task.

## Complexity Tracking

No constitutional exception is proposed. Unresolved research and acceptance
gates above must be resolved rather than waived.
