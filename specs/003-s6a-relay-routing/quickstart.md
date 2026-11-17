# F3 validation guide and implementation evidence

**Status:** F3 local implementation and acceptance verified; 20/20 tasks.
The full Windows run below is historical; Windows is not a target platform.
Focused Linux results follow and do not establish Linux deployment, hosted,
integration or release acceptance. Under the user's
2026-11-06 scoped decoupling, unfinished complete F2 inventory/provenance/audit
work is an external limitation, not a F3 feature-acceptance prerequisite.
Historical failure records below remain evidence, not the current gate policy.

## Prerequisites

Review the [spec](spec.md), [plan](plan.md), contracts and exact Release 19
source in [research](research.md). Scope approval, task generation,
consistency analysis and implementation are complete; use tasks.md and the
evidence below as the record. Keep the existing inbound-only operational
file untouched and use synthetic per-test files/ports.

Use OTP 29.1.2 and rebar3 3.28.0 with current locks. Targeted checks run
first; full resource-heavy stages never overlap. No installed dependency
or manifest is changed merely to prepare this guide.

## Targeted implementation checks

These selectors exercise the implemented configuration and relay surfaces.
On Windows PowerShell, from the repository root:

<!-- example: manual; reason: targeted verification is contributor-operated and requires the pinned local toolchain -->
```powershell
$env:ERL_FLAGS = "+S 1:1 +A 0"
rebar3 compile
rebar3 eunit --module=opendsc_config_tests,opendsc_routing_tests,opendsc_log_tests,opendsc_events_tests,opendsc_catalogue_tests
rebar3 ct --suite=test\opendsc_routing_SUITE.erl
rebar3 ct --suite=test\opendsc_peer_SUITE.erl,test\opendsc_compat_SUITE.erl
```

Stop after a failing command and fix/record the cause. Restore any
pre-existing environment/logging configuration after local verification.
New tests allocate their own loopback ports, restore app/logger state and
remove only the exact temporary files they created.

## Required observations

| Scenario | Expected evidence |
| --- | --- |
| AS-01/02/03 | MME and SGSN ULR/AIR exchanges, 316/318 and 16777251; AVP-by-AVP and raw data/order assertions |
| AS-04 | Two live ingress connections, colliding hop ids, out-of-order answers and independent duplicates |
| AS-05 | Unknown realm 3003; down/watchdog-ineligible/application-ineligible peer 3002; no decoy receives traffic |
| AS-06 | Own Route-Record loop 3005 including mixed case; visited candidate/source exclusion 3002; loop precedes unknown realm |
| AS-07 | Disconnect and 5000 ms answer timeout 3002, no alternate send; malformed envelopes retain required errors |
| AS-08 | Exact safe events, debug observation with temporary capture, telemetry count/allowlist and absent raw private markers |
| AS-09/10/11 | Peer-only/default routes, skip diagnostics, duplicate/reference rules, coherent file failure/restart behavior |
| AS-12 | Existing admission, capabilities, lifecycle/privacy regressions remain intact |

Use a third synthetic relay connection to prove a real returning loop,
not only a pre-populated AVP unit fixture. No independent interoperability
claim is made; F7 adds that acceptance.

## Properties and full acceptance

Add bounded deterministic PropEr runs: at least 1000 pure routing/config
trials plus malformed routing-envelope trials with capped AVP counts,
identity sizes and nesting. Assert selected target is always configured,
usable, application-eligible and not a forbidden candidate; unmodified
payload and non-disclosure hold. Keep minimized synthetic replay inputs,
never subscriber/authentication values from a real network.

After focused checks pass, execute the repository's full
[verification sequence](../../docs/development/testing.md) serially,
including compile/xref/Dialyzer, passing full EUnit/full CT, fresh combined
handwritten-core coverage >=80%, strict docs/catalogues and F3 dependency
declaration/pin/native-lock/startup reconciliation. Record real inventory/audit
results separately: unfinished complete F2 inventory/provenance/audit work is
an external inherited limitation, not a prerequisite for F3 feature acceptance.
Do not disable its fail-closed tooling or CI checks.
Do not combine a previous full suite with a new targeted coverage result
and call it fresh acceptance.

Record exact runtime/revision, commands, exits, coverage numerator/denominator
and generated reports here during implementation. Linux deployment/runtime
checks are separate from Windows tests. F2 hosted and inventory/audit gates
remain open until their own actual evidence closes them. F1 T051 passed local
Linux validation; production deployment acceptance remains separate.

## Preparation evidence (2026-11-06)

Only document/template/path resolution and read-only source research were
performed for this package. No runtime tests, coverage, dependency audit,
Linux deployment or application implementation is claimed.

## Approval and pre-implementation analysis (2026-11-06)

User approved scope/plan: "Approve and proceed with F3 implementation".
Generated 20 tasks. The prerequisite script discovers all required artifacts;
the quality checklist has 16 checked, zero unchecked items.

Analysis: zero critical/high findings; all 16 FRs map to tasks:
FR-001 T005/T008; FR-002/003 T006-T009; FR-004/005/006 T005/T010/T011;
FR-007/008/009 T003/T004/T014; FR-010/011/012 T002/T012/T013;
FR-013 T015/T016; FR-014 T009; FR-015 T006/T009; FR-016 T017/T018.
SC-001 through SC-006 map to T009-T020. No unmapped tasks or duplicated
requirements. Historical approval-stage wording in supporting documents
describes their origin, not a new veto after the explicit approval.
No extension hooks file exists. Existing Erlang ignore patterns cover
generated output; no other detected toolchain needs a new ignore file.

## Implementation evidence (2026-11-06, Windows)

Actual Git branch remains `main`; no commit, push, fetch, branch switch, PR,
stash or reset was performed. The user's inbound-only operational example
is untouched. `pix` is not available on PATH or as an exposed tool; no cache
refresh or external convention context is claimed.

The user explicitly approved the public-call adapter amendment in plan.md.
Initial tests exposed and fixed OTP wrapper/API boundary issues: public
calls refuse relay aliases; packet replies rebuild decoded AVPs; binary-only
reply counters lack a header; explicit peers bypass watchdog/application
indexes. The implementation uses raw header/AVP carriers through the
existing base alias, checks public watchdog state and actual application
support, and retains OTP encoding, correlation and timeout ownership.
No new transaction table, codec, peer cache or alternate route was added.

| Executed command/check | Observed outcome |
| --- | --- |
| `rebar3 compile` | Exit 0 after adding exact telemetry 1.4.2 and crypto declarations |
| `rebar3 eunit --module=opendsc_routing_tests` (initial contracts) | 3 passed, zero failures after expected initial undef failures |
| `rebar3 ct --suite=test\opendsc_routing_SUITE` (initial wire suite) | 3 passed; transparent forwarding, local failures/5000ms timeout and colliding hops/duplicates |
| `rebar3 compile` followed by `rebar3 xref` | Both exit 0 |
| `rebar3 dialyzer` (after type corrections) | Exit 0; 13 project files analyzed |
| `rebar3 ct --suite=test\opendsc_peer_SUITE --case=application_request,configured_inbound,configuration_snapshot,production_capabilities` | 4 passed; intentional minimum-envelope errors and unchanged capability/startup behavior |
| `rebar3 ct --suite=test\opendsc_compat_SUITE --case=inbound_ipv4,inbound_ipv6,delegation_surface,lifecycle_ipv4,lifecycle_ipv6,restart_ipv4,restart_ipv6` | 7 passed |
| Isolated `eunit:test({opendsc_dependency_tests,runtime_pin_test},[verbose])` | Passed; actual manifest/native-lock/supplemental outer hash and crypto/telemetry applications agree |
| `escript scripts\dependencies.escript check` | Exit 2: missing pinned `_build\tools\cyclonedx-win-x64.exe`; not an inventory pass |
| `escript scripts\dependencies.escript audit --output <session-artifact>` | Exit 2 and durable error report: same missing pinned validator asset; not a clean audit |

Focused checks above preceded fleet expansion. A 30-test focused unit run
initially reported four failures: the new event catalogue needed debug
support/updated event names; existing README/status assertions also failed.
Those are being addressed before the final focused rerun. A runtime-pin
selector briefly encountered an in-progress fleet test's illegal guard;
the isolated pin contract passed separately. Do not interpret these
intermediate runs as final acceptance or fresh combined coverage.

Fleet expansion added the dictionary-backed synthetic peers, wire scenarios
and three 1000-trial bounded properties. Its first focused rerun stopped
before execution on unused test functions; this is a compilation failure,
not passing expanded evidence. The test owner is correcting registration
before serialized reruns.

Runtime compile, xref and Dialyzer passed again after adding an allowlisted
request-local ingress diagnostic snapshot for late failures. A temporary
unused adapter argument and nominal peer-reference mismatch were corrected.
Strict documentation subsequently passed using the repository wrapper:
`rebar3 ex_doc --ex_doc scripts\ex_doc_strict.escript`. An initial direct
`--warnings-as-errors` invocation was unsupported by the pinned plugin;
the wrapper is the authoritative strict check. Catalogue generation check
and `escript scripts\check_readme.escript --check` also passed.

### Final focused fleet evidence

| Executed command/check | Observed outcome |
| --- | --- |
| Focused EUnit selector above, plus `opendsc_examples_tests` | 36 passed, zero failures; three deterministic PropEr properties each execute 1000 trials |
| `rebar3 as test compile` | Exit 0 after exporting the restart testcase |
| `rebar3 ct --suite=test\opendsc_routing_SUITE` | 6 passed, zero failures after test-harness corrections; includes MME/SGSN dictionary exchanges, opaque application/command, collisions/duplicates, returning loop, restart routes and watchdog-suspect exclusion |
| `rebar3 ct --suite=test\opendsc_docs_SUITE.erl` | 8 passed, one failed on missing `routing_context/1` doctest inventory |
| `rebar3 ct --suite=test\opendsc_docs_SUITE.erl --case=module_examples` | 1 passed after adding the new function to the inventory; together all nine documentation cases are covered |

The route decoder's empty/non-string peer id diagnostic was corrected to
the approved `invalid_peer_id` reason without changing peer-only behavior.
Expanded wire tests initially exposed a wrongly configured capture-handler,
startup resetting the logger level, incorrect zero-send telemetry expectations
for late failures and a watchdog fixture timing issue. The corrected suite
retains privacy assertions and checks exactly one local timeout/disconnect
rejection with ingress context. Send-intent telemetry counts attempts, not
successful delivery.

One fresh full coverage run was started with
`escript scripts\check_coverage.escript begin` followed by `rebar3 eunit`.
Full Common Test and the combined threshold check must follow serially;
no full result or coverage percentage is claimed while it runs.

### Full-run outcome and remaining acceptance

The existing full EUnit run completed with exit 1 in 982.122 seconds:
118 tests, 15 failures (103 passing). Failures are in dependency audit,
tool inventory and tooling contracts. The pinned Windows CycloneDX
validator is missing; multiple fixture-copy operations also fail with
`enoent`. `opendsc_tooling_tests:resolution_config/0` separately failed evaluating
`rebar.config.script` with `badmatch,false`. This was coupled to the new
runtime pin validation: its old synthetic root dependency did not match
the exact supplemental pins. The fixture now uses those pins, retains
its unrelated override-preservation assertion and explicitly checks that
runtime dependency drift is rejected. The isolated corrected generator
passed: `rebar3 eunit --generator=opendsc_tooling_tests:resolution_config_test_`
(one test, zero failures). The full suite was not redundantly rerun.

Full Common Test subsequently completed once, serially:
`rebar3 ct` exited 0 with **119 passed, zero failures** (compatibility 22,
documentation 9, fuzz 5, peer 77, routing 6). No fresh combined >=80%
coverage acceptance is claimed: the full EUnit run failed and the isolated
rerun replaces its coverage export. No heavy checks were restarted merely
for the coordinator's status request. T019 remains open. Evidence recording is done,
not formal feature acceptance. F1 remains 57 checked/1 waived, and F2
58 checked/18 unchecked. Linux deployment and hosted acceptance remain
unverified. All work persists uncommitted on `main`; no PR exists.

### T019 follow-up: provisioned validator and current diagnosis

The user explicitly authorized isolated locked-SDK acquisition and validator
source fetch/build. `scripts\build_validator.escript` succeeded with the
exact existing Windows asset SHA-256
`e6383163f991169ca95aac0401c019849aee59d0d5bb0b90aaa8268e143762f3`.
The installed tool reports
`0.33.1+b3cfa4b0edc356dad07e0b6e7ab6da0a94af0246`.
No pin, main-checkout branch or remote was changed.

Real dependency check now passes package, bundled ExDoc and validator
recipe/bundle reconciliation, then exits 2 deliberately because complete
release/tool inventory is not implemented. Missing CycloneDX is **resolved**;
the remaining gate is inherited F2 attribution/provenance/integration work.
The earlier audit report's missing-tool error is historical, not current.

The already-started full EUnit rerun finished in 2428.703 seconds:
118 tests, seven failures. The old missing-file failures disappeared.
The seven remaining failures expose F3-coupled test-fixture assumptions:
hard-coded runtime-free graph counts; copied telemetry supplemental pins
against empty synthetic native locks; and a synthetic native package whose
name/checksum differ from telemetry. Production pin checks correctly reject
these inconsistent fixtures before their intended negative assertions.

Surgical test corrections keep the production checks intact: actual graph
expectations derive runtime identities from pins; runtime-free fixtures
declare empty runtime pins; native fixtures pin their synthetic package
name/version/outer checksum. Four focused graph/metadata tests passed
(`resolved_graph_test_` plus `metadata_test_`, 516.743 seconds).
The remaining context/profile/native-lock selector completed: three passed,
one failed in 1194.805 seconds. Context/transitive/profile fixtures now pass.
The native-lock test reaches a later negative checksum mutation but expects
archive corruption while the new earlier runtime-pin check detects declared
pin drift first. It needs separate pin-drift coverage and an archive-corruption
fixture whose declared supplemental/native checksums agree. That last adjustment
is diagnosed but not yet implemented/verified. No new full suite was started
for the diagnosis request.

The current coverage checker reports missing `ct.coverdata`: the latest
`begin` deleted the earlier CT export, and only EUnit ran after that marker.
Targeted reruns also replace the EUnit export. Once affected tests pass,
acceptance requires a new `begin`, full EUnit, full CT and coverage check
serially in one build base, not stale/targeted export aggregation.
This identifies missing coverage evidence, not a measured low percentage.

### User-approved acceptance decoupling (2026-11-06)

The user selected "Decouple F3 acceptance from the unfinished F2 inventory/audit
gate (Recommended)". This changes F3's acceptance boundary only; no F2
requirements, task statuses, tooling, CI security checks or audit results
are removed, relabelled as passing or waived. The real dependency command's
complete-inventory exit 2 remains recorded as an external F2 limitation.
Actual F3 dependency reconciliation remains required.

T019 stays unchecked; F3 remains **19/20 checked**. Remaining local work is
to correct and verify the native-lock negative fixture (declared pin drift
currently preempts its intended archive-corruption assertion), pass full
EUnit/full CT and measure fresh serial combined coverage >=80%. The previous
119/119 CT pass and 7/8 targeted remediation results do not replace that
fresh evidence. No heavy validation was rerun for this documentation change.
No release, main integration, Linux deployment, hosted acceptance or formal
F1/F2 closure is authorized or implied.

### Final T019 verification in progress

The native-lock fixture now asserts outer declared-pin drift separately
from corruption of cached archive bytes with matching declared pins.
`rebar3 eunit --generator=opendsc_tooling_tests:native_lock_test_`
passed one test with zero failures in 767.301 seconds. Neither production
pin reconciliation nor archive-integrity checks were bypassed.
Final `rebar3 compile`, `rebar3 xref` and `rebar3 dialyzer` all exited 0
(13 project modules analyzed).

A new coverage marker now precedes a single serialized
`rebar3 eunit --cover`, `rebar3 ct --cover`,
`escript scripts\check_coverage.escript check` sequence. Each later
stage runs only if its predecessor succeeds. T019 remains unchecked until
the actual full results and >=80% combined coverage are available.

The final native-lock selector passed. The fresh full EUnit run then finished
with 118 tests, one failure in 3589.301 seconds. All prior tooling/runtime-pin
failures were cleared; the sole failure was documentation-inventory coordinates
shifted by the acceptance-boundary prose. Updated README block lines to
111/135/148/176/227 and the testing-guide focused block to 167.
The isolated `documentation_inventory_contract_test_` generator passed
(one test, zero failures, 0.252 seconds).

The fail-fast full chain correctly stopped before CT and coverage. No fresh
combined measurement is available, and no new heavy run was started merely
for the coordinator status request. T019 remains unchecked (19/20 tasks);
the earlier 119/119 CT result is not this run's coverage evidence.

### Final measured F3 acceptance (2026-11-06)

T019 is complete; **20/20 tasks checked**. The final fixture distinguishes
declared outer-pin drift from corrupted archive bytes with matching declared
pins, retaining exact diagnostics and production checks. The documentation
inventory coordinates were corrected and verified before the final full run.

| Final command | Result |
| --- | --- |
| `rebar3 compile`, `rebar3 xref`, `rebar3 dialyzer` | All exit 0; 13 project modules analyzed |
| `escript scripts\check_coverage.escript begin` | Fresh marker `{coverage_run,63961190913}` before either full suite |
| `rebar3 eunit --cover` | Exit 0; 118 tests, zero failures, 3396.085 seconds |
| `rebar3 ct --cover` | Exit 0; 119 tests passed (compatibility 22, documentation 9, fuzz 5, peer 77, routing 6) |
| `escript scripts\check_coverage.escript check` | Exit 0; **89.52% (829/926 executable handwritten-core lines)** |

Both exports belong to that single fail-fast serial chain in `_build`:
`eunit.coverdata` written 14:25:30 and `ct.coverdata` 14:37:22 local time;
marker written 13:28:33, all on 2026-11-06. No targeted run or old CT data
was merged into this measurement. Exact logs are retained as
`f3-verified-eunit.log`, `f3-verified-ct.log`, `f3-verified-coverage.log`
in the session artifacts.

Full EUnit includes runtime-pin/native-lock/manifest/application reconciliation
and all corrected tooling fixtures. The real dependency check separately
reconciles packages, bundled ExDoc and validator recipe/bundle, then exits 2
at the unchanged complete F2 inventory/provenance gate. Under the user's
approved scoped decoupling this remains an external limitation, not a F3
failure or a clean all-group audit claim. F2 remains 58/76 checked; F1 was 57 checked/1 waived as of this historical
2026-11-06 evidence. No Linux, hosted, integration or release acceptance is
claimed by this run. Changes remain persistent and uncommitted on `main`; no PR.

### Focused Linux validation (2026-11-09)

Environment: Linux, OTP 29.1.2, rebar3 3.28.0, with
`ERL_FLAGS='+S 1:1 +A 0'`.

| Command | Result |
| --- | --- |
| `rebar3 compile` | Exit 0 |
| `rebar3 eunit --module=opendsc_config_tests,opendsc_routing_tests,opendsc_log_tests,opendsc_events_tests,opendsc_catalogue_tests` | Exit 0; 61 tests, zero failures |
| `rebar3 ct --suite=test/routing/opendsc_routing_SUITE.erl` | Exit 0; 11 tests passed |
| `rebar3 ct --suite=test/peer/opendsc_peer_SUITE.erl,test/diameter/opendsc_compat_SUITE.erl` | Exit 1; 97 passed, one legacy Windows-only compatibility case skipped, two failures |
| `rebar3 ct --suite=test/peer/opendsc_peer_SUITE.erl --case=production_capabilities` | Exit 0; one test passed |
| `rebar3 ct --suite=test/diameter/opendsc_compat_SUITE.erl --case=restart_ipv4` | Exit 0; one test passed |

The combined peer/compatibility run failed in `production_capabilities` with
an alarm-history `invalid_creation_artifact` startup error and in
`restart_ipv4` when the socket received a CER answer instead of closing.
Both cases passed in isolation; the combined-run failures remain unresolved
and are not reported as a clean regression pass. The F3 routing and focused
configuration/event/catalogue checks passed. Full Linux EUnit/CT, combined
coverage, Linux deployment, hosted acceptance and release acceptance were not
run or claimed.
