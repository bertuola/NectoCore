# Optional F7 External-Interop Quickstart

> This guide describes an opt-in external-peer profile only. It is not
> required for F7, feature acceptance, or CI. Required F7 acceptance uses
> local synthetic/loopback tests and repository governance checks. External
> results are optional or historical; synthetic results do not prove
> independent interoperability.

This optional external-profile guide is not evidence that external peers or CI
credentials are available. See [lab contract](contracts/lab.md),
[scenario matrix](contracts/scenarios.md), and
[evidence contract](contracts/evidence.md).

## Current implementation status

`make interop` has drivers and evidence oracles for the mapped F1-F6 and
end-to-end matrix, including direction-specific F1 lifecycle cases, F6
unavailable-pool/direct-host exception cases, F4 structured logging and F5
alarm recovery. Each trigger needs a trusted `VENDOR_HOOK` that returns the
exact sanitized observation described in the runbook; direction-specific
cases also require the hook's configure operation. This external profile is
optional; unsupported external cases do not block F7 acceptance. The command
writes a private `report-review.md`; it does not edit
`docs/interop/F7.md`.

Direction-specific F1 cases select validated `mme-outbound`,
`hss-outbound`, or intentional MME host/realm mismatch profiles. Configure
`MME_REMOTE_PORT`, `HSS_REMOTE_PORT`, and `HSS_ALT_REMOTE_PORT` with the
external Diameter listener ports (not OpenDSC's inbound listener ports).
These cases also require the vendor hook's `configure CASE_ID PEER_PROFILE`
operation. The lab starts capture before changing peers, restarts only its
owned OpenDSC process, and waits for bounded node/peer evidence; missing
configuration or hook support leaves the case blocked.

## Optional external-profile prerequisites

- Linux development host with OTP 29.1.2 and rebar3 3.28.0 for OpenDSC.
- Authorized, independently implemented MME/HSS peers, their pinned
  Diameter stack versions, and any required license access. Open5GS v2.8.0
  was selected for evaluation at source commit
  `157f611a530e292e40ec50f9d23f0ef5d4fcd6a6` and runtime image digest
  `sha256:012d47b034b3ace4fd2fa41e861cd2453bead9a50b12bb60f31c2c1be2209bdb`;
  the source is AGPL-3.0. It is not yet a full-matrix deployment or acceptance
  hook. Direct probes do not satisfy the F7 run requirements.
- Distinct, stable test addresses for OpenDSC, the MME, and at least two
  eligible HSS endpoints (primary and alternate). Use an isolated test
  network; do not route test traffic to production.
- Three distinct listener ports on the OpenDSC address, one for each inbound
  peer, and corresponding independent-peer configuration.
- A dedicated test interface and test-only IPv4 CIDR configured privately.
  The local address and peers must belong to that CIDR, peer routes must be
  direct through that interface, and the interface must have no default
  route. The operator verifies the network is physically isolated.
- Synthetic-only S6a test data. Never use real subscribers or authentication
  credentials.
- Actual MME and HSS vendor, product, product-build, and Diameter stack
  versions and a non-placeholder `VENDOR_LICENSE_REF` recorded in the private
  environment file; missing values block preflight. For an open-source peer
  the reference can identify its applicable license. The reference is not
  proof of license compliance or peer independence.
- For local capture, an approved packet-capture setup that persists
  only transport and Diameter common headers. Do not retain full AVP payloads.
- For the optional external CI workflow only, an authorized, pinned
  independent MME/HSS service that runs without root, plus the runner's
  rootless isolated-network and header-capture prerequisites.

## Optional external-peer lab

The lifecycle is available for the supported subset. The full F1–F6 and
end-to-end matrix is not complete; unsupported cases remain blocked, and no
independent acceptance is implied.

1. Use the existing ignored local environment file if present; do not
   overwrite it. Otherwise copy the example to the ignored path. Fill any
   missing vendor-approved endpoints, identities, transport, license
   reference and applicable vendor hook paths. Confirm authorization and
   synthetic test data explicitly. The configuration file and evidence
   parent must be owner-only, and the configuration directory must not be
   writable by other users. Run `chmod 600 scripts/interop/interop.local.env`;
   create `interop-evidence/` with `mkdir -m 700 interop-evidence` or set its
   existing mode with `chmod 700 interop-evidence`. Preflight rejects group-
   or world-accessible configuration and evidence paths.
2. Verify the independent peer deployment has a separate
   fixed source address for every MME/HSS endpoint and no production route.
3. Run:

   ```sh
   make interop
   ```

4. The workflow performs preflight, calls the configured vendor hook, renders
   OpenDSC config, starts OpenDSC and capture, waits for CER/CEA and peer-up
   evidence, then invokes the supported cases. Operator-managed peers are not
   stopped by the lab. Without a hook, or for an unsupported case, the result
   remains blocked; manual confirmation alone cannot pass a case.
5. Verify the run directory is unique; each capture is truncated before AVPs;
   each scenario has a status and required result/log/capture references.
   The command collects logs and stops only resources it started, including
   when a case fails.
6. Review sanitized results and update `docs/interop/F7.md` with placeholders,
   independent MME/HSS product and stack versions, OpenDSC revision/runtime,
   scenario outcomes, capture references, blockers, and sign-off status.
   Keep actual capture files in the ignored evidence directory.
7. Repeat for single-homed SCTP after verifying kernel and F8 readiness.

Expected: no scenario passes from an operator confirmation alone; F6
failover records T clear on the first attempt and T set on the alternate
HSS retry, with End-to-End preserved and Hop-by-Hop allowed to change.

## Optional manually dispatched external workflow

The noninteractive rootless profile and current-run evidence staging are
implemented. `.github/workflows/interop.yml` is limited to manual dispatch on
`main` and selects the dedicated `opendsc-interop` self-hosted runner. Runner provisioning and the protected `commercial-interop` environment
secret are external setup prerequisites. This workflow is optional and is not
part of ordinary CI or F7 acceptance.

If dispatched, this optional workflow uses an authorized external MME/HSS
implementation and does not invoke `sudo`, modify host networking, or start a
privileged container.

The `commercial-interop` environment is used only by the optional external
workflow, which is not an Open5GS deployment hook. Do not pass evaluation
binaries or images through that workflow as F7 acceptance evidence.

```sh
make interop-ci
```

The profile fails visibly if vendor images/licenses, peer readiness, rootless
networking, safe capture, or mandatory scenarios are unavailable. Once the
trusted workflow is configured, it must upload the current run's allowlisted
manifest, sanitized logs, and verified header-only captures even after test
failure. It must not upload private environment files, raw logs, full pcaps,
old run directories, or vendor images. A project-owned test peer is not a
fallback.

## Required local verification record (2026-11-17)

The pinned OTP check, formatter, compile, xref, Dialyzer, release, generated
catalogue, README and strict documentation checks passed. The F7 governance
and harness fixture checks passed, including a final isolated pass of
`interop_local_tests.sh`. The F7 configuration-renderer check covers TCP,
SCTP and direction profiles and now verifies schema 4 with an empty backend
list. `rebar3 ct --suite=test/routing/opendsc_routing_SUITE` passed all 50
loopback tests; `rebar3 ct --suite=test/governance/opendsc_docs_SUITE` passed
all 9 documentation tests.

The ordered EUnit command ran 983 tests and failed 8: one alarm-disk
discovery `noproc` failure and seven dependency/tool inventory failures due to
the unexpected `_build/default/lib/src` directory. Full Common Test and the
fresh combined coverage gate were not reached in that sequence. The targeted
alarm-disk module rerun passed, while `opendsc_tooling_tests` retained two
inventory failures in a focused rerun. Dependency checks and audits were not
run because they require a clean authorized source
worktree; see the T060 note in `tasks.md` and the current verification record
in [`F7.md`](../../docs/interop/F7.md). This run does not establish F7
acceptance. T043/T044 and owner sign-off remain open.

## Repository checks

Run the documentation governance test, the relevant interop workflow
contract checks, and repository-wide formatting/docs checks. The current
ordered acceptance sequence is maintained in
[docs/development/testing.md](../../docs/development/testing.md). Record exact
commands and outcomes for required local tests in the feature result. Record
peer versions, run/artifact identifiers and external-service blockers only
when the optional external workflow is run. Required F7 acceptance is based on
local synthetic/loopback tests and repository gates. Do not describe those
results as independent interoperability evidence.

## Privacy and cleanup

- Check with `git check-ignore` that local environment and evidence paths are
  ignored before running.
- Inspect pcap lengths and decoded headers to prove no AVP bytes were stored.
- Scan every CI artifact against its allowlist and synthetic-data/privacy
  rules before upload.
- Preserve failed evidence for diagnosis; never recursively delete broad
  build or workspace directories. Stop only the named resources started by
  this run.

## Additional local verification (2026-11-17)

The ordered pinned run passed OTP 29.1.2 validation, formatting, compile,
xref and Dialyzer, then failed at EUnit: 1,046 tests, 10 failures. One failure
was alarm-disk discovery (`noproc`), eight were tooling/dependency inventory
assertions including `_build/default/lib/src`, and one was an audit
status-redaction assertion. Full CT, coverage, release, dependency checks and
audits were not reached in that sequence.

Focused loopback and documentation suites passed: peer CT (77 passed, one
Windows-only case skipped), routing CT (50 passed), synthetic HSS CT (6
passed), and docs CT (9 passed). All F7 harness/governance checks passed after
restoring the optional T025 task. These results do not clear the ordered
acceptance gate; T043/T044 and owner sign-off remain open. T060 remains
blocked on an authorized clean source worktree and build-artifact provenance.

After that successful focused run, the docs CT rerun failed 2 of 9 cases
(`source_inventory` and `module_examples`) because of an inconsistent
`opendsc_audit_command` source/module inventory in the concurrently changing
F15 worktree. The report/harness checks, catalogue check, README check and
`git diff --check` passed; strict ExDoc was not reached in that rerun. No F15
files were changed.

## Required local verification record (2026-11-19; clean checkout)

The acceptance evidence below was run in the authorized clean checkout
`/tmp/OpenDSC` at revision
`5f25fc6f5e24a76d6a36dd10e2cac7306eaba5ce`, with OTP 29.1.2 and rebar3
3.28.0. The destination worktree has separate uncommitted changes and was not
used for this clean-source run.

| Verification | Result |
| --- | --- |
| Ordered EUnit and Common Test | Pass; 1,105 EUnit tests, 369 Common Test cases, 3 environment/platform skips |
| Combined core coverage | Pass; 81.52% (10,144 / 12,444 executable lines) |
| F7 governance/harness CI block | Pass; all 16 commands |
| Documentation governance suite | Pass; 9 tests |
| Strict ExDoc and README consistency | Pass in the clean verification checkout |
| Default/test dependency inventories and audits | Fail; release-root digest mismatch (expected `c4024fa7…`, found `9f9fba2…`) |

No independent MME/HSS run was conducted, and peer authorization, endpoint
builds, and license evidence were not verified. Local synthetic results do
not establish independent interoperability. T043 is recorded as run; T044
remains open until the inventory/audit gates pass and the owner signs off.
F7 is not accepted, and no owner sign-off is claimed.
