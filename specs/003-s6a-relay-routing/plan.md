# Implementation Plan: F3 - S6a/S6d relay routing

**Branch**: `main` (unchanged) | **Date**: 2026-11-06 | **Spec**: [spec.md](spec.md)

**Input**: [Refined increment](../../docs/increments/F3.md) and specification.
**Status**: Scope and plan approved on 2026-11-06; implementation tasks and
local acceptance are complete. See tasks.md and quickstart.md for evidence
and remaining platform/release boundaries.

## Summary

**Approved implementation amendment (2026-11-06):** User selected "Approve
the public-API relay adapter (Recommended)" after inspection showed OTP's
`{relay, Options}` fallback drops raw Proxy-Info and post-evaluation cannot
transform that answer. Use public `diameter:call/4`; OTP retains candidate
eligibility, encoding, transactions and timeout ownership. The adapter adds
the immediate sender's Route-Record, requests an OTP-generated outgoing hop
identifier, restores the incoming answer hop and constructs local error
answers preserving ordered Proxy-Info. No custom codec or transaction table.
Public calls reject relay aliases in OTP 29.1.2. The existing base alias
therefore carries raw header/AVPs, with explicit admitted peer candidates,
`answer_errors=callback`, and an additional public connection-watchdog and
actual-application eligibility check. Raw header/AVP answer returns avoid
OTP's dictionary reconstruction and binary-only reply counter bug.
This amendment supersedes wrapper-only forwarding statements below.

Add one immutable startup route per destination realm and extend the existing
OTP relay callback to choose only that route's admitted eligible peer.
OTP owns Route-Record insertion, hop rewriting/restoration, transactions and
timeouts. A narrow routing-envelope helper covers minimum relay validation,
case-insensitive own-loop checks and visited-peer exclusion.
Application payload remains opaque. Test-only S6a/S6d endpoints prove ULR/AIR
integrity and privacy. No F6 precedence, default route, balancing or failover.

## Technical Context

**Language/Version**: Existing Erlang/OTP 29.1.2; rebar3 3.28.0.
No Elixir layer or language feature changes.

**Primary Dependencies**: OTP Diameter, json, logger, crypto and existing locked
tooling. Runtime `telemetry` 1.4.2 is pinned and inventoried. No production
S6a dictionary dependency is introduced.

**Storage**: Startup immutable route map in relay callback state; existing
private registry ETS for network state; OTP transactions. No new database,
session/affinity/duplicate cache or persistent_term.

**Testing**: Test-first EUnit, loopback Common Test, bounded PropEr routing
and malformed-envelope/configuration trials, existing privacy/regression
fixtures, documentation/catalogue checks and combined coverage.

**Target Platform**: Linux bare metal/VM only. Windows was used for local
development, but is not a target or acceptance platform; Windows test results
cannot be reported as Linux deployment acceptance.

**Project Type**: Existing single Erlang OTP application `opendsc`.

**Performance Goals**: Correctness, not throughput. Explicit 5000 ms relay
answer timeout, plus bounded test harness scheduling allowance.

**Constraints**: One peer per realm route, startup-only changes, no app
payload decoding, no second network-state owner, no sensitive diagnostics.
Preserve all F1 lifecycle/admission and operational-file failure policies.

**Scale/Scope**: One local Diameter service, current configured peers,
arbitrary finite route array and concurrent independent transactions.
Do not introduce a benchmark, sizing promise or deployment limit.

## Constitution Check

The approved design meets the constraints below. F3 implementation and local
acceptance evidence are recorded in the task list and quickstart; Linux
deployment, hosted and release acceptance remain separate gates.

| Principles | Design response | Gate state |
| --- | --- | --- |
| I-II: standards and OTP reuse | Pinned OTP source/RFC/TS references; no custom FSM, codec or hop table | Design satisfied; wire/dictionary proof required |
| III-VI: layering/state | Erlang core only; no backend/session state; registry remains sole network-state owner | Design satisfied |
| IV: staged routing model | F3 roadmap's single-peer realm subset only; F6 owns full precedence and failover | Documented staging, not full RFC-model completion |
| VII: configuration | Single read, existing startup skip/log policy; no F10 manager/version | Design satisfied |
| VIII-X: events/alarms | Existing event pipeline extended, privacy-safe contract; no new alarms before F5 | Design satisfied |
| XI: tests/coverage | TDD, negative cases, PropEr/fuzz, fresh EUnit+CT combined core coverage >=80% | Full Windows evidence recorded in quickstart |
| XII-XIII: documentation/refinement | Refined increment and approved design; affected documentation updated | Local implementation complete |
| XIV-XVIII: runtime/privacy/lifecycle | Exact pins, Linux target, hash session context, no capture, F1 shutdown preserved | F1 T051 local Linux pass recorded separately; no production deployment claim |
| XIX: governance | Keep all F2 gates open; no commit/PR/main integration or tag; assess F3 feature acceptance independently of unfinished complete F2 inventory/provenance/audit work | F2 remains open; F3 local gates still required |

The user approved scoped F3 acceptance decoupling on 2026-11-06: unfinished
complete F2 inventory/provenance/audit work is an external inherited limitation,
not a F3 feature-acceptance blocker. No F2 requirement, tooling gate or CI
security check is removed or weakened. F2 currently has 58/76 checked
tasks. Its explicit disposition permits isolated F3 work, not integration
to main or release. A clean branch-mode checkout on `main` is not proof of
accepted governance or permission to commit. F1 T051 passed local Linux
validation; production deployment acceptance remains open.

## Project Structure

### Documentation (this feature)

- `docs/increments/F3.md`: implemented scope and acceptance boundaries.
- `specs/003-s6a-relay-routing/spec.md`: requirements and acceptance.
- `plan.md`, `research.md`, `data-model.md`, `quickstart.md`: Phase 0/1 design.
- `contracts/configuration.md`, `contracts/relay.md`: external contracts.
- `checklists/requirements.md`: specification-quality review.
- `tasks.md`: generated implementation checklist; all 20 tasks are complete.

### Source Code (repository root)

These are the implementation surfaces completed for this package:

| Surface | Implemented work |
| --- | --- |
| `src/opendsc_config.erl` | Extended one-read operational decoder/reader, route type and schema; preserve peer-only wrappers |
| `src/opendsc_app.erl`, `src/opendsc_sup.erl`, `src/diameter/opendsc_service.erl` | Thread routes through existing startup; configure relay initial state and callback extras |
| `src/routing/opendsc_routing.erl` (new) | Pure routing-envelope/route matching and identity comparison helper |
| `src/diameter/opendsc_diameter_cb.erl` | Gate errors/loops/routes; return relay; select target via extras; unchanged answer packet |
| `src/peer/opendsc_registry.erl` | Narrow admitted-association/context lookup API; no public ETS or second connectivity cache |
| `src/logging/opendsc_log_events.erl`, `src/logging/opendsc_log.erl`, `src/logging/opendsc_json_formatter.erl` | Exact new safe fields/levels/catalogue and message context |
| `src/opendsc.app.src`, `rebar.config`, `rebar.config.script`, `rebar.lock`, `config/tooling.lock` | Actual runtime telemetry pin, OTP crypto startup dependency and inventory; test-only dictionary generation |
| `test/governance/opendsc_config_tests.erl`, `test/routing/opendsc_routing_tests.erl` (new), `test/logging/opendsc_log_tests.erl`, event/catalogue tests | Pure contracts, boundary cases and privacy |
| `test/routing/opendsc_routing_SUITE.erl`, `test/support/opendsc_s6a_peer.erl`, `test/fixtures/s6a/opendsc_s6a.dia` (new) | Synthetic endpoints, dictionary/provenance matrix, live forwarding and properties |

**Structure Decision**: Reuse the current application/startup, registry and
logging boundaries. A single routing helper prevents duplicating envelope
logic between callbacks and tests. Generate a reviewed minimal dictionary
only in the test profile; production continues with `diameter_gen_relay`.
Do not modify the existing inbound-only peer file or broad draft dictionaries.

## Phase 0 - Research decisions

[research.md](research.md) records alternatives and exact inspected sources:
OTP's relay return values and limitations, RFC loop/error clauses,
single-read configuration, S6a/S6d TS baseline, existing dictionary status,
privacy and telemetry 1.4.2. The approved public-call adapter amendment below
supersedes the initial wrapper-only approach; implementation tests and final
acceptance evidence are recorded in [quickstart.md](quickstart.md).

## Phase 1 - Approved implementation sequence

The approved sequence below was executed; task completion and acceptance
evidence are recorded in `tasks.md` and `quickstart.md`.

1. Establish failing configuration/routing/privacy contract tests and tiny
   live-wire relay probes. Freeze TS source digest/provenance matrix and
   compile the minimal test dictionary in an isolated test-profile output.
   Do not generate or ship every dictionary under `dia`.
2. Extend configuration once, keeping peer-only wrappers and coherent
   startup failure semantics. Pass immutable routes through the existing
   supervision chain; existing two-argument internal callers retain empty
   route defaults where needed and are explicitly tested.
3. Implement routing envelope checks and an admitted-context registry
   boundary. Use `extra` with a tagged request context on every call-specific
   callback, adding the corresponding callback arities as necessary.
   Keep non-relay/base behavior separate. Do not rely on mutated callback
   state without explicitly enabling and testing it.
4. Delegate relay sending to OTP. Restrict its candidate list to the exact
   configured target and exclude source/visited candidates. No shared peers,
   alternate routing or application payload gate. `prepare_retransmit`
   must not create an alternate transmission.
5. Add events, telemetry and hashing at their exact observation points.
   Handle both early and late local errors exactly once, preserving
   Proxy-Info even where OTP's built-in raw relay answer path omits it.
   Observe failure via request-local post-evaluation/answer context, not a
   separate correlation table. Pin/restore/reconcile telemetry and record
   real audit results without treating unfinished complete F2 inventory as
   a prerequisite for F3 feature acceptance.
6. Exercise S6a and S6d ULR/AIR over loopback, concurrency, error answers,
   own and predictive loops, disconnect/timeout and opaque unknown AVPs.
   Run F1 regressions while preserving its admission behavior; add bounded
   properties. T051's local Linux validation is recorded separately.
7. Complete documentation, catalogue generation and required quality gates;
   distinguish focused evidence, full coverage, Linux runtime and hosted
   acceptance. Do not close gates based on draft checklists.

## Documentation and verification deliverables

T017-T020 record these updates and acceptance evidence as complete.

Update configuration reader tables and `docs/configuration.md`; both
architecture guides and module-boundary/testing guides; safe event catalogue
and troubleshooting; threat model with new application-forwarding boundary;
README capability/status/limitations and CHANGELOG. Record the single-peer
staging and OTP adapter/privacy decisions in a new ADR. Register any new
ExDoc extra and keep examples classified and executable as applicable.
Do not claim F1/F2 formally closed or F3 released.

Use the [quickstart](quickstart.md) for targeted tests and the existing
`docs/development/testing.md` acceptance sequence. Run resource-heavy suites
serially and once per fresh evidence set. Keep exact commands, exits,
coverage and failure details; unsupported dependency identities remain
errors. No Windows-for-Linux substitution or stale coverage merge.
F3 local acceptance required compile/xref/Dialyzer, passing full EUnit/full CT,
fresh serial combined core coverage >=80%, documentation and actual F3
dependency reconciliation; these results are recorded in quickstart.md.
Complete F2 inventory/provenance/audit work remains an external limitation,
with its fail-closed tooling/status unchanged. The native-lock fixture failure
was corrected and verified.

## Complexity Tracking

No justified constitutional violation was needed. The only new production
module introduced is the routing helper; all other work extends existing
owners. Test dictionary generation and telemetry are explicit roadmap needs,
not new application architecture.

## Approval boundary

The user approved this scope and defaults on 2026-11-06. Task generation,
consistency analysis and implementation may proceed; no commit, push, PR or
branch change is authorized. All F1/F2 acceptance boundaries remain.
