# Feature Specification: F7 Interoperability Lab

**Branch**: `main` | **Created**: 2026-11-10 | **Status**: Proposal

**Input**: Constitution interoperability rule (independent-implementation verification from F7 onward), F1–F6 specifications, and decisions gathered interactively for this specification.

## User Scenarios & Testing

### User Story 1 - Verify F1–F6 against an independent implementation (Priority: P1)

The project owner verifies, by a manual pass, that every delivered feature
(F1–F6) behaves correctly against the HPE Private 4G/5G ComboCore network, an
implementation independent of the project's own test peers. The result is
recorded in the documentation.

### User Story 2 - Repeat the pass with a runbook (Priority: P1)

A developer can redo the pass, for example for a later ComboCore release, using
a runbook and Bash helper scripts without tribal knowledge. Linux is the
only supported deployment and interoperability acceptance platform.

### User Story 3 - Reuse the format for future features (Priority: P2)

Later features that must record an independent-implementation result append
to a consistent report template and runbook structure.

### Edge Cases

- ComboCore reveals a defect or deviation in F1–F6: F7 is blocked until it is
  fixed in the original feature's scope, then re-verified.
- ComboCore advertises capabilities or applications OpenDSC does not support:
  record in the report as observed behavior; this is a defect only if an F1–F6
  requirement is violated.
- SCTP is requested by a ComboCore peer: out of scope; the report records SCTP
  as not verified and deferred.
- Real hostnames, IPs or realms appear in captured evidence: they MUST NOT be
  committed; the report uses placeholders.

## Test Setup

- **Peer under test**: HPE Private 4G/5G ComboCore, acting in both roles:
  MME (S6a client) and HSS (S6a server).
- **Topology**: ComboCore MME -> OpenDSC (relay) -> ComboCore HSS.
- **Deployment**: ComboCore runs locally on Linux (host, VM or container the
  owner controls), reachable from the OpenDSC host.
- **Transport**: TCP only. No TLS/DTLS, no SCTP.
- **Capture**: `tcpdump` on Linux. Wireshark/`dumpcap` may be used for
  optional inspection; Windows runbook steps are not required.
- **Execution**: a developer runs the pass using the runbook; the project owner
  reviews and signs off.

## Acceptance Scenarios

Each case in the runbook MUST state prerequisites, steps, expected on-wire
result, expected OpenDSC log/alarm/routing behavior, and a pass/fail field.

1. **AS-01 (F1 peer connectivity):** Each ComboCore side establishes a TCP
   Diameter connection with OpenDSC. CER/CEA completes with success, DWR/DWA
   is exchanged, and DPR/DPA closes the connection cleanly. Observable in
   packet capture and F4 logs.
2. **AS-02 (F2 governance/CI):** The repository's CI and governance
   requirements still pass with F7's documents, scripts and inventory entries
   in place.
3. **AS-03 (F3 S6a relay):** ComboCore MME sends ULR; it is relayed to the
   ComboCore HSS, and ULA returns to the MME with matching identifiers and
   AVPs preserved. The same holds for AIR/AIA. (F3 acceptance covers only
   ULR/ULA and AIR/AIA; F7 does not extend this set.)
4. **AS-04 (F4 structured logging):** Connection, relay and error events
   appear in the structured log per the F4 event catalogue, without prohibited
   sensitive content.
5. **AS-05 (F5 alarm management):** An alarm is raised and cleared as defined
   by F5 when a ComboCore peer becomes unavailable and recovers.
6. **AS-06 (F6 routing model):** Routing by Destination-Realm and
   Destination-Host (and AVP-based or failover behavior where F6 acceptance
   defines it) selects the expected ComboCore side, observed through routing
   logs and the capture.
7. **AS-07 (mapped cases):** For each of F1–F6, the runbook contains several
   cases mapped to the acceptance scenarios in that feature's `spec.md`. F7
   reuses those scenarios and does not invent new behavior.
8. **AS-08 (end-to-end S6a):** A single flow exercises F1–F6: peers connect,
   ULR/ULA and AIR/AIA relay, a peer drops, the alarm is raised and logged,
   the peer recovers, the alarm clears, and relay resumes.
9. **AS-09 (pass rule):** A case passes only if the wire behavior (right
   messages and Result-Codes, confirmed by capture) is correct **and** the
   OpenDSC logs, alarms and routing decisions match expectations. Failure and
   negative-path cases beyond those in the mapped scenarios are not required.

## Functional Requirements

### Report and runbook

- **FR-001:** F7 MUST deliver an interop report in `docs/interop/` (for
  example `docs/interop/combocore.md`) containing a per-feature results table
  (F1–F6) and the end-to-end result.
- **FR-002:** The report MUST record the ComboCore version/build, the
  Diameter identities (Origin-Host/Origin-Realm) of the MME and HSS, the
  IP/port plan, the capabilities and supported applications advertised in
  CER/CEA, any Diameter timers (Tc, Tw), and the OpenDSC version and commit.
- **FR-003:** All hostnames, IPs and realms in committed documents MUST be
  placeholders (for example `mme.example.net`, `192.0.2.x`). Real values MUST
  live only in a local, gitignored file.
- **FR-004:** The report MUST include a formal sign-off block: executor,
  reviewer, date, and overall result. The project owner signs off; executor
  and reviewer may be the same person.
- **FR-005:** The report MUST record SCTP and TLS/DTLS as not verified and
  deferred.
- **FR-006:** F7 MUST deliver a repeatable runbook of the manual steps so the
  pass can be redone for a later ComboCore release. It MUST contain the
  per-feature cases (AS-07) and the end-to-end scenario (AS-08).
- **FR-007:** F7 MUST deliver a reusable report template and runbook section
  structure so future features can append independent-implementation results
  in a consistent format.
- **FR-008:** The constitution rule text is not amended by F7; each future
  feature records its own ComboCore result using the template.

### Helper scripts

- **FR-009:** F7 MUST provide Bash helper scripts for Linux only: capture
  commands (`tcpdump`), configuration templates for OpenDSC and ComboCore
  peers using placeholders, and log collection.
- **FR-010:** The runbook MUST describe Linux execution. Windows deployment,
  manual runbook steps and helper scripts are not required.
- **FR-011:** Scripts MUST NOT write real network identifiers into tracked
  files, and local real-value files MUST be gitignored.

### Evidence

- **FR-012:** Packet captures MUST NOT be committed. The report references
  them as local evidence only; log excerpts included in the report MUST be
  redacted to placeholders.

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

## Non-Goals

1. No SCTP or TLS/DTLS verification (deferred).
2. No OpenDSC product-code changes in F7, except defects fixed under their
   original feature's scope.
3. No automated or CI-run interop tests; ComboCore is not available in CI.
4. No committed pcaps or real network identifiers.
5. No performance or load testing.
6. No interfaces other than S6a and base Diameter.
7. No required Windows deployment, helper scripts or manual runbook steps.
8. No additional S6a messages beyond F3's ULR/ULA and AIR/AIA.
9. No amendment of the constitution rule for future features.

## Success Criteria

- **SC-001:** The runbook cases for F1–F6 and the end-to-end scenario all pass
  against ComboCore, with each result recorded in the report.
- **SC-002:** The report contains every field required by FR-002 and a
  completed sign-off block by the project owner.
- **SC-003:** No real hostnames, IPs, realms or pcap files are present in the
  repository.
- **SC-004:** A developer other than the author can repeat the pass using only
  the runbook and scripts.
- **SC-005:** The documentation inventory and its tests pass with the new
  entries, and `docs/interop/README.md` is no longer a placeholder.
- **SC-006:** Repository-required quality gates pass before F7 is marked
  accepted.

## Assumptions and deferred scope

- ComboCore is available locally on Linux and can act as MME and HSS toward
  OpenDSC over TCP.
- F1 explicitly lists SCTP and TLS as out of scope, so SCTP and TLS/DTLS
  interop is deferred to a feature that implements them.
- Linux is the only supported deployment target, under the
  [platform policy](../../docs/deployment.md#supported-platform-policy).
- Reports for later features append to the F7 template; F7 only produces the
  ComboCore baseline.
