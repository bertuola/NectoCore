# NectoCore

NectoCore is an open-source 4G and 5G core on Erlang/OTP, combining a shared
platform, protocol stacks and network functions in one repository. Hot standby
is a core design feature, with session-preserving failover planned for
stateful functions.

**CI:** [![Fast checks](https://github.com/bertuola/NectoCore/actions/workflows/fast.yml/badge.svg?branch=main)](https://github.com/bertuola/NectoCore/actions/workflows/fast.yml?query=branch%3Amain)

## Layout

- `apps/core/` — platform applications.
- `apps/stacks/` — protocol stacks.
- `apps/nf/` — network functions, management and backup CLI.
- `releases/dra/` — DRA release configuration and deployment files.
- `test/` — shared tests and fixtures.

## Build and test

Use the pinned toolchain in `.tool-versions`. Resolve the management Mix
dependencies before building the release:

<!-- example: manual; reason: resolves locked dependencies and builds the local release. -->
```sh
(cd apps/nf/opendsc_management && MIX_ENV=prod mix deps.get --check-locked)
rebar3 release
```

<!-- example: manual; reason: runs the selected repository checks. -->
```sh
bash scripts/check.sh quick  # OTP, validator, format, compile, xref and layers
bash scripts/check.sh eunit  # EUnit only
bash scripts/check.sh        # quick checks, EUnit and Common Test
bash scripts/check.sh full   # all of the above, Mix tests and advisory Dialyzer
```

## First network function

The Diameter Routing Agent (DRA) is the first network function. Its release,
service, installation paths and other operator-visible names retain `opendsc`
until C2; see the [installation guide](docs/installation.md).

## Documentation

- [Design](docs/design.md)
- [Implementation start plan](docs/start-plan.md)
- [Ledger](docs/ledger.md)
- [Constitution](.specify/memory/constitution.md)

## Contributing, security and license

The project is licensed under [Apache-2.0](LICENSE). See [contribution and DCO
guidelines](CONTRIBUTING.md), the [Code of Conduct](CODE_OF_CONDUCT.md),
[security policy](SECURITY.md), and [Changelog](CHANGELOG.md).
