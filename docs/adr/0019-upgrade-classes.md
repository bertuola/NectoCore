# ADR 0019: Upgrade classes and upgrade-safe code

Status: accepted (2026-11-20)

## Context

The target deployment is a 1+1 pair on virtual machines or bare metal. A rolling restart
makes every peer fail over; operators value patches that keep SCTP associations and
in-flight transactions. OTP hot code upgrades can do that, but `mix release` and Elixir
have no appup support, and dependency or runtime changes are not safely hot-upgradable.

## Decision

Three upgrade classes, stated for every release:

| Class | Covers | Method |
|---|---|---|
| Hot patch | Code-only changes in the Erlang core and platform applications | relup via release_handler; state converted by code_change |
| Management restart | Elixir management and web applications | Restart those applications only |
| Rolling restart | OTP, ERTS or Elixir versions, dependencies, incompatible state or schema | Drain, DPR and restart one node of the pair at a time |

The pair supports versions N and N-1 side by side. From the Build phase, code stays
upgrade-safe: versioned state and ETS records, `code_change/3` with every shape change, no
stored functions, callbacks as `{Module, Function, Args}`. Relup tooling and an upgrade
and downgrade test under synthetic traffic arrive in the Harden phase (roadmap U1).

## Consequences

Production stays on releases under systemd; container images are for the lab and
packaging. Upgrade safety becomes a review item for every change to state or persisted
formats.
