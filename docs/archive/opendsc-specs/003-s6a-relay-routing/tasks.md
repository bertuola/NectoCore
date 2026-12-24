# Tasks: F3 S6a/S6d relay routing

**Input:** Approved spec, plan, research, data model and contracts in this directory.
**Approval:** User: "Approve and proceed with F3 implementation", 2026-11-06.
**Policy:** Tests first; preserve unrelated changes; no commit/push/PR.
F2 sequencing permits isolated work only. User-approved 2026-11-06 decoupling
tracks unfinished complete F2 inventory/provenance/audit work as an external
limitation, not a F3 feature-acceptance prerequisite; F2 gates remain unchanged.

## Phase 1: Setup

- [X] T001 Record approval, current baseline and consistency analysis in `specs\003-s6a-relay-routing\quickstart.md`; preserve F1/F2 gates.
- [X] T002 Pin telemetry 1.4.2 and declare crypto in `rebar.config.script`, `config\tooling.lock`, `rebar.lock`, `src\opendsc.app.src`; reconcile actual dependencies without weakening inventories.

## Phase 2: Foundational contracts

- [X] T003 Write failing route decoder and envelope/privacy tests in `test\opendsc_routing_tests.erl` and `test\opendsc_config_tests.erl`, including first-valid canonical duplicates and exact retained-peer references.
- [X] T004 Implement one-read operational decoding in `src\opendsc_config.erl` and thread immutable routes through `src\opendsc_app.erl`, `src\opendsc_sup.erl`, `src\opendsc_service.erl`; preserve peer-only wrappers and missing/error policies.
- [X] T005 Implement pure minimum-envelope validation and route decisions in `src\opendsc_routing.erl`, preserving nominal types, case-insensitive identities and all opaque AVPs.

## Phase 3: US1 - Exchange messages through realm routes (P1)

**Independent test:** AS-01 through AS-04; live MME/SGSN/HSS forwarding.

- [X] T006 [US1] Create reviewed minimal test-only TS29.272 V19.6.0 dictionary and provenance in `test\fixtures\s6a\opendsc_s6a.dia` and `test\fixtures\s6a\README.md`; generate only under test profile.
- [X] T007 [US1] Write failing loopback forwarding/concurrency/duplicate assertions in `test\opendsc_routing_SUITE.erl` and test peer support in `test\opendsc_s6a_peer.erl`.
- [X] T008 [US1] Add admitted association lookup in `src\opendsc_registry.erl` and callbacks/extras in `src\opendsc_diameter_cb.erl`; implement the user-approved public-call adapter amendment in plan.md, preserving OTP transaction/encoding/timer ownership and no alternate retransmission.
- [X] T009 [US1] Prove S6a/S6d ULR/AIR and opaque other application/command, T flag, unknown/grouped AVPs, error answers and colliding incoming hop ids in `test\opendsc_routing_SUITE.erl`.

## Phase 4: US2 - Safe routing failures (P1)

**Independent test:** AS-05 through AS-08; no forbidden peer sees traffic.

- [X] T010 [US2] Write rejection/loop/disconnect/timeout/malformed-envelope tests in `test\opendsc_routing_SUITE.erl` and `test\opendsc_routing_tests.erl`.
- [X] T011 [US2] Preserve generated-error Session-Id/ordered Proxy-Info and Failed-AVP, own-loop precedence, predictive exclusion and 5000ms timeout behavior in `src\opendsc_diameter_cb.erl`.
- [X] T012 [US2] Extend safe event definitions/allowlist/formatter in `src\opendsc_log_events.erl`, `src\opendsc_log.erl`, `src\opendsc_json_formatter.erl`; add Session-Id SHA-256, exact-once rejections and bounded telemetry in callbacks.
- [X] T013 [US2] Assert privacy/event/telemetry contracts and at least 1000 bounded generated routing/config/envelope trials in `test\opendsc_routing_tests.erl` and `test\opendsc_routing_SUITE.erl`.

## Phase 5: US3 - Startup routes and compatibility (P2)

**Independent test:** AS-09 through AS-12; retained F1 connectivity and restart policy.

- [X] T014 [US3] Complete invalid/missing/duplicate/reference/restart route tests and diagnostics in `test\opendsc_config_tests.erl` and `test\opendsc_routing_SUITE.erl`.
- [X] T015 [US3] Update exact schema/config-reader documentation contracts and intentional valid-request result changes in `test\opendsc_peer_SUITE.erl`, `test\opendsc_compat_SUITE.erl`, `test\opendsc_docs_SUITE.erl` and relevant fixtures without changing unrelated F1 assertions.
- [X] T016 [US3] Run targeted routing/config/log/event/catalogue and peer/compatibility checks serially; record results in `specs\003-s6a-relay-routing\quickstart.md`.

## Phase 6: Documentation and acceptance

- [X] T017 Update `docs\configuration.md`, architecture/development guides, threat model, troubleshooting, README/roadmap status and CHANGELOG; add `docs\adr\0007-realm-relay-routing.md` and register actual ExDoc extra/inventory.
- [X] T018 Regenerate `docs\operations\log-events.md` and run schema/catalogue/README/documentation checks via existing scripts; record exact failures rather than bypassing them in `specs\003-s6a-relay-routing\quickstart.md`.
- [X] T019 Pass compile/xref/Dialyzer, full EUnit and full CT, fresh serial combined handwritten-core coverage >=80%, and F3 dependency declaration/pin/native-lock/startup reconciliation; fix and verify the remaining native-lock fixture failure. Record unfinished complete F2 inventory/provenance/audit work as an external inherited limitation, not a F3 acceptance blocker, in `specs\003-s6a-relay-routing\quickstart.md`; preserve all F2 fail-closed tooling/CI gates and release/Linux/hosted boundaries.
- [X] T020 Record implementation evidence and remaining Linux deployment/hosted/F2 acceptance gaps in `specs\003-s6a-relay-routing\quickstart.md`; do not claim formal closure without evidence.

## Dependencies and execution

T001 precedes work. T003 precedes T004/T005. T002 and T004/T005 precede
relay callbacks. T006/T007 precede T008/T009. T010 precedes T011;
T012 precedes T013. US2 shares callback files with US1 and runs sequentially.
US3 depends on foundational configuration and verifies all delivered stories.
T017/T018 follow behavior, then T019/T020. No overlapping heavy suites.

Parallel opportunities: documentation research and standalone test-fixture
preparation can be independent, but no shared-file editing or full-suite
parallelism is allowed. MVP is US1 with required protocol/privacy failure
guards, not forwarding that omits loops/errors. Each checkbox requires
actual implementation and verification, not merely a matching draft.
