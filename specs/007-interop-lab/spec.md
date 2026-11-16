# Feature Specification: F7 Interoperability Lab

**Branch**: `main` | **Created**: 2026-11-10 | **Status**: Proposal

**Input**: Set up a repeatable interoperability lab so every later feature is verified against an independent Diameter implementation. Re-verify F1 peer connectivity, F3 S6a ULR/ULA and AIR/AIA relay, and F6 routing and failover. Produce per-run result records with implementation/version, scenario, outcome, and packet-capture evidence. Provide one-command local execution and a CI-compatible subset. Acceptance includes peer-based F1 scenarios, unknown-peer rejection, and failover with the T flag.

## User Scenarios & Testing

### User Story 1 - Run independent verification locally (Priority: P1)

The project owner or developer runs the interoperability lab with one
documented command and verifies delivered F1–F6 behavior against an
independently implemented Diameter peer, not only the project's own test
peers. Each run produces a result record with the peer implementation and
version, scenario, outcome, and associated packet-capture evidence.

**Why this priority**: Independent protocol evidence is required to establish
interoperability beyond the project's own test harness.

**Independent Test**: Run the documented command against the independent
peer, then confirm the required scenarios complete and their result records
link to captures.

**Acceptance Scenarios**:

1. **Given** a supported local environment, **When** a developer starts the
   lab with its documented single command, **Then** the independent peer,
   OpenDSC, and scenarios run without undocumented manual setup.
2. **Given** any scenario result, **When** the run completes, **Then** its
   record identifies the peer implementation and version, scenario, outcome,
   and associated packet-capture evidence.

### User Story 2 - Run the independent subset in CI (Priority: P1)

The project team runs a bounded interoperability subset in CI so protocol
regressions are detected against independently implemented MME and HSS
peers without requiring root privileges.

**Why this priority**: Repeatable independent evidence on changes prevents
the integration check from being deferred to infrequent manual lab runs.

**Independent Test**: Run the CI subset using the independent MME and HSS
instances and verify that result artifacts show the required scenarios and
outcomes.

**Acceptance Scenarios**:

1. **Given** a CI run, **When** the independent subset executes, **Then** it
   verifies the F1, F3 and F6 scenarios that can run without root, including
   ULR/ULA, AIR/AIA, unknown-peer rejection, and F6 failover retransmission
   with the T flag.
2. **Given** a CI failure, **When** the run is inspected, **Then** the
   failing scenario and its packet-capture evidence are associated with that
   run's result record.

### User Story 3 - Reuse independent result records (Priority: P2)

Later features that change Diameter behavior append independent-peer
verification results using a consistent report template and scenario format.

**Why this priority**: Consistent evidence makes later protocol changes
reviewable and comparable.

**Independent Test**: Add a later feature's result using the template and
verify that its implementation, scenario, outcome, and capture are recorded.

**Acceptance Scenarios**:

1. **Given** a later feature that changes Diameter behavior, **When** its
   independent-peer pass is recorded, **Then** the result uses the shared
   report structure without overwriting earlier feature evidence.

### Edge Cases

- An external peer reveals a defect or deviation in F1–F6: F7 is blocked until it is
  fixed in the original feature's scope, then re-verified.
- An external peer advertises capabilities or applications OpenDSC does not support:
  record in the report as observed behavior; this is a defect only if an F1–F6
  requirement is violated.
- The independent implementation is unavailable or cannot run in CI: record
  the blocked scenario and do not report the independent-interoperability
  acceptance as passed.
- CI is triggered from an untrusted pull request or cannot access an
  authorized independent test system: do not expose credentials or run
  untrusted code on the lab; keep the independent CI run pending.
- A capture contains real identifiers or other sensitive values: keep it in
  an access-controlled local or CI artifact and do not commit it.
- The CI runner cannot start the authorized independent peers as
  unprivileged services: mark the independent CI scenarios blocked; do not
  replace them with OpenDSC-owned peers.
- SCTP multihoming is requested: use the explicitly optional local profile;
  absent independent path-failover evidence remains not verified, not a pass.
- Real hostnames, IPs or realms appear in captured evidence: they MUST NOT be
  committed; the report uses placeholders.

## Clarifications

### Session 2026-11-10

- Q: Which peers are used for independent verification? -> A: The full local pass uses the available external MME and HSS directly. The CI subset uses a separately implemented, pinned Diameter peer and never OpenDSC's own test-peer implementation.
- Q: Placement? -> A: The external MME, external HSS, and OpenDSC are reachable across their configured IP addresses.
- Q: Transport? -> A: TCP first, then single-homed SCTP (F8) with the same cases. TLS/DTLS and SCTP multihoming stay deferred. (Supersedes the earlier TCP-only decision.)
- Q: Addressing plan? -> A: OpenDSC listens on one address (originally one port 3868, TCP and SCTP); the external MME and HSS connect from separate addresses with client port 2001 for both transports. Inbound peers cannot configure a remote port, so admission is by source address and the client port is only a capture/verification expectation. The shared listener port is superseded by the dedicated-port decision below.
- Q: Connection direction? -> A: The external MME and HSS connect to OpenDSC; OpenDSC listens.
- Q: Addressing? -> A: The MME and HSS use separate IP addresses and are configured as distinct peers.
- Q: Capture point? -> A: Capture traffic at the OpenDSC host.
- Q: Executor and reviewer? -> A: Stefano Bertuola for both.

### Session 2026-11-14

- Q: Which independent implementation and CI peer source should the interoperability lab use? -> A: Use the MME and HSS of a version-pinned commercial EPC core with its own Diameter stack; run vendor-provided containers or lab VMs locally and use the same implementation for CI scenarios that do not require root.
- Q: How should local lab execution and per-feature results be organized? -> A: Orchestrate the commercial MME/HSS containers or lab VMs with a Makefile, and store each feature's result with versions and capture-file references at `docs/interop/<feature>.md`; CI runs only scenarios that do not require root.
- Q: How should F7 accommodate F10's exclusive inbound listener assignments? -> A: Use one OpenDSC address with a separate listener port for the MME and for each HSS endpoint. Configure each commercial peer to connect to its assigned port; preserve TCP and single-homed SCTP passes.

### Session 2026-11-15

- Q: May independently implemented MME and HSS simulators replace the
  commercial EPC requirement? -> A: Yes. Use independently implemented,
  version-pinned peers, including two eligible HSS endpoints; project-owned
  peers alone cannot satisfy interoperability. The required scenarios,
  evidence, independent repeat and local/CI acceptance gates remain in force.
  This supersedes the commercial-only choice above.
- Q: Should SCTP multihoming be available as an option? -> A: Yes, include
  independent MME/HSS interoperability with primary-path failure and recovery,
  not just association establishment or synthetic F8 tests. Keep it separate
  from required TCP/single-homed runs. This supersedes the exclusion above.

## Test Setup

- **Peers under test**: the available external MME (S6a client) and HSS
  (S6a server). Record the implementation and build of each independently.
- **Independent peers**: independently implemented MME and HSS peers,
  identified by product/build and their own Diameter stack version. An
  open-source simulator or an authorized commercial EPC may be used.
- **Failover endpoints**: two eligible HSS peer endpoints (primary and
  alternate) are required; they may be instances of the same independent
  implementation.
- **Topology**: external MME -> OpenDSC (relay) -> external HSS for S6a
  flows. The independent peer also supports the configured connection
  direction required by each F1 peer-acceptance scenario.
- **Inbound listeners**: one OpenDSC address with distinct configured listener
  ports and exclusive listener IDs for the MME, primary HSS and alternate
  HSS, compatible with the current F10 configuration schema.
- **Deployment**: OpenDSC runs on Linux and can reach both external peers;
  their hosting platforms are not prescribed.
- **Transport**: two passes over the same cases: TCP, then single-homed SCTP
  (one address per side, `transport` `sctp`). No TLS/DTLS. Optional multihoming
  uses two addresses per endpoint on two dedicated isolated interfaces/CIDRs.
- **Capture**: Capture traffic at the OpenDSC host and associate each capture
  with its run record. Windows runbook steps are not required.
- **Execution**: a Makefile orchestrates the local run using the selected
  independent peer deployment. CI runs only the supported
  non-root scenario subset using those independent MME/HSS implementations
  on a dedicated, isolated runner with authorized peer access.
- **Capture contents**: capture files retain transport and Diameter common
  headers only, not AVP payloads. Result-Code and other AVP assertions are
  recorded in sanitized test results. This prevents subscriber and
  authentication data from being captured in clear.

## Acceptance Scenarios

Each case in the runbook MUST state prerequisites, steps, expected on-wire
result, expected OpenDSC log/alarm/routing behavior, and a pass/fail field.

1. **AS-01 (F1 peer connectivity):** Every F1 acceptance scenario requiring
   an independent peer passes in the connection direction defined by that
   scenario, including capabilities exchange, admission, watchdog, and
   disconnect. An unknown source is rejected with DIAMETER_UNKNOWN_PEER
   (3010) and is never admitted. Run over TCP and again over single-homed SCTP
   where supported. Verify wire behavior in the associated capture and
   lifecycle events in F4 logs.
2. **AS-02 (F2 governance/CI):** The repository's CI and governance
   requirements still pass with F7's documents, scripts and inventory entries
   in place.
3. **AS-03 (F3 S6a relay):** An independent MME sends ULR and AIR; each is
   relayed to an independent HSS, and ULA/AIA returns with matching
   identifiers and required AVPs preserved. F7 does not extend F3's supported
   message set.
4. **AS-04 (F4 structured logging):** Connection, relay and error events
   appear in the structured log per the F4 event catalogue, without prohibited
   sensitive content.
5. **AS-05 (F5 alarm management):** An alarm is raised and cleared as defined
   by F5 when an external peer becomes unavailable and recovers.
6. **AS-06 (F6 routing model):** Destination-Realm and Destination-Host
   precedence selects the expected peer. When failover is exercised, the
   alternate peer receives the retransmission with the T flag set as required;
   routing logs and capture agree.
7. **AS-07 (mapped cases):** For each of F1–F6, the runbook contains several
   cases mapped to the acceptance scenarios in that feature's `spec.md`. F7
   reuses those scenarios and does not invent new behavior.
8. **AS-08 (end-to-end S6a):** A single flow exercises F1–F6: peers connect,
   ULR/ULA and AIR/AIA relay, a peer drops, the alarm is raised and logged,
   the peer recovers, the alarm clears, and relay resumes. It runs once per
   transport (TCP, then single-homed SCTP).
9. **AS-09 (pass rule):** A case passes only if message headers and flags are
   correct in the capture, Result-Codes and required AVP behavior are
   confirmed separately by sanitized endpoint observations, and OpenDSC logs,
   alarms, and routing decisions match expectations. Its result record
   includes peer implementation/version, scenario, outcome, and capture
   evidence. The required unknown-peer and failover/T-flag negative-path
   cases are not optional.

## Functional Requirements

### Report and runbook

- **FR-001:** Each feature MUST store its independent-implementation result
  record at `docs/interop/<feature>.md`; the F7 record is
  `docs/interop/F7.md`. The record MUST contain per-scenario results,
  implementation versions, and references to its capture files. Each lab
  run generates a sanitized run record for review; the reviewed results are
  then incorporated into the canonical feature report without overwriting
  earlier evidence.
- **FR-002:** The report MUST record the implementation and version/build of
  each external peer, the
  Diameter identities (Origin-Host/Origin-Realm) of the MME and HSS, the
  IP/port plan, the capabilities and supported applications advertised in
  CER/CEA, any Diameter timers (Tc, Tw), the OpenDSC version and commit, and
  for each scenario its outcome and packet-capture evidence reference.
- **FR-003:** All hostnames, IPs and realms in committed documents MUST be
  placeholders (for example `mme.example.net`, `192.0.2.x`). Real values MUST
  live only in a local, gitignored file.
- **FR-004:** The report MUST include a formal sign-off block: executor,
  reviewer, date, and overall result. The project owner signs off; executor
  and reviewer may be the same person.
- **FR-005:** The report MUST record single-homed SCTP results separately from
  TCP. Optional SCTP multihoming/path failover MUST be reported separately;
  it remains not verified without genuine evidence. TLS/DTLS remain deferred.
  Baseline SCTP repeats transport-visible connection, relay and recovery cases.
- **FR-006:** F7 MUST deliver a repeatable runbook so the pass can be redone
  when the independent peer implementation changes. It MUST contain the
  per-feature cases (AS-07), end-to-end scenario (AS-08), and the single
  documented Makefile command that starts the supported local lab run.
- **FR-007:** F7 MUST deliver a reusable report template and runbook section
  structure so future features can append independent-implementation results
  in a consistent format.
- **FR-008:** The constitution rule text is not amended by F7; each future
  feature records its own independent-peer result using the template.

### Helper scripts

- **FR-009:** F7 MUST provide Makefile orchestration for independent MME and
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
- **FR-018:** F7 MUST provide `make interop` for starting the local
  interoperability lab and collecting its scenario results and capture
  files.
- **FR-019:** CI MUST run the F1, F3 and F6 scenarios that can be executed
  without root against independent MME and HSS peers on a
  dedicated isolated runner. The subset MUST include ULR/ULA and AIR/AIA,
  unknown-peer rejection, and F6 failover retransmission with the T flag
  using primary and alternate HSS endpoints. It MUST NOT run untrusted
  pull-request code with credentials or access to the lab.
- **FR-020:** CI MUST retain each subset run's result record and
  header-only packet-capture evidence as artifacts, including on failure.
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

F7 introduces lab-only configuration for the local/CI profile, independent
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

Security and privacy acceptance requires isolated synthetic test traffic,
private vendor access, trusted CI execution, no secrets or real network
identities in published records, and header-only capture before persistence.
The lab rejects missing or unsafe configuration and unverifiable capture;
the runbook and focused checks exercise these failure paths.

## Non-Goals

1. No TLS/DTLS verification or required multihoming execution in baseline/CI.
2. No OpenDSC product-code changes in F7, except defects fixed under their
   original feature's scope.
3. No requirement to run the complete local MME/HSS scenario set in CI; CI
   runs the bounded non-root subset in FR-019.
4. No committed pcaps or real network identifiers.
5. No performance or load testing.
6. No interfaces other than S6a and base Diameter.
7. No required Windows deployment, helper scripts or manual runbook steps.
8. No additional S6a messages beyond F3's ULR/ULA and AIR/AIA.
9. No amendment of the constitution rule for future features.

## Success Criteria

- **SC-001:** The runbook cases for F1–F6 and the end-to-end scenario all pass
  against the external MME and HSS, with each result recorded in the report.
- **SC-002:** The report contains every field required by FR-002 and a
  completed sign-off block by the project owner.
- **SC-003:** No real hostnames, IPs, realms or pcap files are present in the
  repository.
- **SC-004:** A developer other than the author can repeat the pass using the
  runbook and one documented local command.
- **SC-005:** The documentation inventory and its tests pass with the new
  entries, and `docs/interop/README.md` is no longer a placeholder.
- **SC-006:** Repository-required quality gates pass before F7 is marked
  accepted.
- **SC-007:** One Makefile command produces a sanitized run record for review
  with independent MME/HSS versions, scenario outcomes, and references to local
  capture files; the reviewed record is incorporated into the canonical
  feature report.
- **SC-008:** The CI subset passes without root against the independent MME and
  HSS for the required F1 peer, S6a relay, unknown-peer, and F6 T-flag
  failover cases, retaining associated result and capture artifacts.

## Assumptions and deferred scope

- The external MME and HSS are available and can connect to OpenDSC over TCP
  and single-homed SCTP.
- F8 implements SCTP; F7 verifies its single-homed association against
  external peers. F8 must be sufficiently complete for this pass. TLS/DTLS
  remain deferred; optional multihoming requires a capable independent hook.
- Linux is the only supported deployment target, under the
  [platform policy](../../docs/deployment.md#supported-platform-policy).
- Reports for later features append to the F7 template; F7 only produces this
  external MME/HSS baseline.
- The selected independent implementation is version-pinned and authorized
  for use; any required licensing credentials remain outside the repository.
  Local and CI runs use the same implementation. CI does not substitute
  OpenDSC test peers or a different Diameter stack.
- The independent test environment exposes two eligible HSS endpoints
  for F6 failover. If it does not, that acceptance case remains blocked.
- CI runs only trusted revisions in a dedicated isolated non-root runner
  provisioned with the independent MME/HSS and required rootless
  networking/capture support.
- CI captures use synthetic identities and are retained as run artifacts.
  Real external-peer captures remain local and access-controlled; neither is
  committed to the repository.
