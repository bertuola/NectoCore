# Feature Specification: F7 Interoperability Lab

**Branch**: `main` | **Created**: 2026-11-10 | **Status**: Proposal

**Input**: Make local synthetic and loopback-peer regression tests the required acceptance basis for Diameter behavior. F7 organizes the existing F1, F3 and F6 verification and harness governance checks. Independent-stack runs and their records are optional external interoperability evidence only; they are not required in local acceptance or CI, and synthetic results must never be represented as proof of independent interoperability.

## User Scenarios & Testing

### User Story 1 - Run local synthetic verification (Priority: P1)

The project owner or developer runs the focused local EUnit, Common Test,
synthetic-peer and governance suites to verify delivered F1–F6 behavior.
Results identify the tests and outcomes; no external Diameter stack is needed.

**Why this priority**: Reproducible local regression tests are the required
acceptance evidence for this project.

**Local verification**: Run the documented focused tests and confirm that
the required local scenarios and governance contracts pass.

**Acceptance Scenarios**:

1. **Given** the pinned local toolchain, **When** the focused test commands
   run, **Then** synthetic/loopback peers exercise the selected F1–F6 paths.
2. **Given** a test result, **When** it is recorded, **Then** the test or
   scenario, outcome, and any local evidence reference are identifiable.

### User Story 2 - Run synthetic verification in CI (Priority: P1)

The project runs the local synthetic/loopback and governance suites in ordinary
CI so protocol regressions are detected without external services or lab
credentials.

**Why this priority**: Local CI checks provide repeatable, available regression
coverage for each change.

**Local verification**: Run the repository's focused synthetic checks in CI
and verify the required local scenarios and outcomes.

**Acceptance Scenarios**:

1. **Given** an ordinary CI run, **When** the focused tests execute, **Then**
   they cover the selected F1, F3 and F6 paths, including ULR/ULA, AIR/AIA,
   unknown-peer rejection, and F6 failover retransmission with the T flag.
2. **Given** a CI failure, **When** the run is inspected, **Then** the
   failing test and its diagnostic output are associated with that run.

### User Story 3 - Preserve optional external reports (Priority: P2)

External interoperability runs, when available, may be recorded using a
consistent report template without becoming a feature acceptance prerequisite.

**Why this priority**: Optional reports preserve useful external observations
without conflating them with local synthetic acceptance.

**Local verification**: Add a sample optional external result using the
template and verify its external source and status are clearly labeled.

**Acceptance Scenarios**:

1. **Given** an optional external run, **When** its result is recorded,
   **Then** the report labels it as external evidence and does not replace
   local acceptance results or earlier records.

### Edge Cases

- A local test reveals a defect or deviation in F1–F6: fix it in the original
  feature's scope, then rerun the affected local tests.
- An external peer advertises capabilities or applications OpenDSC does not support:
  record in the report as observed behavior; this is a defect only if an F1–F6
  requirement is violated.
- An independent implementation is unavailable: local acceptance is
  unaffected; record no independent-interoperability result.
- A capture contains real identifiers or other sensitive values: keep it in
  an access-controlled local or CI artifact and do not commit it.
- External interoperability is attempted: use the optional, isolated profile
  and preserve its privacy and authorization safeguards.
- SCTP multihoming is requested: use the optional profile; absent external
  path-failover evidence remains not verified, not a pass.
- Real hostnames, IPs or realms appear in captured evidence: they MUST NOT be
  committed; the report uses placeholders.

## Clarifications

### Session 2026-11-16

- Q: Must acceptance require independently implemented Diameter stacks? ->
  A: No. Local synthetic/loopback tests are the required acceptance basis;
  external results are optional or historical and must not be inferred from
  synthetic tests.
- Q: Should external peers run in CI? -> A: No. Ordinary CI runs local
  synthetic tests only; any external workflow remains opt-in and non-gating.

### Session 2026-11-10

- Historical decision, superseded 2026-11-16: the full local pass and CI
  subset were originally planned around external peers. Current acceptance
  uses local synthetic/loopback tests; external runs are optional evidence.
- Q: Placement? -> A: The external MME, external HSS, and OpenDSC are reachable across their configured IP addresses.
- Q: Transport? -> A: TCP first, then single-homed SCTP (F8) with the same cases. TLS/DTLS and SCTP multihoming stay deferred. (Supersedes the earlier TCP-only decision.)
- Q: Addressing plan? -> A: OpenDSC listens on one address (originally one port 3868, TCP and SCTP); the external MME and HSS connect from separate addresses with client port 2001 for both transports. Inbound peers cannot configure a remote port, so admission is by source address and the client port is only a capture/verification expectation. The shared listener port is superseded by the dedicated-port decision below.
- Q: Connection direction? -> A: The external MME and HSS connect to OpenDSC; OpenDSC listens.
- Q: Addressing? -> A: The MME and HSS use separate IP addresses and are configured as distinct peers.
- Q: Capture point? -> A: Capture traffic at the OpenDSC host.
- Q: Executor and reviewer? -> A: Stefano Bertuola for both.

### Session 2026-11-14

- Historical decision, superseded 2026-11-16: commercial MME/HSS peers
  and an external CI subset were planned, but are not acceptance requirements.
- Historical decision, superseded 2026-11-16: Makefile orchestration and
  per-feature external reports remain optional tooling; ordinary CI runs
  local synthetic tests.
- Q: How should F7 accommodate F10's exclusive inbound listener assignments? -> A: Use one OpenDSC address with a separate listener port for the MME and for each HSS endpoint. Configure each commercial peer to connect to its assigned port; preserve TCP and single-homed SCTP passes.

### Session 2026-11-15

- Historical decision, superseded 2026-11-16: independently implemented
  simulators were accepted as substitutes for commercial peers. The current
  policy removes the independent-stack requirement entirely.
- Q: Should SCTP multihoming be available as an option? -> A: Yes, include
  independent MME/HSS interoperability with primary-path failure and recovery,
  not just association establishment or synthetic F8 tests. Keep it separate
  from required TCP/single-homed runs. This supersedes the exclusion above.

## Test Setup

- **Peers under test**: project-owned synthetic and loopback peers already
  used by EUnit and Common Test; they are the required local acceptance peers.
- **Topology**: local test MME/client -> OpenDSC -> local synthetic HSS/server
  where an application relay scenario requires both endpoints.
- **Deployment**: tests run with the pinned local Erlang/OTP and rebar3
  toolchain and require no vendor binaries, licenses, external addresses or
  dedicated runner.
- **Transport**: each feature's local tests cover its supported transports.
  External single-homed or multihomed runs remain optional and separate.
- **Capture**: local packet evidence is not required where tests assert the
  wire behavior directly. Any optional capture must follow the privacy rules.
- **Execution**: focused local tests and governance checks run in ordinary CI.
  The external Makefile profile is opt-in and non-gating.
- **Capture contents**: capture files retain transport and Diameter common
  headers only, not AVP payloads. Result-Code and other AVP assertions are
  recorded in sanitized test results. This prevents subscriber and
  authentication data from being captured in clear.

## Acceptance Scenarios

Each case in the runbook MUST state prerequisites, steps, expected on-wire
result, expected OpenDSC log/alarm/routing behavior, and a pass/fail field.

1. **AS-01 (F1 peer connectivity):** Local synthetic peers verify the
   selected capabilities, admission, watchdog and disconnect cases. An
   unknown source is rejected with DIAMETER_UNKNOWN_PEER (3010) and is never
   admitted.
2. **AS-02 (F2 governance/CI):** The repository's CI and governance
   requirements still pass with F7's documents, scripts and inventory entries
   in place.
3. **AS-03 (F3 S6a relay):** A local synthetic MME sends ULR and AIR; each is
   relayed to a local synthetic HSS, and ULA/AIA returns with matching
   identifiers and required AVPs preserved. F7 does not extend F3's supported
   message set.
4. **AS-04 (F4 structured logging):** Connection, relay and error events
   appear in the structured log per the F4 event catalogue, without prohibited
   sensitive content.
5. **AS-05 (F5 alarm management):** An alarm is raised and cleared as defined
   by F5 when a synthetic peer becomes unavailable and recovers.
6. **AS-06 (F6 routing model):** Destination-Realm and Destination-Host
   precedence selects the expected peer. When failover is exercised, the
   alternate synthetic peer receives the retransmission with the T flag set
   as required; routing logs and test observations agree.
7. **AS-07 (mapped cases):** For each of F1–F6, the runbook contains several
   cases mapped to the acceptance scenarios in that feature's `spec.md`. F7
   reuses those scenarios and does not invent new behavior.
8. **AS-08 (end-to-end S6a):** A local synthetic flow exercises F1–F6: peers connect,
   ULR/ULA and AIR/AIA relay, a peer drops, the alarm is raised and logged,
   the peer recovers, the alarm clears, and relay resumes.
9. **AS-09 (pass rule):** A local case passes only when the synthetic peer
   assertions and OpenDSC behavior match the expected protocol, logging,
   alarms and routing decisions. The required unknown-peer and failover/
   T-flag negative-path cases are not optional. This does not establish
   independent interoperability.

## Functional Requirements

### Report and runbook

- **FR-001:** Optional external-interoperability records MAY be stored at
  `docs/interop/<feature>.md`, including `docs/interop/F7.md`. Such records
  MUST identify their external source and scenario outcomes, and MUST be
  labeled optional/historical; they do not establish or replace local
  acceptance.
- **FR-002:** When an external run is recorded, the report MUST record the implementation and version/build of
  each external peer, the
  Diameter identities (Origin-Host/Origin-Realm) of the MME and HSS, the
  IP/port plan, the capabilities and supported applications advertised in
  CER/CEA, any Diameter timers (Tc, Tw), the OpenDSC version and commit, and
  for each scenario its outcome and packet-capture evidence reference.
- **FR-003:** All hostnames, IPs and realms in committed documents MUST be
  placeholders (for example `mme.example.net`, `192.0.2.x`). Real values MUST
  live only in a local, gitignored file.
- **FR-004:** An optional external report MAY include a sign-off block. It
  MUST NOT imply that the result is required for feature acceptance.
- **FR-005:** Optional reports MUST record single-homed SCTP results separately from
  TCP. Optional SCTP multihoming/path failover MUST be reported separately;
  it remains not verified without genuine evidence. TLS/DTLS remain deferred.
  Baseline SCTP repeats transport-visible connection, relay and recovery cases.
- **FR-006:** F7 MAY retain a repeatable optional external runbook so a pass can be redone
  when the independent peer implementation changes. It MUST contain the
  per-feature cases (AS-07), end-to-end scenario (AS-08), and the single
  documented Makefile command that starts the supported local lab run.
- **FR-007:** F7 MAY retain a reusable report template and runbook section
  structure so future features can append independent-implementation results
  in a consistent format.
- **FR-008:** The constitution's required acceptance basis is local
  synthetic/loopback testing. Future features MAY use the template for
  optional external interoperability results.

### Helper scripts

- **FR-009:** Optional tooling MAY provide Makefile orchestration for external MME and
  HSS peers running on the development host or an isolated lab, and
  for capturing traffic, preparing OpenDSC and peer configuration, and
  collecting logs. The orchestration MUST be started by one documented
  command.
- **FR-010:** The runbook MUST describe Linux execution. Windows deployment,
  manual runbook steps and helper scripts are not required.
- **FR-011:** Scripts MUST NOT write real network identifiers into tracked
  files, and local real-value files MUST be gitignored.

### Evidence

- **FR-012:** Packet captures MUST NOT be committed. The report references
  them as attached local or CI run artifacts in each result record; log
  excerpts included in the report MUST be redacted to placeholders. Captures
  containing real identifiers MUST remain access-controlled and uncommitted.

### Defects

- **FR-013:** A defect or deviation found in F1–F6 blocks F7. It MUST be fixed
  within the original feature's scope, after which F7 re-verifies the
  affected cases (and the end-to-end scenario).
- **FR-014:** F7 adds no OpenDSC product code except such defect fixes.

### Documentation inventory

- **FR-015:** `docs/interop/README.md` (currently a placeholder with
  `completing_increment => F7`, `visibility => public`) MUST become a real
  page linking to the report, runbook and template, and its inventory state
  MUST change from `placeholder`.
- **FR-016:** The report, runbook and template MUST be registered as separate
  entries in the documentation inventory
  (`test/fixtures/documentation-inventory.config`), with
  `introduced_release => undefined` until a release is cut. The fixture and
  any tests that read it MUST be updated to match.
- **FR-017:** The README and CHANGELOG MUST describe F7's delivered content
  where the repository's documentation rules require it.
- **FR-018:** Ordinary CI MUST run the focused local synthetic/loopback and
  governance tests for the required F1, F3 and F6 scenarios.
- **FR-019:** CI MUST NOT require an external Diameter stack, vendor license,
  dedicated interop runner, or lab credentials. Any external workflow MUST
  remain opt-in and non-gating.
- **FR-020:** Local test results and diagnostics MUST be retained through
  ordinary CI output; no external-peer capture artifact is required.
- **FR-021:** Capture files MUST contain transport and Diameter common headers
  only and MUST omit AVP payloads. Result-Code and AVP-level outcomes MUST be
  recorded separately in sanitized result data.
- **FR-022:** Provide an opt-in local independent MME/HSS SCTP multihoming
  profile with two isolated networks and two addresses for OpenDSC, the MME,
  primary HSS and alternate HSS. Verify successful ULR/ULA and AIR/AIA on
  primary, secondary and recovered primary paths for each association.
  Require peer-up address observations, ordered primary path-down/path-up,
  stable SCTP verification tags and ports, correlated exchanges and T clear
  (RFC 4960 section 6.4; RFC 6733 sections 2.1.1 and 5.5.4). Reconnection or
  Diameter peer retry is not path failover. Use bounded operator hooks and
  always attempt owned-resource cleanup after startup is attempted. Schema
  validate endpoint observations before persistence and require independent
  capture verification, zero-drop session seals and hash-bound log collection.
  Supplementary results MUST NOT satisfy baseline F7 or CI acceptance.

### Configuration, observability and privacy

Optional external tooling may use lab-only configuration for independent
MME and primary/alternate HSS endpoints and identities, OpenDSC endpoint,
transport, isolated network and capture interface, vendor lifecycle and
scenario hook paths, license references, and bounded timeouts. Actual values
and credentials remain in ignored operator-owned configuration or CI secrets;
no new OpenDSC product configuration authority is introduced.

F7 introduces no product log events or alarm definitions. The lab verifies
the existing F1/F4 peer, relay and error events and the F5 peer-unavailable
alarm's defined raise and clear conditions, severity and recovery behavior
against their catalogues. Each mapped runbook case records its applicable
event and alarm assertions. If a product defect fix introduces changes, its
owning feature documents and tests them.

Required local acceptance uses synthetic test traffic and the repository's
privacy checks. Optional external runs retain private access, no secrets or
real network identities in published records, and header-only capture before
persistence. The harness rejects unsafe configuration and unverifiable
capture.

## Non-Goals

1. No requirement for independent stacks, commercial peers, or external
   interoperability execution in acceptance or CI.
2. No OpenDSC product-code changes in F7, except defects fixed under their
   original feature's scope.
3. No external MME/HSS scenario execution in CI.
4. No committed pcaps or real network identifiers.
5. No performance or load testing.
6. No interfaces other than S6a and base Diameter.
7. No required Windows deployment, helper scripts or manual runbook steps.
8. No additional S6a messages beyond F3's ULR/ULA and AIR/AIA.
9. No amendment of the constitution rule for future features.

## Success Criteria

- **SC-001:** The focused local synthetic/loopback tests for the selected
  F1–F6 cases and end-to-end flow pass.
- **SC-002:** The local test commands, test outcomes and repository gates are
  recorded without claiming independent interoperability.
- **SC-003:** No real hostnames, IPs, realms or pcap files are present in the
  repository.
- **SC-004:** A developer other than the author can repeat the required local
  synthetic checks using the repository test commands.
- **SC-005:** The documentation inventory and its tests pass with the new
  entries, and `docs/interop/README.md` is no longer a placeholder.
- **SC-006:** Repository-required quality gates pass before F7 is marked
  accepted.
- **SC-007:** Any optional external report is clearly identified as external
  and optional and does not replace local acceptance.
- **SC-008:** Ordinary CI passes the focused local synthetic/loopback and
  governance tests without external services, credentials or runners.

## Assumptions and deferred scope

- Local synthetic peers are sufficient for required F7 acceptance.
- External MME/HSS availability and any peer licensing are optional and do
  not affect acceptance.
- Linux is the only supported deployment target, under the
  [platform policy](../../docs/installation.md#supported-platform-policy).
- Reports for later features may append optional external results using the
  F7 template; local tests remain authoritative for acceptance.
- Synthetic-peer tests do not establish independent-stack interoperability.
- Optional external runs may use dedicated peers and isolated runners, but
  their absence does not block acceptance.
- CI captures use synthetic identities and are retained as run artifacts.
  Real external-peer captures remain local and access-controlled; neither is
  committed to the repository.
