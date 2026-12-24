# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

OpenDSC is an Erlang/OTP learning project: a Diameter signalling controller (RFC 6733, GSMA IR.88), currently in the relay (DRA) role. Features are tracked as increments F1–F26 (status table in `README.md`, roadmap in `docs/project-plan.md`, per-increment notes in `docs/increments/`, specs in `specs/NNN-*/`). Governance principles live in `.specify/memory/constitution.md`; work follows Spec Kit (`spec.md` → `plan.md` → `tasks.md` per spec directory; skills in `.claude/skills/speckit-*` for Claude Code and `.github/skills/speckit-*` for Copilot). Architecture decisions are in `docs/adr/`.

## Toolchain

- Exact pins: OTP 29.1.2 and rebar3 3.28.0 (`.tool-versions`). `scripts/check_otp.escript` runs as a compile pre-hook and fails on any other OTP version. Dependency/plugin pins live in `config/tooling.lock` and are validated by `rebar.config.script`; keep pins exact.
- `warnings_as_errors` is on. Formatting is erlfmt (`rebar3 fmt --check`); don't mix broad reformatting with functional changes.
- SCTP (F8) needs OTP built with SCTP support and the Linux `sctp` kernel module.

## Commands

```sh
rebar3 compile
rebar3 xref
rebar3 dialyzer
rebar3 eunit --cover
rebar3 ct --cover
rebar3 cover --min_coverage=80        # combined handwritten-core threshold
rebar3 shell                          # app started with releases/dra/sys.config
rebar3 release                        # Linux release; build on Linux for Linux

# Single test
rebar3 eunit --module=opendsc_routing_tests          # module-based selectors (comma-separated list ok)
rebar3 ct --suite=test/routing/opendsc_routing_SUITE # path under test/
```

The fast tier (`.github/workflows/fast.yml`) is the definition of done in the Build phase; the full ordered sequence in `docs/development/testing.md` is the nightly, report-only tier (`escript scripts/check_otp.escript`, fmt, compile, xref, dialyzer, `scripts/check_coverage.escript begin|check` around eunit/ct, `scripts/dependencies.escript check|audit`, `scripts/gen_catalogues.escript --check`, `scripts/check_readme.escript --check`, `rebar3 ex_doc --ex_doc scripts/ex_doc_strict.escript`). Run EUnit and CT in the same `REBAR_BASE_DIR`; never delete `_build` broadly or mix OTP versions. Unavailable scanners/audits are errors, never "clean".

Test profile notes (`rebar.config`):
- `extra_src_dirs` lists non-overlapping test dirs individually (`test/alarms/core`, `test/peer`, …). Listing a parent and nested dir together compiles modules twice; new test dirs must be added individually (and to `ct_opts` `dir` if they hold CT suites).
- The S6a dictionary module `opendsc_s6a` is generated from `test/fixtures/s6a/opendsc_s6a.dia` (a reviewed minimal S6a/S6d subset, not the drafts under `dia/`) by `scripts/gen_s6a.escript` (test-profile pre-hook) and excluded from coverage. It is test-only: production relays with `diameter_gen_relay` and never decodes subscriber payload.
- Only the pinned OTP 29.1.2 run counts as required evidence; a run on the latest OTP 29 is advisory and never replaces a failing pinned run. The F1 T051 shell-validation waiver is a waiver, not a pass.

## Architecture

Single OTP application `opendsc`. Directories under `src/` (alarms, config, diameter, logging, peer, routing, transport) group by responsibility; module names are flat `opendsc_*`.

Supervision: `opendsc_app` → `opendsc_sup` (`rest_for_one`), children in dependency order:
1. `opendsc_config_guard` — watches the config authority, fails closed on uncertain warm changes; its enforcer owns the fatal-stop deadline.
2. `opendsc_config` — single registered configuration manager (F10, in progress). Starts from validated bootstrap + durable store; serializes runtime apply/history/export/rollback. Validation is pure in `opendsc_config_schema`; atomic artifact publication in `opendsc_config_store`. Runtime children read the current snapshot from `opendsc_config` — `opendsc_sup` itself reads no config.
3. `opendsc_registry` — gen_server owning private ETS for peer/connection/admission state.
4. `opendsc_alarm_sup` (Linux only; the legacy Windows compatibility path disables F5, and Windows is not a supported target) — own `rest_for_one` of store → SASL `alarm_handler` adapter → `opendsc_alarm` manager.
5. `opendsc_service` — owns the OTP `diameter` service; shutdown uses a bounded budget.

A crash earlier in the list restarts everything after it, not vice versa.

Ownership boundaries (don't cross them):
- **OTP `diameter` owns** peer FSMs, CER/DWR/DPR, codec, transaction correlation, per-attempt timers. Never reimplement the base protocol.
- `opendsc_registry` serializes state via synchronous calls. Never read its ETS table directly, in code or tests.
- `opendsc_routing` is a pure helper compiling peer/route config (`releases/dra/diameter.json`: `peers`, optional `routes`, optional `default_route`) into immutable realm/Application-Id routes; no live state.
- `opendsc_diameter_cb` holds request-local relay context and drives one public `diameter:call/4` per distinct peer attempt; retry policy is bounded and callback-owned.
- `opendsc_transport` / `opendsc_socket` / `opendsc_sctp_*` adapt transports without taking over framing.
- `opendsc_app` owns logger formatter/level save-restore.

Configuration split: static paths and OS/management settings come from `releases/dra/sys.config`; the ten Diameter identity/listener/vendor/timer settings come from required `global` in `releases/dra/diameter.json`, alongside peers/routes. No legacy environment fallback. Global updates require disabled, quiescent peers and guarded service recreation. See `docs/installation.md`.

Routing/failure semantics: unsupported-application requests are rejected with 3002 (F1 base path), distinct from F3/F6 relay decisions and mandatory protocol errors — tests must distinguish these and assert rejected requests never reach a forbidden target. Invalid individual peer/route entries are skipped with a reason-bearing, payload-free event; whole-file failures are explicit.

Planned (not yet built): Elixir management/CLI/REST layers that the Erlang core never depends on; backends via an `opendsc_backend` behaviour (see constitution and `docs/development/architecture.md`).

## Conventions

- Logging/diagnostics: build events through the allowlist in `opendsc_log_events`; never log AVP values, literals, or application payloads. Log-event and alarm catalogues (`docs/operations/log-events.md`, `alarms.md`) are generated — change the definitions (`opendsc_log_events`, `opendsc_alarm_defs`) and regenerate with `scripts/gen_catalogues.escript`, not the docs by hand.
- Production errors stay visible; never substitute success-shaped defaults for unsupported input or failed services.
- Add/update tests before changing behaviour; exercise failure paths and restore mutated fixtures. Shutdown tests keep the concurrent cause-2/DPA deadline and use synthetic loopback peers.
- Document all public modules, functions, types and callbacks with `-moduledoc`/`-doc` (xref checks `undocumented_function_calls`; ExDoc runs strict). Modules that take configuration carry a `## Configuration` section/table in their moduledoc.
- New docs must be added to `ex_doc` `extras` in `rebar.config` and to `test/fixtures/documentation-inventory.config`; every doc code fence needs an `<!-- example: ... -->` annotation (checked by `opendsc_docs_SUITE`). The inventory records each example's line number, so edits that shift code fences in a doc require updating its inventory entries.
- Protocol behaviour must cite RFC 6733 / 3GPP TS / IR.88 clauses; record unknowns as open questions, not assumptions.
- README status/coverage lines are validated by `scripts/check_readme.escript` — don't edit them freely. Preserve the F1 T051 waiver wording.
- PRs target `main`; commits need a DCO `Signed-off-by:` line. Record test evidence in the PR.

<!-- phase-model -->
## Active phase: Build

- Definition of done = the fast CI tier (`.github/workflows/fast.yml`): fmt, compile with
  warnings as errors, xref, product EUnit/CT suites, management format/compile/test.
- The full F2 pipeline (`ci.yml`) is a nightly, report-only tier. Look at its failures,
  but they do not block merging in this phase.
- Do not add scripts, CI jobs or tests that enforce Harden/Operate gates, and never add
  tests whose subject is the content of CI workflow files, tool pins or documentation
  line numbers (constitution Part B and principle XX).
- Light lane: a feature that follows an existing pattern needs only spec.md + tasks.md.

<!-- upgrade-audit-rules -->
## Upgrade-safe code and audit (constitution 4.0.0)

- Every gen_server/gen_statem state and every record stored in ETS carries a version; a
  change to its shape comes with the `code_change/3` conversion in the same change.
- Never store funs in ETS, `persistent_term` or a replicated store; reference callbacks as
  `{Module, Function, Args}`.
- A PR that changes state, persisted formats, dependencies or the runtime states its
  upgrade class: hot patch, management restart or rolling restart (Principle XVIII).
- Every security-relevant action, from any interface (REST, CLI, web UI), goes through the
  one management command path and writes its audit record before it takes effect; no
  record, no action (Principle XXI).
