# Getting started

OpenDSC F1 accepts configured Diameter peers, owns its own connection lifecycle,
and rejects application requests without forwarding them. F15's HTTPS management
API and CLI are in progress; release integration and full acceptance remain open.

## Prerequisites

- Linux for supported deployment and release acceptance; see the
  [platform policy](deployment.md#supported-platform-policy).
- Erlang/OTP **29.1.2** and rebar3 **3.28.0**, as pinned in `.tool-versions`.
- A source checkout and network access only when dependencies need to be restored.
- A loopback-only local test environment. No external Diameter peer is needed
  for the supplied tests.

Elixir/Mix **1.20.5** is required to build F15 management; see [installation](installation.md)
for the pinned toolchains and release-build notes. Management release staging
and full acceptance remain in progress.

## Management CLI

The F15 management CLI is a REST client for the enabled management listener
(plain HTTP by default); privileged commands also need provisioned credentials
and the audit service available. Build it from the repository root with
`bash scripts/build_management.sh .`; the executable is
`_build/management/opendsc-management`. It does not call core APIs directly.

Use `--base-url http://HOST:PORT` (`https://` when TLS is enabled) and at most one token
source, required when the server sets `auth` to `token` and for privileged commands:
`OPENDSC_TOKEN` or `--token-file PATH`. Token files must be owned by the invoking user
and mode `0600`; tokens are never accepted as command-line arguments or printed. With HTTPS, `--ca-cert PATH` adds a private CA while
system roots, certificate validation, and hostname verification remain
mandatory; `--ca-cert` with `http://`, redirects, and retries are rejected.
`--help` and parse errors list available options. Mutations use
`--expected-version VERSION`; inspect the API result and restart-required or
uncertain status rather than assuming a timeout canceled an operation.

Commands cover `health`, `peers`, `routes`, `screening`, `topology`, `backends`,
`config`, `alarms`, `backup`, `capture`, `users`, `tokens`, `keys`, and `audit`.
The exact REST method/path, required role, token/TLS rules, output semantics,
and exit status are listed in `specs/015-management-api-cli/contracts/cli.md`.
F14 key and F17 capture commands remain explicit unavailable operations until
their core providers exist; this is not successful provider acceptance.

## Compile and verify

From the repository root, these commands compile and run the local test suites.
They do not start a production listener or require an external peer:

<!-- example: manual; reason: full compile and loopback regression sequence is contributor-operated -->
```sh
rebar3 compile
rebar3 eunit
rebar3 ct
```

The test suites use synthetic peers and loopback sockets. Keep them on an
isolated development machine; do not point test inputs at production systems.

## Local configuration

The checkout includes [OS/bootstrap configuration](../config/sys.config)
and [Diameter globals, peers and routes](../config/diameter.json), read at
startup without file watching. Use the audited configuration API for runtime
changes; globals additionally require disabled, quiescent peers.

The JSON and Erlang-term examples in those files are **illustrative
configuration examples**. Read the complete [configuration reference](configuration.md)
before changing identity, address, timer, or peer values. For a first local
run, retain the loopback listener and do not add a remote peer.

## Build a local release

For the Linux target, build on Linux with the exact pinned toolchain:

<!-- example: manual; reason: release assembly is an operator procedure, not a bounded documentation smoke test -->
```sh
rebar3 release
```

This command assembles a local release under `_build/default/rel/opendsc`.
The generated release is not a published or security-accepted distribution;
F2 remains gated on complete inventory and advisory evidence. See
[installation](installation.md) before running it.

## What is delivered

F1 provides startup-only configuration, inbound/outbound peer connections,
capabilities admission, bounded shutdown, and payload-free structured logs.
F3 routing, F5 alarms, F7 synthetic/loopback acceptance, F11 lifecycle, F13
backends and F15 management remain in progress; F16 and F17 remain future work.

## Running the local shell on Linux

The default `rebar3 shell` starts the core application, not the separately
built management application. Before starting it, configure the paths and
Diameter globals in `config/diameter.json` for the local host. Provision
the `alarm_history_path` parent directory for the OpenDSC user with mode
`0700`, and install the independently supervised disk sampler for that same
history path using the installer in a built Linux release. Run the installer
as the same OS user that will run the shell. A working systemd user manager
and bus are required; see [F5 deployment](deployment.md#f5-alarm-management)
for the installation command and prerequisites.

`disk_supervision_unavailable` with `service_unavailable` means that the
sampler socket is missing or the service cannot be contacted. Check the
per-history systemd user unit and its journal before retrying. The shell
fails closed rather than running without disk supervision.
