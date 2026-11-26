# Copilot instructions — OpenDSC

OpenDSC is an Erlang/OTP learning project: a Diameter signalling controller (RFC 6733, GSMA IR.88). Features are tracked as increments F1–F26 (see `README.md` status table, `docs/increments/`, `specs/NNN-*/`). Governance principles are in `.specify/memory/constitution.md`; work follows Spec Kit (`.github/skills/speckit-*`).

## Toolchain, build, test

- Exact pins: OTP 29.1.2, rebar3 3.28.0 (`.tool-versions`). `scripts/check_otp.escript` runs as a compile pre-hook and fails on other versions. Dependencies/plugins are locked via `config/tooling.lock` (validated by `rebar.config.script`); keep pins exact.
- `warnings_as_errors` is on. Formatting: `rebar3 fmt --check` (erlfmt); don't mix broad reformatting with functional changes.
- Common commands (from repo root):
  ```sh
  rebar3 compile
  rebar3 xref
  rebar3 dialyzer
  rebar3 eunit --cover
  rebar3 ct --cover
  rebar3 cover --min_coverage=80     # combined handwritten-core threshold
  ```
- Single test:
  ```sh
  rebar3 eunit --module=opendsc_routing_tests
  rebar3 ct --suite=test/routing/opendsc_routing_SUITE
  ```
  EUnit selectors are module-based; CT selectors are paths under `test/`.
- Definition of done in the Build phase: the fast tier in `.github/workflows/fast.yml`. The full sequence is the nightly, report-only tier (order matters, includes `scripts/check_coverage.escript begin|check`, `scripts/dependencies.escript check|audit`, `gen_catalogues.escript --check`, `check_readme.escript --check`, `rebar3 ex_doc --ex_doc scripts/ex_doc_strict.escript`) is in `docs/development/testing.md`. Run EUnit and CT in the same `REBAR_BASE_DIR`; never delete `_build` broadly or mix OTP versions. Unavailable scanners/audits are errors, never "clean".
- The test profile lists non-overlapping `extra_src_dirs` explicitly (`test/alarms/core`, `test/peer`, …). Adding a parent and nested dir together compiles modules twice; new test dirs must be added to `rebar.config` individually. The S6a dictionary is generated from `dia/*.dia` by `scripts/gen_s6a.escript` (pre-hook in test profile); `opendsc_s6a` is excluded from coverage.

## Architecture

Single OTP application (`opendsc`); directories under `src/` group by responsibility (alarms, diameter, logging, peer, routing, transport) without changing module names.

Supervision: `opendsc_app` → `opendsc_sup` (`rest_for_one`) → `opendsc_registry` (gen_server owning private ETS) then `opendsc_service` (owns the OTP `diameter` service). A registry crash restarts the service, not vice versa.

Ownership boundaries (don't cross them):
- **OTP `diameter` owns** peer FSMs, CER/DWR/DPR, codec, transaction correlation, per-attempt timers. Never reimplement base protocol.
- `opendsc_registry` serializes peer/connection/admission state; callers use synchronous messages. Never read its ETS table directly (in code or tests); it's not an operator API.
- `opendsc_routing` is a pure helper compiling startup peer/route config (`config/diameter.json`) into immutable realm/Application-Id routes; no live state.
- `opendsc_diameter_cb` holds request-local relay context and drives one public `diameter:call/4` per distinct peer attempt; retry policy is bounded and callback-owned.
- `opendsc_transport`/`opendsc_socket`/`opendsc_sctp_*` adapt transports without taking over framing.
- `opendsc_app` owns logger formatter/level save-restore.

Routing/failure semantics: unsupported application requests are rejected with 3002 (F1 base path) vs. F3/F6 relay decisions and mandatory protocol errors — tests must distinguish these and assert rejected requests never reach a forbidden target. Invalid individual peer/route entries are skipped with a reason-bearing, payload-free event; whole-file failures are explicit.

The planned design (Erlang core, Elixir management/CLI/REST layers that the core never depends on; backends via an `opendsc_backend` behaviour) is in the constitution and `docs/development/architecture.md`.

## Conventions

- Logging/diagnostics: build events through the existing allowlist (`opendsc_log_events`); never add AVP values, literals, or application payloads. Log-event and alarm catalogues are generated/deterministic (`scripts/gen_catalogues.escript --check`); update definitions, not just docs.
- Production errors stay visible; never substitute success-shaped defaults for unsupported input or failed services.
- Add or update tests before changing behavior; exercise failure paths and restore mutated fixtures. Shutdown tests keep the concurrent cause-2/DPA deadline and use synthetic loopback peers.
- Document public modules, functions, types and callbacks (xref flags undocumented calls; ExDoc runs strict). New docs must be listed in `ex_doc` `extras` in `rebar.config`, and doc code fences need an `<!-- example: ... -->` annotation (checked by `opendsc_docs_SUITE`).
- Protocol behaviour must cite RFC 6733 / 3GPP TS / IR.88 clauses; record unknowns as open questions, not assumptions.
- Preserve the F1 T051 waiver wording; README status/coverage lines are validated by `check_readme.escript` — don't edit them freely.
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
