# Tasks: F4 - Structured Logging Completion

**Input**: [spec.md](spec.md), [plan.md](plan.md), [research.md](research.md),
[data model](data-model.md), [log contract](contracts/log-events.md), and
[quickstart](quickstart.md).

**Prerequisites**: F3 local acceptance is verified. The user's explicit
sequencing approval permits isolated F4 work while F2 remains open; F2 and F1
gates remain unchanged. No commit, push, PR, main integration, or release.

**Tests**: Test-first is required by the specification and constitution XI.
Add failing focused tests before each implementation surface; run expensive
full suites serially.

## Phase 1: Setup

**Purpose**: Record the inherited acceptance boundary and confirm no runtime
dependency/configuration changes are needed.

- [x] T001 Record F4 approval, F3 baseline (20/20; EUnit 118/118; CT 119/119; 89.52% coverage), F1 waiver, F2 58/76 status, unavailable pix, and absent local org/elixir/app-nf/openapi conventions in `specs\004-structured-logging\quickstart.md`; preserve the user's existing F1/F2/F3 evidence.
- [x] T002 Confirm `rebar.config`, `src\opendsc.app.src`, `.gitignore`, test profiles, and catalogue scripts need no new dependency, handler sink, configuration setting, or ignore rule; record findings in `specs\004-structured-logging\quickstart.md`.

## Phase 2: Foundational contracts

**Purpose**: Define and test the single output schema, complete field sensitivity
catalogue and fail-closed formatter before story integration.

- [x] T003 Write failing EUnit assertions in `test\opendsc_log_tests.erl` for nested schema, explicit nulls, six-digit UTC RFC3339 `ts`, removal of flat fields/numeric `timestamp`, private prefix hints, and sensitivity-driven masking/suppression (IMSI 2/3-digit MNC, MSISDN country code, IPv4, IPv6, authentication and profile markers).
- [x] T004 Write failing registry-contract assertions in `test\opendsc_events_tests.erl` requiring a sensitivity class for every common and event-specific field, unique event names, and the new `diameter.realm.unreachable` event with level, trigger and nested context.
- [x] T005 Implement the complete field inventory, nested paths, field meanings, sensitivity classes, allowed fields, and realm-unreachable definition in `src\opendsc_log_events.erl`; keep event names/levels stable and preserve F3's `session_id_hash`.
- [x] T006 Implement one safe nested-event normalizer and fail-closed sensitivity handling in `src\opendsc_log.erl`; reject unknown fields, suppress `never_log` content, and keep internal registry/callback inputs compatible without outputting both schemas.
- [x] T007 Implement nested JSON formatting and six-digit UTC RFC3339 `ts` in `src\opendsc_json_formatter.erl`; safely classify OTP runtime domains, omit arbitrary report/process state, and use current UTC only when logger time is absent or invalid.

## Phase 3: User Story 1 - Diagnose route availability and peer state (Priority: P1)

**Goal**: Emit exactly one realm-unreachable transition event for each outage
after a configured F3 route was usable, with complete peer context.

**Independent Test**: Loopback peer Common Test observes peer-down and exactly
one realm-unreachable event, suppresses duplicate terminal observations, then
observes a new event after reconnect and a later outage.

### Tests for User Story 1

- [x] T008 [US1] Write failing private-registry tests in `test\opendsc_registry_tests.erl` for route usability transitions, duplicate down/watchdog/owner/TCP terminal observations, recovery reset, and routes whose peer never became usable.
- [x] T009 [US1] Add a loopback Common Test case in `test\opendsc_routing_SUITE.erl` (the suite already owns the configured F3 route fixture) that stops and reconnects a route peer and asserts one unreachable event per outage with correct `impact.realms_without_route` and full configured/exchanged peer context.

### Implementation for User Story 1

- [x] T010 [US1] Track configured F3 route reachability and per-outage deduplication in the existing private state of `src\opendsc_registry.erl`; emit `diameter.realm.unreachable` only on usable-to-unavailable transition and reset only after the route becomes usable again.
- [x] T011 [US1] Populate peer `connection.uptime_ms` and `connection.reconnect_attempt` for existing up/down/watchdog/retry events in `src\opendsc_registry.erl` without changing current lifecycle ordering or event trigger semantics.
- [x] T012 [US1] Verify F3 routing tests and telemetry behavior remain unchanged after registry transition wiring; add/adjust only the focused route-outage assertions in `test\opendsc_routing_SUITE.erl`.

## Phase 4: User Story 2 - Read complete, privacy-safe structured events (Priority: P1)

**Goal**: Migrate every log consumer to the nested schema and ensure
subscriber/address masking, never-log suppression, safe OTP reports, and
timestamp correctness.

**Independent Test**: Synthetic EUnit and Common Test logs have only nested
context; sensitive markers are masked or absent; OTP report output remains
one safe JSON object.

### Tests for User Story 2

- [x] T013 [US2] Write failing logger-filter and report-format tests in `test\opendsc_log_tests.erl` for authentication/profile material, unknown nested keys, raw Session-Id, arbitrary crash terms, `runtime.sasl`, `runtime.os_mon`, and invalid/missing timestamp metadata.
- [x] T014 [US2] Migrate and strengthen privacy/schema assertions in `test\opendsc_routing_SUITE.erl`, `test\opendsc_peer_SUITE.erl`, `test\opendsc_registry_tests.erl`, and `test\opendsc_compat_SUITE.erl`; update every event assertion to nested paths and RFC3339 timestamps.

### Implementation for User Story 2

- [x] T015 [US2] Add field-directed masking for IMSI (requires private MNC length), MSISDN (requires private country-code length), IPv4 and IPv6 plus fail-closed omission of invalid/missing metadata in `src\opendsc_log.erl`; ensure prefix hints and raw values never enter formatted context.
- [x] T016 [US2] Add the OTP Logger safety filter in `src\opendsc_app.erl` and normalize `sasl`, `os_mon`, and generic reports through the allowlisted nested schema in `src\opendsc_json_formatter.erl`; preserve prior handler/filter state during application stop/start failure.
- [x] T017 [US2] Migrate all source, test, generated-doc and documentation consumers from flat context/numeric `timestamp` to the nested schema and `ts`; search the complete repository and ensure no consumer depends on old fields.

## Phase 5: User Story 3 - Operate and audit the event catalogue and retention policy (Priority: P2)

**Goal**: Publish deterministic field-sensitivity documentation and state
the journald-only retention boundary without adding an application file sink.

**Independent Test**: Catalogue staleness and documentation checks pass;
startup adds no rotating-file handler; guides state journald owns retention.

### Tests for User Story 3

- [x] T018 [US3] Extend `scripts\gen_catalogues.escript` output and `test\opendsc_docs_SUITE.erl` / `test\opendsc_catalogue_tests.erl` to verify every emitted event and nested field has a documented meaning, sensitivity class, level and trigger, including exactly-once realm-unreachable semantics.

### Implementation for User Story 3

- [x] T019 [US3] Regenerate `docs\operations\log-events.md` from `src\opendsc_log_events.erl`; do not hand-edit generated output.
- [x] T020 [US3] Update `docs\operations\troubleshooting.md`, `docs\development\event-processing.md`, `docs\security\threat-model.md`, `docs\configuration.md`, `README.md`, and `CHANGELOG.md` for nested event schema, privacy classes/masking, realm-unreachable behavior, journald-only retention, and F4 status without claiming F1/F2 closure.

## Phase 6: Polish and acceptance

**Purpose**: Verify F4 and inherited boundaries without weakening gates or
mixing coverage exports.

- [x] T021 Run focused compile/EUnit/route Common Test/docs/catalogue/README commands in `specs\004-structured-logging\quickstart.md`; resolve regressions before full verification.
- [x] T022 Run `rebar3 compile`, `rebar3 xref`, and `rebar3 dialyzer`; record exact outcomes and fix warnings/errors caused by F4.
- [x] T023 Start a fresh coverage marker, run full EUnit then full Common Test serially with coverage, and verify combined handwritten-core coverage >=80%; record exact test counts and percentage in `specs\004-structured-logging\quickstart.md`.
- [x] T024 Run strict ExDoc and all event-catalogue, README-status, docs/privacy/schema checks; update `docs\increments\F4.md`, `docs\project-plan.md`, and README F4 status only to reflect verified local implementation and remaining acceptance gates.

T023 verified 2026-11-07: fresh-marker full EUnit with coverage passed
124/124 in 3277.899 seconds; full Common Test with coverage passed 120/120;
combined handwritten-core coverage passed at 89.28% (1049/1175 executable
lines), and `rebar3 cover --min_coverage=80` passed. A prior coverage run had
three cancellations when a nested dependency-tool process exceeded its
60-second deadline. Isolated tooling tests later passed; no timeout was
increased and no unrelated tooling behavior was changed.

## Dependencies and execution

T001-T002 establish the baseline. T003-T004 are failing contracts before T005-
T007. T008-T009 are failing route tests before T010-T012; T005 provides the
event contract required by T010. T013-T014 precede T015-T017. T018 precedes
the generated catalogue T019. T020 follows implementation and schema
migration. T021-T024 run after functional and documentation changes; full
EUnit, CT and coverage must remain serial.

User stories are executed in priority order because all share the logger
envelope and event registry. There are no independent parallel source edits
to the shared logger/registry. T003 and T008 can be drafted independently
before implementation but test/build runs remain sequential. T020 can be
split across documentation files only if no two edits touch the same file.

## Implementation strategy

1. Establish failing schema/sensitivity/route-transition tests.
2. Implement the authoritative event contract, safe normalizer, formatter,
   route transition tracking and runtime filter in dependency order.
3. Migrate all event consumers atomically, regenerate the catalogue, and
   update documentation.
4. Run focused checks, static checks, then a fresh serialized full test and
   coverage sequence.

**MVP**: US1 (single deduplicated route-outage event with correct peer context).
The full increment is not complete until US2 privacy/schema and US3
catalogue/retention documentation, then acceptance tasks, also pass.
