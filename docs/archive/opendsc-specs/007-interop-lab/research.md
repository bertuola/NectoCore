# F7 interoperability lab: research and decisions

## Historical external-peer decision (2026-11-15; superseded 2026-11-16)

The 2026-11-15 plan replaced the commercial-only requirement with
independently implemented MME and HSS peers, still as mandatory local and CI
evidence. The 2026-11-16 policy supersedes that plan: external runs are
optional or historical, and local synthetic/loopback tests are the required
acceptance basis. Synthetic results must not be presented as independent
interoperability evidence.

The user selected Open5GS for evaluation. The proposed source baseline is
[v2.8.0](https://github.com/open5gs/open5gs/releases/tag/v2.8.0),
commit `157f611a530e292e40ec50f9d23f0ef5d4fcd6a6`, under AGPL-3.0.
Its
[quickstart](https://open5gs.org/open5gs/docs/guide/01-quickstart/) describes
independent MME and HSS components and an HSS subscriber database. Its
[MME](https://github.com/open5gs/open5gs/blob/main/configs/freeDiameter/mme.conf.in)
and [HSS](https://github.com/open5gs/open5gs/blob/main/configs/freeDiameter/hss.conf.in)
freeDiameter configurations describe TCP and SCTP support, subject to build
configuration. Their existence does not establish that F7's individual
scenario triggers, sanitized endpoint observations, failover or rootless
deployment are supported. Verify those capabilities and pin the selected
versions before claiming a pass.

At that release, the
[HSS registers AIR and ULR handlers](https://github.com/open5gs/open5gs/blob/157f611a530e292e40ec50f9d23f0ef5d4fcd6a6/src/hss/hss-s6a-path.c)
and the [MME's ULR function requires UE and eNodeB contexts](https://github.com/open5gs/open5gs/blob/157f611a530e292e40ec50f9d23f0ef5d4fcd6a6/src/mme/mme-fd-path.c).
Its [attach tests](https://github.com/open5gs/open5gs/blob/157f611a530e292e40ec50f9d23f0ef5d4fcd6a6/tests/attach/issues-test.c)
connect an eNodeB fixture to the MME and SGW. The upstream quickstart
identifies MongoDB as the HSS database. These are integration prerequisites,
not evidence that the F7 hook can drive the required negative cases. The
source pin is not yet a tested deployment.

The upstream attach executable is an eNodeB/UE test candidate, not a
ready-made F7 hook. Its
[EPC initializer](https://github.com/open5gs/open5gs/blob/157f611a530e292e40ec50f9d23f0ef5d4fcd6a6/tests/app/epc-init.c)
starts MME, HSS and other EPC children unless individually disabled, connects
to MongoDB, and waits a fixed five seconds. Its default attach configuration
also enables Diameter message dumps. A safe external-peer invocation must
explicitly disable unwanted children and dumping, supply bounded external
readiness checks, and verify its GTP-U and S1AP addressing. Its suite-level
selection and test output do not by themselves provide F7's individual
noninteractive triggers or sanitized result observations.

On 2026-11-15, the upstream v2.8.0 `tests/attach/attach` executable was
built from the pinned source in a temporary rootless build container. Its
runtime libraries resolved in the candidate Open5GS image. With all embedded
EPC children disabled, no Diameter peer configured, log persistence
disabled and MongoDB available, the `s1setup-test` suite passed against a
separately started MME over isolated SCTP. This exercised S1 setup only:
there was no subscriber, AIR/ULR, HSS or OpenDSC traffic. The build used
unreviewed container package versions and is an evaluation artifact, not an
acceptance-ready reproducible build.

An isolated follow-up used that attach executable with separate MME and HSS
containers, MongoDB on tmpfs, disabled persistent peer logs and core dumps,
and removed the Diameter dump extension. A host-controlled capture streamed
through the privacy filter before persistence; the separate header verifier
accepted the temporary output. It contained one request and one answer each
for S6a AIR (318) and ULR (316). The attach suite exited with status 139,
whose cause was not established. Packet-drop and completeness counters,
endpoint Result-Codes and request/answer correlation were not verified.
The traffic went directly between the candidate peers, not through OpenDSC;
this is an exploratory trigger observation, not an F7 scenario pass or
evidence of a complete, sealed capture. The temporary capture, containers
and network were removed.

An instrumented reproduction subsequently aborted in `testsctp_send` while
the full attach suite tried to send an Initial Context Setup response.
The probe has no SGW/bearer deployment, so continuing into that part of the
full attach suite is not an appropriate S6a-only trigger. The evaluation
fixture patch at `scripts/interop/open5gs/s6a-trigger.patch` adds an explicit
`OPEN5GS_TEST_S6A_ONLY` build mode: after receiving and checking the ESM
Information Request, it removes the synthetic database entry, closes its
test sockets and releases its UE context. It does not change the MME/HSS
protocol implementation or claim that full attachment succeeded.

`scripts/interop/open5gs/build-s6a-trigger.py` builds this separate
`build/tests/attach/attach-s6a` executable from the pinned Open5GS and
freeDiameter revisions and an existing build tree. It prepares a patched
copy in an isolated temporary Git repository without modifying the
upstream source or replacing the original attach executable. It rejects
unknown revisions, ambiguous recipes and compiler failures, and emits an
evaluation-only receipt with source, patch, fixture and binary hashes.
Its `--source` argument selects the checkout; optional `--container` selects
an existing user-owned rootless compiler container mounting that checkout at
`/work`. It does not provision a deployment or attest the existing linked
objects, dependency versions or image provenance. Five focused tests,
including nested-checkout patch application, pass and are wired into the
ordinary CI harness checks without peer or container dependencies.

The separate MME and HSS daemons were also built from the pinned source
using the retained Meson 0.56.2 build tree and temporary rootless compiler
container. Direct S6a-only probes over both TCP and single-homed SCTP then
exited with status 0 and independently verified one request and one answer
each for AIR and ULR. These used the same no-persistence peer configuration,
tmpfs database and pre-persistence header filter. An earlier build-recipe
attempt failed to apply the fixture patch inside a nested checkout; its
full-attach executable failed and was not treated as a successful trigger.

SCTP evaluation exposed two real capture compatibility gaps. Both the
candidate image and pinned source daemons used PPID 0 on an observed DATA
chunk. RFC 6733 section 2.1.1 recommends PPID 46 for cleartext Diameter but
also describes the unspecified PPID 0; that observation alone is not proof
of an image/source mismatch. The capture filters and independent verifiers
now accept PPID 0 only under the same complete Diameter framing checks as
PPID 46. The live pcapng path also supports bundled control chunks with at
most one complete DATA chunk, retaining only compacted chunk headers and
the common-header comment, never control bodies or AVPs. The independent
verifier checks original padded chunk lengths and header offsets.
Sentinel-based tests cover both chunk orders, malformed lengths, forged
offsets, leaked control bodies, encrypted/other PPIDs and multiple DATA
rejection. Unsupported framing still fails closed. The legacy pcap path
continues to reject bundles.

Neither of those earlier successful probes traversed OpenDSC or established endpoint
Result-Codes, capture completeness sealing, two-HSS failover or any other
required local/CI scenario. The existing compiler/dependency inputs remain
evaluation-only, not a reproducible acceptance deployment. T050 and final
F7 acceptance remain open.

On 2026-11-15, rootless Podman 4.9.3 was verified on the development host.
The community `gradiant/open5gs` image at manifest digest
`sha256:012d47b034b3ace4fd2fa41e861cd2453bead9a50b12bb60f31c2c1be2209bdb`
reports Open5GS v2.8.0. Network-isolated MME and HSS invocations printed that
version but did not establish a working lab: the MME exited on unresolved SGW
configuration and the HSS could not connect to MongoDB. These were not
interoperability tests. The image's build provenance, applicable licenses,
scenario control, deployment topology and rootless network/capture boundaries
remain to be established before it is selected for acceptance.

### Open5GS image and rootless-network evaluation

The image identifies its producer as Gradiant and labels itself Apache-2.0.
The producer's public
[build recipe](https://github.com/Gradiant/5g-images/blob/2c5f4ffa236fb08f0b35869b73f865d2a082e155/images/open5gs/Dockerfile)
checks out an Open5GS version tag, and its repository is Apache-2.0. That
label does not establish the license of every component or prove that this
particular image digest was built from the reviewed source commit. Verify the
image provenance and all applicable component licenses before acceptance.
The upstream v2.8.0 annotated tag was resolved to the Open5GS commit above.

On 2026-11-15, read-only inspection of the same image found that its default
MME and HSS freeDiameter configurations load `dbg_msg_dumps.fdx` with
`0x8888`, which can dump complete Diameter messages. Its HSS configuration
also sets `No_SCTP`. Do not use these defaults for F7 traffic: provide and
verify privacy-safe configurations before sending synthetic subscriber or
authentication data, and separately verify SCTP support. The image contains
the MME and HSS daemons but no Open5GS attach-test executable.
Inspection with the network disabled showed that the HSS executable links
`libsctp.so.1`; this does not prove that the configured HSS or the host can
establish SCTP associations.
The pinned upstream
[HSS handler](https://github.com/open5gs/open5gs/blob/157f611a530e292e40ec50f9d23f0ef5d4fcd6a6/src/hss/hss-s6a-path.c)
also includes IMSIs in some warning, error and informational messages.
Removing the freeDiameter dump extension alone therefore does not establish
privacy-safe peer logging. Log configuration and any collection path must
be verified against failure as well as success cases before traffic runs.
The pinned
[MME Diameter handler](https://github.com/open5gs/open5gs/blob/157f611a530e292e40ec50f9d23f0ef5d4fcd6a6/src/mme/mme-fd-path.c)
also includes IMSIs in some informational and error messages.

An isolated startup-only probe used MongoDB 7.0.16 at amd64 manifest digest
`sha256:a3ba70fe8da14d155e158245fc89a9dd6adf92ae34976ebce24464a3c1573c78`.
After an independent database ping, an HSS with the message-dump extension
and outgoing peer removed reported initialization complete and remained
running. No subscribers or Diameter peers were configured and no Diameter
traffic was sent; this is not privacy, interoperability or scenario
evidence. The image's `DB_URI` environment variable overrode the YAML in the
first attempt: the HSS reported a database failure but exited with status 0.
Any integration must check bounded service readiness rather than relying
on the process exit code. Temporary containers, their anonymous volumes, the
network and the database image downloaded for this probe were removed.
A separate isolated probe removed the image's `No_SCTP` directive, waited
for HSS initialization, and established an SCTP transport association
from the rootless bridge namespace to that HSS. It sent no Diameter
messages. This establishes transport connectivity for this host and image
only, not SCTP Diameter interoperability or F8/F7 acceptance.
The MME also reported initialization complete in an isolated startup-only
probe with the message-dump extension and outgoing Diameter peer removed;
its SGW/SMF addresses were set to loopback placeholders. No SGW, eNodeB,
subscriber or Diameter exchange was exercised. Temporary resources were
removed.

An additional MME startup-only probe set Open5GS logging to `none`, directed
its file log to `/dev/null`, disabled Podman log persistence, removed the
message-dump extension and configured no Diameter peer. A valid configuration
produced a running process and a listening Diameter socket; an intentionally
unresolvable SGW configuration terminated and did not pass readiness. This
shows one potential no-persistence boundary for these startup paths, not a
privacy proof for subscriber traffic or a source of sanitized endpoint
observations. The integration must expose actionable failure status and
independently observed results without persisting raw peer output.
The pinned freeDiameter headers expose received/sent message hooks, which
may support a separate, strictly allowlisted observation extension without
replacing the peer's protocol implementation. That approach has not been
implemented or validated; in particular, its callback must not persist
identities, authentication material or raw AVPs and cannot be assumed to
cover failure injection or all required endpoint assertions.

A rootless Podman 4.9.3 TCP probe using two separate containers with
`slirp4netns:allow_host_loopback=true` and a host loopback listener observed
both source addresses as `127.0.0.1`. This particular topology cannot satisfy
F7's distinct source-address admission or dedicated-interface requirements.
It does not establish that all rootless Podman networking modes fail; a
different isolated, capture-capable topology must be verified.

In a second temporary probe, an internal rootless Podman bridge and a
listener entered with `podman unshare --rootless-netns` preserved distinct
container source addresses. A separate probe captured one synthetic TCP
packet on that private bridge with `tcpdump -Z root`, without writing a pcap.
The existing F7 capture session does not pass `-Z root`; its readiness,
signal handling, filtering and zero-drop sealing still need testing in this
namespace. The
containers and networks were removed afterward. These probes are not F7
scenario, SCTP, capture-filter or zero-drop evidence.

An actual `capture-session.py` probe in the rootless network namespace used
only synthetic loopback traffic. It reached readiness but failed to seal
the capture after a permission error; the synthetic AVP sentinel was not
present in the persisted output. Cleanup was also unable to stop both
child processes. A fixture-tested cleanup change now attempts both child
processes and removes the readiness marker even when one signal fails, and
reports any remaining process by PID. This does not resolve the rootless
capture permission problem or constitute zero-drop capture evidence.

Kernel audit records show that the host's AppArmor `tcpdump` profile
denied signals from the `podman` profile. A second probe confirmed this
even with `tcpdump -Z root` inside the namespace. An unprivileged controller
outside the Podman profile was able to signal a namespace capture by pidfd
without changing host policy; it piped synthetic loopback traffic through
the privacy filter and the persisted output did not contain the sentinel.
This was not an F7 capture session or an independently verified capture:
tcpdump reported 9 captured and 18 received packets despite zero kernel
drops, which fails the existing completeness gate. A production controller,
its identity boundary and complete capture-window semantics remain unproven.
In a subsequent isolated rootless bridge probe, a container sent a synthetic
Diameter-framed TCP message to a listener in the shared network namespace.
An unprivileged host-side pidfd controller stopped tcpdump; the streaming
filter and separate verifier both succeeded, and the sentinel was absent
from the filtered output. Tcpdump reported 10 captured, 10 received and zero
kernel drops. The first attempt used an incorrectly sized synthetic message
and was rejected by the filter and verifier; it was not treated as a pass.
The temporary container, network and filtered capture were removed. The
successful probe is not a sealed F7 capture window, peer scenario, SCTP test
or evidence that the actual lab lifecycle implements this controller.

The shared rootless network namespace reports effective UID 0, mapped to
the invoking unprivileged host UID. The existing CI preflight rejects UID 0,
so this topology cannot currently use `make interop-ci` unchanged. The safety
and portability of any adaptation, including the namespace and capture
privilege boundary, must be established and tested before changing that
gate. The existing physical-isolation requirement also remains in force.
The user approved permitting verified rootless user namespaces. A check of
`/proc/self/uid_map` alone is not sufficient verification: Linux documents
that it maps to the immediate parent user namespace, which may itself be
nested. Keep the existing fail-closed UID check until a trusted host-namespace
identity verification and its failure-path tests are designed.

| F7 cases | Open5GS evaluation status |
|---|---|
| I-F1-01 through I-F1-22 | Not run. Peer-specific lifecycle, negative-case control and endpoint observations require an independent driver and safe configuration. |
| I-F3-01 and I-F3-02 | Not run through OpenDSC. The S6a-only fixture now completes direct TCP/SCTP peer probes with verified AIR/ULR headers, but endpoint observations and sealed relay evidence remain unimplemented. |
| I-F4-01 and I-F5-01 | Not run. Safe peer logging, independent traffic and alarm correlation are not yet established. |
| I-F6-01 through I-F6-06 | Not run. Two distinguishable HSS connections and deterministic, independently observed failure injection are not yet established. |
| I-E2E-01 | Not run. Requires the preceding peer, relay, alarm and recovery evidence. |

The CI subset (`I-F1-01`, `I-F1-05`, `I-F3-01`, `I-F3-02`, `I-F6-01`,
`I-F6-03`) is also not run. No case is claimed unsupported merely because its
driver or isolated environment has not yet been implemented. T050 remains
open until the selected deployment's capabilities have actually been assessed
against the required cases.

R1 and commercial-only wording in the historical decisions below are
superseded by this decision; the other safety and evidence boundaries remain.

### Subsequent sealed rootless evaluation (2026-11-15)

The actual capture-session lifecycle now supports an optional host-side
rootless Podman controller. Its child waits for authorization before exec;
the controller checks pidfd identity, caller UID and owned-process ancestry
and signals the pinned child without changing host AppArmor policy.
Twelve lifecycle tests passed, including rootless success, dropped-packet
rejection and refusal of an unowned PID or unavailable rootless runtime.
This does not establish the trusted CI initial-host-namespace UID boundary.

Direct pinned-source Open5GS MME/HSS probes completed one request and answer
each for AIR (318) and ULR (316), with driver exit 0, on TCP and single-homed
SCTP. The actual capture-session filter, independent verifier and normal
SIGINT seal succeeded with matching captured/received counts and zero drops.
Private captures and seals are mode 0600:

| Transport | Private evaluation directory | Capture SHA-256 |
| --- | --- | --- |
| TCP | `interop-evidence/f7-sealed-source-eval-jmanfqr7` | `adeb9c1e4d57a09222486305a47ecac0c5ddad4beb35f58b96dce638dad4fc17` |
| SCTP | `interop-evidence/f7-sealed-source-eval-6noie474` | `e36532ffa8ef751512b58a4eee69516e2a924b1d78465954ac496da393aea0df` |

Each directory contains `capture-80.pcapng` and `.capture-80.meta.json`.
Owner-only peer configurations require
`--userns=keep-id:uid=999,gid=999` with the candidate image's UID 999;
otherwise the daemons cannot read them. Permissions were not relaxed.
No endpoint Result-Code, OpenDSC relay, failover or acceptance is inferred.

An exploratory OpenDSC relay deployment remains blocked before readiness.
Native execution inside `podman unshare` fails the intentional private-path
authority: host-root-owned ancestors appear as unmapped UID 65534.
A separate rootless carrier runs pinned host OTP with its matching loader
and libraries mounted read-only, and only the compiled application,
required project metadata and private run directory exposed. It gets past
the path/root checks but fails with
`disk_supervision_unavailable / service_unavailable`: the required
authenticated, cgroup-verified disk-supervision service is absent.
Provide a compatible supervised deployment; do not disable F5, substitute a
test service, or loosen ownership checks. Probe containers and networks were
removed; failed private evidence was retained. This carrier is not an
acceptance-ready reproducible build. T050-T053 and genuine relay/CI evidence
remain open.

### Supervised-carrier prerequisite (2026-11-15)

The existing user systemd manager reports running. A network-disabled,
rootless container launched by an owned transient user service with
`--cgroups=disabled`, `--cgroupns=host`, `--userns=keep-id` and UID 1000
reported exactly that service's user cgroup, with no nested container scope.
The probe used the already pinned candidate image, dropped all capabilities
and enabled no-new-privileges. It exited successfully; the container was
removed and the transient unit collected. This verifies cgroup inheritance
only, not the sampler's exact expected-unit, UID, PID or lock authentication.

The next Podman/private-pod and sampler-runtime prerequisite check was denied
by CLI permissions. It was not retried or repackaged. Shared private PID
visibility, authenticated sampler startup and application/relay readiness
remain unverified. A future authorized deployment must pass those existing
checks; the successful cgroup probe does not justify disabling F5, accepting
a nested cgroup, exposing the host PID namespace or claiming F7 acceptance.

### Read-only endpoint observer implementation (2026-11-15)

Independent of the denied deployment prerequisite, an opt-in freeDiameter
receive-hook extension and bounded C observer were added under
`scripts/interop/open5gs/`. The hook reads the stack's already delimited,
decrypted receive buffer without modifying messages or peer state. For S6a
answers to commands 316/318, the observer emits only a fixed event name,
command/Application-Id, Hop-by-Hop/End-to-End identifiers and the actual
base Result-Code (RFC 6733 sections 3, 4.1 and 7.1). It skips other AVP
values without copying them. Missing, duplicate, vendor-specific or malformed
Result-Code AVPs fail visibly; Experimental-Result-only answers are not
supported. Received observations do not attest later application acceptance.

The existing `build-s6a-trigger.py` supports `--observer --source PATH`
for a native, pinned-checkout build. It publishes a separate
`build/tests/attach/f7-observer.fdx` only after compilation/linking succeed,
returns source/binary hashes and always labels the receipt evaluation-only.
The extension is not enabled by default and has not been loaded into peers.
Its stdout must be consumed by an in-memory allowlisted collector, not
persisted alongside arbitrary upstream diagnostics.

The pure C observer and build failure paths are covered by the existing
Open5GS fixture governance suite, including success/error results, payload
sentinels, unrelated traffic, malformed/truncated answers, output bounds
and preservation of a previously built extension after compiler failure.
The native extension build failed on missing `gnutls/gnutls.h`.
Downloading the identified header package into private evidence storage,
without installing it on the shared host, was permission-denied and was not
retried. Extension compilation/loading, collection integration and genuine
endpoint observations remained unverified at that point. The authorized
follow-up below supersedes those deployment blockers. T050/T051 remain open.

### Authorized endpoint and relay follow-up (2026-11-15)

After the user explicitly confirmed changed CLI permissions, the previously
denied prerequisites were retried. Private GnuTLS headers enabled the native
observer build; no host package was installed. A matched native loader/library
mount supports the extension's GLIBC ABI while retaining image dependencies.
This exploratory runtime is not reproducibly pinned acceptance tooling.

Direct independent TCP and SCTP runs each completed AIR and ULR with driver
exit 0 and observed Result-Code 2001. The read-only MME receive observations
match the corresponding captured answer Hop-by-Hop/End-to-End identifiers.
Private evaluation-only observation files and genuine zero-drop seals remain
outside tracked source:

| Transport | Private evaluation directory | Capture SHA-256 |
| --- | --- | --- |
| TCP | `interop-evidence/f7-sealed-source-eval-r7skpa1n` | `6f6f69293c4915bb69305f6e76dbf1575d2482793be3e9b371190e2c41f6609d` |
| SCTP | `interop-evidence/f7-sealed-source-eval-r1v64y0_` | `753824f6495b7c1ed75c68d376a7a9ec48407a57dbb8f9beca47855e7625f8e2` |

The sampler authentication probe returned `ok` using a standalone rootless
container under its exact transient user-service cgroup; OpenDSC enters the
same private PID namespace through exec. Neither the host PID namespace nor
weakened UID/cgroup/lock checks were used. Relay startup admits all three peers.
Environmental sampling still reports `alarm_environment_sample_failed`;
authentication/readiness is not F5 health or acceptance evidence. A private
CA and hostname-verified alternate-HSS certificate resolved its distinct
identity's startup failure without disabling freeDiameter verification.

The first relay attempt exposed an ingress capability defect: registry
metadata omitted Vendor-Specific/Accounting applications and ingress ignored
the relay wildcard. Capability extraction and membership are now shared with
egress selection (RFC 6733 section 2.4). New vendor-specific and relay-only
wire regressions failed before the fix and passed afterward, alongside existing
S6a forwarding, on TCP and SCTP (three selected cases per transport).
The renderer also now publishes a complete schema-3 seed and explicit per-peer
policies limited to Application-Id 16777251, commands 316/318 and configured
origin/destination realms. Missing-policy denial remains intact.

A subsequent genuine TCP relay capture shows two requests and two answers per
command, with the primary-HSS forwarding/reverse paths and retained End-to-End
identifiers verified. The MME observer reports AIR 2001 but ULR 5012, not success.
Private directory `interop-evidence/f7-sealed-source-eval-t9jyls2o` retains
correlated endpoint observations and zero-drop capture SHA-256
`e0e41f3a06817d5879fcc13419eea725b093396e9e1b69c62f6ae01381ce9376`.
The attach fixture does not complete and is stopped at its bounded deadline.
These are failed evaluation results, not completed F7 scenarios.

Protocol-name-only in-memory decoder diagnostics identify missing/omitted
QoS-Class-Identifier and Pre-emption-Capability/Vulnerability enum domains in
the current production S6a dictionary. Its ULA validation reports 5004 for
Subscription-Data before the relay returns 5012. The scoped dictionary already
records the QoS domain as pending authoritative evidence. Official ETSI
TS 129 212 V19.1.0 PDF and matching 3GPP archive retrieval both returned HTTP
403; no enum values were guessed or validation bypassed. Source verification
and dictionary remediation remain blockers. The subsequent SCTP relay probe
stopped before traffic because sealed capture readiness failed; it is not a
passed relay or multihoming run.

The 14 Open5GS fixture tests, renderer checks, formatting, compile, xref and
Dialyzer passed. This does not supersede the complete ordered acceptance gate,
trusted CI runs, independent repeat or owner sign-off. T050-T053/T056 remain
open; session-only controllers are not the production noninteractive hook.

### Verified ULA remediation and alternate-HSS evaluation (2026-11-15)

The official TS 29.212 V19.1.0 PDF became downloadable with a standard browser
user agent. SHA-256:
`fa28d29127f0f3694bc6141c6a8e6d25607d15feb81b44a15911ebf4458213a3`.
Its clauses 5.3.17, 5.3.46 and 5.3.47 establish the QoS-Class-Identifier and
pre-emption domains. The production dictionary now includes all 26
standardized QCIs, operator-specific values 128-254, and pre-emption values
0/1 with the specified enabled/disabled meanings. Spare/reserved QCIs and
invalid pre-emption values remain rejected. The validator no longer bypasses
QCI domain checks; the separate incomplete RAT-Type domain was not changed.
A source-to-dictionary inventory comparison verified the complete QCI set.

The nested ULA and QCI decoding regressions failed before remediation.
All 15 focused dictionary/validation/optional-AVP tests pass afterward.
Formatting, compile, xref and Dialyzer also pass on pinned OTP 29.1.2.
Genuine independent TCP and single-homed SCTP relay reruns both finish with
driver exit 0, AIR/ULR Result-Code 2001 observed at the MME, two requests/two
answers per command, matching identifiers and primary-HSS forwarding/reverse
paths. Each has an independently verified, zero-drop capture-session seal:

| Evaluation | Private directory | Capture SHA-256 |
| --- | --- | --- |
| TCP relay | `interop-evidence/f7-sealed-source-eval-oykuljfq` | `044c75d1c29ee854980991be6c10bc1d80c021787b885724e0c3b8044ceef219` |
| SCTP relay | `interop-evidence/f7-sealed-source-eval-t0bahdbj` | `2deaffe3e1d984a66edbcb21d24d83b645fef9f5f8e41dcb1bb584b1d7311113` |
| TCP alternate retry | `interop-evidence/f7-sealed-source-eval-qe19j94h` | `dc02db99c614b7e7f2a137a65db8c7b784b2c46ae3a65bebbe2a90ae5f291f52` |

The alternate-retry evaluation stops only its owned primary-HSS process after
all three peers are admitted, uses a configured 500ms per-peer deadline and
resumes that process during cleanup. It does not modify peer protocol code,
host networking or existing processes. For AIR and ULR, the capture verifies
three requests/two answers, the original and primary sends with T clear,
alternate sends with T set, preserved End-to-End identifiers and actual
alternate-HSS return paths. Both MME results are 2001 and the driver exits 0.
This is timeout-driven retry evidence, not transport-loss/recovery or a
completed I-F6-03 acceptance case.

The equivalent SCTP timeout probe has driver exit 0 but fails the capture/
privacy-filter pipeline. No valid seal or passing retry result is claimed;
its failure remains for investigation. Baseline SCTP relay evidence above
does not substitute for that failed case or optional multihoming.

These results supersede the ULA/source-download and baseline capture-readiness
blockers above, not the full F7 acceptance gates. Session-only controllers
remain evaluation artifacts; complete case controls, production hook, pinned
runtime/dependency provenance, alarm sampling, trusted CI, independent repeat
and owner sign-off remain outstanding.

### SCTP retry capture follow-up (2026-11-15; evaluation only)

Two further single-homed SCTP primary-timeout probes completed with driver
exit 0, independently observed MME AIR/ULR Result-Code 2001, three requests
and two answers per command, initial T clear, alternate T set, retained
End-to-End identifiers and actual alternate-HSS return paths. Their captures
passed the independent privacy verifier and have matching hashes and genuine
zero-drop capture-session seals:

| Evaluation | Private directory | Capture SHA-256 |
| --- | --- | --- |
| SCTP alternate retry | `interop-evidence/f7-sealed-source-eval-edf9wuvu` | `e76f49d84d10bdc36c02cd00e78650cbb9126515af56789f45f631c2830157c4` |
| SCTP alternate retry repeat | `interop-evidence/f7-sealed-source-eval-9mtg1kqt` | `6cadc1bad2cf521e0221f2f723cb5716ac36973488c22bf4c4f97c7d8338b367` |

An intervening repeat completed its driver but was rejected because capture
completeness could not be established, rather than privacy filtering. It
has no valid seal and is not promoted to a passing evaluation. The exact
failing statistic was not exposed by that version of the diagnostic.
Capture-session errors now distinguish incomplete diagnostics, missing
statistics, drops, unmatched captured/received counts and an empty window
using fixed, payload-free reasons. Filter stderr is bounded and only known
fixed reasons may be surfaced; arbitrary or oversized output remains generic.
All original completeness, framing, privacy and process-authority gates remain
intact. Three existing failure-path tests reproduced the missing completeness
diagnostics before the change; all 14 lifecycle tests pass afterward.

The first probe after the reason-specific completeness diagnostics succeeded;
the next stopped at database readiness before capture or traffic. No failing
counter has yet been observed with the new diagnostics, and neither capture
repeatability nor the database failure's cause is established. No packet
framing support was expanded based on speculation. Owned containers and
networks were cleaned up, including after the unsuccessful probes.

These are timeout-retry evaluations, not transport-loss/recovery, optional
multihoming, completed required scenarios or independent developer repeat.
T050-T053 and all remaining F7 acceptance gates stay open.

### Owned recovery and base answers (2026-11-15; evaluation only)

The earlier database-readiness failure was investigated with separately owned,
network-disabled MongoDB containers and bounded pings. Both the existing
256 MiB database tmpfs and a 512 MiB comparison reached readiness; no database
error or tmpfs-exhaustion diagnostic was observed. Logs were consumed only in
memory and reduced to fixed diagnostic categories. Subsequent full probes also
reached database readiness. The earlier cause remains unknown; no capacity
change, host package installation or shared-resource cleanup was justified.

A session-only recovery control stops only the owned primary-HSS container,
waits for its peer-down event, triggers AIR/ULR through the alternate HSS,
restarts that same container, waits for fresh primary admission and triggers
both commands again through the primary HSS. The verified version explicitly
configures startup grace 0ms and raise/clear debounces 500ms using the existing
F5 bootstrap settings, without changing production defaults. It waits for
fresh, non-replayed `peer_down` alarm raise and clear events rather than
mistaking startup transitions for this withdrawal. Preliminary probes using
default alarm timers completed relay recovery but did not establish alarm
transitions and are not used as alarm evidence.

TCP and single-homed SCTP both completed the verified recovery probe with
two successful driver invocations, four independently observed AIR/ULR answers
total, all Result-Code 2001, and four requests/four answers per command across
the two relay stages. Each stage retains its own End-to-End identifier and
uses only the expected HSS forwarding/reverse path; initial sends have T clear.
Ordered primary down, alarm raise, primary up and alarm clear observations are
recorded in owner-only `recovery-evaluation.json`, alongside the capture hash
and configured alarm timers. This is controlled withdrawal/recovery, not
in-flight transport-failure retry or completed I-E2E-01 acceptance.

The C observer and Python pre-persistence parser now additionally accept
CEA (257), DWA (280) and DPA (282), only with Application-Id 0, per RFC 6733
sections 5.3, 5.5 and 5.4. Output remains limited to common-header identifiers
and one actual base Result-Code. Identity, capability, Disconnect-Cause and
subscriber AVP values are not copied. Wrong command/application combinations,
malformed/truncated results, private output fields and requests remain
rejected or ignored as appropriate; the existing S6a path is preserved.
Two new tests failed before implementation; all 16 fixture/observer tests pass.
The native extension was rebuilt using the already retained private GnuTLS
headers, after a missing-header failure; no host package was installed.
Its evaluation-only binary SHA-256 is
`6ced20cb232272b020a241fafca658b3e2aaed6e45c4ef1ae56d3e51abc6f01a`.

A separate bounded base-lifecycle probe configures the independent MME
TwTimer to 6 seconds (the pinned freeDiameter parser requires greater than
5), waits for an actual DWA and then gracefully stops only the owned MME.
TCP and SCTP each independently observe CEA/DWA/DPA Result-Code 2001 and
correlate every observation's command, Hop-by-Hop and End-to-End to the actual
captured answer delivered to the MME. AIR/ULR also complete with 2001. The
owner-only `base-endpoint-observations.json` records this timer and the
strictly allowlisted observations; it does not attest unobserved capabilities,
other peer roles, negative cases or all Disconnect-Cause variants.

All four selected captures passed the independent privacy verifier and have
genuine zero-drop seals with matching hashes:

| Evaluation | Private directory | Capture SHA-256 |
| --- | --- | --- |
| TCP withdrawal/recovery with alarms | `interop-evidence/f7-sealed-source-eval-rs9jbbnl` | `c4c567b6df5d4fe0d949e04e3e9abe6061843155e117d3f93f4eb4c4e16eb7f7` |
| SCTP withdrawal/recovery with alarms | `interop-evidence/f7-sealed-source-eval-yytwjiwm` | `f447e6dad697fa419dcf39b74ead8edf13df8bb78894d7c1311e29a369341ec1` |
| TCP base lifecycle | `interop-evidence/f7-sealed-source-eval-5r7meyno` | `d51bd48898c3ca4c77b1d78dfa57f65e548f28479eb5af0e4339ff59f3ee5554` |
| SCTP base lifecycle | `interop-evidence/f7-sealed-source-eval-buz1o_fd` | `c8ad87cb47912f6561df2869798031ede15e4b8da416c37ea48b0035f3d1572a` |

The earlier intermittent completeness rejection remains unresolved; supported
framing and statistics gates were not weakened. Environmental alarm sampling,
complete required-case controls, reproducible runtime/dependency provenance,
production hook, trusted CI, independent developer repeat and owner sign-off
remain open. These session controls are not the production VENDOR_HOOK;
no F7 acceptance task is marked complete from the probes.

Post-change validation passes all 16 observer/fixture tests, all 14 capture
lifecycle tests, formatting and all nine documentation CT cases on pinned
OTP 29.1.2. Independent re-verification confirms all four selected captures'
hashes, zero-drop seals, observation schemas and owner-only file permissions.
The remote interop workflow now reports active, superseding its earlier 404.
The repository runner inventory remains zero; no CI workflow was dispatched
and rootless success/induced-failure evidence remains pending.

### Independent admission rejections (2026-11-15; evaluation only)

A bounded session-only control sends an actual independent MME CER with an
unconfigured source, mismatched expected host, mismatched expected realm or
an outbound-configured MME arriving on a sibling managed HSS listener.
The direction control deliberately leaves the outbound remote port unavailable
and includes that port in capture scope. No attach driver or application
traffic is started. Existing rejection and TCP/SCTP connection oracles are
reused; their expected reasons are not relaxed.

All four controls now pass on TCP and single-homed SCTP: independently received
CEA Result-Code 3010, captured CER/CEA flags and matching identifiers, the
expected payload-free rejection event, no MME admission and captured transport
closure before deliberate owned MME shutdown. Observer readers are drained
before final validation; every received observation must be CEA 3010.
The latest private record retains `closed_before_owned_stop_us` so cleanup
cannot be mistaken for rejection-induced closure. This covers the evaluated
negative admission controls under RFC 6733 section 5.3.1, not all F1 lifecycle
or F7 acceptance cases.

The initial TCP direction evaluation in
`interop-evidence/f7-sealed-source-eval-zqg344lk` failed strictly: CEA 3010
was correct, but the event classified a configured outbound identity as
`unknown_address`. It was retained as failed evidence, not promoted to a pass.
Managed admission candidates contain only their endpoint generation's peer,
so the outbound identity was absent from the rejection classifier.
Two owning registry regressions reproduced the diagnostic failure before
the correction. Already-denied requests now consult matching current outbound
identities solely for rejection reason/context, while reservation candidates,
sibling inbound isolation and retiring-generation fencing remain unchanged.
Ambiguous matches do not select an arbitrary diagnostic peer.
All 75 registry tests pass, including TCP/SCTP outbound recognition, mismatched
identity, sibling inbound denial, valid endpoint admission and retirement
checks. Formatting, compilation, xref and Dialyzer pass on pinned OTP 29.1.2.

| Evaluation | Private directory | Capture SHA-256 |
| --- | --- | --- |
| TCP unknown source | `interop-evidence/f7-sealed-source-eval-5_3e6qn3` | `105f82089bfb362825d5d2526feb42b30d6d5f1493422132b5ac4df1fef998a8` |
| TCP host mismatch | `interop-evidence/f7-sealed-source-eval-bv7r6hz8` | `5ca3e48fae0f9d563e815916d601c5dd15fd82d329a78c23573f2d2e803e5fe0` |
| TCP realm mismatch | `interop-evidence/f7-sealed-source-eval-cfh9ahlq` | `83f407964e03b9b9598396adbbbee8f7197b24edf48a3f8ec3b6f4912a0edb36` |
| SCTP unknown source | `interop-evidence/f7-sealed-source-eval-jg6_kzj8` | `db40a72a95cc1d3aa51d1f302ae6ee567df282539867b8ae7d2a45ff8af0f1a3` |
| SCTP host mismatch | `interop-evidence/f7-sealed-source-eval-9c7t3_bc` | `fb6c05151df19852827454bd396a6651ad936528a5711f33acbf9012970c2404` |
| SCTP realm mismatch | `interop-evidence/f7-sealed-source-eval-3em6zebz` | `e96b615ef28d2aaf3d94a10062795c343d2b1ba1debe68bd60e5b304af910a05` |
| TCP wrong direction, corrected | `interop-evidence/f7-sealed-source-eval-lh0kylns` | `1b6e1ffb11f04de107d89d0aac4288c7a310a92e5cdad2ee8193be8cdfb7f1ec` |
| SCTP wrong direction, corrected | `interop-evidence/f7-sealed-source-eval-65aab398` | `5f2dcb703d1a346d0156298d3eaf7ed5e1a837b01bb52766c580d188a574e2fe` |

Both corrected direction captures were independently re-verified for privacy,
hashes, zero-drop seals, exact private record/observer schemas, identifiers and
per-connection closure before the retained owned-stop timestamp. Directories
are mode 0700 and capture/seal/observation files mode 0600. No evaluation
containers or non-default Podman networks remain. Thirteen selected existing
admission/capabilities/transport oracle tests passed; a positive TCP relay also
passed after the shared capture-finalization refactor.

The controllers and records remain evaluation-only, not canonical scenario
records or the production VENDOR_HOOK. T050/T051 and all remaining acceptance
tasks stay unchecked. Intermittent capture/database causes, environmental
sampling, remaining controls and in-flight transport-failure retry, reproducible
provenance, trusted CI, live multihoming, independent repeat and sign-off are
not established by these successes.

The initial final formatter/documentation CT rerun was denied by the CLI
permission gate and was not retried until explicit user authorization.
After authorization on 2026-11-15, formatting and all nine documentation CT
cases passed, clearing that validation blocker. Compile/xref/Dialyzer and the
latest 75 registry tests also passed. The six earlier admission records were checked against their
documented hashes and zero-drop seals, and `git diff --check` passed.
No implementation extension hooks were registered.

### In-flight AIR transport-loss retry (2026-11-15; evaluation only)

A bounded session-only control pauses only its owned primary HSS, starts the
independent attach driver, waits for primary AIR forwarding and then kills
that owned HSS. The final proof requires the actual captured primary request
to precede the kill request and captured transport closure to precede the
alternate request. A forwarding log alone cannot establish an in-flight
request. The configured attempt deadline is 5000ms, distinct from the earlier
500ms timeout control; the failover event must say `connection_failure`,
not `answer_timeout`.

Three preliminary TCP attempts retained failed evidence in
`interop-evidence/f7-sealed-source-eval-55o4ihcz`,
`interop-evidence/f7-sealed-source-eval-l_ecc0lm` and
`interop-evidence/f7-sealed-source-eval-6l2uen4w`. They never reached the loss
control because the required debug forwarding events were filtered. Later
attempts completed the driver through ordinary timeout retry, which was not
accepted as transport-loss evidence. None has a passing loss-evaluation record.

The logging investigation found that F4 startup intentionally installs the
info level, overriding a rendered kernel debug level. The production default
and renderer were therefore left unchanged. The F7 owned-node evaluation,
and the actual lab's post-application-start expression on every restart,
now explicitly enable debug after startup. Existing payload-free formatting
and safety filters remain installed. A focused local-harness regression
executes that actual expression after `opendsc_log:configure()` and verifies
that both required routing event levels are allowed. It failed before the
fix; the full local lifecycle suite passes afterward.

TCP and single-homed SCTP each now complete a genuine AIR connection-failure
retry, with three AIR requests/two answers, initial T clear, alternate T set,
retained End-to-End and correlated Hop-by-Hop/return paths. Both independent
MME AIR and ULR results are 2001. The subsequent ULR uses the already healthy
alternate directly with T clear, two requests/two answers; this is not ULR
in-flight retry evidence. Primary peer-down and the five required ordered
selection/forwarding/failover events are present. This follows RFC 6733
section 5.5.4, without claiming AVP preservation or canonical I-F6-03 acceptance.

| Evaluation | Private directory | Capture SHA-256 |
| --- | --- | --- |
| TCP in-flight AIR loss | `interop-evidence/f7-sealed-source-eval-gvzwav3j` | `4dc550e7abf33adf7d5038ca7d6e74c0843479c477cef054bee2d9a358ffd4fd` |
| SCTP in-flight AIR loss | `interop-evidence/f7-sealed-source-eval-zcyt9iae` | `7ced7ae9ec4296b39f9eb7457b4c24d9f3bdf9a9a3e2c27878ac751c5ed105fe` |

The owner-only `inflight-loss-evaluation.json` binds the capture hash, actual
endpoint observations and primary/loss/alternate timestamps. Both captures
were independently re-verified for privacy, hashes, zero-drop seals, schemas,
identifiers, closure ordering and 0700/0600 directory/file permissions.
Four focused session-only assertion tests cover successful TCP/SCTP proof,
a primary request captured only after loss, timeout misclassification and
cleanup closure too late to explain retry. They do not attest independence;
the actual peer probes supply the evaluation evidence.

No evaluation containers or non-default Podman networks remain.
At this AIR-loss checkpoint, ULR in-flight retry and the production
deployment/hook, complete case controls, AVP preservation, reproducible
provenance, environmental sampling, trusted CI, optional live multihoming,
independent repeat and owner sign-off remained outstanding. The separate
ULR follow-up below does not close T050 or the acceptance tasks.

Post-change validation passed the local lifecycle suite, scenario-dispatch
suite, ordinary CI harness contract, shell syntax checks, formatting and all
nine documentation CT cases on pinned OTP 29.1.2. The owned regression crash
dump was removed; failed evaluation evidence was retained. No implementation
extension hooks were registered.

### Gated ULR transport-loss retry (2026-11-15; evaluation only)

The optional `--ulr-gate` fixture adds a bounded NAS-driver barrier immediately
before Security Mode Complete, after the independent MME has completed AIR.
It emits only the fixed `F7_TRIGGER_ULR_READY` marker and waits up to 5000ms
for a one-byte `C` release. Timeout, invalid release and controller closure
fail-stop; it neither implements Diameter nor inspects or prints AVPs.
The builder stages the additional patch/header and publishes a separate
`attach-s6a-ulr-gate` target with source and binary hashes. The baseline
`attach-s6a` binary remains unchanged.

Native compilation initially lacked development headers; the cached pinned
runtime image also lacked a compiler. The user selected private restoration,
not host package installation. A normal private installation required 243MB
with only about 341MiB free on the shared host, so it was not performed.
Instead, signed APT metadata and package verification supplied a RAM-backed
SDK in an owned rootless container. GCC 10.2.1 and development/runtime packages
matched Debian 11's installed libc 2.31-13+deb11u14, talloc 2.3.1-2+b1,
Mongo/BSON 1.17.6-1+deb11u2, YAML 0.2.2-1, SCTP 1.0.18+dfsg-1 and GnuTLS
3.7.1-5+deb11u10. Package indexes, archives and extracted SDK lived in bounded
tmpfs; only small development-link aliases used the disposable container's
writable layer. No host package was installed, runtime library upgraded or
authentication/freshness check disabled. The container and RAM SDK were
removed after the successful build. This restores an evaluation compiler,
not acceptance-ready reproducible dependency provenance.

The gated binary SHA-256 is
`429f5a149e3e9863073ec5c8daeb7624ce5d325aa3c40b30cb25cf44df60a152`.
The unchanged baseline SHA-256 is
`a24d461ea1d9878106dfd362423d8b25530894159f5f5212114d056c6332361d`.

The session controller waits for the exact marker and independently observed
AIR 2001 before pausing only its owned primary HSS. It then releases the
native driver, waits for primary ULR forwarding and kills that owned HSS.
The 5000ms relay-attempt deadline is unchanged. Final evidence requires the
actual captured ULR to precede the kill request, closure to precede alternate
forwarding, `connection_failure`, initial T clear, retry T set and retained
End-to-End/correlated Hop-by-Hop identifiers, per RFC 6733 section 5.5.4.
AIR remains an ordinary successful primary relay, not an AIR retry used as
a substitute for ULR evidence.

Three preliminary TCP attempts remain in
`interop-evidence/f7-sealed-source-eval-b91gff2w`,
`interop-evidence/f7-sealed-source-eval-aa4w37_h` and
`interop-evidence/f7-sealed-source-eval-o4_dpq8k`, without passing loss records.
The first exposed premature primary suppression before AIR. The next two
used a readiness deadline shorter than upstream `app_initialize()`'s fixed
5000ms startup wait. The controller now allows bounded 18-second startup,
then a separate two-second observation deadline inside the native barrier.
Neither the native five-second release limit nor the upstream startup was
weakened.

| Evaluation | Private directory | Capture SHA-256 |
| --- | --- | --- |
| TCP in-flight ULR loss | `interop-evidence/f7-sealed-source-eval-_w516jgh` | `99fa895f7b28b54ed3cbf5bd30da43f9957115fe25fb7adeaaeeca272da70936` |
| SCTP in-flight ULR loss | `interop-evidence/f7-sealed-source-eval-u78j0yw6` | `c2341094a83130c494bd76e4b4d74dfb1db6ede3712eedc602cdea64603b6abb` |

Both complete with three ULR requests/two answers and two AIR requests/two
answers; the independent MME receives AIR/ULR 2001. Owner-only loss records
bind the gated binary, capture hash, endpoint observations and loss ordering.
Both new ULR and both previous AIR captures were independently re-verified
for header-only privacy, hashes, zero-drop seals, exact sidecar/observation
schemas, configured endpoints, ordinary exchange paths, identifiers, closure
ordering and 0700/0600 permissions. The ULR recheck also requires captured
AIR completion before the primary ULR.

All 20 fixture/observer/native-barrier tests and seven session loss-verifier
tests pass. The new verifier cases failed before command-specific ULR support;
AIR wire evidence, timeout classification and cleanup-only closure cannot
prove ULR retry. No owned evaluation/compiler containers or non-default
Podman networks remain.

T050/T051 and acceptance tasks remain open: complete required scenario
coverage, the production noninteractive deployment/hook, AVP preservation,
reproducible provenance, environmental sampling, trusted CI, optional live
multihoming, independent repeat and owner sign-off are still outstanding.

### Operator-managed peer setup (2026-11-16; exploratory)

The operator confirmed an isolated, synthetic-data lab and manually managed
external peers. A primary HSS CER and an operator-supplied alternate HSS CER
were inspected in memory for capability IDs; the latter's source and identity
matched the configured alternate. Numeric capability lists were recorded only
in the ignored private configuration. The supplied raw packet output and
temporary probe programs were removed.

The initially observed HSS Origin-Hosts were identical. After the operator
reconfigured the alternate, a temporary OTP Diameter listener restricted to
its configured source verified the new identity. A subsequent probe on its
assigned TCP listener observed peer-up. The private configuration now uses
the distinct observed identity, and local preflight passed at that time. These short-lived
probes do not verify OpenDSC admission, sealed captures, endpoint application
results, peer build provenance or any F7 scenario. The manually controlled
deployment has no integrated noninteractive hook, and the repository runner
inventory remains empty; T050, T051 and acceptance remain open.

A subsequent local `make interop` attempt exited 2 during result initialization
before peer startup or capture: the reported four-component HSS product
versions match the result validator's IPv4-shaped privacy filter. The operator
confirmed the two product builds and the alternate build was corrected in the
ignored configuration; no result manifest or capture was created. A separate
non-root capture-access check failed with `Operation not permitted` even after
the operator reported capture readiness. Preflight now rejects IPv4-shaped
metadata explicitly, including the reported four-component builds; a
privacy-safe representation of the actual builds remains unresolved.
Preflight does not prove capture readiness; neither privacy filtering nor
capture requirements were relaxed.

### Selected-peer hook readiness (2026-11-16)

The pinned Open5GS source/image and AGPL-3.0 reference are now stated in the
local quickstart and runbook, along with an explicit warning that the
evaluation trigger is not the full-matrix `VENDOR_HOOK` and is not the current
CI deployment. The configuration example carries the same limitation.

A prior non-sensitive inspection of the owner-only local configuration found
it properly mode 0600, but with no configured executable `VENDOR_HOOK` and
incomplete observed peer build metadata. The repository currently has zero
trusted interop runners. Thus T051's selected deployment, configure/trigger
operations, bounded lifecycle and local/CI identity cannot be implemented or
verified against the available authorized environment. The direct-probe
controller covers only scoped evaluation cases; treating it as the full hook
or inventing observations for unsupported cases would violate independence
and evidence contracts. No peer deployment was started.

On 2026-11-16, the focused local lifecycle, scenario-dispatch, rootless CI,
trusted-workflow and Open5GS fixture/barrier checks passed, as did shell
syntax, formatting and all nine documentation tests. The workflow-contract
tests still verify that missing runner/peer prerequisites fail closed. These
checks do not unblock T025/T032 or make T051/T052 complete. T051/T052/T053,
the independent runs/repeat, clean-source dependency audits and owner
sign-off remain open.

## R1 Independent implementation

- **Decision:** Use the MME and HSS supplied by the commercial EPC core. Record
  the EPC product/build and the versions of its MME, HSS, and Diameter stack
  independently in each run result.
- **Rationale:** These are the explicitly selected independent
  implementations. Project-owned loopback peers cannot satisfy F7's
  interoperability gate.
- **Alternatives considered:** Reuse the OpenDSC test peers or a different
  open-source Diameter implementation. Rejected for the F7 acceptance run
  because neither verifies interoperability with the specified commercial
  stack.
- **Constraint:** Vendor images, VM disks, license material, and vendor
  configuration remain outside the repository. The lab must not bypass or
  redistribute vendor licensing.

## R2 Local orchestration and opaque vendor interface

- **Decision:** Make is the single local entry point (`make interop`).
  Vendor-specific provisioning and scenario triggers are supplied through
  operator-owned, gitignored configuration or documented manual checkpoints;
  Make targets coordinate readiness, OpenDSC setup, capture, collection,
  teardown, and result generation without depending on an undocumented
  vendor API.
- **Rationale:** The EPC can be delivered as vendor containers or lab VMs, and
  this project cannot assume a particular product's lifecycle interface.
- **Alternatives considered:** Hard-code Docker/Compose commands or a
  hypervisor/vendor API. Rejected until a specific product and supported
  provisioning contract are selected.
- **Operational rule:** An operator-confirmed action is not by itself a pass.
  The expected wire and OpenDSC evidence must also be observed. Missing
  automation or readiness is a visible blocked result, not a success-shaped
  fallback.

## R3 Lab addressing, readiness, and repeatability

- **Decision:** Keep the MME and each HSS endpoint on distinct, fixed source
  addresses on a host-only or otherwise isolated lab network. Preflight
  verifies listener/address configuration, required peer readiness,
  evidence-directory permissions, and ignored private configuration before
  starting a case.
- **Rationale:** F1/F8 inbound admission matches configured identities and the
  actual source address; NAT or shared source addresses can invalidate that
  test. The F7 quickstart already uses distinct MME/HSS source addresses.
- **Decision:** Use a fresh UTC/run-id evidence directory and bounded
  readiness deadlines. Start capture before any peer connections; stop
  captures and collect logs on both success and failure. Do not rely on fixed
  sleeps as readiness proof.
- **Decision:** The F6 failover case requires two independently configured,
  eligible HSS peer endpoints (primary and alternate). If the commercial EPC
  lab cannot provide both, mark that scenario blocked rather than claim
  failover from the single-HSS topology in the older runbook.

## R4 Capture privacy and format

- **Decision:** Keep packet captures as per-run `.pcapng` files locally or as
  synthetic-data CI artifacts, referenced by the Markdown feature report.
  Never commit captures, raw journals, private configuration, vendor images,
  or real identities.
- **Decision:** Captures are header-only: retain link/network/transport
  metadata and the Diameter common header, and truncate before AVPs. Record
  Result-Code and other AVP-level assertions separately in sanitized scenario
  results. Verify capture truncation with representative messages, including
  AIR/AIA, before treating a capture as safe.
- **Framing limits:** The pcapng stream filter and separate verifier accept
  Ethernet with up to two VLAN tags, unfragmented IPv4, TCP anchored by SYN,
  and complete single-chunk SCTP DATA messages using Diameter PPID 46. TCP
  header splits and coalesced messages are represented by header fragments
  and original payload offsets in pcapng packet comments, without generating
  synthetic packets. SCTP fragmentation or bundled chunks, retransmissions,
  gaps, unanchored traffic, unsupported links and malformed/truncated frames
  fail the capture rather than guess. IPv4 and TCP options are zeroed. The
  legacy-format filter rejects header-split and coalesced messages. These
  limits can block a commercial run; synthetic fixtures are not commercial
  acceptance evidence.
- **Rationale:** Header fields prove command, flags, correlation identifiers,
  and transport behavior while excluding subscriber and authentication AVP
  payloads. The project privacy policy forbids capturing authentication
  material in clear and requires identifiers to be protected.
- **Alternatives considered:** Full-payload pcap. Rejected because S6a
  authentication and subscriber data may be present even in a test exchange.
- **Retention:** Local evidence remains in the gitignored evidence directory
  with restrictive permissions. CI artifacts contain synthetic-only data,
  an allowlisted result manifest, and header-only pcaps; upload them even on
  failure, with the repository's pinned artifact action and short retention.

## R5 Rootless CI subset

- **Decision:** `make interop-ci` runs only the commercial MME/HSS scenarios
  that work in an unprivileged Linux CI job. It uses the same independent EPC
  stack as the local lab, and does not silently substitute OpenDSC test peers
  or a different implementation.
- **Decision:** The job must not use `sudo`, host-network changes, or
  privileged containers. Use high ports and isolated user-owned networking.
  Header-only capture may use a network namespace or rootless container with
  only the minimum scoped packet-capture capability. Preflight verifies the
  runner supports this mode; unsupported capability, unavailable vendor
  artifacts, or license access is a blocked/error result, not a pass.
- **Decision:** Restrict the job to trusted revisions on a dedicated,
  isolated runner. Do not make commercial lab access or vendor credentials
  available to untrusted pull-request code.
- **Coverage:** Exercise F1 capabilities/admission/watchdog/disconnect cases
  that can run rootlessly, ULR/ULA, AIR/AIA, unknown-peer rejection, and F6
  retransmission to an alternate HSS with T set. SCTP is local-lab-only unless
  the CI environment independently satisfies F8's kernel and capability
  prerequisites.
- **Evidence:** Upload only the run result, sanitized logs/transcript,
  manifest, and verified header-only captures. Fail upload when the required
  record or capture is absent. Never upload local external-lab evidence.
- **Important limit:** Application-level traces can support assertions but
  are not wire-capture evidence. CI must not claim a capture-backed pass
  unless it actually produced and verified the header-only pcap.

## R6 Report model and F7 record

- **Decision:** The per-feature result record is `docs/interop/F7.md`.
  Preserve the existing `docs/interop/mme-hss.md` as historical detailed
  evidence and cross-link it rather than discarding or rewriting its dated
  observations.
- **Decision:** The report contains placeholders only: peer product and
  version/build, OpenDSC revision/runtime, transport, scenario outcome,
  result-code/flag observations, and capture file or artifact reference.
  Real identities, endpoint addresses, and raw evidence stay outside tracked
  documentation.
- **Rationale:** This meets the requested `docs/interop/<feature>.md` layout
  while retaining prior F7 worktree evidence and privacy boundaries.

## R7 Standards and outcome oracle

- **Decision:** Preserve existing F1–F6 case requirements in
  `docs/interop/runbook.md`; map each result to its acceptance case rather
  than introducing new Diameter semantics.
- **Failover oracle:** RFC 6733 §5.5.4 requires the retransmitted request to
  carry the T flag after link failover; its End-to-End identifier is retained
  and Hop-by-Hop may change. The first transmission has T clear. F6 FR-003
  permits a direct Destination-Host connection failure to enter the matching
  route pool; direct-host timeout and Result-Code do not trigger failover.
- **Result rule:** A scenario passes only when the expected wire/header
  evidence, the separately observed AVP/result evidence, and OpenDSC logs,
  alarms, and routing outcomes agree. Peer-side diagnostics are recorded as
  unavailable when the vendor stack does not expose them; they are never
  inferred.
- **Traceability:** The F7 runbook already separates F1 admission/watchdog/
  disconnect, F3 ULR/ULA and AIR/AIA, and F6 realm/host/failover scenarios.
  Update the failover case to use two HSS endpoints and assert T-bit behavior.

## R8 Optional independent SCTP multihoming assessment

- **Approved scope:** Optional local independent MME/HSS interoperability,
  including primary-path failure and recovery on the same SCTP association.
  This is not an association-only test, a synthetic F8 regression, or a
  replacement for baseline TCP/single-homed F7 acceptance.
- **Implemented harness:** A separate Make target, two-network isolation
  preflight, dual-address F8/F10 rendering, bounded hook operations and a
  private supplementary oracle. Trigger output is schema-validated before
  persistence. The oracle joins verified SCTP verification tags/ports and
  correlated ULR/AIR headers across primary/secondary/recovered traffic with
  peer-up address lists and ordered path-down/path-up events. Reconnection,
  duplicate exchanges, unsuccessful endpoint results, nonzero capture drops,
  missing session seals and mismatched collection hashes cannot pass.
- **Pinned-source assessment:** In the reviewed freeDiameter revision
  `539ca5f2ded19413b756544ef8538755e9792877`, `libfdcore/fdd.y` appends repeated
  `ListenOn` directives to local endpoints and repeated `ConnectTo` directives
  within one peer block to remote endpoints. `libfdcore/sctp.c` binds address
  arrays with `sctp_bindx`, connects with `sctp_connectx`, obtains local/remote
  address arrays and subscribes to `SCTP_PEER_ADDR_CHANGE`. It enables SCTP
  heartbeats. These are concrete source-level multihoming capabilities,
  **not** evidence that the configured Open5GS deployment survived failover.
- **Deployment requirement:** The Open5GS candidate needs two internal
  rootless bridges, dual network attachments for OpenDSC/MME/both HSS roles,
  repeatable sanitized endpoint result observations and scoped reversible
  primary-path controls. Keep interfaces up and capture processes alive while
  interrupting a path. Repeated S6a-only triggers through OpenDSC, alternate-HSS
  behavior and path recovery have not been verified; a capable hook is not
  yet integrated. Do not claim those unsupported/unexecuted controls work.
- **Validation:** Ordinary fixture checks validate the runner, schemas and
  positive/negative oracle behavior, including independent pcapng verification.
  Fixture session receipts are not genuine capture-session acceptance
  evidence. All focused F7 shell/Python harness suites passed, including the
  nine multihoming tests and actual F10 dual-address schema rendering.
  `rebar3 fmt --check` and all nine `opendsc_docs_SUITE` cases passed on pinned
  OTP 29.1.2. The final targeted rerun covered overlapping-network rejection,
  log/capture tampering and stale observations. `git diff --check` passed.
  No independent multihoming run has occurred, and no evaluation containers
  or non-default Podman networks remain.
- **Remaining F7 gates:** T050 still needs full required-scenario capability
  assessment and acceptance-ready pinned build provenance; T051/T052 still
  need the independent hook and its trusted rootless capture lifecycle.
  Actual local/CI runs, clean-source repository/dependency gates, independent
  repeat and owner sign-off remain outstanding. Host-side pidfd signalling
  from the direct probe is not integration of the real capture-session API or
  proof of the trusted host-UID boundary.
