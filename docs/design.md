# NectoCore design document

Dec 20, 2026 · @Stefano Bertuola

## Summary

NectoCore is an open-source 4G and 5G core on Erlang/OTP, built as one platform (the necto\_core application) hosting many network functions. Resiliency and hot standby are core features: stateful functions keep their sessions across a node failure or a planned switchover.

The main design choices for review:

- **One new repository** for the platform, the protocol stacks and the BEAM network functions, created from OpenDSC with its history. OpenDSC, NeXgenCore and NeXgenDiameter are archived once the Diameter agent runs from it. The user plane lives in a separate repository.
- **Hot standby by design.** Every application declares its redundancy mode and the class of each piece of state. Replicated state (mode C) is built with the first stateful function, the ePDG, not after the other platform features.
- **Three layers with one direction:** network functions use stacks and Core, stacks use Core, Core uses neither. Functions talk to each other only through their 3GPP interfaces, with an optional internal transport when co-located.
- **Light governance:** move-only changes proven by unchanged tests, behaviour changes through full Spec Kit.

This document supersedes the roadmap in the earlier plan documents. The platform decisions from “NeXgenCore review: decisions so far” stay the baseline and are summarised in Platform services.

## Goals, scope and constraints

**Goal:** a full 4G and 5G core, control plane on the BEAM, deployable from an all-in-one private network node up to distributed pairs, with session-preserving failover.

| Area | In scope | Not in scope (now) |
| --- | --- | --- |
| EPC and non-3GPP access | DRA/DEA (existing), ePDG, 3GPP AAA server, MME, SGW-C, PGW-C, HSS, PCRF | Lawful interception (decide in or out before the first session-holding function ships) |
| 5GC | AMF, SMF, AUSF, UDM, UDR, PCF, NRF, NSSF; later NEF, SMSF, SEPP, CHF | Roaming via SEPP until 5GC basics work |
| User plane | PFCP control (N4, Sxb) from the BEAM | The UPF and SGW-U/PGW-U themselves: separate repository, not Erlang |
| Platform | The 20 decided areas (Platform services), plus hot standby | Kubernetes as a supported target; containers for labs and CI only |

**Constraints:**

- Ubuntu 26.04.1 LTS, x86\_64, Erlang/OTP 29, Elixir for management and web, no Node.js toolchain.
- Apache-2.0 licence for the whole repository (OpenDSC ADR-0001).
- The 3GPP and IETF specifications are the source of truth; reference projects show one reading of them, not the right one.
- One developer working with GitHub Copilot CLI and Spec Kit: the process must keep approvals and evidence work small.

## Repository organisation

One repository holds the platform, the protocol stacks and every BEAM network function. Most changes cut across these (a GTPv2-C fix touches MME, SGW-C, PGW-C and the ePDG; a Core contract touches every function), and the product ships as profiles of one tree.

```
apps/core/     necto_core, necto_mgmt, necto_web
apps/stacks/   necto_diameter, necto_gtpv2c, necto_pfcp, necto_s1ap, necto_ngap, necto_nas, necto_sbi
apps/nf/       necto_dra, necto_epdg, necto_aaa, necto_mme, necto_smf, necto_amf, ...
releases/      dra, epdg, epc, 5gc, all (relx profiles)
test/          cross-function and pair tests (failover, mixed versions, interop)
docs/          adr/, operations/, ledger.md
```

Rules, enforced by an xref layer check in the build:

1. `nf` may call `stacks` and `core`; `stacks` may call only `core`; `core` calls neither.
2. A network function never calls another function’s modules. Functions talk through their 3GPP interfaces, so each one can be tested alone, replaced by a third-party function, or moved to its own repository later.
3. Code generated from ASN.1 (S1AP, NGAP), Diameter dictionaries and the 3GPP OpenAPI files is produced by the build, not committed.
4. Module and application names use the `necto_` prefix.

**Versioning:** one release version for the tree. OTP relups still upgrade per application: a release in which only the SMF changed reloads only the SMF’s modules.

**CI:** pull requests build and test the touched applications and everything that depends on them; the full suite, Dialyzer and fuzzing run nightly.

**When to split:** move `core` and `stacks` to a platform repository if others consume them; move a network function out if it gets its own team or release schedule. Rule 2 keeps either split mechanical.

**User plane:** UPF and SGW-U/PGW-U go in a separate repository (eBPF/XDP, VPP or DPDK, to decide), connected over PFCP like any external peer.

## Resiliency and hot standby

Every session-holding function runs as an active/standby pair with replicated state. A failure or a planned switchover keeps the sessions; peers see at most a reconnect of their TCP or SCTP association to the same floating address.

*Diagram: The standby already holds the sessions when the active fails (active/standby pair · replication, mate link, witness)*

Peers · eNodeB, gNB, HSS, PGW, other functions\
Floating address\
serves now\
after takeover\
Node A: active · ePDG and AAA: active · Serves the sessions · Streams every change · Core · Roles, health, address mover\
Node B: standby · ePDG and AAA: standby · Applies the stream · Holds the same sessions · Core · Roles, health, address mover\
Replication stream\
per application, TLS\
Heartbeats on two paths\
multihomed SCTP\
Configuration sync\
TLS distribution\
Gateway witness · Asked only if all paths fail

In mode C, each application streams its replicated tables to its mate. On takeover the standby takes the floating address; UDP flows carry on, and TCP or SCTP peers reconnect to the same address.

### Redundancy modes

Each application declares in its manifest which modes it supports; the deployment document picks one per application and, where applicable, names its mate (decisions 1, 1b).

| Mode | Behaviour | Typical use |
| --- | --- | --- |
| A: independent actives | Both nodes serve; peers balance and fail over themselves | DRA, NRF, stateless proxies |
| B: active/standby, no state | Floating address moves; sessions are re-established | Functions whose state is cheap to rebuild |
| C: active/standby, replicated state (hot standby) | Floating address moves; the standby already holds the sessions | ePDG, AAA, MME, SGW-C, PGW-C, AMF, SMF, PCRF/PCF |

The DRA uses mode A: both nodes serve independently, and peers fail over themselves. The DRA re-routes across multiple configured peers on answer timeouts or configured result codes, using `routes` settings `failover.on_timeout` and `failover.result_codes`.

Mode B uses the mode C active/standby mechanisms without replication. Mode C is the default for any function that holds sessions. It is built with the ePDG, the first such function.

### State classes

Each table an application owns is declared in its manifest with one class:

- **replicated:** streamed to the standby (UE contexts, sessions, bearers, PDU sessions, allocation blocks, restart indicators).
- **rebuildable:** derived again after takeover (peer tables, discovery caches, routing caches).
- **local:** never replicated (sockets, per-node counters).

An undeclared table fails the build (manifest rule). This makes the replication cost of each function visible in review.

### Replication (proposal)

- The active node applies a change, then appends a change record (table, key, operation, value, sequence number) to that application’s stream. The standby applies the records in order.
- Each application has its own replication connection over TLS on the mate-link network, separate from configuration sync, with flow control. Lag is measured in records and milliseconds and raises an alarm above a threshold.
- **Asynchronous by default** (decision 12a): replies are not held for the standby, so a crash can lose the last few changes.
- **Acknowledged tables:** a table can be declared “standby acknowledges before reply” where losing a change would break peers, such as allocation blocks. Cost: one mate round trip on those transactions only.
- **Catch-up:** a new or restarted standby takes a snapshot, then the stream. It reports standby-ready (decision 20b) only once caught up; an unready standby is promoted only by an operator’s explicit force.
- **Versioned records:** every table’s record format has a version, and N and N+1 must read each other’s records (upgrade rule).

### Identifier allocation

TEIDs, SEIDs, UE IP addresses, GUTI/M-TMSI and charging IDs are allocated from blocks. Reserving a block is an acknowledged change; allocations inside it are asynchronous. After takeover the new active starts after the last reserved block, so no identifier is reused even when the last allocations were lost.

### Takeover sequence

1. **Detection:** heartbeats on at least two mate-link paths, the gateway witness when all paths fail (decisions 1e, 1f), and node health (20b).
2. **Promotion, per application:** stop applying the stream, arm timers from replicated deadlines, take the floating addresses with gratuitous ARP and unsolicited Neighbour Advertisement (1d).
3. **Transports:** TCP and SCTP associations cannot move between hosts, so Diameter, S1AP, NGAP and SBI peers reconnect to the floating address. UDP protocols (GTPv2-C, PFCP, GTP-U) carry on.
4. **Restart indicators stay unchanged:** the GTPv2-C Recovery restart counter, the PFCP Recovery Time Stamp and the Diameter Origin-State-Id are replicated and kept. Peers then see a path interruption, not a restart, and keep their sessions instead of deleting them.
5. **In-flight requests:** a request the old active received but never answered is lost; peers retransmit by their protocol timers. The new active must recognise duplicates by replicated sequence or transaction numbers where the protocol needs it.

### 5GC resilience options

3GPP also defines NF sets, binding indications and contexts kept in a UDSF (TS 23.501 on NF and NF service resilience, TS 23.527 on restoration). Pair replication comes first because it works the same for EPC, 5GC and all-in-one nodes. NF sets come later for scale-out, as a second backend of the same replication behaviour.

### Targets

Mode A targets are set by already configurable Diameter timers and route failover (decision 6a). Mode C targets for detection time, takeover time, maximum replication lag and the share of sessions kept are to be decided before R2 (open decision 6b). They decide whether acknowledged tables are needed beyond allocation blocks.

### Verification gates

- **Mode A failure suite** in `test/` (R1): exercise node loss, peer loss, answer timeouts and re-routing across peers.
- **Mode C failure suite** in `test/` (R2): kill the active node, kill one application, cut one mate-link path, cut all paths, fill the disk, step the clock. It runs under load from synthetic peers, UERANSIM and SIPp, and measures sessions kept and takeover time.
- **Mixed-version pair:** the previous release tag and the current head run as a pair, with switchover in both directions. A release gate from the first mode C function on.
- **Planned switchover:** drain and switchover as used by the pair upgrade (decision 10b).

## Platform services

The platform decisions from the 11 December review stand unchanged. In short:

| # | Area | Decision |
| --- | --- | --- |
| 1 | Redundancy | Modes A, B and C per application; Core’s own role state machine, address mover, dual-path heartbeats, gateway witness, no preemption; multihomed SCTP mate link plus TLS Erlang distribution for sync |
| 2 | Packaging | Profiles of Core plus applications; a bootstrap package, then release tarballs applied by Core’s upgrade manager; containers for labs and CI only |
| 3 | Networking | nmstate with NetworkManager, network contexts as VRFs, layer-2 floating addresses first, BGP later |
| 4 | Application model | Static JSON manifest per application; administrative and operational states; drain, stop, start at runtime |
| 5 | Configuration | One versioned deployment document for all nodes; JSON Schema 2020-12; candidate, validate, diff, commit; mate sync with divergence handling |
| 6 | Logging | Core-owned event envelope mapped to OpenTelemetry; journald locally; Fluent Bit for delivery |
| 7 | Alarms | 3GPP TS 28.532 model; mate’s alarms shown read-only; parent-child correlation |
| 8 | Audit | Every state change and sensitive read; hash chain with signed checkpoints; prompt remote shipping |
| 9 | Observability | Prometheus endpoint, fixed-cardinality labels; OTLP traces; trace context between functions only with trusted peers |
| 10 | Backup and upgrade | Scheduled encrypted backups to SFTP or S3; pair upgrade orchestrated by Core; N and N+1 interoperate |
| 11 | Management | REST plus Server-Sent Events, pair addressing, a command-line client, then an interactive CLI |
| 12 | State replication | Asynchronous pair replication, Raft later for small consistent data (made a core feature here, see Resiliency) |
| 13 | Certificates and secrets | Internal CA for the deployment’s own links; envelope-encrypted secret fields, node key sealed to the TPM |
| 14 | Web | Phoenix LiveView in steps: dashboard, operations, configuration |
| 15 | Northbound FCAPS | Deferred; SNMPv3 traps, the 3GPP fault MnS and VES kept open |
| 16 | Performance management | Measurements declared in manifests; Prometheus now, SNMPv3 MIB as a second path |
| 17 | Node protection | Core load manager, per-application memory limits, admission classes with priorities |
| 18 | Trace | 3GPP management-based trace (TS 32.421/32.422) with expiry, audit and masking |
| 19 | Identity and roles | Local users, OpenID Connect, LDAP next; five roles grantable per application |
| 20 | Time and health | chrony generated by Core, no going active unsynchronised; live, ready and standby-ready checks per application |

The full wording, with the reasons, is in the earlier plan document’s section “NeXgenCore review: decisions so far”.

## Protocol stacks and communication between functions

A stack is a library that provides instances; a network function owns its instances: identity, peers, transports, network context (decision 4b). Functions reach each other only through their stacks.

### Stacks needed, and where each comes from

| Stack | First user | Starting point | To decide |
| --- | --- | --- | --- |
| Diameter | DRA (exists) | OpenDSC code, OTP `diameter`, existing dictionaries | Whether SWm, SWx and S6b dictionaries exist (OpenDSC spec 024) |
| IKEv2, IPsec, EAP-AKA | ePDG | Not on the BEAM: strongSwan | Patched strongSwan with its own protocol, or unmodified strongSwan through VICI and RADIUS |
| GTPv2-C | ePDG (S2b), later MME, SGW-C, PGW-C | TS 29.274 | Reuse an Erlang library (licence of `gtplib` unverified) or build |
| GTP-U | ePDG | Linux kernel `gtp` module, driven over netlink | Same for PGW-U tests until the user plane exists |
| PFCP | SMF, SGW-C, PGW-C | TS 29.244 | Reuse or build |
| S1AP, NGAP | MME, AMF | OTP `asn1` (PER) from the 3GPP ASN.1 | Generated in the build |
| NAS (EPS, 5GS) | MME, AMF | TS 24.301, TS 24.501 | Build; security algorithms through OTP `crypto` |
| SBI | 5GC functions | HTTP/2 server and client, models from the 3GPP OpenAPI files | Library choice; code generation |

Native code policy (open decision 8): a crash in a NIF stops every function on the node. Proposal: OTP `crypto` and `asn1` only inside the BEAM; anything else native runs as a separate OS process (port) or an external daemon, as strongSwan and the kernel GTP module do.

### Internal transport for co-located functions (proposed decision 4d)

The calling function’s code is the same whether its peer is remote or on the same node; the stack’s routing picks the transport per peer.

| Level | Skips | Keeps | Use |
| --- | --- | --- | --- |
| 1. Loopback socket | The physical network | Everything, including encoding | Default (decision 4b) |
| 2. In-VM transport with encoded messages | Sockets, kernel, TCP/SCTP, TLS | Encoding, decoding, all protocol checks | Diameter first: OTP `diameter` accepts custom transport modules |
| 3. Decoded messages as Erlang terms | Also encoding and decoding | Message content, routing, timers, errors | SBI, where JSON over HTTP/2 costs most |

Rules:

- The internal path uses the same admission control, overload handling (DOIC, SBI overload), metrics, traces and audit as the external one; captures encode messages only when a capture runs.
- A local peer can be down, draining or standby; routing then falls back to the remote mate.
- Local SBI traffic is trusted only when the configuration says so; OAuth2 and topology hiding apply otherwise.
- The choice is per peer in the deployment document (`transport: local`).
- Each stack’s Common Test suites run on both paths with identical expected results.
- Between nodes, only standard interfaces: no Erlang distribution between functions for signalling.

Start at level 1, measure, and add level 2 or 3 per stack where the numbers justify it.

## Host and node

| Item | Design | Status |
| --- | --- | --- |
| Operating system | Ubuntu 26.04.1 LTS, x86\_64; one VM or server, one Core per host | Decided (2c) |
| Swap | Off on every node. Memory pressure shows as alarms and per-application limits (17a) instead of paging; no latency spikes in the BEAM | Proposed rule for the bootstrap package |
| Disk layout | Separate filesystems so that a full capture or backup area cannot stop audit or configuration commits. Proposal: `/` (OS and releases under `/opt/nectocore`), `/var/lib/nectocore` (deployment document, state, keys), `/var/log/journal` (journald, audit namespace included), `/var/lib/nectocore/spool` (Fluent Bit buffer, captures, local backups) | Open decision 4 |
| Encryption at rest | Secret fields encrypted (13b), backups encrypted (10a). Disk encryption (LUKS on `/var/lib/nectocore`, unlocked by the TPM) not decided | Open decision 5 |
| Time | chrony configured by Core; applications go active only when synchronised (20a) | Decided |
| Networking | nmstate with NetworkManager; VRFs per network context; floating addresses through a Core-owned macvlan (3a, 3b) | Decided |

The NexGenCore-old storage profile (raw NVMe only, no LVM, a separate witness disk) is not reused: tamper evidence for audit now comes from the hash chain, signed checkpoints and remote shipping (8b), not from disk topology.

The development host’s encrypted swap, set up by an agent for a one-off archive task, is to be switched off; it was never a product decision.

## Development process and governance

Every pull request is one of two classes. Approvals happen at a few fixed gates, not at every command.

| Class | Covers | Proof | Spec Kit |
| --- | --- | --- | --- |
| Move | Relocating, renaming, splitting modules and applications; a registration behaviour that replaces a direct call with the same result | Rename map in the pull request; tests unchanged after applying it; full suite and layer check green | Not needed; the pull request lists the ledger lines it closes |
| Behaviour | Anything an operator, peer, application or test can observe | Tests written first; operator-contract changes listed; docs in the same pull request | `specify`, `plan`, `tasks`, `analyze`, `implement` |

When unsure, a change is a behaviour change.

**Not gates:** evidence files, protected or immutable tags, SBOMs, exact SHA pins, parity runs per increment. The OpenDSC 526-case baseline runs once, when the `dra` profile replaces the OpenDSC release. Dialyzer and fuzzing run nightly and report.

**Constitution:** one constitution for the repository, with a Platform part, one part per stack and network function, and the two change classes. It merges the NeXgenCore 2.0.0 and NeXgenDiameter 3.0.0 drafts and adds three principles:

- **Hot standby by design:** every application declares its redundancy modes and the class of every table; session-holding functions support mode C.
- **Interfaces only between functions:** no function calls another’s modules; co-located traffic uses the stack’s internal transport.
- **Reference code rule:** no code copied or closely translated from GPL, AGPL or BSL projects; Apache-2.0 code ported with its notice.

Principles tied to a feature (manifests, one door for management, upgrade safety, hot standby) apply from the increment that builds it.

**Orchestration:** Spec Kit workflows drive the process, run through Copilot CLI.

- *Move workflow:* shell steps for the rename script, `scripts/check.sh` and the unchanged-test check, one gate before the pull request.
- *Behaviour workflow:* `specify` then a gate; `plan`, `tasks`, `analyze` then a gate; `implement`, tests and a review prompt, then a final gate.
- *Agents:* planner (read-only), implementer (edits), reviewer (read-only, a different model from the implementer).
- *Parallel work:* background sessions in separate worktrees, for example one per in-tree split.

**Fewer approvals:** a launcher script `scripts/agent.sh` starts Copilot CLI with an allow-list (`write`, `rebar3`, `mix`, `erlfmt`, `scripts/check.sh`, `git`) and a deny-list (`git push`, `rm`, `sudo`). Pushing and merging stay manual. Development runs in a dev container or WSL2, which the SCTP tests need anyway and which makes broad approval safe.

**Agent scope:** each session works in one area of the tree, with instructions naming what it may touch and which workspace repositories are reference-only.

## Migration and increment order

The new repository starts from OpenDSC with its history, finishes the platform/Diameter split in place, and then builds resiliency before the wider platform features, because hot standby is a core feature.

| # | Increment | Class | Done when |
| --- | --- | --- | --- |
| M0 | Create the repository from OpenDSC at `19c65ec` with history; line-ending rules; ledger; constitution; `scripts/check.sh`, `scripts/agent.sh`, the two Spec Kit workflows. Freeze OpenDSC, NeXgenCore and NeXgenDiameter | Move | Suite green in the new repository |
| M1 | Break the 5 remaining platform-to-Diameter calls with registration behaviours (configuration schema contributions, backup items, state-table owners) | Move | No platform-to-Diameter call in xref |
| M2 | Done 23 December 2026. Platform in `apps/core` (`necto_core`, `necto_log`); Diameter protocol library (dictionaries, validators, backend contract, DOIC helpers, SCTP parameters, capture codec) in `apps/stacks/necto_diameter`; the DRA in `apps/nf` with its names kept until C2. Configuration stays with the DRA; core reaches it through `necto_config_provider` | Move | Test counts unchanged at every step; layer check with no exceptions |
| M3 | Place the unchanged management app and backup CLI under `apps/nf`; defer the platform management split to C1, with management resources declared in the manifest | Move | Management tests green |
| M4 | Done 24 December 2026. The DRA release replaces the OpenDSC release; installer and units move in | Move | Release built from `releases/dra` and checked on every PR |
| C1 | Manifest and application runtime, including redundancy modes and state classes (reuse `nexgen_manifest` from the NeXgenCore archive) | Behaviour | Undeclared use fails the build |
| C2 | Deployment document, JSON Schema, candidate and commit, mate sync of configuration. Renames the DRA application `opendsc` to `necto_dra` with a `sys.config` migration; the DRA tests move into it | Behaviour | DRA runs from the deployment document |
| R1 | DRA as mode A: two independent nodes from one deployment document; failure suite for node loss, peer loss, answer timeouts and re-routing; first external interop against an external MME/HSS lab | Behaviour | Both nodes serve; the failure suite and external interop run pass |
| C3–C6 | Event envelope, 3GPP alarm model, audit chain, metric declarations | Behaviour | Each with its own spec; can run in parallel with R2 |
| R2 | Mode C framework: multihomed SCTP mate link and dual-path heartbeats, role state machine, floating addresses, split-brain rules and gateway witness, no preemption, health and time checks; replication streams, acknowledged tables, catch-up, allocation blocks, restart indicators kept, failure suite with a test application. Mode B uses the same active/standby mechanisms without replication | Behaviour | Test application keeps all sessions across takeover |
| S1 | Diameter endpoint API: peer management, transport and the diameter service move from the DRA into necto\_diameter, with no DRA concepts; SWm and S6b dictionaries added | Behaviour | The DRA runs on the endpoint API with its suite green |
| D1 | ePDG and 3GPP AAA on mode C: strongSwan, GTPv2-C (S2b), kernel GTP-U, SWm, SWx, S6b | Behaviour | VoWiFi attach survives a switchover under load |
| R3 | Pair upgrade with the mixed-version gate (2b, 10b) | Behaviour | N and N+1 pair passes switchover both ways |
| E | Remaining platform features in the decided order: networking, packaging, backup v2, certificates and secrets, management v2, identity, load and admission, web, trace | Behaviour | Per feature spec |
| F | EPC functions (MME, SGW-C, PGW-C, HSS, PCRF), then 5GC functions, each on mode C where it holds sessions | Behaviour | Per function spec |

What moves in from the old repositories, beyond OpenDSC: `nexgen_manifest`, `nexgen_application_runtime`, the audit chain and the configuration transaction ideas from the NeXgenCore archive branch (for C1, C2, C5); the source and test inventories and xref reports from NeXgenDiameter (for the ledger and the M2 order); the NexGenCore-old items already listed for reuse. Everything else stays in the archived repositories.

## Backlog from OpenDSC specifications

The OpenDSC open-task report classifies tasks from their text, not from an independent implementation audit. The archived specifications are reference material, not executable plans. Paths in the task descriptions below are historical.

- **002 Governance and CI:** cancelled, replaced by the NectoCore constitution.
- **009 TLS identity:** carry the remaining work into E.
- **016 REST backend interface:** undecided.
- **023 Gy/Ro online charging:** carry into F or cancel; decision open.
- **024 EPS AAA interfaces:** carry into S1/D1.
- **026 DOIC overload control:** carry remaining tasks into S1.

Other tasks classified functional in the report, preserved individually:

- **012 T088** ([source](archive/opendsc-specs/012-s6a-proxy-screening/tasks.md#L399)): Complete the current research verification register's conditional audit in `specs/012-s6a-proxy-screening/research.md` and affected command/role tests in `src/diameter/opendsc_s6a_validation.erl`, `test/diameter/opendsc_s6a_validation_tests.erl` and `test/routing/opendsc_routing_SUITE.erl` under FR-005. For each predicate record source clause/release, grouped path, trusted/observable inputs, all permitted/prohibited alternatives, exact result/Failed-AVP rules and decoded/live-wire no-forward/no-retry evidence. Keep unresolved applicability visibly open; do not infer AIR intent, RAT or subscriber history. Review the whole reachable closure, not only listed representative gaps.
- **012 T100** ([source](archive/opendsc-specs/012-s6a-proxy-screening/tasks.md#L453)): Obtain and record standards-reviewer dispositions for every open V001-V010 predicate in `specs/012-s6a-proxy-screening/research.md`; complete the remaining reachable conditional/value-rule audit and affected command/role decoded and live-wire evidence only where sources establish applicability. Preserve unresolved trusted-context inputs and owners without inferring AIR intent, RAT context or subscriber history per FR-005, US3/AC4 and SC-003 (partial). Reviewer direction recorded 2026-11-25: when an open predicate's applicability cannot be established from the request and trusted context, accept and log a payload-free exception; do not infer missing context. V001 unknown sender type is specifically accept-and-log. Obtain reviewer direction before adding a rejection solely for an open point.
- **012 T104** ([source](archive/opendsc-specs/012-s6a-proxy-screening/tasks.md#L460)): Resolve the remaining standards-reviewer dispositions and conditional/value-rule closure carried forward from T088 and T100: classify every V001-V010 predicate with its source clause, trusted context, disposition for unavailable inputs, and affected command/role evidence; implement only substantiated rules per FR-005, US3/AC4 and SC-003 (partial).
- **014 T033** ([source](archive/opendsc-specs/014-topology-hiding/tasks.md#L160)): Document schema-5 configuration, key generation, restrictive file permissions, rotation, retention, backup/restore, and key-loss behavior in `docs/installation.md`, `docs/operations/lifecycle.md`, and `docs/security/threat-model.md`.
- **014 T034** ([source](archive/opendsc-specs/014-topology-hiding/tasks.md#L161)): Add `-moduledoc` and `-doc` coverage, including `## Configuration` sections where applicable, to new public modules in `src/diameter/opendsc_pseudonym.erl`, `src/diameter/opendsc_topology_hiding.erl`, `src/diameter/opendsc_pseudonym_keys.erl`, `src/alarms/opendsc_pseudonym_health.erl`, and `src/state/opendsc_pseudonym_store.erl`; verify with xref and strict ExDoc.
- **014 T054** ([source](archive/opendsc-specs/014-topology-hiding/tasks.md#L265)): Diagnose the failure marker and stall observed in the pinned full EUnit run, resolve any F14-caused defect, and rerun the full suite with a recorded result per T037, T044, T050, and SC-001 through SC-008 (partial).
- **017 T034** ([source](archive/opendsc-specs/017-metrics-pcap-tracing/tasks.md#L190)): Include active configured command identities in the version-consistent metrics snapshot and enforce command retirement during scrape or reporter cleanup; test retired commands while their peer and application remain active per FR-003 and SC-012 (partial). The current implementation requires `dict/0`, but the existing bootstrap contract accepts dictionaries without it; preserve that contract or explicitly resolve the incompatibility before closing this task.
- **019 T038** ([source](archive/opendsc-specs/019-cx-ims-interface/tasks.md#L131)): Write failing real F17 integration cases in `test/diameter/opendsc_cx_privacy_SUITE.erl` for SCTP Cx flows in masked and authorized audited time-limited subscriber-unmasked modes, persisted pcapng and decoded structure, actual exported traces, logs and bounded metrics, unchanged live wire traffic, expiry and fail-closed persistence.

## Reference projects and licence rules

Five open-source cores in the workspace serve as design references. Their licences decide whether they can also be a source of code for an Apache-2.0 project.

| Project | Language and scope | Licence | Use in NectoCore | Most useful for |
| --- | --- | --- | --- | --- |
| open5gs | C; EPC and 5GC in one repository, a daemon per function | AGPL-3.0 | Design only | 4G and 5G in one tree; shared protocol libraries; HSS and PCRF |
| free5gc | Go; 5GC, a repository per function joined by submodules | Apache-2.0 | Design, and code ported with its notice | SBI models from the 3GPP OpenAPI files; NRF and OAuth2 |
| ClaudIA 5GC | Go; 14 5GC functions, Rel-19, Docker, built for AI-assisted development | GPL-3.0-or-later | Design only | Rel-19 coverage; agent-driven development and operation |
| Ella Core | Go; one binary with all functions, LTE and 5G | BSL 1.1 (Apache-2.0 four years after each version) | Design only (some files may carry other licences: check `REUSE.toml`) | Co-located functions in one process; all-in-one private networks |
| osmo-ePDG | Erlang/OTP; ePDG with embedded AAA | AGPL-3.0 | Design only | BEAM control plane with strongSwan for IKEv2/IPsec and the kernel for GTP-U; per-UE state machines |

Rules:

1. Reading how a project solves a problem is fine. Copying or closely translating code from GPL, AGPL or BSL projects is not: a port from C or Go to Erlang can still be a derivative work.
2. Apache-2.0 code may be ported, keeping its copyright notice and listing it in `NOTICE`.
3. Agent instructions name the reference-only repositories, and reviews check for copied code.
4. Where a project disagrees with the specification, the specification wins.

These are the usual readings of the licences, not legal advice.

## Open decisions

Numbered so other sections can refer to them. The first three block M0.

- [ ] 1\. Name: NectoCore; repository nectocore, module prefix necto\_ (decided 21 December 2026).
- [ ] 2\. Git object format: SHA-1 (as OpenDSC and most tooling) or SHA-256 (as NeXgenCore and NeXgenDiameter). The start plan assumes SHA-1.
- [ ] 3\. Start from a clone of OpenDSC with full history (proposed, and assumed in the start plan), or a single import commit naming `19c65ec`.
- [ ] 4\. Disk layout: the four filesystems proposed in Host and node, or another split.
- [ ] 5\. Encryption at rest on nodes: LUKS on `/var/lib/nectocore` unlocked by the TPM, or secret-field encryption only.
- [x] 6a\. Mode A targets: set by already configurable Diameter timers and route failover.
- [ ] 6b\. Mode C targets: detection time, takeover time, maximum replication lag and share of sessions kept; decide before R2.
- [ ] 7\. Accept internal transport as decision 4d (levels 1 to 3, chosen per peer, same suites on both paths).
- [ ] 8\. Native code policy: OTP `crypto` and `asn1` only in the BEAM, other native code in separate processes.
- [ ] 9\. strongSwan integration for the ePDG: patched with its own protocol, or unmodified through VICI and RADIUS.
- [ ] 10\. GTPv2-C and PFCP stacks: reuse an Erlang library after a licence check, or build from TS 29.274 and TS 29.244.
- [ ] 11\. Subscriber data store for HSS and UDR: Mnesia, an external database, or a Raft-replicated store.
- [ ] 12\. Subscriber keys and AKA: K/OPc storage, Milenage/TUAK, SUCI private key; HSM or TPM for master keys.
- [ ] 13\. Identifier allocation by replicated blocks, as proposed.
- [ ] 14\. Which tables beyond allocation blocks need standby acknowledgement before reply (depends on 6b).
- [ ] 15\. Lawful interception: in or out of scope.
- [ ] 16\. User plane technology: eBPF/XDP, VPP or DPDK.
- [ ] 17\. Target 3GPP release per interface, and how newer releases are added.
- [ ] 18\. NeXgenDiameter’s encrypted pre-extraction archive: keep (with a verified GPG key backup) or drop.

Sources: the repositories OpenDSC (`19c65ec`), NeXgenCore (`ca5bc9e`), NeXgenDiameter (`7ea46cb`), NexGenCore-old and the five reference projects, read on 20 December 2026; the earlier plan document’s decision sections.
