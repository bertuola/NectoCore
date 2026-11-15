# F7 interoperability lab: research and decisions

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
