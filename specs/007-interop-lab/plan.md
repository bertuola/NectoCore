# Implementation Plan: F7 Interoperability Lab

**Branch**: `007-interop-lab` | **Date**: 2026-11-14 | **Spec**: [spec.md](spec.md)

**Input**: Independent MME and HSS using their own Diameter stack; run in an
isolated lab, orchestrated by
Make. Store feature results in `docs/interop/<feature>.md`. Run the subset
that supports unprivileged execution in CI.

## Summary

F7 will make independent interoperability runs repeatable against independently
implemented MME and HSS peers, not project-owned peers. A root Makefile will
provide one local entry point and coordinate peer deployment
operations through an explicit operator configuration contract. Each run
gets a fresh evidence directory and a sanitized run record for review, with
peer and OpenDSC versions, case outcomes, and references to its header-only
packet captures. Reviewed results are incorporated into the canonical feature
report without overwriting earlier evidence.
The existing MME/HSS report remains as historical evidence and is linked from
the new `docs/interop/F7.md`.

The CI job uses the same independent MME/HSS implementation for the
rootless F1/F3/F6 subset. It does not replace unavailable peers with
OpenDSC's own test peers or a different stack. Full payload pcaps are
prohibited; capture files contain only transport and Diameter common headers,
while AVP-level results are recorded separately in sanitized test results.
Existing OpenDSC product code changes remain out of F7 scope except defects
fixed and tested in their original feature.

## Technical Context

**Language/Version**: Makefile, Bash, Erlang/OTP 29.1.2 and rebar3 3.28.0
for existing OpenDSC startup and validation.

**Primary Dependencies**: Independently implemented MME/HSS peers, including
their authorized deployment and any license artifacts; existing
`tcpdump`/capture support; no new Erlang dependency. The user selected
Open5GS v2.8.0 for evaluation; it is not an accepted solution until its
scenario and evidence support is verified.

**Storage**: Gitignored `interop-evidence/<run-id>/` for private local
configuration, header-only pcaps and logs. Public per-feature Markdown
reports under `docs/interop/`. CI uploads synthetic-only result manifests,
sanitized logs and verified header-only captures as short-retention artifacts.

**Testing**: Shell syntax and Makefile contract checks; focused documentation
inventory and runbook governance tests; rootless CI integration against
independent MME/HSS for supported scenarios. Full local TCP and single-homed
SCTP runs are operational acceptance, not substituted with project loopback
tests.

**Target Platform**: Linux development host and Linux CI. Independent
peers may run in containers, lab VMs, or an isolated deployment. CI uses unprivileged
ports and isolated user-owned networking; no `sudo`, host-network changes,
or privileged container.

**Project Type**: Repository-level interoperability harness and documentation;
no Diameter product behavior is added by F7.

**Performance Goals**: No throughput target. Each readiness, case, and
cleanup wait has a finite timeout and produces an explicit outcome.

**Constraints**:
- F1 inbound admission uses the actual configured source address; MME and
  HSS endpoints must be distinct and address-stable, without NAT obscuring
  the peer source. The current F10 schema requires an exclusive inbound
  listener ID per peer: use one OpenDSC address and distinct listener ports
  for the MME and each HSS, configured on the independent peers.
- The operator supplies a dedicated interface and test-only IPv4 CIDR.
  Preflight checks address membership and direct routes on that interface,
  rejects its default route, and fails closed if inspection is unavailable.
  The operator remains responsible for ensuring physical isolation from
  production; route checks alone cannot prove it.
- F6 failover needs primary and alternate eligible HSS endpoints. If the
  independent lab lacks both, failover remains explicitly blocked.
- Local full lab and CI use the same independent MME/HSS implementation.
  Licensed peer binaries/images, VM disks, configuration and credentials are
  never committed.
- Capture is header-only: filtering occurs before packet bytes are persisted,
  and a separate verifier checks the persisted artifact before acceptance.
  Raw S6a AVPs can contain authentication and subscriber data; an unsafe or
  unverifiable frame must not be written to capture files.
- CI is rootless. If the independent peer, its license, or the required
  rootless networking/capture capability is unavailable, the job reports a
  visible blocker/failure and never falls back to OpenDSC-owned peers.
- Run the independent-peer job only on trusted revisions in its dedicated
  isolated runner. Do not expose vendor access or credentials to fork or
  otherwise untrusted pull-request code.
- A user-confirmed/manual vendor action alone is not evidence of a passing
  case; wire and OpenDSC outcomes must be observed.
- Existing project formatter and documentation inventory rules apply. New
  public documentation is registered in `rebar.config` and the documentation
  inventory fixture.

**Scale/Scope**: One bounded F7 run covers F1 peer lifecycle, F3 ULR/ULA and
AIR/AIA, F6 routing and failover, the relevant F2/F4/F5 checks and the
end-to-end flow. TCP is required; single-homed SCTP is in the local lab after
F8 prerequisites. Optional independent SCTP multihoming/path failover is a
separate local profile, not baseline acceptance. TLS/DTLS, performance, and
full F1–F6 execution in CI are out of scope.

The optional `make interop-sctp-multihoming` entry point uses
`scripts/interop/multihoming.sh` and the existing authorization, runtime,
network and timeout helpers. Both dedicated interfaces must have direct
routes and no default route; eight distinct endpoint addresses are required.
`render-config.sh` uses F8/F10 listener and peer address arrays, leaving the
default single-address profile unchanged. An independent operator hook owns
deployment and reversible path interruption inside the isolated lab; the
wrapper never changes host networking. `multihoming.py` validates endpoint
observations in memory before writing them, verifies both captures and their
session seals, audits selected raw path/peer events and checks stable SCTP
verification tags across ULR/AIR exchanges. Results remain private and
supplementary, with `f7_acceptance: false`; baseline staging/reporting is
unchanged. Fixture tests exercise the oracle and failures without peers.

## Constitution Check

**Pre-research gate: PASS, subject to the constraints below.**

| Principle | F7 evidence / constraint |
|---|---|
| I, II: standards and OTP Diameter ownership | Reuse the mapped F1–F6 scenarios; F6's T-flag oracle follows RFC 6733 §5.5.4. No replacement protocol implementation. |
| VII, XV: configuration and peer trust | Use the current F10 schema, F8 transports, exclusive listener IDs and exact source-address admission. Keep vendor credentials and endpoint configuration outside tracked files. |
| VIII, IX, XVI: logging, alarms, privacy | Correlate privacy-safe structured logs and alarms. Packet files are header-only with no AVP payload; captures and real identifiers are never committed. |
| X, XII: specification, tests, documentation | Record each result in the feature-specific report, register docs, update README/changelog, and run docs governance tests. |
| XI: test-first and coverage | No F7 product behavior; add focused harness/governance checks. Existing product defect fixes follow their owning feature's tests and gates. |
| XIII, XIV: small increments and pinned runtime | Keep F7 documentation and helper scope bounded; record pinned OTP/rebar versions and tested OpenDSC revision/runtime in every run. |
| XVII: independent interoperability | Independently implemented MME/HSS peers are required. OpenDSC-owned peers cannot satisfy this gate. |
| XVIII, XIX: lifecycle and CI | Make orchestration must stop only processes it started and collect failure evidence. CI action pins follow repository policy; CI executes only the rootless independent subset. |

No constitutional exception is proposed. If privacy-safe header capture or
authorized rootless access to the independent stack cannot be established, the
affected evidence remains blocked; do not weaken privacy or independence
requirements to claim acceptance.

## Phase 0: Research Decisions

See [research.md](research.md). The design decisions are:

1. Use independently implemented MME and HSS peers and record their product/build and
   Diameter stack versions separately.
2. Use Make targets as the local entry point. Vendor-specific container/VM
   start, stop and trigger operations are explicit operator-supplied hooks;
   manual checkpoints are allowed, but do not count as proof without observed
   protocol evidence.
3. Use a fresh run directory, bounded readiness checks, two HSS endpoints
   for failover, and cleanup traps for lab-owned captures/services.
4. Filter before persistence and persist only header-only captures. Store
   AVP-level/result-code checks in sanitized scenario records; independently
   verify no AVP bytes reach capture files.
5. Require CI to use the same independent implementation under a rootless
   configuration. Missing licenses, images, network namespace support or
   capture capability fail visibly; no project-peer fallback.
6. Store the canonical F7 report at `docs/interop/F7.md`, linking the
   existing historical `docs/interop/mme-hss.md`.

The exact peer release and deployment identifiers must be pinned and
recorded at run time, not guessed in source. CI enablement requires authorized
access to that release. Verify scenario triggers and sanitized observations
before selecting a candidate for acceptance.

## Phase 1: Design and Contracts

### Run data model

See [data-model.md](data-model.md) for run identity, implementation metadata,
scenario outcome, capture artifact and lifecycle state.

### Contracts

- [Lab orchestration contract](contracts/lab.md): `make interop` and
  `make interop-ci`, operator-owned vendor hooks/config, readiness, error
  handling and cleanup.
- [Evidence contract](contracts/evidence.md): `docs/interop/F7.md`,
  gitignored run directories, header-only pcaps, sanitized result manifest,
  redaction, CI artifact allowlist and upload behavior.
- [Scenario contract](contracts/scenarios.md): required local and rootless CI
  cases, independent MME/HSS roles, two-HSS failover oracle and mapping to
  the F1–F6 runbook.

### Validation guide

[quickstart.md](quickstart.md) defines prerequisites, local and CI commands,
expected case outcomes, privacy checks and documentation gates.

## Project Structure

```text
Makefile                                  # make interop / make interop-ci
scripts/interop/
├── common.sh                            # existing private configuration loader
├── render-config.sh                     # current F10 schema, F8 transports
├── capture.sh                           # update to verified header-only pcap
├── collect-logs.sh                      # existing journald collection
├── lab.sh                               # lifecycle, readiness, per-case driver
└── interop.local.env.example            # placeholders and hook contract
.github/workflows/ci.yml                 # isolated rootless independent job
docs/interop/
├── F7.md                                # canonical per-feature result record
├── mme-hss.md                           # historical detailed F7 evidence
├── runbook.md                           # F1–F6 manual and automated cases
└── template.md                          # reusable per-feature report
specs/007-interop-lab/
├── research.md
├── data-model.md
├── contracts/
└── quickstart.md
test/fixtures/documentation-inventory.config
test/governance/                         # inventory and workflow contract checks
rebar.config                             # new public docs in ExDoc extras
README.md, CHANGELOG.md, docs/project-plan.md, docs/increments/F7.md
.gitignore                               # private env and per-run evidence
```

**Structure Decision**: Extend existing F7 scripts, reports and governance
patterns. Add one root Makefile and one dedicated CI job. Do not introduce a
new project language, product-code module, vendor dependency, or second
configuration authority.

## Risks and Mitigations

| Risk | Mitigation |
|---|---|
| Vendor image/VM license or test automation unavailable in the developer lab or CI | Check access in preflight; report blocked, preserve independence, and do not claim a pass. |
| One HSS endpoint only, making failover impossible | Require primary and alternate eligible HSS endpoints; record F6 failover as blocked otherwise. |
| Rootless CI cannot use the vendor image/network or scoped capture capability | Probe the real runner; fail visibly rather than use privileged services or substitute peers. |
| Header-only capture leaks AVP bytes due to variable framing or stream boundaries | Filter before persistence using verified framing and stream state; fail closed on unsupported or ambiguous traffic, independently verify stored artifacts, and never upload unverified files. |
| MME/HSS reconnect, boot, license or alarm timing varies | Use bounded readiness and event-based checks; distinguish peer-not-ready from product failure. |
| Peer trigger requires GUI or manual operation | Provide a documented manual checkpoint; record it only with independent wire and OpenDSC evidence. |
| F7 report and historic evidence diverge | Make `F7.md` the status/summary record and link prior dated evidence without rewriting its results. |
| CI evidence includes sensitive content or stale local files | Generate per-run directories; synthetic identities only; allowlist artifact files and run content/privacy checks before upload. |

## Constitution Check (Post-design)

**PASS with explicit deployment prerequisites.** The design maintains the
independent Diameter implementation requirement, uses existing
OpenDSC lifecycle and configuration boundaries, and preserves privacy by
excluding AVP payloads from pcaps. The F7 gate remains open until the
independent lab/CI access is available, all required scenario evidence is
recorded, and repository validation passes.
