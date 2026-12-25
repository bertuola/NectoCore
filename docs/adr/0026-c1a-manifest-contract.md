# ADR 0026: C1a Application Manifest Contract

Status: Accepted

Date: 2026-12-25

## Context

Platform applications, protocol stacks and network functions need static
metadata for kind, redundancy, providers, observable contracts and state
ownership. Build-time validation must fail before a release is accepted.

## Decision

Every Erlang or Elixir application under `apps/` declares
`priv/necto.manifest.json`. The platform-owned `necto.manifest.schema.json`
defines the contract. `scripts/check_manifest.escript` validates manifests and
their declarations; `scripts/check_layers.escript` uses manifest kind and
network-function group instead of source paths.

Provider resolution prefers the static manifest. Existing application
environment keys remain compatibility fallbacks for one release and emit a
payload-free warning when used.

This C1a increment adds metadata validation only. It does not move application
start, drain or stop behavior from C1b.

## Consequences

- Missing, malformed or undeclared contracts fail quick builds.
- Existing runtime provider behavior remains unchanged during the
  compatibility period.
- Core test support can replace providers without loading DRA modules.
