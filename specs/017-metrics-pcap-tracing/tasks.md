# Tasks: Metrics, Packet Capture, and Tracing

**Input**: Design documents in `specs/017-metrics-pcap-tracing/`

**Prerequisites**: `plan.md`, `spec.md`, `research.md`, `data-model.md`, `contracts/`, and `quickstart.md`

**Tests**: Tests are required by the F17 acceptance scenarios and the project constitution. Write the focused tests before their implementations and verify they fail for the missing behavior.

**Organization**: Tasks are grouped by user story. Shared configuration, dependency, and event foundations precede all stories.

## Phase 1: Setup

**Purpose**: Pin dependencies and register the observability test suites without overlapping test source directories.

- [X] T001 Pin `opentelemetry_api` 1.5.0, `opentelemetry` 1.7.0, `opentelemetry_exporter` 1.10.0, `telemetry_metrics` 1.2.0, and `telemetry_metrics_prometheus_core` 1.2.1 in `rebar.config`, `config/tooling.lock`, `management/mix.exs`, and `management/mix.lock`; order OTel release applications before `opendsc` and add `test/observability` individually to EUnit `extra_src_dirs` and Common Test `ct_opts` in `rebar.config`.

---

## Phase 2: Foundational

**Purpose**: Establish validated F17 settings and payload-free event/trace metadata before story implementation.

- [X] T002 [P] Add configuration-schema tests in `test/config/opendsc_config_schema_tests.erl` for capture quota absence/invalidity, the 1..604800000 ms retention range and 86400000 ms default, protected storage-directory validation, and protected OTLP settings.
- [X] T003 [P] Add allowlist tests in `test/logging/opendsc_events_tests.erl` for capture-started, capture-stopped, capture-deleted, and canonical trace/span ID fields; assert payloads, AVP values, raw Session-Id, and arbitrary paths are rejected.
- [X] T004 Implement the F17 settings in `src/config/opendsc_config_schema.erl`, `src/opendsc_config.erl`, and `config/sys.config`: require a finite positive `capture_storage_quota_bytes` with no default, default `capture_retention_ms` to 86400000 and cap it at 604800000, validate the protected absolute capture directory, and load OTLP endpoint/secret references through the configuration authority.
- [X] T005 Define the three bounded capture lifecycle events and trace/span metadata in `src/logging/opendsc_log_events.erl`, then regenerate and verify `docs/operations/log-events.md` with `scripts/gen_catalogues.escript`.

**Checkpoint**: Shared F17 settings and event fields are validated; user-story work can begin.

---

## Phase 3: User Story 1 - Scrape Safe Service Metrics (Priority: P1) 🎯 MVP

**Goal**: Expose authenticated Prometheus metrics with configuration-bounded labels and explicit errors when required snapshots are unavailable.

**Independent Test**: Exercise configured and unknown peer/application/command traffic, scrape `GET /v1/metrics` with and without viewer credentials, and verify counts, latency, state, alarms, configuration version, unknown-value aggregation, and removal of retired label values.

### Tests for User Story 1

- [X] T006 [P] [US1] Add EUnit tests in `test/observability/opendsc_metrics_tests.erl` for fixed `unknown` mapping, configured label allowlists, result-code classes `2xxx`/`3xxx`/`4xxx`/`5xxx`/`unknown`, retired-series suppression, and the absence of subscriber, Session-Id, host, or payload values in labels.
- [X] T007 [P] [US1] Add ExUnit tests in `management/test/metrics_test.exs` for viewer-authenticated HTTPS access, denied anonymous/non-viewer access, Prometheus text content type and exposition, and explicit errors when configuration, peer, or alarm snapshots fail.

### Implementation for User Story 1

- [X] T008 [US1] Emit normalized request, answer, and monotonic answer-latency telemetry from `src/diameter/opendsc_diameter_cb.erl`, `src/opendsc.erl`, and `src/diameter/opendsc_backend_dispatch.erl`; derive tags only from configured peer IDs, configured application aliases, dictionary command names, and fixed result classes, mapping all unknown dimensions to `unknown`.
- [X] T009 [US1] Implement the fixed metric inventory, telemetry handlers, snapshot gauges, and config-commit retirement projection in `management/lib/opendsc_management/observability/metrics.ex` and `management/lib/opendsc_management/application.ex`; render peer state, active alarms by severity, and configuration version without using the version as a label.
- [X] T010 [US1] Register the fixed `getMetrics` viewer operation and implement `GET /v1/metrics` in `management/lib/opendsc_management/operations.ex`, `management/lib/opendsc_management/router.ex`, and `management/lib/opendsc_management/resources/metrics.ex`; return `text/plain; version=0.0.4; charset=utf-8` and propagate required snapshot failures instead of fabricating zero metrics.

**Checkpoint**: The authenticated scrape satisfies the independent test without creating series from network-supplied values.

---

## Phase 4: User Story 2 - Capture a Privacy-Protected Diameter Exchange (Priority: P1)

**Goal**: Start and stop one bounded, authorized peer capture at a time; write only redacted, quota-bounded pcapng files that Wireshark decodes natively.

**Independent Test**: Use synthetic TCP and SCTP peers to capture Authentication-Information and subscriber/profile/location markers; verify same-length zeroed authentication bytes, default masking, audited administrator-only unmasked subscriber capture, native Diameter dissection, quota and expiry behavior, restart cleanup, restrictive permissions, and visible failures.

### Tests for User Story 2

- [X] T011 [P] [US2] Add redaction tests in `test/observability/opendsc_capture_redactor_tests.erl` for recursive grouped AVPs, same-length zeroing of authentication material in both modes, default masking of subscriber/profile/UE-network/location data, preservation rules for unmasked subscriber IDs, and fail-closed handling of unknown, malformed, or unclassifiable AVPs.
- [X] T012 [P] [US2] Add pcapng encoding tests in `test/observability/opendsc_capture_pcapng_tests.erl` for pcapng block lengths, synthetic RFC 5737 addresses and ports 40000/3868, TCP framing, and SCTP PPID 46/stream-zero/unordered DATA with valid CRC32c.
- [X] T013 [P] [US2] Add synthetic-peer lifecycle scenarios in `test/observability/opendsc_capture_SUITE.erl` for callback handoff, one-active-capture races, expiry, quota exhaustion, stop/restart cleanup, storage/deletion failures, and unchanged live Diameter outcomes; require Wireshark/tshark decode checks for TCP and SCTP captures.
- [X] T014 [P] [US2] Add management-provider tests in `management/test/capture_resources_test.exs` for operator/admin authorization, authoritative owner and masking state, audit failure before unmasked start, finite-duration validation, conflict while active, and explicit unavailability without valid quota.

### Implementation for User Story 2

- [X] T015 [P] [US2] Implement recursive, dictionary-aware redaction and sanitized re-encoding in `src/capture/opendsc_capture_redactor.erl`; never pass unknown or failed-to-classify messages to the writer, and keep authentication AVPs zeroed at the original encoded length in every mode.
- [X] T016 [P] [US2] Implement synthetic IPv4 TCP/SCTP pcapng records in `src/capture/opendsc_capture_pcapng.erl`, including bounded packet comments and valid SCTP CRC32c, with no real endpoint addresses or packet-derived comments.
- [X] T017 [US2] Implement the documented capture lifecycle, protected files/sidecars, single-active-capture guard, exact prospective-byte quota accounting, finite expiry, retention cleanup, restart failure cleanup, and visible error states in `src/capture/opendsc_capture.erl`; do not delete unexpired artifacts to free quota.
- [X] T018 [US2] Hand transient Diameter callback binaries to the redaction/writer path and expose documented start/stop APIs in `src/diameter/opendsc_diameter_cb.erl` and `src/opendsc.erl`; add the capture service as the final supervisor child after Diameter/audit in `src/opendsc_sup.erl` and register it in `src/opendsc.app.src`, ensuring its failure cannot restart Diameter processing.
- [X] T019 [US2] Replace the unavailable capture stubs with provider-backed start/stop operations in `management/lib/opendsc_management/core.ex` and `management/lib/opendsc_management/resources/captures.ex`; use authenticated F15 identity and audit state, never request-supplied owner or path values.

**Checkpoint**: A successful capture is sanitized before persistence, natively decodable, within quota, time-limited, and governed by the existing audited management boundary.

---

## Phase 5: User Story 3 - Follow a Request Across Processing Stages (Priority: P2)

**Goal**: Emit one always-sampled, privacy-safe trace per request across applicable edge, routing, relay, proxy, and backend stages, and correlate related structured logs.

**Independent Test**: Send synthetic relay and backend requests and verify stage coverage, explicit context propagation, matching trace/span IDs in related logs, Session-Id hash only, no IMSI or payload, and unchanged Diameter behavior when the collector is unavailable.

### Tests for User Story 3

- [X] T020 [P] [US3] Add synthetic-peer trace integration tests in `test/observability/opendsc_tracing_SUITE.erl` for relay/backend stage spans, one trace per request, context propagation across workers, trace/log correlation, absence of IMSI/raw Session-Id/payload, and exporter-failure isolation from answers and routing. Existing routing and backend suites provide the synthetic-peer fixtures.
- [X] T021 [P] [US3] Add ExUnit tests in `management/test/tracing_test.exs` for safe trace/span logger metadata, bounded exporter diagnostics, and internal process-label inspection without exposing labels as metric dimensions.

### Implementation for User Story 3

- [X] T022 [US3] Implement documented OpenTelemetry root/child spans, explicit context attach/detach across request workers, the SHA-256 Session-Id attribute, fixed bounded attributes, always-on sampling, and bounded asynchronous OTLP/HTTP export in `src/observability/opendsc_trace.erl`, `src/diameter/opendsc_diameter_cb.erl`, `src/routing/opendsc_routing.erl`, `src/diameter/opendsc_backend_dispatch.erl`, `src/opendsc_app.erl`, and `config/sys.config`; disable automatic instrumentation that could add payload or endpoint values.
- [X] T023 [US3] Add current `trace_id`/`span_id` to allowlisted structured-log metadata and assign fixed-role or configured-ID process labels in `src/logging/opendsc_log.erl`, `src/peer/opendsc_registry.erl`, `src/opendsc_config.erl`, and `src/diameter/opendsc_backend_dispatch.erl`; use `Process.get_label/1` only in the internal helper `management/lib/opendsc_management/observability/process_labels.ex`, never for metric labels.

**Checkpoint**: Traces and associated logs are correlated across tested stages without exposing subscriber identifiers or affecting protocol behavior.

---

## Phase 6: Polish & Cross-Cutting Concerns

**Purpose**: Complete public contracts, operational/security documentation, release records, and full acceptance validation.

- [X] T024 [P] Update `docs/api/management.openapi.json` and `management/test/openapi_test.exs` for the plaintext metrics scrape and successful capture start/stop schemas, documenting the existing authentication, role, audit, duration, and conflict behavior.
- [X] T025 [P] Document metrics access, capture storage/permissions/quota/retention, trace export, and privacy controls in `docs/operations/monitoring.md`, `docs/configuration.md`, `docs/security/threat-model.md`, and `docs/development/architecture.md`; add the F17 design record in `docs/adr/0017-f17-observability.md`.
- [X] T026 Update `README.md`, `CHANGELOG.md`, `docs/increments/F17.md`, and `specs/017-metrics-pcap-tracing/quickstart.md` with the implemented F17 status, exact focused test selectors, setup requirements, and operator-facing behavior.
- [ ] T027 Run the F17 quickstart and the ordered acceptance sequence in `docs/development/testing.md` under the pinned OTP/Elixir toolchain; verify formatting, compilation, xref, Dialyzer, EUnit and Common Test in one `REBAR_BASE_DIR`, coverage gates, Mix tests/coverage, generated catalogues, OpenAPI/docs checks, and dependency checks, recording any unavailable required tool as a validation failure.

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: T001 has no prerequisites.
- **Foundational (Phase 2)**: T002 and T003 follow T001 and are independent; T004 follows T002, and T005 follows T003. All foundational tasks block user-story implementation.
- **User Stories (Phases 3–5)**: Each story begins after the foundation. Tests within a story precede their implementation.
- **Polish (Phase 6)**: T024–T026 follow implementation of the stories they document; T027 follows every implementation and documentation task.

### User Story Dependencies

- **US1 (P1)**: Starts after the foundation; it has no dependency on another story.
- **US2 (P1)**: Redaction, pcapng, and management-provider tests and modules can proceed independently of US1. Callback/supervisor integration T018 follows T008 because both extend the shared Diameter callback/public API files.
- **US3 (P2)**: Tests can start after the foundation. Span integration T022 follows T008 and T018 because it extends the same request callback/public processing path; log/process correlation T023 follows T022.

### Direct Task Dependencies

- T004 depends on T002; T005 depends on T003.
- T008 follows T006. T009 follows T006 and T008. T010 follows T007 and T009.
- T015 follows T011; T016 follows T012; T017 follows T015 and T016. T018 follows T008, T013, and T017. T019 follows T014 and T018.
- T022 follows T008, T018, and T020. T023 follows T021 and T022.
- T024 follows T010 and T019. T025 follows T005, T019, and T023. T026 follows T024 and T025. T027 follows T026.

### Within Each User Story

- Add and run failing tests before implementing behavior.
- Keep core capture decoding/redaction separate from pcapng framing and lifecycle/quota ownership.
- Integrate capture into callbacks and supervision only after its redactor and writer are available.
- Keep metrics normalization in the core event path and scrape rendering in the Elixir management layer.
- Propagate trace context explicitly; do not rely on automatic instrumentation or packet-derived metadata.

### Parallel Opportunities

- T002 and T003 can run in parallel; T004 and T005 can run in parallel after their respective tests.
- T006 and T007 can run in parallel. US2 test tasks T011–T014 target separate test files and can be authored in parallel after setup/foundation.
- T015 and T016 can run in parallel after their tests; T017 integrates them.
- T020 and T021 can run in parallel. T024 and T025 can run in parallel after feature implementation.
- US1 metrics work, US2 redaction/format work, and US3 test authoring can be developed concurrently where tasks do not share files; shared callback changes remain ordered as stated above.

---

## Parallel Example: User Story 2

```text
After Phase 2, author T011, T012, T013, and T014 concurrently; they use separate test files.
After those tests fail as expected, implement T015 and T016 concurrently; integrate both in T017.
Run T018 after T008, T015, T016, and T017; then implement the provider in T019.
```

## Implementation Strategy

### MVP First (User Story 1 Only)

1. Complete setup and foundational tasks.
2. Complete US1 telemetry, bounded metrics, authenticated scrape, and focused tests.
3. Validate US1 independently, including unknown-value aggregation and retired-series suppression.
4. Treat US1 as the first deployable F17 increment; do not claim capture or tracing is delivered until their stories and acceptance gates pass.

### Incremental Delivery

1. Complete setup and foundation.
2. Deliver US1 metrics and validate its independent scrape contract.
3. Deliver US2 protected captures and validate TCP/SCTP decoding, redaction, quota, lifecycle, and authorization.
4. Deliver US3 traces and validate privacy, correlation, context propagation, and exporter-failure isolation.
5. Complete documentation, generated artifacts, and the full repository acceptance sequence.

## Notes

- `[P]` marks tasks that use distinct files and have no dependency on incomplete tasks.
- `[US1]`, `[US2]`, and `[US3]` map to the corresponding specification stories.
- Every implementation task names the source or test path it changes; generated documentation is updated from its source definitions rather than edited as a substitute.
- Protocol acceptance uses project-owned synthetic/loopback peers. Native packet decoding is required evidence, not an optional interoperability claim.

## Phase 7: Convergence

- [X] T028 CRITICAL: Replace the implicit `public` fallback in `src/capture/opendsc_capture_redactor.erl` with reviewed, dictionary-aware explicit sensitivity classifications; fail closed for known but unclassified AVPs and test sensitive markers and unknown classifications in both capture modes per Constitution XVI and FR-007 (contradicts).
- [X] T029 CRITICAL: Validate capture-directory ownership against the actual service identity rather than the current directory owner in `src/capture/opendsc_capture.erl`; exercise the packaged systemd layout with a root-owned working directory and service-owned capture directory, plus unauthorized ownership cases, per FR-006 and plan: capture lifecycle and quota (partial). The layout is exercised in-process with `/` as the working directory; this is not a packaged systemd-node acceptance run.
- [X] T030 Correct synthetic TCP sequence accounting in `src/capture/opendsc_capture_pcapng.erl` and the capture writer, maintaining independent byte-based sequence positions per direction; add a multi-message request/answer capture test that verifies every record is natively dissected by tshark per FR-006 and US2/AC1 (contradicts).
- [X] T031 Schedule retention cleanup at the actual configured deadlines and preserve retryable metadata when deleting a capture file fails in `src/capture/opendsc_capture.erl`; test short retention, automatic deletion, partial deletion failure and subsequent recovery per FR-009, FR-010 and SC-005 (contradicts).
- [X] T032 Restore production capture configuration and perform incomplete-artifact cleanup after supervised capture-process restart without restarting Diameter; exercise the real supervisor path and explicit failure reporting per FR-010 and plan: restart cleanup (partial).
- [X] T033 Resolve capture peer eligibility and transport from the active committed configuration, including warm peer additions, removals and changes; test that stale peers cannot be captured and newly configured peers can per FR-006 and CFG-002 (contradicts).
- [ ] T034 Include active configured command identities in the version-consistent metrics snapshot and enforce command retirement during scrape or reporter cleanup; test retired commands while their peer and application remain active per FR-003 and SC-012 (partial). The current implementation requires `dict/0`, but the existing bootstrap contract accepts dictionaries without it; preserve that contract or explicitly resolve the incompatibility before closing this task.
- [X] T035 Isolate tracer-provider stalls and failures from Diameter processing in `src/observability/opendsc_trace.erl` without blocking request callbacks or executing them twice; test provider unavailability and timeout while asserting unchanged request outcomes per FR-014 and plan: tracing failure isolation (contradicts).
- [X] T036 Emit bounded request, answer-class and latency telemetry for the unrouted rejection path in `src/diameter/opendsc_diameter_cb.erl`; verify unsupported-application and mandatory-error responses are counted exactly once without changing their protocol outcomes per FR-002 and SC-001 (partial).
- [ ] T037 Complete T027 after the convergence fixes: run and record the full ordered pinned F17 acceptance sequence, fresh combined coverage, strict documentation and both dependency inventory/audit profiles in a clean source context with the reviewed native baseline; record unavailable tools or failed audits as blockers per T027 and plan: implementation gates (partial).
