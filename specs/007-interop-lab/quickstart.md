# F7 Lab Quickstart

This is the planned validation guide; it is not evidence that commercial
peers or CI credentials are available. See [lab contract](contracts/lab.md),
[scenario matrix](contracts/scenarios.md), and
[evidence contract](contracts/evidence.md).

## Current implementation status

`make interop` has drivers and evidence oracles for the mapped F1-F6 and
end-to-end matrix, including direction-specific F1 lifecycle cases, F6
unavailable-pool/direct-host exception cases, F4 structured logging and F5
alarm recovery. Each trigger needs a trusted `VENDOR_HOOK` that returns the
exact sanitized observation described in the runbook; direction-specific
cases also require the hook's configure operation. Cases that the commercial
peers or hook cannot perform remain explicitly blocked. The run stays
non-passing until every required case and independent-run provenance gate is
verified. The command writes a private `report-review.md`; it does not edit
`docs/interop/F7.md`.

Direction-specific F1 cases select validated `mme-outbound`,
`hss-outbound`, or intentional MME host/realm mismatch profiles. Configure
`MME_REMOTE_PORT`, `HSS_REMOTE_PORT`, and `HSS_ALT_REMOTE_PORT` with the
external Diameter listener ports (not OpenDSC's inbound listener ports).
These cases also require the vendor hook's `configure CASE_ID PEER_PROFILE`
operation. The lab starts capture before changing peers, restarts only its
owned OpenDSC process, and waits for bounded node/peer evidence; missing
configuration or hook support leaves the case blocked.

## Prerequisites

- Linux development host with OTP 29.1.2 and rebar3 3.28.0 for OpenDSC.
- Authorized commercial EPC MME/HSS containers or lab VMs, their supported
  Diameter stack versions, and vendor-required license access.
- Distinct, stable test addresses for OpenDSC, the MME, and at least two
  eligible HSS endpoints (primary and alternate). Use an isolated test
  network; do not route test traffic to production.
- Three distinct listener ports on the OpenDSC address, one for each inbound
  peer, and corresponding commercial-peer configuration.
- A dedicated test interface and test-only IPv4 CIDR configured privately.
  The local address and peers must belong to that CIDR, peer routes must be
  direct through that interface, and the interface must have no default
  route. The operator verifies the network is physically isolated.
- Synthetic-only S6a test data. Never use real subscribers or authentication
  credentials.
- Actual MME and HSS vendor, product, product-build, and Diameter stack
  versions and a non-placeholder `VENDOR_LICENSE_REF` recorded in the private
  environment file; missing values block preflight. The reference identifies
  vendor-approved access and is not proof that the license is valid.
- For local capture, an approved packet-capture setup that persists
  only transport and Diameter common headers. Do not retain full AVP payloads.
- For the CI subset, an authorized, pinned commercial MME/HSS service that
  runs without root, plus the runner's rootless isolated-network and
  header-capture prerequisites.

## Planned full local lab

The lifecycle is available for the supported subset. The full F1–F6 and
end-to-end matrix is not complete; unsupported cases remain blocked, and no
commercial acceptance is implied.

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
2. Verify the vendor-provided container or VM configuration has a separate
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
   commercial MME/HSS product and stack versions, OpenDSC revision/runtime,
   scenario outcomes, capture references, blockers, and sign-off status.
   Keep actual capture files in the ignored evidence directory.
7. Repeat for single-homed SCTP after verifying kernel and F8 readiness.

Expected: no scenario passes from an operator confirmation alone; F6
failover records T clear on the first attempt and T set on the alternate
HSS retry, with End-to-End preserved and Hop-by-Hop allowed to change.

## Rootless CI status

The noninteractive rootless profile and current-run evidence staging are
implemented. `.github/workflows/interop.yml` is limited to manual dispatch on
`main` and selects the dedicated `opendsc-interop` self-hosted runner. Runner
provisioning and the protected `commercial-interop` environment secret remain
external setup prerequisites; CI acceptance is pending.

The completed CI job will use the same authorized commercial MME/HSS implementation and
does not invoke `sudo`, modify host networking, or start a privileged
container.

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

## Repository checks

Run the documentation governance test, the relevant interop workflow
contract checks, and repository-wide formatting/docs checks. The current
ordered acceptance sequence is maintained in
[docs/development/testing.md](../../docs/development/testing.md). Record exact
commands, runtime, exits, peer versions, run/artifact identifiers, and any
external-service blocker in the feature result. Do not claim F7 acceptance
until the commercial local and rootless CI evidence and required repository
gates pass.

## Privacy and cleanup

- Check with `git check-ignore` that local environment and evidence paths are
  ignored before running.
- Inspect pcap lengths and decoded headers to prove no AVP bytes were stored.
- Scan every CI artifact against its allowlist and synthetic-data/privacy
  rules before upload.
- Preserve failed evidence for diagnosis; never recursively delete broad
  build or workspace directories. Stop only the named resources started by
  this run.
