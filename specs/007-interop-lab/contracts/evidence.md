# F7 Result and Capture Contract

This contract governs optional external-peer run records and artifacts.
Required F7 acceptance is established separately by local synthetic/loopback
tests and repository governance checks. External evidence is optional or
historical, and synthetic test results do not prove independent
interoperability.

## Feature report

The canonical report is `docs/interop/F7.md`. It contains:

- For an optional external run, independent peer product/build, MME and HSS
  roles, and actual Diameter stack versions when available. Missing external
  metadata prevents that external report from claiming completeness; it does
  not affect F7 acceptance.
- OpenDSC version, commit, worktree state, OTP/rebar versions, transport,
  run id, and run time.
- Per-scenario status, expected and observed message/Result-Code/flag
  outcome, safe OpenDSC log/alarm/routing references, and a capture reference.
- A capture/manifest SHA-256 or CI artifact reference; no sensitive identity
  or address.
- Explicit blocked/not-run reasons, outstanding cases, and sign-off status.

Prior detailed observations in `docs/interop/mme-hss.md` are preserved as
historical evidence and linked from the F7 report. They are not silently
reclassified as accepted-release results.

For machine validation, each reviewed run is also represented once in a
visible JSON code block between `<!-- opendsc-interop-record-v1 -->` and
`<!-- /opendsc-interop-record-v1 -->`. The block is immediately preceded by
`<!-- example: illustrative; reason: sanitized run record -->`; register its
line in the documentation inventory. Its `run` object contains the run's
complete public metadata, including separately recorded MME and HSS builds
and stack versions. Its `scenarios` array contains each case's status,
interval, expected and observed outcome, sanitized log references, capture
references and reason. It omits `configuration_ref` and all private
configuration. The verifier compares the record to the validated manifest and
rejects missing, duplicate, malformed or mismatched run records. Adding a
record does not replace earlier records.

## Run directory and manifest

Local run artifacts are stored under
`interop-evidence/<feature>-<UTC timestamp>-<run-id>/`, which is gitignored
and owner-readable only. Files use scenario names, for example
`I-F1-01.pcap`, `I-F6-03.pcap`, `result.json`, and sanitized logs.

Run IDs are reserved durably in the owner-only
`interop-evidence/.used-run-ids/` authority before a result is initialized.
The directory and its sibling `.registry-established` sentinel must be
retained and backed up when runs are archived or removed; an ID remains
reserved even when initialization fails after reservation. The sentinel
prevents automatic recreation of a lost registry even if no run directories
survive. Every result update also requires its intact reservation. Use a fresh
ID after a failed reservation or initialization.

Loss of the registry requires operator recovery from a trustworthy, complete
backup; it cannot be reconstructed from surviving run directories alone.
`results.sh restore-registry EVIDENCE_ROOT` reads a JSON object with an
absolute `backup_directory` and `confirmed_trustworthy: true` from standard
input. The backup must be an owner-only registry directory with intact,
owner-only reservation files. Recovery checks all surviving run records but
cannot detect omitted IDs for deleted runs; the operator must confirm the
backup includes those reservations before invoking it. It refuses to overwrite
an established registry. An interrupted recovery blocks all registry use and
can be resumed with the identical backup. A damaged recovery marker requires
operator investigation and restoration from a trusted complete backup.

The manifest records run metadata and, for every scenario, its status,
expected/observed safe protocol fields, event references, capture path and
SHA-256, and any block/failure reason. It never contains private endpoint
values, credentials, subscriber identifiers, raw AVP values, or
authentication data.

The owner-only `.peer-observations.json` sidecar snapshots the operator-
observed MME, primary-HSS, and alternate-HSS Origin-Host/Origin-Realm values
and their real address/port plans for that run. `result.json` binds the
sidecar's fixed relative path and SHA-256, but does not contain its values.
Initialization and the pass gate validate its ownership, mode, schema,
peer/port correspondence, and hash. The canonical report and CI artifact
allowlist exclude the sidecar and its values.

After a run is terminal, `results.sh review RUN_DIRECTORY` writes an atomic,
owner-only `report-review.md` containing the exact sanitized JSON record used
by the canonical report verifier. The runner prepares this block for review
but does not edit `docs/interop/F7.md`; the operator must review and add it
without overwriting earlier records.

Initialization checks the supplied commit and clean/dirty state against the
local Git checkout, including untracked files that Git does not ignore.
This is a point-in-time checkout observation, not proof of the deployed
binary, peer implementation or later checkout state.

Before a scenario begins, the runner snapshots the current peer configuration
inside its owner-only run directory. The private snapshot and its hash are
bound to that case, so later configuration changes cannot alter a previous
result. The manifest contains only the snapshot's relative filename and
hash, never its contents. Snapshots are private inputs and must not be staged
or uploaded as CI artifacts.

CI uploads an explicit allowlist from the current run only, even when tests
fail. It includes the manifest, sanitized test/log output, and verified
header-only captures generated with synthetic test identities. It excludes
private configuration, hidden files, full-payload pcaps, old run directories,
and vendor images. Artifact upload uses the repository-pinned action and
short retention.

## Packet capture privacy boundary

Capture files are valid pcap/pcapng artifacts with packet bytes truncated
before the first AVP. They may include link, IP, TCP/SCTP, and the 20-byte
Diameter common header only. AVP payloads, including Origin-Host/Realm,
Session-Id, User-Name, Result-Code, authentication vectors, location data,
and unknown AVPs, must not be present in persisted capture files.

For the live pcapng format, TCP packet bytes stop at the transport header.
SCTP retains the DATA chunk header or, for supported control chunks, only the
four-byte chunk header; control bodies, including cookies and addresses, are
removed. The live pcapng filter supports bundled control chunks and at most
one complete DATA chunk per packet. It retains only the ordered, compacted
chunk headers; the declared original chunk lengths preserve their wire
offsets for independent verification. Multiple DATA chunks, unknown chunk
types and incomplete chunk boundaries are rejected. The legacy pcap filter
continues to reject bundled chunks.
Complete, unfragmented cleartext SCTP DATA may use PPID 46 or the
unspecified PPID 0 described in RFC 6733 section 2.1.1. Both require the
same valid Diameter common header and matching message/chunk length before
any bytes are persisted. Encrypted PPID 47 and other PPIDs are rejected.
An unanchored, payload-free TCP reset is retained only when the reverse
connection's SYN was captured; it does not anchor later TCP payload.
Each packet's `opendsc-diameter-header-v1` comment records observed
common-header fragments as hexadecimal bytes and their offsets in that
packet's original TCP or SCTP user payload. This preserves separately
observed headers even when a TCP packet coalesces messages, without inserting
synthetic packets or retaining intervening AVPs. The independent verifier
reconstructs the stream boundaries from packet metadata and these comments.
Ordinary packet dissectors will not display the comment bytes as TCP payload.
For SCTP, the offset is relative to byte 16 of the first original chunk;
control chunks preceding DATA contribute their full original padded lengths.
This keeps an unbundled DATA header at offset zero.

The capture pipeline filters packet bytes **before persistence**. It tracks
the framing and message boundaries needed to retain only transport metadata
and Diameter common-header bytes, including TCP segmentation and coalescing
and SCTP chunk boundaries. It accounts for variable link, IP and transport
headers. A frame whose safe bytes cannot be determined is not persisted; the
affected capture and scenario fail closed. Raw or temporarily unfiltered
capture bytes must not be written to a pcap, journal, trace or other file.

Negative wire assertions require a completed capture session covering the
entire scenario interval. The session seals a hash-bound private marker only
after a normal stop, a successful privacy verification, zero reported packet
drops and matching captured/received counts. Missing or unverifiable capture
statistics fail closed. A bounded deadline prevents an abandoned session from
remaining active indefinitely; its expiry does not create a completion
marker. Log windows must likewise cover the complete scenario interval.

The implementation must document the framing it supports and test the
pre-persistence filter with representative TCP/SCTP frames, malformed or
truncated input and AVP sentinel bytes. An independent verifier checks the
persisted artifact and fails closed when it cannot establish that no AVP
bytes were stored. Verification after writing is defense in depth, not a
substitute for filtering before persistence. An unverifiable artifact is not
accepted or uploaded, and the scenario evidence gate fails.

Result-Code and AVP-level assertions are made at the trusted test endpoint
and written as an allowlisted, sanitized result. This structured observation
is supplementary and must not be mislabeled as packet-capture data.

For F4, `scripts/interop/log-schema.py` can audit one private raw JSON event
supplied on standard input. It checks the complete current envelope and
selected peer-up, routing and unknown-peer rejection fields without printing
event values. `collect-logs.sh` records the raw and sanitized file hashes and
collection interval only after the interval has ended and journal collection
has succeeded without warnings. `results.py` can validate selected raw
references against that hash-bound sanitized stream and the scenario
interval. For `I-F4-01`, selected peer-up, ULR/AIR route, and unknown-peer rejection
events are correlated with configured endpoints, exchange identifiers, and
the complete header-only capture. Every recognized F4 event in the scenario
window must be referenced. The selected-event audit rejects unexpected
fields, known never-log keys, and unbounded reason details. The sanitized
event writer also validates its complete output schema: published strings
are restricted to fixed event, level, peer, state, reason, route, and timestamp
allowlists; other published values are bounded protocol numbers or booleans.
This constrains the published log artifact, but does not prove that the private
raw journal contains no sensitive values or that journal access was complete.
The capture/log join is limited to the defined F4 exchanges; neither check
authorizes overall F7 acceptance.

## Publication boundary

- Never commit `.pcap`, `.pcapng`, raw journals, private configuration,
  vendor runtime images, VM disks, or credentials.
- Public Markdown contains placeholders for real addresses, identities, and
  vendor-restricted details.
- A local pcap reference is a gitignored path; a CI pcap reference is a
  run/artifact identifier. A missing capture is not a pass.
- Run a content/privacy scan before any evidence is copied to documentation
  or uploaded as a CI artifact.

## Optional SCTP multihoming supplement

`multihoming-result.json` is a private supplementary record, never a baseline
`run-result.json`, CI artifact or canonical F7 acceptance claim. It always
contains `profile: optional-sctp-multihoming` and `f7_acceptance: false`.
Success requires all three roles (MME, HSS, HSS_ALT), each with command codes
316 and 318 in phases primary, secondary and recovered. Endpoint observations
contain only phase, command code, End-to-End identifier and Result-Code;
2001 is required. The source attestation is `independent-mme-hss`, not proof
of independent provenance or overall F7 acceptance.

The two header-only pcapng files are `capture-90.pcapng` and
`capture-91.pcapng`, sealed by the existing capture-session implementation.
Each matching request/answer pair must have the expected address direction,
Application-Id 16777251, correlated Hop-by-Hop/End-to-End identifiers, T clear,
fixed ports and stable nonzero SCTP verification tags across all three
phases. Verification tags come from the independently verified SCTP common
header; they are not inferred from configuration or endpoint claims.
Duplicate observed exchanges, reconnection, missing address observations,
missing primary path-down/path-up transitions, unsuccessful endpoint results,
unverified frames and unsealed/nonzero-drop captures cannot pass.

Reuse `collect-logs.sh` for hash-bound private raw/sanitized logs and interval
receipts; capture and collection intervals must cover the observation.
Selected peer-up and path events receive the existing full-envelope and
bounded-detail schema audit. As with the F4 baseline, this is a selected-event
audit, not a blanket privacy or completeness proof for the private journal.

## Optional rootless capture backend

The leading `--podman-rootless` capture-session flag changes only execution
and signal control. The host-side controller authorizes the owned child by
pidfd identity, caller UID and process ancestry before permitting capture.
All existing readiness, privacy verification, normal-SIGINT, interval,
packet-count and zero-drop requirements still apply. Authorization failure
or unsuccessful cleanup is an error, never a completeness seal.

A seal from this backend does not attest the trusted CI host-UID boundary,
independent build provenance, endpoint Result-Codes or scenario acceptance.
Direct peer probes remain evaluation-only even with genuine session seals.
