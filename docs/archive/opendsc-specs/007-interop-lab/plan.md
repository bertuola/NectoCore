# Implementation Plan: F7 Interoperability Lab

**Branch**: `007-interop-lab` | **Date**: 2026-11-14 | **Spec**: [spec.md](spec.md)

**Input**: Required F7 acceptance uses local synthetic/loopback Diameter peers
and governance tests. The external-peer Make profile and its reports are
optional interoperability tooling; they are not required in CI or acceptance.

## Summary

F7 makes the local synthetic/loopback test path explicit and runs its focused
governance checks in ordinary CI. These tests are the required acceptance
basis for the selected F1/F3/F6 behavior. External-peer orchestration, reports
and captures remain available only as optional evidence; their absence never
blocks acceptance. Synthetic tests must not be described as proof of
independent interoperability. Historical external reports remain unchanged
and clearly labeled. Product-code changes remain out of F7 scope except
defects fixed and tested in their original feature.

## Technical Context

**Language/Version**: Makefile, Bash, Erlang/OTP 29.1.2 and rebar3 3.28.0
for existing OpenDSC startup and validation.

**Primary Dependencies**: Existing local synthetic/loopback peers and the
repository's pinned test toolchain; no external peer, license, dedicated
runner or new Erlang dependency is required. Existing external-peer tooling
may still be used by operators on an opt-in basis.

**Storage**: Gitignored `interop-evidence/<run-id>/` for private local
configuration, header-only pcaps and logs. Public per-feature Markdown
reports under `docs/interop/`. CI uploads synthetic-only result manifests,
sanitized logs and verified header-only captures as short-retention artifacts.

**Testing**: Focused local synthetic/loopback EUnit and Common Test scenarios,
interop harness/governance tests, and documentation checks. No external
Diameter stack participates in required CI or acceptance.

**Target Platform**: Linux development host and Linux CI. Independent
peers may run in containers, lab VMs, or an isolated deployment. CI uses unprivileged
ports and isolated user-owned networking; no `sudo`, host-network changes,
or privileged container.

**Project Type**: Repository-level interoperability harness and documentation;
no Diameter product behavior is added by F7.

**Performance Goals**: No throughput target. Each readiness, case, and
cleanup wait has a finite timeout and produces an explicit outcome.

**Constraints**:
- Local synthetic peer tests use the configured source identity/address and
  F10's exclusive inbound listener assignments.
- The operator supplies a dedicated interface and test-only IPv4 CIDR.
  Preflight checks address membership and direct routes on that interface,
  rejects its default route, and fails closed if inspection is unavailable.
  The operator remains responsible for ensuring physical isolation from
  production; route checks alone cannot prove it.
- F6 failover behavior is exercised by local synthetic peers and fixtures.
- External peer binaries/images, configuration and credentials are never
  committed; external runs are opt-in only.
- Capture is header-only: filtering occurs before packet bytes are persisted,
  and a separate verifier checks the persisted artifact before acceptance.
  Raw S6a AVPs can contain authentication and subscriber data; an unsafe or
  unverifiable frame must not be written to capture files.
- CI runs the local synthetic test profile. The optional external workflow is
  manual-only, isolated, and never a required check.
- A user-confirmed/manual external action alone is not evidence of a passing
  optional interoperability case; wire and OpenDSC outcomes must be observed.
- Existing project formatter and documentation inventory rules apply. New
  public documentation is registered in `rebar.config` and the documentation
  inventory fixture.

**Scale/Scope**: Focused local tests cover selected F1 peer lifecycle, F3
ULR/ULA and AIR/AIA, F6 routing/failover, relevant F4/F5 behavior and the
end-to-end flow. Each feature's supported transports are verified in its own
local tests. External SCTP multihoming/path failover remains optional.
TLS/DTLS and performance are out of scope.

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
| XVII: synthetic protocol verification | Local synthetic/loopback peers and focused regression tests are the acceptance basis. External interoperability is optional and synthetic results are not independent-interoperability evidence. |
| XVIII, XIX: lifecycle and CI | Local tests run in ordinary CI. Optional external orchestration stops only owned processes and collects failure evidence; CI action pins follow repository policy. |

The optional external profile retains its privacy and authorization safeguards.
Its absence, unavailable peer, or missing capture capability does not affect
the local acceptance gate.

## Phase 0: Research Decisions

See [research.md](research.md). The design decisions are:

1. Use local synthetic/loopback peers and focused harness tests for required
   acceptance; no external implementation is needed.
2. Run the focused tests in ordinary CI and report their exact outcomes.
3. Keep the existing external Make profile opt-in, with bounded hooks,
   authorization and privacy protections.
4. Label all external records optional/historical; do not treat synthetic
   results as independent interoperability.
5. Store historical and optional records in `docs/interop/` without
   overwriting earlier evidence.

When an optional external run is performed, record its actual peer release
and deployment identifiers. No external result is needed to select or pass
the local acceptance path.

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
- [Scenario contract](contracts/scenarios.md): required local synthetic
  cases and optional external MME/HSS scenarios, including two-HSS failover.

### Optional external-profile guide

[quickstart.md](quickstart.md) defines optional external-profile prerequisites
and commands, plus pointers to required local tests and documentation gates.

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
.github/workflows/ci.yml                 # local synthetic governance tests
.github/workflows/interop.yml            # optional external-peer workflow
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
patterns. Add one root Makefile and a separate optional external workflow. Do not introduce a
new project language, product-code module, vendor dependency, or second
configuration authority.

## Risks and Mitigations

| Risk | Mitigation |
|---|---|
| Optional external peer, license or test automation unavailable | Keep external results not-run/blocked; required local acceptance remains unaffected. |
| One HSS endpoint only, making failover impossible | Require primary and alternate eligible HSS endpoints; record F6 failover as blocked otherwise. |
| Optional external workflow cannot use the vendor image/network or scoped capture capability | Probe the runner and fail visibly; do not make this a local acceptance gate. |
| Header-only capture leaks AVP bytes due to variable framing or stream boundaries | Filter before persistence using verified framing and stream state; fail closed on unsupported or ambiguous traffic, independently verify stored artifacts, and never upload unverified files. |
| MME/HSS reconnect, boot, license or alarm timing varies | Use bounded readiness and event-based checks; distinguish peer-not-ready from product failure. |
| Optional external peer trigger requires GUI or manual operation | Provide a documented manual checkpoint; record only as external evidence. |
| F7 report and historic evidence diverge | Make `F7.md` the status/summary record and link prior dated evidence without rewriting its results. |
| CI evidence includes sensitive content or stale local files | Generate per-run directories; synthetic identities only; allowlist artifact files and run content/privacy checks before upload. |

## Constitution Check (Post-design)

**PASS.** Required acceptance is local synthetic/loopback tests and repository
validation. The optional external profile preserves OpenDSC ownership and
privacy boundaries; external lab/CI access is not an acceptance prerequisite.
