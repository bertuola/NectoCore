# Data Model: Platform Parity Baseline

The generated JSON is a versioned repository evidence record, not runtime
application state. No schema is persisted by the Erlang application.

## Baseline record

| Field | Type | Constraints |
|---|---|---|
| `schema_version` | string | Identifies this report shape; required. |
| `generated_at` | UTC timestamp | Required; identifies report generation, not test start. |
| `baseline` | object | Required source identity and status (`provisional` or `final`). A final parity report requires the local `v1.0.0` tag to resolve to the measured commit; a provisional report may exist only at an explicit non-final path. Required `release_verification` is exactly `not_established`: this report does not verify or assert release acceptance. |
| `toolchain` | object | Required OTP and rebar3 versions; values must match repository pins. |
| `compile` | object | Required outcome and exit status for the application compile prerequisite. |
| `eunit` | object | Required command outcome and exit status; used in combined coverage. |
| `common_test` | object | Required command outcome plus a directory list derived from the configured CT directories. |
| `inventory_environment` | object | Required recorded non-secret settings affecting suite discovery; `OPENDSC_RUN_NETNS` is explicitly unset for both inventory and CT execution. |
| `coverage` | object | Required command outcome and combined EUnit/CT line coverage module results; generated dictionaries follow configured exclusions. |
| `interop` | object | Required explicit workflow result for the measured commit, or unavailable status with a reason. |

## Common Test directory inventory

Each configured Common Test directory has one entry, including directories
with no discovered suites.

| Field | Type | Constraints |
|---|---|---|
| `directory` | repository-relative path | Must be one of the `ct_opts` directories in the `test` profile. |
| `suite_count` | nonnegative integer | Count of discovered `*_SUITE.erl` modules. |
| `declared_case_count` | nonnegative integer | Count each case reference reachable from `all/0` through group definitions; repeated case or group references count again, unreachable groups are excluded, and runtime repetition does not multiply the count. |

`compile.outcome`, `eunit.outcome`, `common_test.outcome`, and
`coverage.outcome` record their individual command states and exit statuses.
The application compile runs first because the test-profile build hooks depend
on the compiled `opendsc_backend` behaviour. Inventory counts do not imply
that every declared case passed. A command that completes with a nonzero exit
status remains `failed` in the report when inventory and coverage evidence
are valid; this does not imply a passing test gate. The runner must preserve
diagnostics.

## Module coverage

| Field | Type | Constraints |
|---|---|---|
| `module` | Erlang module name | Unique; required for each handwritten application module. |
| `covered_lines` | nonnegative integer | Count of executable lines with at least one hit. |
| `executable_lines` | positive integer | Denominator from line-level cover analysis. |
| `percent` | number | Derived from covered/executable lines, in the range 0–100; not used in place of exact counts. |

The module set comes from compiled application sources excluding only
`cover_excl_mods`. Missing exports, missing instrumentation, invalid
denominators, or analysis errors are reported as failures; they are not
omitted or treated as zero coverage.

## Interoperability result

`interop.status` is exactly one of `success`, `failure`, or `unavailable`.

- `success` requires the workflow run identifier or URL, the exact tested
  commit, and the operator's verification source and time.
- `failure` requires the run identifier or URL, tested commit, and failure
  reason, as well as the operator's verification source and time.
- `unavailable` requires a reason; it must not be presented as a successful
  interop result. When no workflow ran, the tested commit and run reference
  are null, not invented; the baseline commit remains separately identified.
- Any supplied run SHA must equal the baseline measured commit.
- The operator checks authoritative GitHub Actions metadata for repository,
  workflow path, event, branch, completion status, conclusion, run URL and
  commit. Supplied metadata must retain that verification provenance. The
  offline generator checks structure and consistency, not authenticity.
- The result contains no lab secrets or private configuration.

## Incomplete-run diagnostic

A separately named operator-specified diagnostic records the measured
revision, an overall `incomplete` outcome, a reason, and one entry for each of
EUnit, Common Test, and coverage. Each entry is `passed`, `failed`, or
`not_run`; exit status is null only when not run. It excludes secrets and
payloads, and cannot replace a valid baseline report. The generator exits
nonzero on an incomplete run. Completed nonzero command outcomes with
otherwise valid evidence belong in the baseline report rather than being
discarded as an incomplete collection. If it cannot write the diagnostic, it
prints the write error and available outcomes to standard error and exits
nonzero.

## Boundary coupling entry in ADR 0023

Each coupling is one distinct directed source-module/target-module dependency
pair, whether compile-time or runtime; multiple references to the same pair
are evidence for one entry. Comments and documentation-only mentions are
excluded. ADR 0023 records all 19 platform-to-Diameter pairs. Each entry
records:

| Attribute | Meaning |
|---|---|
| `source` | Calling or depending module and its source directory. |
| `target` | Referenced module and its source directory. |
| `direction` | Platform-to-Diameter; all counted pairs are current violations/debt. |
| `evidence` | Verifiable call/dependency reference in the repository. |
| `rule_status` | Existing platform-to-Diameter violation/debt. |

Directory ownership is stated separately from individual couplings so
unclassified or shared top-level modules cannot disappear from the inventory.
