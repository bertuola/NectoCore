# OpenDSC — Open Diameter Signaling Controller

An Erlang/OTP learning project for Diameter routing and governance, following IETF RFC 6733 and GSMA IR.88.

**CI:** No accepted F2 CI run is recorded.

**Combined core coverage:** No accepted F2 coverage run is recorded.

> **Learning project.** OpenDSC is developed to study Diameter signalling and OTP in depth. It is not intended for production networks.

## What OpenDSC is

The current implementation extends the F1 peer foundation with F3 relay routing
and the F6 routing model; F10 runtime configuration and F13 edge middleware
are in progress. F18 S13/S13' dictionary, routing, synthetic backend and
privacy-redaction work is also in progress; its dependencies and acceptance
gates remain open.
F2 inventory checks pass, but its dependency audits report vulnerabilities.
F2, F8, and F11 feature-specific acceptance gates remain open. F10 T071/T072
pass under an explicit OSV audit waiver; retained audit findings are not represented
as clean. The roadmap
plans three roles, selectable per Diameter application and realm:

- **Relay agent**: F1 exchanges capabilities and maintains peers; F3 adds realm routes to an eligible admitted peer. F6 adds typed decoding only for configured AVP rules, without rewriting payloads. F10 adds a local runtime configuration API, pending acceptance.
- **Proxy agent (DRA / DEA)**: F12 screening, role selection and peer-scoped validation-mode work is in progress. Per-peer strict/non-strict configuration and S6a/S6d request/answer disposition are implemented locally, but the production dictionary, broader standards-validation gates and proxy acceptance remain open, so production proxy operation is not enabled. F12 specifies topology-derived allow-all only for finite, nonempty, symmetric realm relationships; asymmetric, empty, missing or unbounded topology remains default-deny unless an explicit partner-scoped override applies. Named Application-Ids and S6a/S6d commands retain numeric compatibility. `non_strict` logs and permits only safely decoded application-validator findings from that peer; it is an interoperability exception, not a standards-compliance claim. GSMA IR.88 border functions and PCRF session binding are not implemented.
- **Edge middleware**: in-node backend delivery is in progress under F13; feature acceptance and independent interoperability remain open.

Planned interfaces, in implementation order: S6a/S6d, S13/S13', Cx, Sh, SLg, SLh, Gy/Ro, SWx/S6b/SWm/SWd and Gx/Rx/S9. Dx and Dh are deferred.

## Status

The roadmap builds the routing agent (DRA) first and adds the edge (DEA) functions from F12.

| ID  | Feature                                          | Status                                                         |
| --- | ------------------------------------------------ | -------------------------------------------------------------- |
| F1  | Peer connectivity (DRA foundation)               | Implemented locally; local acceptance and external TCP F1 cases passed |
| F2  | Project governance and CI                        | In progress; acceptance gates open                             |
| F3  | S6a/S6d relay routing                            | Implemented locally; F3 acceptance verified                     |
| F4  | Structured logging completion                    | Implemented locally; F4 local acceptance verified                |
| F5  | Alarm management (SASL, os_mon)                  | Implemented locally; Linux acceptance passed (T025)             |
| F6  | Routing model (precedence, selection, failover)  | Implemented locally; F6 acceptance gates verified               |
| F7  | Interoperability lab                             | Local synthetic suites pass; dependency inventory/audit gates remain unresolved; external interop optional |
| F8  | SCTP transport                                   | Implemented locally; privileged validation passed; external interop optional |
| F9  | TLS over TCP with identity validation            | Implementation deferred; T004 public certificate/session-to-Diameter-owner handoff remains unresolved |
| F10 | Runtime configuration with rollback and recovery | In progress; acceptance gates open                             |
| F11 | Operational lifecycle                            | In progress; acceptance gates open                             |
| F12 | S6a proxy mode with screening and validation     | In progress; peer validation mode implemented; production dictionary and standards gates open |
| F13 | Edge middleware with in-node backends            | In progress; implementation and acceptance gates open        |
| F14 | Topology hiding                                  | Implementation in progress; standards and full acceptance gates open |
| F15 | Management API and CLI                           | In progress; release integration and acceptance gates open    |
| F16 | REST backend interface                           | Not started                                                    |
| F17 | Observability: metrics, pcap export, tracing     | In progress |
| F18 | S13/S13' equipment identity check                | In progress; dependency and acceptance gates open              |
| F19 | Cx (IMS CSCF to HSS)                             | Not started                                                    |
| F20 | Sh (application server to HSS)                     | Implementation started; foundation and focused tests in place; relay/proxy/middleware and privacy acceptance remain open |
| F21 | SLg (location services, GMLC to MME)             | Implementation started; focused relay/proxy/middleware/privacy tests pass; dependency and acceptance gates remain open |
| F22 | SLh (location services, GMLC to HSS)             | Implementation in progress; focused relay/proxy/middleware, F21 end-to-end and privacy checks pass; acceptance gates remain open |
| F23 | Gy/Ro online charging                            | Not started                                                    |
| F24 | SWx/S6b/SWm/SWd (3GPP EPS AAA interfaces)       | Not started                                                    |
| F25 | Gx/Rx/S9 with PCRF session binding               | Implementation deferred                                        |
| F26 | DOIC overload control                            | Not started                                                    |

The full roadmap, with dependencies and the Spec Kit commands for each feature, is in [docs/project-plan.md](https://github.com/bertuola/OpenDSC/blob/main/docs/project-plan.md).

**Platform track:** P1 catalogue registration and P2 reusable logging are implemented
locally; merge and full acceptance remain open. See [ADR 0024](docs/adr/0024-catalogue-registration.md)
and [ADR 0025](docs/adr/0025-platform-logging.md).

**Dependency status (2026-11-13):** In a temporary clean snapshot on pinned
OTP, default and test inventory checks passed (128 components, 12 shipped).
Both OSV audits completed but returned `vulnerable`, with 11 affected component
identities and 26 advisory references in each profile. F2 audit acceptance
remains open; see the [F2 validation record](https://github.com/bertuola/OpenDSC/blob/main/specs/002-governance-ci/quickstart.md).

## Capabilities

Nothing is released yet. F1 local acceptance, including T051, passed on Linux
with OTP 29.1.2 using an isolated F5 history path. A later configured-path release
smoke and all five F1 TCP interoperability cases passed against external peers
using a release built from the uncommitted worktree. This does not establish
production deployment acceptance; the startup alarm-sampling error remains
unexplained. These are historical external interoperability observations, not the local
synthetic acceptance basis; see the [F7 status](docs/interop/F7.md) and
[historical interop evidence](docs/interop/mme-hss.md#packaged-tcp-two-peer-wire-evidence-on-2026-11-13).
The Windows interactive shell startup and 2026-11-06 inbound loopback CER/CEA
handshake (2001 DIAMETER_SUCCESS) are historical test evidence only, not
Windows deployment support. See the [measured T051 validation](https://github.com/bertuola/OpenDSC/blob/main/specs/001-peer-connectivity/quickstart.md#t051-shell-and-plain-release-validation).
It delivers peer connectivity:

- Diameter peer connections over TCP, IPv4 or IPv6, each peer configured as inbound or outbound, with dedicated inbound listener endpoints (the primary defaults to port 3868).
- Capabilities exchange (CER/CEA) as a pure relay, advertising the Relay Application-Id.
- Admission of inbound peers only when Origin-Host, Origin-Realm and source address match the configuration; anything else is answered with DIAMETER_UNKNOWN_PEER (3010).
- Watchdog (DWR/DWA), reconnects of outbound peers, and graceful disconnect (DPR/DPA).
- Structured JSON log events for the peer lifecycle and configuration.
- F3 implemented locally: exact Destination-Realm routes, own/visited-loop
  exclusion, OTP-owned transactions and per-attempt timers, ordered Proxy-Info
  preservation, hashed-session routing events and bounded send-intent telemetry.
  S6a/S6d ULR/AIR are test scenarios, not local HSS behavior or payload screening.
  F3 full tests pass with fresh 89.52% combined core coverage (829/926 lines);
  complete F2 inventory checks pass, but its OSV audits report vulnerabilities;
  F2 acceptance remains open and is tracked separately from F3. F2 fail-closed
  checks and release restrictions remain unchanged.

### Current limitations

- F6 runtime integration has focused OTP 29.1.2 verification and its local
  acceptance gates pass. Routing adds Destination-Host precedence, ordered typed
  AVP rules for exact Application-Id routes, wildcard/default routes,
  priority/weight pools and connection failover. Timeout and E-bit/exact-base-
  Result-Code retries are opt-in per route. Per-attempt timeouts now default
  to 1000 ms (100..5000), including legacy routes; there is no total deadline.
  F6 adds no production 3GPP dictionaries. See the [routing reference](docs/operations/routing.md)
  and [verification record](https://github.com/bertuola/OpenDSC/blob/main/specs/006-routing-model/quickstart.md).
  Local backend delivery is being implemented under F13. The F1 base
  callbacks still reject rather than route.
- F8 SCTP is implemented locally and privileged validation passed, but the
  latest ordered acceptance attempt failed an EUnit native-closure check.
  Ordered acceptance remains open; external F7 SCTP interoperability is
  optional and unverified.
  F9 TLS implementation is deferred while the public pre-admission
  certificate/session-to-Diameter-owner handoff remains unresolved; no
  production TLS behavior is enabled. F9 is
  Linux-only with no plaintext fallback for TLS-configured peers. See the
  [F9 blocker and evidence gates](docs/increments/F9.md#acceptance-and-readiness).
- F12 has partial request-screening and independent role-selection code.
  Per-peer validation-mode configuration and strict/non-strict request/answer
  handling are implemented, but the production S6a/S6d dictionary is not
  registered and the broader standards audit and proxy acceptance remain
  incomplete. Topology hiding and
  middleware are not implemented. Its screening requirements allow the
  topology-derived allow-all default only for finite, nonempty symmetric realm
  sets; asymmetric, empty, missing/indeterminate or unbounded topology remains
  default-deny unless an explicit `allow_all` override is scoped to that
  partner/realm relationship. Peer `validation_mode` defaults to `strict`;
  `non_strict` logs and may forward safely decoded application-validator
  findings from that peer. It does not bypass decoding, correlation, admission,
  screening or routing checks. Named Application-Ids and S6a/S6d command names
  retain numeric and decimal-string compatibility.
- F10's in-node configuration API supports version-checked route/peer changes,
  rollback and recovery, but full validation and ordered acceptance remain
  open. Bootstrap/listener-catalogue changes require restart; editing
  configuration files does not hot-reload the running node. Schema-1 named
  Diameter timer sets, per-peer selection, bootstrap inheritance and warm
  replacement are implemented, with synthetic SC-019/SC-020 acceptance
  evidence; management presentation remains with F15. Peer updates may disrupt
  in-flight requests and inbound reconnects.
- F5 alarm management is implemented locally, with Linux persistent-history and
  sampler-service preflight; pinned Linux acceptance passed locally (T025).
  F5 is explicitly disabled on Windows, where alarms are not available.
- F11 lifecycle implementation is in progress: local liveness/readiness,
  systemd `Type=notify`, bounded request draining, protected backup/restore,
  and release upgrade/rollback procedures are implemented. Real systemd-host,
  local synthetic regression, F10 snapshot, and final acceptance gates remain
  open. External F7 interoperability is optional. See the [lifecycle guide](docs/operations/lifecycle.md) and
  [F11 validation record](https://github.com/bertuola/OpenDSC/blob/main/specs/011-operational-lifecycle/quickstart.md).
- Historical external MME/HSS testing verified F1 TCP cases; it is optional
  evidence, not the F7 acceptance basis. F8 privileged validation has passed;
  external SCTP interoperability is optional and unverified. See
  [interop status](docs/interop/README.md).

## Requirements

- Erlang/OTP 29, tested with the pinned patch release 29.1.2
- rebar3
- For SCTP (F8): OTP built with SCTP support (kerl with `libsctp-dev` installed)
  and the Linux `sctp` kernel module
- Linux is the only supported deployment target. Windows deployment, release
  artifacts and feature parity are not required. Existing Windows-compatible
  behavior and historical test evidence do not imply a support commitment.
  Other feature-specific Linux, hosted and release acceptance gates remain
  open.
- F5's Linux persistence, privacy, sampler-service, slow-storage and reboot
  acceptance passed locally on pinned OTP 29.1.2 (T025). Production-deployment,
  hosted and release acceptance remain open.

From later features: Elixir 1.20.5 with OTP 29 (F15), the `sctp` kernel module and `lksctp-tools` (F8).

## Quick start

<!-- Confirm the paths against the repository. -->

These optional Windows PowerShell commands are for contributor checks only.
They do not build supported deployment artifacts; build releases on Linux:

<!-- example: manual; reason: full checkout and validation steps are contributor-operated instructions -->

```powershell
git clone https://github.com/bertuola/OpenDSC.git
cd OpenDSC

rebar3 compile

# Tests with coverage
rebar3 eunit --cover
rebar3 ct --cover
rebar3 cover --verbose

# Interactive shell with the application started
rebar3 shell

# Windows release and deployment are unsupported.
# Use the Linux release commands below.
```

Build and deploy releases only on Linux. Use a Linux host matching the server's
architecture, then start the release in the foreground. Stop it from another
terminal in the release directory:

<!-- example: manual; reason: foreground Linux release startup is an operator procedure, not an isolated smoke test -->

```sh
rebar3 compile
rebar3 release
cd _build/default/rel/opendsc
./bin/opendsc foreground
# In another terminal, from this directory:
./bin/opendsc stop
```

The foreground command is not a systemd integration. F11 provides a
`Type=notify` unit and local readiness/status API; real systemd-host,
synthetic regression, and F10 snapshot acceptance remain open. External F7
interoperability is optional.
See the [lifecycle guide](docs/operations/lifecycle.md).

### Application lifecycle in Eshell

<!-- example: manual; reason: this transcript starts the configured application and is operator guidance -->

```erlang
opendsc:start().
opendsc:stop().
opendsc:start().
```

Both calls return `ok` on success and are idempotent. Failures return `{error, Reason}`
and emit structured error logs. Stop sends cause-2 DPR to connected peers concurrently,
waits for each independent DPA deadline, closes connections and cancels retries within
one bounded shutdown budget. It stops only OpenDSC, leaving shared Diameter, SASL and
os_mon applications running. Start reads configuration again.

See [configuration and shutdown deadlines](docs/installation.md#configuration-reference) for settings and
failure behavior. The [supplied CER/CEA capture](https://github.com/bertuola/OpenDSC/blob/main/specs/001-peer-connectivity/quickstart.md#user-supplied-interactive-handshake-2026-11-06)
verifies a Windows loopback handshake; Linux shell and release evidence is recorded
in the [T051 validation results](https://github.com/bertuola/OpenDSC/blob/main/specs/001-peer-connectivity/quickstart.md#t051-shell-and-plain-release-validation).

## Configuration

OpenDSC separates two kinds of configuration:

- **Bootstrap settings** (local paths, OS and management settings) in the release configuration.
- **Operational data** (required Diameter `global` settings, `peers`, optional `routes` and `default_route`) in a managed JSON configuration selected at startup and changed explicitly through the local F10 API.

The F10 requirements additionally define optional named `diameter_timer_sets`
and a per-peer `diameter_timer_set` reference. Schema-1 profile validation,
bootstrap inheritance and warm fan-out are implemented; overall F10 acceptance
remains open. F12 specifies realm-dependent partner screening and
named Application-Id / S6a/S6d command representations; see the increment
documents for exact validation and compatibility requirements.

Example peer file (each inbound peer has its own local address and port; see
`docs/installation.md` for the full reference):

<!-- example: illustrative; reason: shows the peer-file shape and uses documentation-only identities and addresses -->

```json
{
  "schema_version": 1,
  "global": {
    "origin_host": "dra.example.net",
    "origin_realm": "example.net",
    "vendor_id": 10415,
    "tc_ms": 30000,
    "tw_ms": 30000,
    "capx_timeout_ms": 5000,
    "dpa_timeout_ms": 2000
  },
  "peers": [
    {
      "id": "hss-1",
      "diameter_host": "hss01.epc.mnc001.mcc001.3gppnetwork.org",
      "diameter_realm": "epc.mnc001.mcc001.3gppnetwork.org",
      "direction": "outbound",
      "address": "10.0.1.20",
      "local_address": "10.0.1.10",
      "port": 3868
    },
    {
      "id": "mme-1",
      "diameter_host": "mme01.epc.mnc001.mcc001.3gppnetwork.org",
      "diameter_realm": "epc.mnc001.mcc001.3gppnetwork.org",
      "direction": "inbound",
      "address": "2001:db8:10::31",
      "local_address": "2001:db8:10::10",
      "local_port": 3868
    }
  ],
  "roles": [],
  "partners": [],
  "backends": [],
  "routes": [
    {"realm": "epc.mnc001.mcc001.3gppnetwork.org", "peer_id": "hss-1"}
  ]
}
```

YAML is deliberately not supported: its implicit typing turns values such as `mnc: 001` into the number `1`.

## Documentation

The public documentation site is planned after F2 acceptance and will be generated
by ExDoc from an accepted main revision. It is not yet a published or validated site.

- **For users** (operators, administrators, integrators): [installation and configuration](docs/installation.md), [architecture](docs/architecture.md), [threat model](docs/security/threat-model.md), [backends](docs/backends.md), and operations: [lifecycle](docs/operations/lifecycle.md), [troubleshooting](docs/operations/troubleshooting.md), [log events](docs/operations/log-events.md), [alarms](docs/operations/alarms.md), and [monitoring](docs/operations/monitoring.md).
- **For developers** extending OpenDSC: [internal architecture](docs/development/architecture.md), [coding guidelines](docs/development/coding-guidelines.md), [module design](docs/development/module-design.md), [behaviours](docs/development/behaviours.md), [backend development](docs/development/backend-development.md), [event processing](docs/development/event-processing.md), and [testing](docs/development/testing.md).
- **API reference**: [API documentation status](docs/api/README.md); generated from the `-moduledoc` and `-doc` attributes in the source (`rebar3 ex_doc`, output in `doc/`, not committed).
- **Project plan**: [docs/project-plan.md](https://github.com/bertuola/OpenDSC/blob/main/docs/project-plan.md) — constitution, roadmap, design reference, specifications baseline; increment specifications in `docs/increments/`.
- **Interoperability results**: [docs/interop/](docs/interop/README.md) (evidence is added in F7).

F2 has added documentation structure and governance files locally; future-feature
pages remain explicitly identified placeholders, and the increment is not accepted.

## Standards

OpenDSC follows IETF RFC 6733 (Diameter base protocol), GSMA IR.88 (LTE and EPC roaming guidelines) and GSMA FS.19 (Diameter interconnect security), with 3GPP specifications pinned to Release 19 (or the latest earlier release where a specification has no Release 19 version): TS 29.272 (S6a/S6d, S13), TS 29.228 and 29.229 (Cx; Dx deferred), TS 29.328 and 29.329 (Sh; Dh deferred), TS 29.172 (SLg), TS 29.173 (SLh), TS 32.299 with RFC 8506 (online charging) and TS 29.212, 29.213, 29.214 and 29.215 (policy and DRA). The complete list is in section 11 of the [project plan](https://github.com/bertuola/OpenDSC/blob/main/docs/project-plan.md#11-specifications-baseline).

## Project layout

<!-- Adjust to the actual repository structure. -->

<!-- example: illustrative; reason: this is a shortened repository layout, not executable input -->

```text
src/          Erlang core application, grouped by responsibility
test/         EUnit/CT suites grouped by responsibility; fixtures remain in fixtures/
apps/stacks/necto_diameter/dia/  Diameter dictionaries (.dia)
config/       release and operational configuration
docs/         project plan and documentation
.specify/     Spec Kit constitution, templates and feature specifications
```

## Contributing, security and license

The project is licensed under [Apache-2.0](LICENSE). See [contribution and DCO
guidelines](CONTRIBUTING.md), the [Code of Conduct](CODE_OF_CONDUCT.md),
[security policy](SECURITY.md), and [Changelog](CHANGELOG.md).
