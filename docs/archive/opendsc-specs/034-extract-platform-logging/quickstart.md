# Validation Guide: Reusable Platform Logging

## Prerequisites

Use the exact `.tool-versions` pins: OTP 29.1.2, rebar3 3.28.0 and
Elixir/Mix 1.20.5 for OTP 29. Prepare the locked validator and environment as
in the existing fast workflow. Use one `REBAR_BASE_DIR` for EUnit and Common
Test; do not mix OTP versions or broadly delete `_build`.

Implementation setup verified OTP 29.1.2, rebar3 3.28.0 and Mix 1.20.5 on
`main`; the `p1-application-catalogue-split` tag is present. The worktree
contains existing unrelated changes. The selected isolated build directory is
`_build/p2-implementation`. The setup checks used
`PATH=/home/demolab/.kerl/29.1.2/bin:$PATH`, `ERL_FLAGS='+S 2:2'`,
`escript scripts/check_otp.escript`, `mix --version` and
`/home/demolab/.copilot/session-state/4f73ef58-2d2b-44b2-a299-a7e4e097933f/files/toolchain/rebar3 --version`.
Use that rebar3 executable with the same OTP path and build directory; do not
change the pinned tools.

On the isolated build, compile before test-profile execution so the synthetic
HSS can resolve the core backend behaviour:
`REBAR_BASE_DIR=$PWD/_build/p2-implementation rebar3 compile`. With the pinned
PATH and flags above, `rebar3 eunit --module=opendsc_log_tests,opendsc_catalogue_tests`
passed 27 tests; `rebar3 ct --suite=test/diameter/opendsc_catalogue_registration_SUITE --case=snapshot_publication_compatibility`
passed one case. The latter preserves the supplied event table, staging-derived
alarms, invalid-input failures and the snapshot after failed replacement.
The full `rebar3 ct --suite=test/diameter/opendsc_catalogue_registration_SUITE`
passed all 46 cases, including concurrent reads across 20 owner replacements
and the existing duplicate, invalid-provider and actual-restart cases.
`rebar3 ct --suite=test/lifecycle/opendsc_lifecycle_SUITE` passed all three
cases, including logger restoration and the explicit conflicting-audit-handler
error. `rebar3 fmt --check` passed.

Representative pre-extraction outcomes: a forged normalization marker and
synthetic session hash are rejected by the safety filter and format as
`runtime.report`; a missing catalogue raises `catalogue_not_registered` for
catalogue access and formats a payload-free `catalogue_unavailable` report;
the synthetic timestamp 123456 formats as `1970-01-01T00:00:00.123456Z`.
An invalid `publish_table/2` argument raises `function_clause` without
changing the existing snapshot. Only the node identity and generated private
token are inherently variable in these checks.

Before adding `plat_log`, `rebar3 eunit --module=plat_log_tests` compiled and
ran four tests; all four failed with `undef` for the intended missing
`plat_log_catalogue:build/2`, `plat_log_event:filter/3` and
`plat_log_json_formatter:encode/3` implementation.

After adding the generic mechanisms, `rebar3 eunit --module=plat_log_tests,opendsc_log_tests,opendsc_catalogue_tests`
passed all 32 cases. The newly expanded formatter scope exposed existing
formatting differences in `apps/opendsc/src/logging/opendsc_audit.erl` and
`opendsc_audit_reader.erl`; after formatting those files, `rebar3 fmt --check`
passed.

Before dependency wiring, the isolated
`rebar3 ct --suite=test/lifecycle/opendsc_release_SUITE --case=declared_logging_runtime`
fixture reached its child VM and failed with exit status 3, the expected
missing-application result. With `MIX_BUILD_PATH=$PWD/../_build/p2-implementation/management-test`
from `management/`, pinned `MIX_REBAR3`, and the same OTP path and flags,
`mix test test/core_services_integration_test.exs:24` failed as expected with
`{:error, :nofile}` for `plat_log_catalogue`.
After wiring, that Mix test passed in a fresh
`MIX_BUILD_PATH=$PWD/../_build/p2-implementation/management-clean`; the
isolated `declared_logging_runtime` Common Test case passed. The existing relx
application closure includes the new umbrella app, while management staging
continues to stage non-native dependencies separately; no extra staging rule
was needed. `bash scripts/build_management.sh "$PWD"` passed with the pinned
toolchain and isolated `REBAR_BASE_DIR`.

After moving snapshot ownership, `rebar3 ct --suite=test/diameter/opendsc_catalogue_registration_SUITE,test/lifecycle/opendsc_lifecycle_SUITE`
passed all 49 cases. These include concurrent complete snapshots, legacy
supplied-table parity, failed replacement retention, actual owner restart and
failed-start logger cleanup.
Before changing the event path, `rebar3 eunit --module=opendsc_events_tests`
passed all 16 cases, including unknown events, malformed correlation metadata,
conditional levels and payload-free handling.

After extraction, `rebar3 eunit --dir=test/logging` passed 149 tests and
`rebar3 eunit --module=opendsc_audit_handler_tests,opendsc_alarm_log_tests,opendsc_catalogue_test_bootstrap_tests`
passed 16 tests. The catalogue registration and lifecycle CT suites passed
all 49 cases after updating the standalone sampler, backup fixture and
catalogue generator fixture for the logging dependency. The sampler's
missing-dependency failure was also checked in its focused CT case.
`rebar3 fmt --check` passed and `rebar3 release` assembled a release containing
`plat_log`; relx reported source-not-found warnings for Elixir modules.
`bash scripts/build_management.sh "$PWD"` succeeded.
Using `ERL_FLAGS='+S 2:2'`, the release's `erts-*/bin/erl` with
`-boot $REL/releases/1.0.0/start_clean -noshell` and only the release's
`opendsc`, `opendsc_diameter` and `plat_log` ebin directories added via
`-pa` loaded the applications, registered the catalogue, built and formatted
`node.ready`, and decoded the JSON with timestamp
`1970-01-01T00:00:00.123456Z`. The loaded catalogue beam was under
`$REL/lib/plat_log-1.0.0/ebin`, where
`REL=$PWD/_build/p2-implementation/default/rel/opendsc`; no umbrella
development paths were supplied.
The same release `erl -boot .../start_clean -noshell` invocation, with its
packaged `opendsc_management` ebin also added via `-pa`, called
`'Elixir.OpenDSC.Management.Core.Erlang':emit_event(<<"node.ready">>, #{})`
successfully. Both the management adapter and `plat_log_catalogue` resolved
under the assembled release's `lib/` directory.

Management validation used the pinned `MIX_REBAR3`, an isolated
`MIX_BUILD_PATH=$PWD/_build/p2-implementation/management-validation`, and the
hash-locked OpenAPI validator from `tools/openapi-validation/requirements.lock`.
From `management/`, `mix format --check-formatted`,
`mix compile --warnings-as-errors`, and `mix test --warnings-as-errors`
passed; the test run reported 604 passes (27 properties and 577 tests).
An initial run without the validator failed its OpenAPI test with `:enoent`;
the validator was installed in an isolated environment before the passing run.

Before creating the independent-owner fixture,
`rebar3 eunit --module=plat_log_isolation_tests` compiled successfully and
failed its sole case at the expected missing
`test_apps/plat_log_synthetic/rebar.config` assertion.
After creating the fixture, the same command passed. It builds a separate
release and verifies no OpenDSC or Diameter library is packaged, checks that
OpenDSC logging, alarm and OTP Diameter modules are unavailable and their
applications are not running, and emits `orchard.harvest` with the synthetic
value masked to `98xxxxxxx`. Invalid provider data and conflicting field
metadata returned explicit errors rather than tables.

After extraction, `mix test test/catalogue_bootstrap_test.exs
test/core_services_integration_test.exs --warnings-as-errors` passed all 49
cases using the isolated management build above. The existing bootstrap needed
no additional changes. `rebar3 ct --suite=test/lifecycle/opendsc_release_SUITE
--case=declared_logging_runtime` passed after extraction, proving the declared
dependency closure still loads `plat_log` in the isolated fixture. The
catalogue/lifecycle and audit-handler reruns are recorded above.

The report-only documentation suite passed five of nine cases. Its existing
public API version checker rejects the new modules' `Introduced in 1.0.0.`
markers, and pre-existing configuration documentation/reader mismatches and
missing inventory entries for unrelated modules prevent the remaining cases
from passing. The focused Markdown examples case passed.

The pinned Build fast tier used `REBAR_BASE_DIR=$PWD/_build/p2-implementation`
and the locked validator built by `bash scripts/prepare_validator.sh`.
`rebar3 fmt --check`, `rebar3 compile` and `rebar3 xref` passed. The exact
fast-tier product EUnit directory group passed 1,671 tests. Common Test groups
passed: `--dir=test/peer` 82 passed and one Windows-only skip;
`--dir=test/diameter` 300 passed; and
`--dir=test/config,test/lifecycle,test/observability,test/routing,test/transport`
304 passed and two opt-in audit acceptance cases skipped. Management format,
compile and 604 test/property results passed as recorded above.
These fast-tier results were collected in the original shared worktree, which
also contained unrelated changes. The isolated PR candidate, based on the
merged P1 `main`, was separately checked with `rebar3 fmt --check`,
`rebar3 compile`, `rebar3 xref`, `rebar3 eunit --dir=test/logging` (150
passed), and the catalogue registration, lifecycle and release Common Test
suites (56 passed). Its management format, compile and focused bootstrap/core
integration tests also passed (49 cases).
`escript scripts/gen_catalogues.escript --check` and the same command with
`--alarms --check` passed.

The P2 boundary review found no OpenDSC, Diameter or alarm references in
`apps/plat_log/src/`, no callback fun stored in its catalogue, and one
composition-owned `persistent_term` write for the combined snapshot. Existing
platform-to-Diameter debt remains as documented in ADR 0023; the extraction
adds no such call. P2 introduces no new event, operator setting, protocol
behavior or durable format.

Before extraction, capture synthetic representative outputs, levels, field
allowlisting, sensitive-input outcomes, startup/stop and error results. Record
the commands and expected results without secrets. Normalize only inherently
variable values and independently check RFC 3339 timestamp format.

## Focused parity and lifecycle

Run the existing logging tests and catalogue registration suite before and
after implementation:

<!-- example: manual; reason: contributor-operated focused validation -->
```sh
rebar3 compile
rebar3 eunit --dir=test/logging
rebar3 ct --suite=test/diameter/opendsc_catalogue_registration_SUITE
```

Expected: existing tests and added focused regressions pass; public APIs,
pre-start views, representative JSON and masking match baseline. Tests must
cover forged normalization markers, absent catalogue fallback, rejected
provider inputs, complete atomic publication, owner restart and cleanup
after failed startup. Concurrent readers observe only complete snapshots.
Check that the legacy `publish_table/2` retains a caller-supplied sealed event
table even when it differs from one built from the staging, and preserves
invalid-argument failures. A failed replacement retains the previous snapshot.

## Isolated owner

Run the synthetic-owner acceptance test added during implementation in a
separate Erlang runtime whose code path contains OTP, `plat_log` and the
fixture, but no OpenDSC, Diameter or alarm implementation. The test must
assert absence from the runtime, register its own definitions, emit and
inspect a permitted event, verify sensitive fields cannot leak, and reject
invalid or conflicting registration. Record the concrete command and result
as implementation evidence; application-not-started checks alone do not prove
isolation.

## Build and packaging

Run the Build fast tier exactly as defined in
[fast.yml](../../.github/workflows/fast.yml), including the locked validator,
`rebar3 fmt --check`, `rebar3 compile`, `rebar3 xref`, product EUnit and each
Common Test directory group, plus management `mix format --check-formatted`,
`mix compile --warnings-as-errors` and `mix test --warnings-as-errors`.
Install locked dependencies only if they are missing.

The fast CT dependency test creates its own minimal runtime from the compiled
OpenDSC application's declared dependency closure. It must not add `plat_log`
by hand, rely on the umbrella development code path, or require Mix or a
prebuilt production release. The resulting isolated VM must load `plat_log`
from the fixture. Run the test before dependency wiring to confirm the
expected missing-application failure, then again after wiring.

Run the existing release and management build/staging checks relevant to the
changed packaging. Inspect the built release and staged management runtime to
confirm `plat_log` is present and loadable, and exercise an existing
management workflow. Before the US1 checkpoint, exercise the extracted logging
path from the built runtime without the umbrella development code path. Confirm
generated event/alarm catalogues are unchanged
unless their authoritative definitions legitimately changed. Record exact
commands, toolchain, results and any unavailable prerequisite; do not report
an unavailable check as passing. Deployment upgrade class: **rolling
restart**.
