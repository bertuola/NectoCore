# F12 Acceptance Evidence

**Status:** Partial; F12 acceptance is not complete. Results below were
collected on the working tree at revision `0da6f73` on `main`; the worktree
contained uncommitted changes. Additional focused checks below were run later
on the same worktree, still based on `0da6f73`. Runtime was OTP 29.1.2 with
rebar3 3.28.0
(`rebar3 --version` reported Erlang/OTP 29, ERTS 17.1.1).

## Latest acceptance update

The later pinned-toolchain run supersedes the older full-suite snapshots below
for current status. `rebar3 compile`, `rebar3 xref`, `rebar3 dialyzer`, and
`rebar3 fmt --check` passed. The focused `opendsc_config_SUITE` and
`opendsc_routing_SUITE` runs passed 42 and 44 cases, respectively, and
`opendsc_s6a_validation_tests` passed 7 cases.

The full `rebar3 eunit --cover` run executed 901 tests and had 7 failures.
The full `rebar3 ct --cover` run had 305 passes, 15 failures, and 1 skip.
The EUnit failures included dependency/tool inventory checks; the Common Test
failures included the missing `opendsc_proxy_SUITE` referenced by the OTP
spike suite, legacy peer expectations that conflict with F12 behavior, and
SCTP timeouts/failures. These complete suites therefore remain failed.

A fresh combined coverage report was 80.83% (7952/9838); the minimum-coverage
command reported 80%. This metric does not turn the failed full suites into a
passing acceptance run. The dependency/tool audit and remaining ordered
acceptance commands are still not cleanly complete.

## Focused evidence

| Check | Result |
|---|---|
| `escript scripts/check_otp.escript` | Pass: strict OTP 29.1.2 |
| `rebar3 fmt --check` | Pass |
| `rebar3 compile` | Pass |
| `rebar3 xref` | Pass |
| `rebar3 dialyzer` | Pass after keeping generated dictionary dispatch dynamic for excluded dictionary modules |
| `rebar3 eunit --module=opendsc_s6a_validation_tests,opendsc_s6a_dictionary_tests` | 9 tests, 0 failures |
| `rebar3 eunit --module=opendsc_config_tests,opendsc_examples_tests` | 155 tests, 0 failures |
| Focused routing Common Test cases for malformed answers, validation precedence, and drain deadline | 4 passed; the pre-deadline drain case passed separately |
| `rebar3 ct --suite=test/governance/opendsc_fuzz_SUITE --case=malformed_s6a_inputs` | 1 passed |
| `rebar3 ct --suite=test/routing/opendsc_routing_SUITE --case=malformed_s6a_live_inputs` | 1 passed; generated missing-AVP/invalid-enum, malformed AVP-length and unsupported-version inputs, plus an E-bit-on-request header, received protocol-required 5005/5004/5014/5011/3008 replies, were not forwarded, and left the service alive |
| `rebar3 eunit --module=opendsc_s6a_validation_tests` | 6 tests, 0 failures; includes generic E-bit protocol-error answer validation |
| Focused routing cases `forwarding`, `timeout_failover`, `result_code_failover`, `drain_deadline_answers_pending_with_3002`, and `drain_preserves_answer_before_deadline` | 5 passed; exercises the explicit `diameter:call/4` path, configured F6 retry decisions, generic error-answer preservation, and F11 deadline handling |
| `rebar3 ct --suite=test/routing/opendsc_routing_SUITE` | Latest run: 15 passed, 1 failed, 28 skipped. `same_id_retry` remains failing in the delegated runtime-configuration case; see T047. |
| `rebar3 ct --suite=test/governance/opendsc_docs_SUITE` | 9 tests, 0 failures; documentation metadata now distinguishes bootstrap settings from same-named AVP/context fields |
| `rebar3 xref` and `rebar3 dialyzer` | Pass after the error-answer validation change |
| `rebar3 eunit --module=opendsc_config_schema_tests,opendsc_config_snapshot_tests,opendsc_s6a_dictionary_tests,opendsc_s6a_validation_tests` | 41 tests, 0 failures |
| `rebar3 ct --suite=test/routing/opendsc_routing_SUITE --case=proxy_optional_drmp_removal` | 1 passed |
| `rebar3 ct --suite=test/config/opendsc_config_SUITE --case=same_id_retry` | 1 passed; the synthetic inbound CER now advertises S6a and the test supplies explicit partner screening policies, exercising retry against the replaced peer revision |
| `rebar3 ct --suite=test/routing/opendsc_routing_SUITE --group=sctp` | 17 passed on the SCTP-capable host |
| `rebar3 fmt --check` | Pass after the latest test updates |

These are focused results, not full acceptance.

The latest full `opendsc_config_SUITE` attempt reported 36 failures and 6
passes. The failures include F10 test fixtures that still start from schema-2
documents without partner policies; F12 correctly fails those S6a requests
closed as `missing_policy`. The focused `same_id_retry` case was isolated and
now supplies the schema-3 policies it needs. This suite is not yet a clean
acceptance gate.

The latest full `opendsc_routing_SUITE` attempt reported 41 passed and 3
skipped, with a nonzero command exit. `restart_routes`, `hot_apply_routes`,
and `realm_unreachable` could not start the configuration manager from their
schema-3 external seed (`invalid_primary`). The SCTP group was then run
independently and all 17 cases passed.

## Ordered acceptance attempt

The static portion passed after generated dictionary modules were excluded
from Dialyzer: OTP check, formatting, compile, xref and Dialyzer. The first
full `rebar3 eunit --cover` attempt ran 896 tests and reported 14 failures.
Seven failures were feature-coupled schema-3 expectations and generated
dictionary inventory handling; those were corrected and the affected
configuration/documentation tests then passed (155/155). The full EUnit suite
was not rerun afterward.

The remaining full-suite failures involved dependency/tool inventory checks.
An isolated run of
`REBAR_BASE_DIR=_build/f12-acceptance rebar3 eunit --module=opendsc_dependency_tests,opendsc_tooling_tests,opendsc_tool_inventory_tests`
reported 28 tests and 15 failures. It could not read the required
`cyclonedx-linux-x64` tool and found incomplete resolved package/tool
inventories. A follow-up attempt to build the locked validator failed during
archive extraction when the filesystem reached 100% usage; the exact partial
archive/build artifacts from that attempt were removed, recovering about
626 MB. The scanner remains unavailable, so these failures are not a clean
audit.

`rebar3 ct --cover` and later ordered acceptance commands were not reached in
the `set -e` sequence after EUnit failed. The coverage checker reported
34.03% (3303/9706 executable lines), below the 80% threshold; the run did not
provide a valid full-suite EUnit/CT coverage result. Release, dependency
checks/audits, catalogue and README checks, and strict ExDoc acceptance are
not claimed as passed.

## Remaining gates

- T024 remains incomplete: conditional AVP semantics and the full RAT-Type
  and QoS-Class-Identifier domains are not validated from complete verified
  standards evidence. DRMP values 0-15 are now included from the local RFC
  7944 source and decoded by the production dictionary; this does not close
  the remaining enum and conditional-semantic gates.
- T029-T033 now cover a deliberately narrow removal profile: root DRMP
  (vendor ID 0/code 301) for supported S6a/S6d request commands whose
  production grammar marks it optional. Schema tests reject required,
  protected, unknown, nested, duplicate-scope and jointly unsafe rules.
  Loopback evidence covers the audit event, in-flight policy change and
  fail-closed post-removal validation with no forwarding or retry. This is
  not a general AVP-removal proof engine; all other paths remain rejected.
- T037 remains open because no independent S6a/S6d peer was available; local
  loopback tests are not interoperability evidence.
- T038 remains open until the full ordered suite, fresh coverage threshold,
  dependency checks/audits, and documentation/release gates pass.
- T049 remains open: the complete F10 configuration suite and routing-suite
  setup failures above must be resolved and the pinned-OTP acceptance sequence
  must pass before the 80% coverage gate can be claimed.
- Inherited F7 interoperability and F10 acceptance gates remain open.

The local interop environment file was present, but `OPENDSC_INTEROP_PEER`
was not configured and no independent peer was connected to the local Diameter
listener. The external prerequisite for T037 is an independently implemented
MME/HSS or S6a/S6d peer brought online and configured to establish a live
connection to that listener; the independent implementation/version,
supported transport, and synthetic test identities must then be recorded.

No subscriber or production identifiers were used.
