# F6 Routing Verification

## Current status

The revised runtime integration is implemented and verified by focused EUnit
and real TCP loopback tests on OTP 29.1.2. The callback keeps immutable
request-local retry state and makes a separate public call per peer attempt.
Startup now supplies Application-Id dictionaries to `compile/4` and emits
bounded invalid-AVP-route diagnostics. The full test and coverage gates pass;
T021 acceptance is complete; the strict documentation build passes.

## Commands

Run from the repository root with Erlang/OTP 29.1.2 and rebar3 3.28.0
available. In this environment, prepend `/home/opendsc/otp/29.1.2/bin` to
`PATH`:

```sh
rebar3 eunit --module=opendsc_config_tests,opendsc_routing_tests,opendsc_alarm_conditions_tests,opendsc_events_tests
rebar3 ct --suite=test/routing/opendsc_routing_SUITE --case=forwarding,s6a_forwarding,failures,concurrent,watchdog_suspect,avp_selection,timeout_failover,result_code_failover,connection_failover
rebar3 ct --suite=test/governance/opendsc_docs_SUITE
rebar3 compile
rebar3 xref
rebar3 dialyzer
rebar3 fmt -c -- src/diameter/opendsc_diameter_cb.erl src/diameter/opendsc_service.erl src/routing/opendsc_routing.erl src/logging/opendsc_log_events.erl test/routing/opendsc_routing_SUITE.erl test/routing/opendsc_routing_tests.erl test/alarms/core/opendsc_alarm_conditions_tests.erl
escript scripts/gen_catalogues.escript --check
git diff --check
```

The focused suite must include synthetic-dictionary AVP path/operator tests,
AVP route selection through loopback, and pinned-OTP tests for connection,
timeout and configured Result-Code failover. Observe alternate peer attempts,
T flags, per-attempt timeouts and exhaustion behavior. Run full tests and
coverage serially:

```sh
escript scripts/check_coverage.escript begin
rebar3 eunit --cover
rebar3 ct --cover
escript scripts/check_coverage.escript check
rebar3 cover --min_coverage=80
```

## Results

- OTP guard: passed with strict pin 29.1.2.
- rebar3 version: 3.28.0 on Erlang/OTP 29.
- OTP 29.1.2 callback and `diameter:call/4` source-contract review: complete;
  Result-Code retries must be issued by the application, not OTP transport
  failover callbacks.
- Focused EUnit command above: **46 passed, 0 failed** (config 23, routing 14,
  alarm conditions 7, events 2).
- Focused routing Common Test command above: **9 passed, 0 failed**.
  Five F3 regressions preserve opaque AVPs, identifiers, answers, ingress
  exclusion, watchdog eligibility, telemetry and late-failure selected-peer
  context. The default-timeout assertion now verifies 1000 ms, not 5000 ms.
- `avp_selection`: real nested synthetic dictionary routing, exact AVP rule
  order, wildcard/default/direct precedence, unavailable direct-peer behavior,
  matched-ineligible-pool rejection, startup diagnostics and predicate/payload
  privacy.
- `timeout_failover`: opt-in timeout retry, distinct attempts and T flags,
  two independent 600 ms timeouts exceeding the 1000 ms default total,
  mixed exhaustion and direct-host timeout exemption.
- `result_code_failover`: E-bit/exact-base-code gating, unchanged non-trigger
  answers, Experimental-Result/vendor-specific exclusions, alternate success,
  first-trigger answer preservation, mixed timeout exhaustion and direct-host
  Result-Code exemption.
- `connection_failover`: real pending socket closure, distinct alternate,
  direct-to-realm/default fallback, fallback route policy, exhaustion and T.
- Compilation, xref, Dialyzer, the targeted formatter check, catalogue
  regeneration/check and `git diff --check`: **passed**.
- Documentation Common Test after synchronization: **9 passed, 0 failed**.
  Schema/module tables, nested reader-key classification, map-valued defaults,
  exported-function/example inventories and published F6 documentation agree.
  See the final documentation checks below.
- The full routing Common Test suite, including `restart_routes` and
  `realm_unreachable`, passed **11/11**. Its test-managed private `/tmp`
  history/sampler fixture was approved and cleaned by the suite.
- Full repository EUnit with coverage collection: **457 tests, 0 failures**.
- Full repository Common Test (`rebar3 ct --cover`): **124 passed, 0 failed,
  1 legacy Windows-only F5 compatibility skip** across all five suites.
  Windows is not a target-platform gate.
- `escript scripts/check_coverage.escript check`: combined handwritten core
  coverage **80.07% (3,882/4,848 executable lines)**.
- `rebar3 cover --min_coverage=80`: **passed**.
- `rebar3 ex_doc --ex_doc scripts/ex_doc_strict.escript`: **passed** with
  warnings treated as errors. The F5 ADR links to the source quickstart on
  GitHub because specifications are not registered ExDoc extras.
- T020 and T021 are complete; all F6 acceptance gates pass locally.

## Final documentation checks (2026-11-09)

All commands used OTP 29.1.2 via
`export PATH=/home/opendsc/otp/29.1.2/bin:$PATH`.

| Command | Final result |
| --- | --- |
| `rebar3 eunit --module=opendsc_config_tests,opendsc_events_tests` | Exit 0; **25 tests, 0 failures** |
| `rebar3 ct --suite=test/governance/opendsc_docs_SUITE` | Exit 0; **9 passed, 0 failed** |
| `escript scripts/gen_catalogues.escript` | Exit 0; event catalogue regenerated |
| `escript scripts/gen_catalogues.escript --check` | Exit 0; generated event catalogue current |
| `escript scripts/gen_catalogues.escript --alarms --check` | Exit 0; existing alarm catalogue unchanged/current |
| `escript scripts/check_readme.escript --check` | Exit 0; structure, roadmap statuses and release claims consistent |
| Targeted formatter command below | Exit 0; all matched files use erlfmt style |
| `git diff --check` | Exit 0; no whitespace errors |
| `rebar3 ex_doc --ex_doc scripts/ex_doc_strict.escript` | Exit 0; strict warnings-as-errors documentation build passed |

```sh
rebar3 fmt -c -- rebar.config src/opendsc_app.erl src/opendsc_config.erl src/alarms/opendsc_alarm_conditions.erl src/alarms/opendsc_alarm_sup.erl src/diameter/opendsc_diameter_cb.erl src/diameter/opendsc_service.erl src/peer/opendsc_registry.erl src/routing/opendsc_routing.erl src/logging/opendsc_log_events.erl test/governance/opendsc_docs_SUITE.erl
```

The application-inventory failures came from a stale, manually compiled
`_build/test/lib/opendsc/ebin/opendsc_config_tests.beam`, not a production source
module. That generated artifact was removed and the application resource
regenerated by rebar3. The final docs suite also passed immediately after the
focused EUnit run. Source/application inventories still compare exactly;
no test module was added to the public API or excluded from governance checks.

The strict ExDoc runner is tracked without an executable bit in this checkout.
It was temporarily given owner-execute permission for the invocation, then
restored. The F5 ADR's verification-guide link now points to the source
quickstart on GitHub because specification files are not registered ExDoc
extras. The strict ExDoc build passes for HTML and EPUB with warnings treated
as errors; no warnings are suppressed.

T008 and T017 are complete for the F6 schema/module/documentation changes,
catalogue checks and nine-case governance suite. T019's listed build,
formatting, xref, Dialyzer and governance checks pass. T020 is complete:
full EUnit, Common Test and the 80% coverage gate pass. T021 is complete:
strict ExDoc passes, and F6's callback, dictionary, failover, privacy and
documentation gates are verified. F6 local acceptance is closed; broader
project, release and F5 acceptance remain independently open. Routing
behavior and the approved specification were not changed by documentation
synchronization.

### Documentation/governance synchronization files

- `README.md`, `CHANGELOG.md`, `rebar.config`.
- `docs/configuration.md`, `docs/architecture.md`,
  `docs/development/architecture.md`, `docs/development/event-processing.md`,
  `docs/security/threat-model.md`.
- `docs/operations/routing.md`, `docs/operations/troubleshooting.md`,
  `docs/operations/log-events.md`, `docs/increments/F6.md`.
- Module documentation/schema/event metadata in `src/opendsc_config.erl`,
  `src/opendsc_app.erl`, `src/alarms/opendsc_alarm_conditions.erl`,
  `src/alarms/opendsc_alarm_sup.erl`, `src/diameter/opendsc_diameter_cb.erl`,
  `src/diameter/opendsc_service.erl`, `src/peer/opendsc_registry.erl`,
  `src/routing/opendsc_routing.erl`, `src/logging/opendsc_log_events.erl`.
- `test/governance/opendsc_docs_SUITE.erl`,
  `test/fixtures/documentation-inventory.config`,
  `specs/006-routing-model/tasks.md`, this verification record.

## Runtime integration files

Changes made on top of the configuration/AVP agents' shared work:

- `src/diameter/opendsc_diameter_cb.erl`
- `src/diameter/opendsc_service.erl`
- `src/routing/opendsc_routing.erl`
- `src/opendsc_config.erl` (optional runtime config-map type keys only)
- `src/logging/opendsc_log_events.erl`
- `test/routing/opendsc_routing_SUITE.erl`
- `test/routing/opendsc_routing_tests.erl`
- `test/alarms/core/opendsc_alarm_conditions_tests.erl` (retain expected peer
  alarms while asserting multi-application realm availability)
- `docs/operations/routing.md`
- `docs/operations/log-events.md` (regenerated)
- `docs/increments/F6.md`
- `specs/006-routing-model/plan.md`
- `specs/006-routing-model/quickstart.md`
