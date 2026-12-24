# Documentation, Examples, and Catalogues

## Documentation coverage

Discover every handwritten production module from the application's compiled module list and source tree; fail if either inventory is incomplete. Read its EEP-48 chunk with `code:get_doc/1`.

- Every module has substantive inline `-moduledoc` and a Configuration section.
- Public functions, exported types, and callbacks have contracts; public functions identify their introducing release as 0.1.0 where introduced by F1/F2.
- Cross-module helpers are documented even when they are not the top-level user API.
- Runtime-only callbacks may be `-doc false` only when explicitly classified against their behavior/callback contract. Compiler-generated exports are distinguished from handwritten exports.
- No blanket `xref` suppression or public-documentation exclusion replaces missing documentation.

Configuration tables use exactly these columns: Parameter, Source, Type, Default, Valid values, Change class, Effect. Compare parameter identities and properties with `opendsc_config:schema/0`; identify readers of normalized configuration as well as modules accessing application environment or peer JSON directly. Modules with no assigned parameters state "This module reads no configuration."

Preserve existing validation defaults and failure policies. Tests include missing/extra parameters, incorrect defaults/units, an unregistered reader, a missing public function/type/callback description, and a hidden supported helper.

## Executable versus illustrative examples

F2 includes examples in module documentation and Markdown guides; the old increment draft's Markdown deferral is not applicable.

- Erlang shell transcripts use numbered prompts and expected results, with deterministic setup and cleanup.
- A Markdown block representing literal configuration, JSON, command output, or future-feature design is explicitly illustrative and carries a reason; illustrative does not mean "executed successfully."
- Markdown fences that are not native `erlang` examples carry an adjacent HTML marker: `<!-- example: shell; reason: ... -->` for bounded shell-smoke input, `<!-- example: illustrative; reason: ... -->` for explanatory content, or `<!-- example: manual; reason: ... -->` for interactive/manual instructions. Shell commands without a bounded inventory and setup/cleanup contract fail classification; unsupported languages fail rather than being silently ignored.
- Runnable shell instructions identify a bounded smoke scenario that can execute in an isolated working directory. Interactive shell/service sessions state their manual nature and link to an actual automated equivalent or recorded manual evidence; do not report an interactive transcript as automatically executed.
- Every operative guide/example is inventoried. Historical increment/specification prose is identified as design material rather than being executed as current production instructions.
- Unsupported or unclassified runnable examples fail validation rather than being silently skipped.

Use `ct_doctest:module/1,2,3` for EEP-48 module examples and `ct_doctest:file/1,2,3` for standalone Markdown guides; both are built into OTP 29. The Common Test documentation suite owns only inventory/result handling and other runnable-example smoke scenarios, not a second Erlang/Markdown interpreter. Check return values and exceptions, reconcile expected skipped-block/missing-test declarations, and reject unexpected empty/comment-only execution.

Each runner invocation has a finite timetrap and reports document/location, expected/observed output, and reproduction command. Examples run with synthetic values on loopback only, restore application/logger state, and never require production credentials.

T012's [native API proof](../../../test/governance/opendsc_doctest_tests.erl) uses four
EEP-48 module templates and eight Markdown fixtures. All six API arities
execute witnessed examples; module bindings are per-entry maps and file
bindings are passed directly. Tests distinguish `ok`, missing-function
comments, `{error, enoent}` and exact missing/skipped/error exceptions.
An illustrative or comment-only Erlang block counts as one skipped block;
an empty file can return `ok` with zero skips without executing anything.
Neither outcome satisfies execution proof. An explicitly skipped module
entry remains unwitnessed while its function example still executes.
The generator is limited to 60 seconds; a monitored unbounded example
acknowledges native execution before a 100 ms deadline and is terminated
with monitor cleanup. Temporary source/BEAM files, loaded fixture modules
and process-dictionary witnesses are removed. This is Windows/native Linux
OTP 29.1.2 foundation evidence, not the general documentation suite or
accepted whole-guide/F1 example coverage.

## Required pages and publication

Keep the established project-plan paths: operator guides in `docs`, developer guides in `docs/development`, event catalogue in `docs/operations`, security model in `docs/security`, ADRs in `docs/adr`.

Substantive F1 content includes getting started, installation, configuration, current architecture, lifecycle, troubleshooting, internal architecture/module boundaries, coding/testing conventions, event processing, and the threat model.

Future pages explicitly name the feature that completes them:

| Page/topic | Completing increment |
|---|---|
| Full structured logging/retention | F4 |
| Alarm catalogue | F5 |
| Independent interoperability results | F7 |
| Service-manager deployment and complete operational lifecycle | F11 |
| In-node backend contract, behavior and development guide | F13 |
| Management API | F15 |
| REST backend API | F16 |
| Monitoring/metrics/tracing | F17 |

Mixed pages explain available F1 behavior and separately label deferred sections; an entire lifecycle page cannot be replaced by a placeholder when F1 startup/shutdown already exists.

Do not publish fake valid OpenAPI contracts for absent APIs. Create clearly marked future-API descriptions and reserved JSON placeholder paths that identify their status/completing increment; they are not advertised or validated as implemented OpenAPI documents. Empty directories use a descriptive placeholder page rather than relying on Git to track directories.

Include every configured ExDoc extra and validate internal guide/API links. Render all guides and API in one ExDoc site, with a coverage indicator based on the exact accepted pinned run. Missing extras, unresolved links, examples, or warnings fail before deployment.

T011's locked strict wrapper and clean/failing/restored provider fixtures
are implemented on Windows and native Linux. This is warning-fatal tooling
proof only; existing missing guide extras and incomplete public documentation
must still be completed and validated before claiming a successful full site.
See the [strict wrapper interface](automation.md#strict-exdoc-wrapper-t011)
for its argv, active-base, executable and upstream-provider path constraints.

## Event registry and generated output

`opendsc_log_events` is the authoritative F1 event inventory. Its definitions retain existing common context/null handling, field allowlisting, descriptions, and conditional levels. Reuse these definitions from `opendsc_log` without changing event payloads, emitted names, level policy, or privacy behavior.

Generation is stable: sort event names and fields, use stable line endings, and do not include wall-clock timestamps. The default generation command rewrites only the named catalogue; `--check` compares expected bytes and fails for any mismatch, including a missing tracked output.

The docs suite compares:

1. Literal and configuration-returned event names in source against registry entries.
2. All captured F1 lifecycle/configuration/request events against the registry.
3. Registry output against committed `docs/operations/log-events.md`.
4. Sensitive synthetic payloads against captured JSON to preserve the F1 non-disclosure contract.

No runtime alarm manager or new event family is added. `alarms.md` remains a clearly labeled F5 placeholder.

## README and decision records

Check exact feature-ID coverage and statuses between the README and roadmap rather than comparing table formatting or feature descriptions. Missing, duplicate, or malformed rows fail. Synchronize existing F1 waiver wording and all F2 status updates in the same changeset; preserve the distinction between local acceptance, release, and waived validation.

Keep the agreed eleven-section README structure and write ADR-0001 through ADR-0006 using MADR. Documentation backfill includes the legal/governance files, conduct contact, security timelines, and F1+F2 change history.
