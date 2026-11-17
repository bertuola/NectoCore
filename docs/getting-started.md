# Getting started

OpenDSC F1 accepts configured Diameter peers, owns its own connection lifecycle,
and rejects application requests without forwarding them. Peer status is
available through structured logs; there is no management API, runtime reload,
metrics endpoint, alarm manager, or service-manager integration in F1.

## Prerequisites

- Linux for supported deployment and release acceptance; see the
  [platform policy](deployment.md#supported-platform-policy).
- Erlang/OTP **29.1.2** and rebar3 **3.28.0**, as pinned in `.tool-versions`.
- A source checkout and network access only when dependencies need to be restored.
- A loopback-only local test environment. No external Diameter peer is needed
  for the supplied tests.

Elixir is not required before F15. Systemd/service-manager deployment is not
implemented before F11. See [installation](installation.md) for the pinned
toolchain and release-build notes.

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

The checkout includes [loopback bootstrap configuration](../config/sys.config)
and a [startup peer file](../config/peers.json). OpenDSC reads both at
application startup. Changes require an application restart; the peer file is
not watched or reloaded.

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
F3 routing, F5 alarms, F7 local synthetic/loopback acceptance results, F11
service-manager deployment, F13 backends, F15 management APIs, F16 REST APIs,
and F17 monitoring remain future increments.
