# OpenDSC — Open Diameter Signaling Controller

An open-source Diameter Routing Agent (DRA), Diameter Edge Agent (DEA) and edge Diameter middleware built on the BEAM (Erlang/OTP and Elixir), following IETF RFC 6733 and GSMA IR.88.

<!-- Badges are added in F2, when CI exists:
[![CI](https://github.com/bertuola/OpenDSC/actions/workflows/ci.yml/badge.svg)](https://github.com/bertuola/OpenDSC/actions)
-->

> **Learning project.** OpenDSC is developed to study Diameter signalling and OTP in depth. It is not intended for production networks.

## What OpenDSC is

OpenDSC sits between Diameter nodes and operates in three roles, selectable per Diameter application and realm:

- **Relay agent**: routes requests by realm and application without changing them.
- **Proxy agent (DRA / DEA)**: inspects, screens, modifies or rejects requests; provides the GSMA IR.88 border functions (screening, topology hiding) and the PCRF session binding of 3GPP TS 29.213.
- **Edge middleware**: terminates Diameter on behalf of backend applications (HSS, PCRF or OCS logic) that run in the same release or behind a REST interface, so they do not need their own Diameter stack.

Planned interfaces, in implementation order: S6a/S6d, S13/S13', Cx/Dx, Sh/Dh, SLg, SLh, Gy/Ro and Gx/Rx/S9. SWx/S6b/SWm and SWd are not implemented at this stage.

## Status

The roadmap builds the routing agent (DRA) first and adds the edge (DEA) functions from F12.

| ID | Feature | Status |
|---|---|---|
| F1 | Peer connectivity (DRA foundation) | Implemented locally; not formally closed (T051 skipped by user) |
| F2 | Project governance and CI | Planned |
| F3 | S6a/S6d relay routing | Planned |
| F4 | Structured logging completion | Planned |
| F5 | Alarm management (SASL, os_mon) | Planned |
| F6 | Routing model (precedence, selection, failover) | Planned |
| F7 | Interoperability lab | Planned |
| F8 | SCTP transport | Planned |
| F9 | TLS over TCP with identity validation | Planned |
| F10 | Runtime configuration with rollback and recovery | Planned |
| F11 | Operational lifecycle | Planned |
| F12 | S6a proxy mode with screening and validation | Planned |
| F13 | Edge middleware with in-node backends | Planned |
| F14 | Topology hiding | Planned |
| F15 | Management API and CLI | Planned |
| F16 | REST backend interface | Planned |
| F17 | Observability: metrics, pcap export, tracing | Planned |
| F18 | S13/S13' equipment identity check | Planned |
| F19 | Cx/Dx (IMS CSCF to HSS and SLF) | Planned |
| F20 | Sh/Dh (application server to HSS and SLF) | Planned |
| F21 | SLg (location services, GMLC to MME) | Planned |
| F22 | SLh (location services, GMLC to HSS) | Planned |
| F23 | Gy/Ro online charging | Planned |
| F24 | Gx/Rx/S9 with PCRF session binding | Planned |
| F25 | DOIC overload control | Planned |

The full roadmap, with dependencies and the Spec Kit commands for each feature, is in [docs/project-plan.md](docs/project-plan.md).

## Capabilities

Nothing is released yet. F1 is implemented and locally validated but is not formally
closed; actual interactive shell startup is verified; remaining T051 checks were
explicitly skipped by the user, not reported as passed. See
[measured results and waiver](specs/001-peer-connectivity/quickstart.md#local-implementation-evidence).
It delivers peer connectivity:

- Diameter peer connections over TCP, IPv4 or IPv6, each peer configured as inbound or outbound, with one listener (default port 3868).
- Capabilities exchange (CER/CEA) as a pure relay, advertising the Relay Application-Id.
- Admission of inbound peers only when Origin-Host, Origin-Realm and source address match the configuration; anything else is answered with DIAMETER_UNKNOWN_PEER (3010).
- Watchdog (DWR/DWA), reconnects of outbound peers, and graceful disconnect (DPR/DPA).
- Structured JSON log events for the peer lifecycle and configuration.

### Limitations after F1

- No message forwarding: valid application requests are answered with DIAMETER_UNABLE_TO_DELIVER (3002) until S6a routing arrives (F3); mandatory protocol validation errors retain their RFC result.
- TCP only: no SCTP (F8) or TLS (F9).
- Relay role only: no proxy behaviour, screening, topology hiding or middleware.
- Configuration is read once at start-up; changes need a restart (F10).
- No alarms (F5) and no peer status query: logs are the only view of peer state.
- Tested only against the project's own test peers; independent interoperability testing starts with F7.

## Requirements

- Erlang/OTP 29, tested with the pinned patch release 29.1.2
- rebar3
- Development and local validation currently use a Windows laptop.
- Linux (bare metal or VM) is the target runtime; build the release on Linux for the server's architecture. Linux production-runtime validation is still pending. systemd integration is planned for F11.

From later features: Elixir 1.20.x, tested with 1.20.2 (F15), the `sctp` kernel module and `lksctp-tools` (F8).

## Quick start

<!-- Confirm the paths against the repository. -->

Run the development and test commands from Windows PowerShell:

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

# Release
rebar3 release
```

Do not deploy the release produced on Windows. Build the Linux release on the
Linux server or a Linux build host matching its architecture, then start it in
the foreground:

```sh
rebar3 compile
rebar3 release
./_build/default/rel/opendsc/bin/opendsc foreground
```

The foreground command is not a systemd integration; managed service lifecycle
support is planned for F11.

### Application lifecycle in Eshell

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

See [configuration and shutdown deadlines](docs/configuration.md) for settings and
failure behavior. T051's remaining interactive wire/file/stop checks were explicitly
waived; these instructions do not claim that skipped validation passed.

## Configuration

OpenDSC separates two kinds of configuration:

- **Bootstrap settings** (local Diameter identity, listen addresses, transports) in the release configuration.
- **Operational data** (the peers in F1; routes from F3) in a JSON file read at start-up.

Example peer file (see `docs/configuration.md` for the full reference):

```json
{
  "peers": [
    {
      "id": "hss-1",
      "origin_host": "hss01.epc.mnc001.mcc222.3gppnetwork.org",
      "origin_realm": "epc.mnc001.mcc222.3gppnetwork.org",
      "direction": "outbound",
      "address": "10.0.1.20",
      "port": 3868
    },
    {
      "id": "mme-1",
      "origin_host": "mme01.epc.mnc001.mcc222.3gppnetwork.org",
      "origin_realm": "epc.mnc001.mcc222.3gppnetwork.org",
      "direction": "inbound",
      "address": "2001:db8:10::31"
    }
  ]
}
```

YAML is deliberately not supported: its implicit typing turns values such as `mnc: 001` into the number `1`.

## Documentation

Published documentation (from F2): https://bertuola.github.io/OpenDSC/, generated by ExDoc from this repository on every merge to main.

- **For users** (operators, administrators, integrators): `docs/` — getting started, installation, configuration, deployment, architecture, backends, security, and operations (log event and alarm catalogues generated from code, lifecycle, troubleshooting, monitoring).
- **For developers** extending OpenDSC: `docs/development/` — internal architecture, coding guidelines, module design, behaviours, backend development, event processing, testing.
- **API reference**: generated from the `-moduledoc` and `-doc` attributes in the source (`rebar3 ex_doc`, output in `doc/`, not committed).
- **Project plan**: [docs/project-plan.md](docs/project-plan.md) — constitution, roadmap, design reference, specifications baseline; increment specifications in `docs/increments/`.
- **Interoperability results**: `docs/interop/` (from F7).

F1 delivers this README and `docs/configuration.md`; F2 creates the rest of the structure.

## Standards

OpenDSC follows IETF RFC 6733 (Diameter base protocol), GSMA IR.88 (LTE and EPC roaming guidelines) and GSMA FS.19 (Diameter interconnect security), with 3GPP specifications pinned to Release 19 (or the latest earlier release where a specification has no Release 19 version): TS 29.272 (S6a/S6d, S13), TS 29.228 and 29.229 (Cx/Dx), TS 29.328 and 29.329 (Sh/Dh), TS 29.172 (SLg), TS 29.173 (SLh), TS 32.299 with RFC 8506 (online charging) and TS 29.212, 29.213, 29.214 and 29.215 (policy and DRA). The complete list is in section 11 of the [project plan](docs/project-plan.md#11-specifications-baseline).

## Project layout

<!-- Adjust to the actual repository structure. -->

```
src/          Erlang core application
test/         EUnit and Common Test suites, test MME and HSS peers
dia/          Diameter dictionaries (.dia)
config/       release and operational configuration
docs/         project plan and documentation
.specify/     Spec Kit constitution, templates and feature specifications
```

## Contributing, security and license

Contribution guidelines, the code of conduct, the security policy for private vulnerability reporting and the license are added in F2 (Apache-2.0 is the recommended license). Until then, please open an issue before proposing changes.
