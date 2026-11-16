# F7 Local and CI Lab Contract

Required F7 acceptance is established by local synthetic/loopback tests and
ordinary repository CI. External-peer lifecycle and traffic generation below
describe an optional profile only; they do not gate F7 or later feature
acceptance. Synthetic results are not independent-interoperability evidence.

## Local entry point

`make interop` runs the optional external-peer profile. The Makefile is the
stable user entry point; external-peer lifecycle and traffic-generation
details remain in operator-supplied scripts or documented manual checkpoints. It
must not encode vendor credentials, redistribute peer binaries, or call
undocumented vendor APIs.

The local profile:

1. Validates private configuration, ignored paths, peer endpoints, runtime
   versions, evidence permissions, required network isolation, and capture
   capability.
2. Starts only the configured independent peer components or pauses for the
   operator to configure and start the MME/HSS, then confirms that the
   operator-managed peers are ready. Already-running peers remain
   operator-owned and are not stopped by the lab.
3. Starts OpenDSC and waits for the independent MME/HSS peers using bounded,
   observable readiness checks.
4. Runs each case or presents an explicit manual trigger; starts capture
   before case traffic; records observed outcomes.
5. Stops captures and collects logs on success and failure; stops only
   services/processes owned by this invocation.
6. Writes a sanitized result record in the run-specific evidence directory
   and prepares a placeholder-only `docs/interop/F7.md` update for review.
   The reviewed results are incorporated into the canonical report without
   overwriting earlier evidence; the command does not publish unreviewed
   results.

Required operator configuration is kept in an ignored file or secure
environment. It includes the selected container/VM profile, MME and HSS
addresses/identities, primary and alternate HSS endpoints, OpenDSC endpoint,
transport, distinct OpenDSC listener ports for each inbound peer,
peer lifecycle/trigger hook paths, and applicable license references. Secrets
and real network identities are never printed or copied into tracked files.

Hooks use an executable file path and documented arguments (for example
`up`, `ready`, `configure <case-id> <peer-profile>`,
`trigger <case-id>`, `down`); commands are invoked as argument vectors, not
evaluated shell strings. For a direction-specific case, `configure` prepares
the independent peer without starting traffic; OpenDSC capture is then started,
the lab restarts only its own OpenDSC process under the selected peer
configuration, and the case trigger follows the bounded node/peer readiness
checks. A missing or unsuccessful configure operation blocks the case.
Operator-managed independent peers are never stopped by the lab. If automation
is absent, a local operator can configure peers and perform a manual trigger,
but the result passes only when independent wire and OpenDSC evidence is
collected. The noninteractive CI profile cannot substitute these manual
checkpoints.

## Optional external CI entry point

`make interop-ci` runs the optional non-root external-peer profile using the same independent
MME/HSS implementation. CI is noninteractive and must not invoke `sudo`,
change host networking, or start a privileged container. Use unprivileged
ports and a rootless isolated network supported by the actual runner and
peer deployment.

The optional CI job performs preflight and then the rootless cases in
[scenarios.md](scenarios.md). It exits nonzero for failed cases, missing
licensed peer artifacts, missing readiness, unsupported rootless networking,
unsafe/missing capture, or absent result files. It does not silently skip a
required scenario or substitute project-owned peers.

The workflow is limited to trusted revisions and an isolated runner. It must
not execute fork/untrusted pull-request code with credentials, licensed
artifacts, or access to the lab network.

## External-profile exit and cleanup behavior

- `0`: all selected required scenarios passed and evidence checks succeeded.
- nonzero: a scenario failed, preflight failed, cleanup/evidence collection
  failed, or a required artifact is missing.
- A run manifest distinguishes `failed`, `blocked`, and `not_run`.
- Cleanup is idempotent and restricted to process IDs, units, containers,
  namespaces, and files created by the run. Evidence is not deleted on
  failure.
- Every wait is bounded. Readiness is established by peer-up events and
  observed CER/CEA, not fixed sleeps alone.
- The run id is unique, UTC-based, and included in all evidence paths.

## Environment safety

The lab uses only a dedicated isolated test network, synthetic subscriber
data, and vendor-authorized software. Preflight rejects production route
configurations, unignored private environment files, reused run IDs, or
unsafe evidence-directory permissions. Local evidence directories are
restricted to the owner. CI receives only the minimum required vendor
credentials and image access.

The operator supplies a dedicated interface and test-only IPv4 CIDR in the
private configuration. Preflight checks that all lab addresses are distinct
and in that CIDR, the local address belongs to the interface, no default
route uses it, and peer routes are direct through it. Unavailable route
inspection or unsupported addressing blocks the run. These checks do not
prove physical isolation: the operator must also ensure the network is not
bridged or routed to production.

Preflight requires an explicit operator confirmation of peer authorization
and synthetic data; it does not independently verify a vendor license or
prove that a peer is independent. Those claims and peer readiness must be
established by the authorized lab and scenario evidence before acceptance.
The existing `VENDOR_LICENSE_REF` field may identify an applicable
open-source license rather than a commercial license; it is an operator
reference, not proof of license compliance or peer independence.
The private configuration file and evidence parent must be owner-only; their
parent directories must not be writable by other users.
