# Tasks: F1 - Peer Connectivity

**Input**: [plan](plan.md), [specification](spec.md), [research](research.md),
[data model](data-model.md), [contracts](contracts/interfaces.md),
[quickstart](quickstart.md), [refined F1](../../docs/increments/F1.md) and
[constitution](../../.specify/memory/constitution.md).

**Status**: Implementation/local acceptance complete; T051 completed on
2026-11-09 on Linux with OTP 29.1.2.
Current progress: **63 completed, 0 skipped, 0 pending tasks**. Recorded full validation: **41 EUnit,
99 Common Test, 91% combined coverage**, static checks and rebuilt packaged wire/file
smoke. Compatibility, delayed/reordered terminal cleanup, crash/restart and multi-peer
public/direct shutdown deadline/envelope gates pass in both IP families.
T051 shell lifecycle/configuration checks and plain-release start/stop/restart passed
on Linux with OTP 29.1.2. The tests used a temporary copy of `config/sys.config`
that changed only the F5 history path because `/var/lib/opendsc` is unavailable on
the test host; production deployment acceptance remains open. The
[2026-11-06 supplied capture](quickstart.md#user-supplied-interactive-handshake-2026-11-06)
now verifies the Windows interactive inbound loopback CER/CEA handshake with
DIAMETER_SUCCESS (2001). See [measured validation and remaining gates](quickstart.md#local-implementation-evidence).
All locally executable A1-A21/G1-G3 scopes pass.

**Tests**: Required by specification SC-008 and constitution XI. Write each unit or
integration test before its corresponding implementation; demonstrate the expected
failure, then make it pass. Use OTP peers and controlled raw TCP peers on loopback.
Both IP families are required, not silently skipped. Fuzzing/CI/full documentation
backfill remain F2; independent interoperability F7; alarms F5.

**Organization**: Setup, shared foundation, five story phases in specification
priority order, then cross-cutting validation. Foundational admission primitives are
shared with US1/US2; never activate an unguarded listener.

## Format: `[ID] [P?] [Story] Description`

- `[P]` means independent files after the explicitly listed prerequisites; it does
  not override dependencies or authorize concurrent edits to shared files.
- `[US1]` through `[US5]` map to the five specification stories.
- Paths in task descriptions are repository-relative Windows paths; Markdown links
  are relative to this document. Root single-application layout uses `src`, `test`,
  `config` and `docs`, not an umbrella or Elixir application.

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: Buildable, pinned single-app skeleton without live Diameter transports.

- [X] T001 Configure the single-app build, warnings-as-errors, local xref/Dialyzer, EUnit/CT coverage aggregation and plain relx release in `rebar.config`; preserve existing ExDoc options and justified generated-dictionary exclusions, add no handwritten exclusions or new application dictionary, and pin/check OTP 29.1.2 for build/release.
- [X] T002 [P] Create application metadata in `src\opendsc.app.src` with OTP diameter/kernel/stdlib/sasl/os_mon dependencies and `opendsc_app` callback; retain no Elixir/backend dependency and no experimental runtime features.
- [X] T003 [P] Create credential-free loopback examples in `config\sys.config`, `config\vm.args` and `config\diameter.json` using the documented bootstrap names/defaults and `{ "peers": [...] }` shape without schema version; configure shell/release startup without adding systemd or a management interface.

**Checkpoint**: T001 precedes T002/T003; compile the skeleton before foundation work.

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: Test and implement the shared configuration/logging/transport boundary.
Foundation must validate G1/G2 and the socket-observation subset of G3 before US1.
US3 must validate timer/lifecycle G3 before its checkpoint; US4 must validate
disconnect/shutdown G3 before its checkpoint. All subsets are required for release.
Use test-owned service setup in the compatibility suite; production lifecycle wiring
is US1. No private OTP dictionaries, private FSM tracing or replacement timer/FSM.

### Tests first, then shared implementation

- [X] T004 [P] Create reusable OTP/raw loopback peer controls in `test\opendsc_test_peer.erl` for immediate CER/CEA, arbitrary claimed identities/Host-IP-Address, DWR silence/answers, DPR/DPA identifiers/causes, application requests and socket failures; parameterize IPv4/IPv6 and clean up only owned sockets/processes using bounded waits.
- [X] T005 [P] Create an OTP logger capture handler in `test\opendsc_capture_handler.erl` that collects formatted JSON for assertions, supports deterministic observation waits and restores prior handler configuration after tests without exposing packet payload.
- [X] T006 [P] Write complete bootstrap/peer-file unit tests in `test\opendsc_config_tests.erl` for all data-model types/defaults, ordered retained-valid-entry indexes, DiameterIdentity comparison, literal-IP normalization, unknown fields, inbound restrictions, duplicates, missing/invalid entries, malformed JSON/missing or non-array peers, missing file and non-missing read errors; verify explicit diagnostics/counts and top-level extra-field policy before implementing configuration.
- [X] T007 [P] Write formatter/event unit tests in `test\opendsc_log_tests.erl` for every F1 event field/level, escaped network strings, explicit nulls, claimed/configured provenance and safe runtime/SASL/os_mon classifications; ensure synthetic packet/configuration secrets never appear in output.
- [X] T008 Implement the complete startup parser/file policy in `src\opendsc_config.erl` using OTP JSON: "required DiameterIdentity `origin_host`, `origin_realm`", literal `listen_address`, "required path `diameter_file`", "`listen_port` integer 1–65535, default 3868", "`vendor_id` unsigned 32-bit default 10415", "positive integer milliseconds `tc_ms=30000`, `capx_timeout_ms=5000`, `dpa_timeout_ms=2000`" and "`tw_ms=30000`, integer at least 6000"; peer "`id`: non-empty string unique among retained entries", "`origin_host`: DiameterIdentity unique across directions", "`origin_realm`: DiameterIdentity", "`direction`: inbound/outbound", "`address`: one parsed IPv4/IPv6 literal", "Outbound requires integer `port` 1–65535, optional `local_address` of the same IP family", "Inbound forbids both fields. Unknown peer fields are invalid", "first valid occurrence wins" and "Shared IPs are permitted"; compare identities case-insensitively retaining original spelling and IPs as tuples; fail bootstrap/malformed JSON/missing or non-array peers/non-missing read errors, warn/start empty only for missing file, skip invalid entries with indexed reason/unknown field/counts, ignore top-level extras without schema version, and return structured diagnostics for T009/T017 to publish without a logger dependency.
- [X] T009 Implement shared event construction in `src\opendsc_log.erl` and JSON formatting in `src\opendsc_json_formatter.erl` with OTP logger/json:encode; enforce "nulls for unavailable data", stable F1 event names/levels, full known context and escaped identities, safe allowlisted runtime reports and explicit endpoint/association error classifications; never dump arbitrary reports, sockets or raw bytes.
- [X] T010 Write registry unit tests in `test\opendsc_registry_tests.erl` and foundational boundary tests in `test\opendsc_compat_SUITE.erl` for FIRST module-option delegation/all nine exports, either endpoint/owner arrival order, immediate/concurrent accepts/connects/failures, strict observed-source admission, atomic duplicate discard, failed-exchange cleanup, unchanged messages/ack false and successful-versus-failed DPR send observation.
- [X] T011 Implement the serialized supervised ETS association/reservation core in `src\opendsc_registry.erl`: "configured peer id or null", "type connect/accept, role initiator/responder", "local/remote IP and port", monotonic times and capabilities provenance; key attempts separately from listener ref, merge provisional TCP-PID observations, monitor immediately, enforce "Same owner is idempotent; a different live owner gets duplicate_connection/discard", release only on physical termination, and never call service APIs inside registry calls.
- [X] T012 Implement the nine delegates in `src\opendsc_socket.erl`: gen_tcp listen/2, accept/1, connect/3, send/2, close/1 and inet setopts/2, sockname/1, peername/1, getstat/1; preserve returned sockets/results, controlling process and standard TCP messages, synchronously record actual endpoints before acquisition returns, and close/log/fail on endpoint observation errors rather than accepting claimed addresses.
- [X] T013 Implement `src\opendsc_transport.erl` start/3 and the admission callback boundary in `src\opendsc_diameter_cb.erl`: pre-register caller FSM/ref/type, attach returned TCP PID before returning, inject FIRST `{module,opendsc_socket}`, preserve TCP options with sender=false/no accept prefilter, and use self()-associated registry validation with ok/3010/discard and explicit fail-closed association errors; require restrict_connections=false and complete identity/source match before atomic reserve.
- [X] T014 Implement unchanged send/recv/ack observation at the transport boundary in `src\opendsc_transport.erl` and sanitized disconnect records in `src\opendsc_registry.erl`: decode only base metadata, retain Hop-by-Hop/End-to-End/cause/send time, "Never store Session-Id or other application AVPs", emit dpr_sent only on successful send/ack once, and return no action for ack false without duplicating receive/send actions.
- [X] T015 Run the foundational compatibility cases in `test\opendsc_compat_SUITE.erl` and units in `test\opendsc_registry_tests.erl`, `test\opendsc_config_tests.erl` and `test\opendsc_log_tests.erl` on OTP 29.1.2; record exact invocation/results in `specs\001-peer-connectivity\quickstart.md`, fix failures in T008-T014, and stop dependent implementation if ordering/ownership/transport contracts fail rather than weakening admission.

**Checkpoint**: Shared configuration/logging and tested G1/G2/socket-observation
portion of G3 are usable. Timer-role/terminal-reason/shutdown G3 tests are added
test-first in US3/US4 and remain mandatory for their respective checkpoints.

## Phase 3: User Story 1 - Connect to Configured Peers (Priority: P1)

**Goal**: Real authorized inbound/outbound relay connectivity, never forwarding.

**Independent Test**: Run A1/A3/A4/A16 in `opendsc_peer_SUITE` over both families;
inspect CER/CEA and actual sockets, then verify connecting/up or mismatch/no-up logs.
The A16 retry portion completes with US3. Foundational policy always guards admission.

### Tests first

- [X] T016 [US1] Write A1/A3/A4/A16 connection cases in `test\opendsc_peer_SUITE.erl` for one listener, outbound with/without bind, inbound success and host-only/realm-only outbound CEA mismatch; assert both IP families, source/local-address equality, every required/absent capability and no up on mismatch.

### Implementation

- [X] T017 [US1] Implement service startup in `src\opendsc_service.erl`: load immutable validated config from T008 and publish its diagnostics once through T009, fail startup on fatal configuration errors and preserve skip/missing exceptions, subscribe before transport creation, start one listener and only outbound connectors, map connect_timer/watchdog_timer/capx_timeout/dpa_timeout from config, wire decorator/callbacks/restrict_connections=false, and clean up partial service/transports on explicit startup error without empty-success fallback.
- [X] T018 [US1] Configure bundled base/relay dictionaries and capabilities in `src\opendsc_service.erl`: only Relay Auth-Application-Id 0xFFFFFFFF, configured Origin-Host/Realm/Vendor-Id, Supported-Vendor-Id 10415 and Product-Name OpenDSC; omit firmware/state and service Host-IP-Address so each TCP transport supplies its actual local address; wire direct `{answer_message,3002}` initially, never a relay/backend path.
- [X] T019 [US1] Implement `rest_for_one` registry-before-service supervision in `src\opendsc_sup.erl` and startup in `src\opendsc_app.erl`; make registry loss restart the service so live admissions cannot survive lost ownership, and test-owned startup/shutdown must not introduce circular registry/service calls.
- [X] T020 [US1] Implement the documented idempotent `opendsc:start/0` API in `src\opendsc.erl` and connection state/event joins in `src\opendsc_service.erl` and `src\opendsc_registry.erl`; preserve configured versus CER/CEA provenance, emit connecting/up only at actual attempt/admission transitions and explicit outbound mismatch rejection without falsely marking up.
- [X] T021 [US1] Run focused A1/A3/A4/A16 wire/content assertions in `test\opendsc_peer_SUITE.erl`; validate default and overridden Vendor-Id, independent listener/outbound families, bind-derived Host-IP-Address and complete JSON peer context, and update connection/start examples in `specs\001-peer-connectivity\quickstart.md` with verified outcomes only.

**Checkpoint**: Authorized connection demo works with the complete baseline admission
guard and direct error-answer boundary. Do not call this a completed F1 release.

## Phase 4: User Story 2 - Reject Unauthorized and Duplicate Connections (Priority: P1)

**Goal**: Deterministic rejection of every unauthorized or duplicate inbound connection.

**Independent Test**: A5-A8/A17: observe 3010 for source/identity/direction failures;
duplicates receive no CEA and never displace the original, including concurrent arrivals.

### Tests first

- [X] T022 [P] [US2] Extend registry units in `test\opendsc_registry_tests.erl` with shared addresses, reordered entries, fields split across different peers, case-insensitive DiameterIdentity comparison, idempotent same-owner reserve, live suspect ownership and stale/queued monitor generations.
- [X] T023 [P] [US2] Write A5/A6/A7/A8/A17 cases in `test\opendsc_peer_SUITE.erl` for forged Host-IP-Address, unknown actual source, separate host/realm mismatch, complete outbound match, shared-IP order invariance and simultaneous duplicates; assert response/close/reason/provenance and continuing original usability without down/up.

### Implementation

- [X] T024 [US2] Complete admission indexing/classification in `src\opendsc_registry.erl`: full inbound match first, otherwise complete outbound match wrong_direction, otherwise any configured address identity_mismatch, otherwise unknown_address; never combine fields across entries, trust claimed Host-IP-Address or release live suspect ownership.
- [X] T025 [US2] Complete rejection mapping/logging in `src\opendsc_diameter_cb.erl` and `src\opendsc_registry.erl` with 3010 for unauthorized peers and discard/no CEA for duplicate_connection; include actual observed endpoints, claimed identity and known configured context without invented peer ids.
- [X] T026 [US2] Extend `test\opendsc_compat_SUITE.erl` to stress simultaneous reservations, failed capabilities exchange after reserve, physical owner/socket death and registry/service restart; fix cleanup in `src\opendsc_registry.erl` so old monitors never erase new ownership and OTP restrictions never preempt duplicate policy with 4003.
- [X] T027 [US2] Run A5-A8/A17 and G1/G2 concurrency regressions in `test\opendsc_peer_SUITE.erl`, `test\opendsc_compat_SUITE.erl` and `test\opendsc_registry_tests.erl`; require all matrix attempts rejected and zero displaced originals, and document verified rejection behaviour in `specs\001-peer-connectivity\quickstart.md`.

**Checkpoint**: US1+US2 form the smallest safe connectivity/admission MVP.

## Phase 5: User Story 3 - Detect Failure and Restore Connectivity (Priority: P1)

**Goal**: Observe actual failures, standard watchdog/retry behaviour and remote DPR.

**Independent Test**: A2/A9/A10/A11, A16 retry and A20 healthy-watchdog portion;
check actual attempts and timer bounds, not delayed event-publication timestamps.

### Tests first

- [X] T028 [P] [US3] Write lifecycle/retry observation units in `test\opendsc_registry_tests.erl` for "timer kind tc/tw, timing kind exact/bounded, delay_min_ms/delay_max_ms", attempt/generation, monotonic anchors, reordered state/terminal messages, one schedule per generation and bounded sanitized tombstone eviction.
- [X] T029 [P] [US3] Write A2/A9/A10/A11/A16-retry/A20-healthy CT cases in `test\opendsc_peer_SUITE.erl`: unreachable/repeated failure, withheld CER/CEA, silent/healthy established peers, abrupt socket closure and DPR causes 0/1/2 in both directions; measure configured capx anchors, Tc/rapid-restart guard and independently jittered Tw with explicit scheduler tolerance and unchanged recovery counters.

### Implementation

- [X] T030 [US3] Join subscription/socket/owner observations in `src\opendsc_service.erl` and `src\opendsc_registry.erl` for actual connect_failed/capx_timeout/up/down/watchdog transitions with reasons/endpoints/uptime; retain physical connection ownership through suspect and distinguish watchdog down from physical closure.
- [X] T031 [US3] Implement truthful reconnect_scheduled observations in `src\opendsc_registry.erl`: "Initial/terminated watchdog retry uses Tc; surviving watchdog DOWN recovery uses Tw", exact known Tc uses equal bounds, unknown subsecond guard uses bounds, Tw uses delay_min_ms=tw_ms-2000/delay_max_ms=tw_ms+2000, and "event publication delay is not the start of the OTP timer"; retain standard OTP scheduling, no second scheduler or random-delay introspection.
- [X] T032 [US3] Complete received DPR/DPA/terminal correlation in `src\opendsc_transport.erl` and `src\opendsc_registry.erl`: retain received cause, preserve OTP DPA/closure, join outstanding outgoing DPR with matching identifiers before dpa_timeout classification, and distinguish incoming-DPR close grace; finalize bounded tombstones/provisional cleanup so endpoint context survives late closed/down events without raw packet retention.
- [X] T033 [US3] Extend `test\opendsc_compat_SUITE.erl` with pinned capx anchors, inbound fresh reaccept versus outbound DOWN/REOPEN, received-DPR watchdog termination/Tc restart and send/terminal event-order races; require measured retry bounds without private timer hooks before declaring G3 lifecycle behaviour verified.
- [X] T034 [US3] Run A2/A9/A10/A11/A16/A20-healthy and G3 lifecycle cases in `test\opendsc_peer_SUITE.erl` and `test\opendsc_compat_SUITE.erl`; verify healthy peers never spuriously reconnect and retry log bounds match actual attempts, then record timer anchors/tolerance and results in `specs\001-peer-connectivity\quickstart.md`.

## Phase 6: User Story 4 - Stop Safely and Refuse Application Traffic (Priority: P2)

**Goal**: Concurrent bounded graceful stop and privacy-safe correlated 3002 answers.

**Independent Test**: A12/A13/A20-stop: multiple responding/silent peers, open suspect
peer and pending connection/retry; verify DPR cause 2, overlapping DPA waits, no new
admission/attempt, and E-bit/correlated 3002 with no forwarding or payload logs.

### Tests first

- [X] T035 [US4] Write stop and request cases in `test\opendsc_peer_SUITE.erl`: multiple silent/responding peers, still-Open suspect connection, pending CER/CEA/retry, repeated start/stop and independent deadlines from successful DPR send; test default timeout and dpa_timeout_ms=6000 through public stop and direct supervisor teardown, verifying no conventional 5000ms call/child timeout preempts waits or final events and overall duration follows the shared shutdown budget rather than peer-count multiplication; application requests carry synthetic sensitive AVPs and must receive E-bit 3002 with preserved RFC correlation but no sensitive values in any log.
- [X] T036 [US4] Extend `test\opendsc_compat_SUITE.erl` with outgoing versus incoming dpa_timeout terminal reason, nonmatching DPA identifiers, failed send/ack false, parallel service stop signaling and non-Open FSM closure; assert actual DPR transmission, not intent, and no false outgoing timeout for incoming close grace.

### Implementation

- [X] T037 [US4] Complete `handle_request/3` and rejection events in `src\opendsc_diameter_cb.erl`: return `{answer_message,3002}` directly, let OTP construct base AVPs/E-bit/correlation, and log only permitted peer/header/command/Application-Id/result/forwarding_disabled fields; add no application-value decoding, originating API or backend/relay fallback.
- [X] T038 [US4] Implement the explicit goaway disconnect callback in `src\opendsc_diameter_cb.erl` and idempotent stopping path in `src\opendsc_service.erl`; signal one OTP service shutdown, gate new admissions/attempts, close pending non-Open connections and use independent configured dpa_timeout for all Open FSMs including still-open suspect peers.
- [X] T039 [US4] Complete `opendsc:stop/0` in `src\opendsc.erl`, application prep_stop in `src\opendsc_app.erl`, service child shutdown budget in `src\opendsc_sup.erl` and bounded terminate teardown in `src\opendsc_service.erl`; implement the shared deadline/budget relationships in `specs\001-peer-connectivity\contracts\interfaces.md#shutdown-budget`, document finite signaling/join/outer allowances, ensure API/call/child timeouts cannot preempt configured DPA waits, keep registry alive until terminal events are joined/submitted to logger, preserve shared OTP dependencies, return/log explicit failures and make repeated/local stop suppress all subsequent retry schedules without renewing the deadline.
- [X] T040 [US4] Complete outgoing disconnect deadline/terminal logging in `src\opendsc_registry.erl`: "Only successful send/ack emits dpr_sent", matching DPA completes the exchange, and actual owner dpa_timeout with outstanding outgoing DPR emits timeout; do not log intent as send or restart after stop, and deduplicate callbacks/monitors.
- [X] T041 [US4] Run A12/A13/A20-stop and disconnect compatibility cases in `test\opendsc_peer_SUITE.erl` and `test\opendsc_compat_SUITE.erl`; measure overlapping versus accumulated waits with multiple silent peers, assert all forbidden synthetic AVPs absent from JSON and no forwarding/admission/retry, then update verified stop/request instructions in `specs\001-peer-connectivity\quickstart.md`.

## Phase 7: User Story 5 - Load Peer Configuration and Diagnose Problems (Priority: P2)

**Goal**: Complete startup error/partial-validation diagnostics, unchanged runtime configuration.

**Independent Test**: A14/A15/A18/A19/A21: preserve valid peers, correct skip/load
counts, listener with missing file, explicit whole-file/startup failures, no hot
reload, and escaped single-object JSON with truthful incomplete context.

### Tests first

- [X] T042 [P] [US5] Expand invalid-entry/whole-file tests in `test\opendsc_config_tests.erl`: missing/type-invalid fields, id/Origin-Host duplicates including case variants, first invalid versus first valid occurrence, direction, ports, literal IPv4/IPv6, local-family mismatch, unknown fields, malformed JSON/missing/non-array peers, missing file and other read errors; verify indexed reason/field/counts and top-level extra-field contract.
- [X] T043 [P] [US5] Write A14/A15/A18/A19/A21 end-to-end cases in `test\opendsc_peer_SUITE.erl` for real startup outcomes/valid-peer connectivity, zero-peer listener CER rejection, file edits without reload, JSON metacharacters and incomplete endpoint/identity context; require corresponding structured errors rather than empty success.

### Diagnostic integration and additional validation

- [X] T044 [US5] Validate the foundation parser's ordered retention against expanded cases in `test\opendsc_config_tests.erl` and `test\opendsc_peer_SUITE.erl`, including first-invalid/first-valid duplicates and case variants; confirm valid-peer connectivity, tuple IP comparison and original identity spelling from `src\opendsc_config.erl`, and fix only demonstrated regressions rather than introducing basic validation after US1.
- [X] T045 [US5] Validate end-to-end file diagnostics from T008/T017 in `test\opendsc_peer_SUITE.erl`: fatal errors prevent startup, missing file alone warns/starts empty, skipped entries have indexed reason/field and correct counts, events publish once and file edits cause no reload; fix demonstrated diagnostic integration gaps in `src\opendsc_config.erl` and `src\opendsc_service.erl` without deferring baseline file policy to this phase.
- [X] T046 [US5] Complete safe configuration/incomplete-peer logging in `src\opendsc_log.erl` and `src\opendsc_json_formatter.erl`; ensure A21 escaping, explicit unknowns and truthful identity provenance across config/admission/connect errors, and safe OTP runtime reports without raw invalid entry/secret/payload dumps.
- [X] T047 [US5] Run A14/A15/A18/A19/A21 in `test\opendsc_peer_SUITE.erl` plus config/log units in `test\opendsc_config_tests.erl` and `test\opendsc_log_tests.erl`; require all error cases/counts and unchanged running config, then update validated configuration examples in `specs\001-peer-connectivity\quickstart.md`.

## Phase 8: Polish & Cross-Cutting Concerns

**Purpose**: Complete F1 documentation and verify the delivered release, not broaden scope.

- [X] T048 [P] Update `README.md` with delivered F1 status/capabilities/exclusions, exact OTP requirement, start/stop API, shell/release quickstart, credential-free configuration example and documentation links; add public module/function Erlang documentation where exposed in `src\opendsc.erl`, `src\opendsc_transport.erl`, `src\opendsc_socket.erl` and `src\opendsc_diameter_cb.erl` without requiring F2 full rendered docs now.
- [X] T049 [P] Deliver `docs\configuration.md` with every bootstrap/peer type/default/unit, startup failure/skip/missing policy, identity/source admission, shutdown/timer anchors/jitter/guard, stable log context and the pinned non-public module-option compatibility limitation; explain no runtime reload, alarms or management state view.
- [X] T050 Run compilation with warnings-as-errors, xref, Dialyzer, EUnit/CT combined cover and `rebar3 cover --min_coverage=80` using `rebar.config`; verify all A1-A21 and G1-G3 across IPv4/IPv6, JSON/privacy assertions and error/timeout branches, fix uncovered relevant behaviour without weakening checks, and record measured commands/results in `specs\001-peer-connectivity\quickstart.md`.
- [X] T051 Build and exercise the shell and plain OTP release from `rebar.config`, `config\sys.config` and `config\vm.args`; verify OTP 29.1.2, SASL/os_mon, valid/missing/mixed-invalid/malformed peer files, socket cleanup and graceful stop; update release commands in `README.md` and `quickstart.md` from actual runs. Completed 2026-11-09 on Linux: targeted CT 5/5 passed, the shell harness passed lifecycle/configuration checks, and the plain release passed start, public stop/restart and shutdown. Tests used a temporary copy of `config\sys.config` with only the inaccessible F5 history path redirected to private storage; production deployment remains open.
- [X] T052 Reconcile delivered acceptance/log/config status in `docs\increments\F1.md`, `specs\001-peer-connectivity\spec.md`, `specs\001-peer-connectivity\plan.md` and `specs\001-peer-connectivity\tasks.md`; verify documentation file links/whitespace and exact tested outcomes, preserve future-feature exclusions and leave tasks unchecked unless their implementation and validation actually passed.

## Dependencies & Execution Order

### Phase dependencies

```text
Setup T001 -> {T002, T003}
  -> Foundation T004-T015 (G1/G2 and socket-observation gate)
  -> US1 T016-T021
  -> US2 T022-T027 (safe MVP checkpoint with US1)
  -> US3 T028-T034 (timer/lifecycle G3)
  -> US4 T035-T041 (disconnect/shutdown G3)
  -> US5 T042-T047
  -> Polish T048-T052
```

Recommended execution is sequential phases above because service/registry/callback
and CT files recur. Logical story prerequisites are US1 after foundation; US2 and
US3 after US1; US4 after US1 and US3 (terminal/retry joins); US5 after US1. US2 is
not a code prerequisite of US3, but its validation is required for the safe MVP.
No story can bypass foundation or activate an unguarded listener.
US5 edge-case tests need US1 startup, but US1 uses foundation's complete documented
configuration parser; there is no late dependency on an unfinished parser.

### Task-level prerequisites

- T004/T005 require Setup, not each other; T006/T007 are independent test files
  after Setup (capture-based runs need T005).
- T008 requires T006 and returns diagnostics without calling the logger; T009
  requires T007 and implements diagnostic publication. Run both test files before
  T010. T017 combines the already complete parser and logger for startup.
- T010 requires T004/T005 and T008/T009; write failing compatibility/registry tests.
  T011 -> T012 -> T013 -> T014 -> T015 are sequential after T010.
- Every story's tests precede implementation. T017-T020 follow T016 in order;
  T021 requires all US1 implementation.
- T022/T023 require US1; both precede T024 -> T025 -> T026 -> T027.
- T028/T029 require US1 (and recommended US2 checkpoint); both precede
  T030 -> T031 -> T032 -> T033 -> T034.
- T035/T036 follow US3 and are sequential edits to the integration boundary;
  both precede T037 -> T038 -> T039 -> T040 -> T041.
- T042/T043 require US1 (recommended after US4); both precede
  T044 -> T045 -> T046 -> T047.
- T048/T049 can run together after all stories. T050 follows all stories and docs;
  T051 follows T050; T052 follows completion or an explicitly recorded waiver of T051.
- Any task extending a compatibility suite writes its new cases first and confirms
  failure before correcting implementation. Run focused selectors first, full
  combined acceptance/coverage only at T050.

### Parallel opportunities

Marked tasks: T002/T003, T004/T005, T006/T007, T022/T023, T028/T029,
T042/T043 and T048/T049. Unmarked tasks may not be assumed parallel:
shared service/registry/transport/CT files and event-order dependencies are deliberate.
Never run socket-owning suites concurrently against the same listener/config/logger.

## Parallel Examples per User Story

- **US1**: No independent production-file pair after tests; T017-T020 share service
  startup/admission wiring. Reuse parallel foundation fixtures T004/T005; run US1
  wire cases only after the service is assembled. Do not invent a `[P]` opportunity.
- **US2**: After US1, run T022 registry units preparation and T023 CT case preparation
  together; they edit different test files. Serialize policy implementation afterward.
- **US3**: After US1, run T028 registry timing units preparation and T029 CT failure/
  watchdog cases preparation together. Run real timer suites serially with isolated peers.
- **US4**: No marked pair: T035/T036 define successive integration/compatibility cases,
  and T037-T040 share callback/service/registry state. Serialize to preserve stop ordering.
- **US5**: After US1, run T042 parser units preparation and T043 startup CT preparation
  together; serialize parser/event integration afterward.

## Acceptance Traceability

| Scenarios / contract | Task coverage |
|----------------------|---------------|
| A1/A3/A4 relay connectivity/content/bind | T016-T021 |
| A2 unreachable/repeated retries | T028-T031, T033-T034 |
| A5-A8/A17 source/identity/direction/duplicate/shared-IP | T010-T015, T022-T027 |
| A9 capabilities deadlines, both directions | T029-T030, T033-T034 |
| A10 silent-peer watchdog/recovery | T028-T034 |
| A11 remote DPR, every cause/direction | T029, T032-T034 |
| A12 stop / independent DPA waits | T035-T036, T038-T041 |
| A13 protocol 3002 / no forwarding / privacy | T018, T035, T037, T041 |
| A14/A15/A18/A19 configuration/errors/no reload | T006/T008, T042-T047 |
| A16 outbound identity mismatch/retry | T016, T020-T021, T029, T034 |
| A20 healthy watchdog/pending stop/retry | T029/T034, T035-T041 |
| A21 JSON escaping/incomplete context | T007/T009, T043, T046-T047 |
| G1 endpoint ordering/nine delegates | T010-T015, T026-T027 |
| G2 atomic ownership/duplicate/restart | T010-T015, T022-T027 |
| G3 successful send/terminal/timer/correlation | T010/T014-T015, T028-T034, T036-T041 |
| Public lifecycle/supervision/dependency safety | T019-T020, T035, T038-T041 |
| README/config reference/release/local 80% gate | T048-T052 |

## Implementation Strategy

### Safe MVP first

1. Complete Setup and the foundational source-boundary compatibility gate.
2. Implement US1 with complete baseline admission and direct 3002, then US2
   rejection/concurrency coverage before the safe connectivity/admission demo.
3. Validate that both authorized directions work and no unauthorized/duplicate
   connection is admitted. This MVP is not a finished F1 release: lifecycle,
   graceful stop and remaining configuration acceptance are still required.

### Incremental delivery

Add US3, US4 and US5 with focused test-first checkpoints, then complete release,
documentation, all A1-A21/G1-G3 and measured combined core coverage >=80%.
No code generation or test execution occurs during this task-generation command.
Do not merge/tag/claim completion merely because the task list exists.

### Summary

Original 52 tasks: Setup 3, Foundation 12, US1 6, US2 6, US3 7, US4 7, US5 6, Polish 5.
Phases 9 and 10 add six convergence tasks, for 58; Phase 11 adds T059 for the
2026-11-23 Application-Id alias clarification, for 59 completed tasks.
14 tasks have `[P]` markers in seven independent pairs. All story tasks have
their `[USn]` label; every task has a sequential ID, checkbox and exact file paths.

## Phase 9: Convergence

Assessment on 2026-11-01 found the following remaining work in the current implementation and acceptance tests. Existing completion markers are preserved; T051's explicit user-authorized skip remains in effect and is not reopened.

- [X] T053 **CRITICAL** Preserve synchronously observed outbound endpoints when merging provisional TCP records with configured owner context in `src\opendsc_registry.erl`: configuration defaults, nulls and wildcard bind addresses must never overwrite an acquired socket's actual local/remote addresses and ports. Add failing-then-passing regressions in `test\opendsc_registry_tests.erl` for endpoint-first and attachment-first ordering, IPv4/IPv6, absent and explicit/wildcard local binds; verify complete actual endpoint context in emitted peer events and retain configured-versus-observed provenance. The assessment's endpoint-first probe observed local 127.0.0.2:45000 but attachment replaced its local address with null; the 12-combination regression now passes. Update directly related measured evidence after validation per Constitution VIII, FR-019, SC-006, plan: G1 endpoint association, T010/T011/T021 (contradicts).
- [X] T054 Complete silent-watchdog acceptance in `test\opendsc_peer_SUITE.erl` and the relevant pinned cases in `test\opendsc_compat_SUITE.erl`: exercise established inbound and outbound peers over IPv4/IPv6, measure actual first DWR, suspect transition, down transition and physical closure against each applicable Tw +/-2000ms interval with explicit scheduler/observation tolerance, assert required ordered state/context events, and verify silent outbound failure uses standard surviving-watchdog recovery without replacing OTP timers or counters. Replace the assessment's aggregate upper-limit/suspect-only test with per-interval assertions and actual silent outbound recovery. Record exact anchors, tolerances and results in `specs\001-peer-connectivity\quickstart.md` and `docs\increments\F1.md` per FR-012, US3/AC4, SC-004/SC-005, T029/T034 (partial).
- [X] T055 Complete the production shutdown matrix in `test\opendsc_peer_SUITE.erl` with simultaneously established inbound and outbound peers, including two silent peers and one matching-DPA responder, using default dpa_timeout_ms=2000 and configured 6000 through both public `opendsc:stop/0` and direct supervisor teardown over IPv4/IPv6. Assert actual cause-2 DPR on every connection, overlapping sends/waits, independent DPR-relative timeout bounds, matching-DPA socket closure, required terminal logs, the shared total budget, preserved Diameter/SASL/os_mon and no post-stop admission/up/retry. Reuse the existing deadline helpers and correct `specs\001-peer-connectivity\quickstart.md`/`docs\increments\F1.md` evidence to describe the actual fixtures/results: all eight family/API/deadline combinations now use one outbound silent peer, one inbound silent peer and one inbound responder. Fix only demonstrated production failures per FR-014, US4/AC1-AC2, SC-005, T035/T039/T041/T052 (partial).
- [X] T056 Add the missing public lifecycle API instructions to `README.md`: executable `opendsc:start().` and `opendsc:stop().` examples in the interactive shell, idempotent behavior, explicit error outcomes, bounded concurrent graceful shutdown and preservation of shared OTP dependencies, with a link to `docs\configuration.md` for configuration/deadline details. Preserve the documented T051 waiver as it stood at the time; the waiver was reopened and T051 completed on 2026-11-09 per FR-020, T048/T052 (partial).

Validation on 2026-11-01: 40 EUnit tests, 99 Common Test cases (77 production,
22 pinned compatibility), 91% combined core coverage, warnings-as-errors, xref,
Dialyzer and release assembly pass. The rebuilt bundled runtime separately passes
IPv4/IPv6 actual outbound peer-up endpoint/CEA provenance, real inbound/outbound
CER/CEA, cause-2 DPR/matching DPA, socket closure and shared dependency preservation
(`CONVERGENCE_PACKAGED_ENDPOINTS_STOP_OK`). At that point T051 remained skipped.

## Phase 10: Convergence

Assessment on 2026-11-01 verified the Phase 9 corrections and identified the two remaining contracts below. Existing task markers and T051's explicit user-authorized waiver are preserved.

- [X] T057 **CRITICAL** Close the application-request rejection callback bypass in `src\opendsc_service.erl` and `src\opendsc_diameter_cb.erl`: the relay application's default OTP request-error policy currently answers an application request with its P bit cleared using 3001 before `handle_request/3`, so it neither receives the required 3002 nor emits `diameter.request.rejected`. A real wire probe with command 316/Application-Id 16777251 returned 3002 for flags 0xC0 and 3001 for flags 0x80, with only one rejection event. Add failing-then-passing IPv4/IPv6 regressions in `test\opendsc_peer_SUITE.erl` covering this automatic-error path and the existing successful callback path; verify E-bit/correlation, exactly one payload-free rejection event per request and no forwarding. Use documented OTP request-error callback controls rather than replacing its codec or traffic machinery; explicitly reconcile non-proxiable/invalid-request handling with RFC 6733 and the feature's universal application-rejection contract, preserving mandatory base-protocol validation. Update directly related standards and measured-behavior documentation in `specs\001-peer-connectivity\research.md`, `specs\001-peer-connectivity\quickstart.md` and `docs\increments\F1.md` without claiming untested request classes per Constitution IV/II/I/XVI, FR-015/FR-019, SC-003/SC-006, US4/AC3, plan: direct 3002 request boundary, T018/T035/T037/T041 (contradicts).
- [X] T058 Complete the capabilities-timeout event contract in `src\opendsc_registry.erl` and `src\opendsc_log.erl`: emit and allowlist the required connection direction for `diameter.peer.capx_timeout` instead of omitting it or relying solely on role. The real inbound timeout probe produced role=responder and deadline_ms=200 but no direction; `capx_timeout/3` currently discards the CER/CEA direction and `event/2` has no direction field. Define the inbound/outbound representation consistently with the configured-peer contract, retaining explicit unknowns where genuinely unavailable and all known local/remote endpoint/identity context. Add unit assertions in `test\opendsc_log_tests.erl` and timeout-generation regressions in `test\opendsc_registry_tests.erl`, then assert direction, deadline, level and full known context for real inbound and outbound timeout events over IPv4/IPv6 in `test\opendsc_peer_SUITE.erl`. Update directly related event documentation and measured evidence in `docs\configuration.md`, `docs\increments\F1.md` and `specs\001-peer-connectivity\quickstart.md` per FR-007/FR-019 (Log Events: capx_timeout direction/deadline), SC-006, US3/AC2-AC3, T007/T009/T029/T030/T034 (partial).

Phase 10 validation on 2026-11-02: 41 EUnit tests, 99 Common Test cases, 91%
combined core coverage, warnings-as-errors, xref, Dialyzer and release assembly pass.
The final configuration-direction assertion also passes in a focused 11-test unit run.
The rebuilt bundled runtime passes both IP families' valid P-set/P-cleared 3002,
mandatory 3008/5011 errors, exactly one appropriate header-only event per request,
inbound/outbound 200ms timeout direction/context, cause-2 DPR/DPA/closure and shared
dependency preservation (`PHASE10_PACKAGED_REQUEST_TIMEOUT_STOP_OK`).
The user confirmed valid-request 3002 with mandatory protocol errors preserved;
the specification and related contracts record this boundary. T051 remained skipped
at the time of this 2026-11-02 validation; it was completed on 2026-11-09.

## Phase 11: Convergence

- [X] T059 Normalize F1 peer `advertised_applications` in `src/config/opendsc_config_schema.erl`: accept case-insensitive `cx`, `sh`, `s6a`/`s6d`, and `s13` aliases, decimal strings, and legacy numeric IDs; normalize before duplicate/proxy validation, reject unknown/out-of-range or field-inappropriate values, and keep Relay distinct from application-specific lists. Add regression coverage in `test/config/opendsc_advertised_applications_tests.erl` and align schema documentation in `src/diameter/opendsc_service.erl` and `docs/configuration.md` per FR-022. Focused configuration EUnit passes 70/70, including alias and numeric normalization.

Pre-Phase-12 snapshot (superseded by T060/T061 below): `escript scripts/check_otp.escript`, formatting and
compilation pass. F1 peer plus compatibility Common Test reports 103 passed,
2 failed and 1 skipped; both failures are `management_peer_views` variants
returning `audit_unavailable` while directly provisioning an administrator.
`rebar3 xref` fails because ignored `generated/sh_r19/opendsc_sh_r19.erl`
calls missing `ts29229_cx:avp_header/1`; the full docs suite also encounters
untracked SLG/SLH generated modules absent from its source inventory. The
targeted alias EUnit passes 5/5.

## Phase 12: Convergence

- [X] T060 Restore the SC-008/T050 Common Test gate: seed the F15 peer-view test administrator in the test configuration and perform mutations through audited `opendsc_config:command/2`; run the management-view cases from `opendsc_f15_management_SUITE` rather than the F1 suite. The F1 peer suite passes 81 tests with one Windows-only skip; the F15 suite passes 2/2 (partial).
- [X] T061 Resolve the SC-008/T001/T050 xref failure: generate the inherited `ts29229_cx` dictionary into the existing `generated/cx_r19` source directory and remove the duplicate test-fixture source directory/hook. Pinned compile and `rebar3 xref` pass without new xref exclusions (partial).
- [X] T062 Keep the F15 peer-view acceptance cases out of the F1 suite and render registered negotiated Application-Ids as lowercase aliases (`s6a` canonical for S6a/S6d); preserve unknown IDs numerically. The F15 suite verifies Relay, Cx, Sh, S6a, S13 and an unknown ID in both IP families (unrequested).

## Phase 13: Convergence

- [X] T063 Reconcile current F1 completion summaries per T052/SC-008: update the task and quickstart progress counts to reflect all 63 completed tasks, and distinguish retained Phase 11 validation results from the resolved Phase 12 follow-up so current status is unambiguous (partial).
