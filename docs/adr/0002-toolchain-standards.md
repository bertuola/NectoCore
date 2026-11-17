# ADR-0002: Toolchain and standards baseline

- Status: Accepted
- Date: 2026-11-02

## Context

Protocol behavior, dependency compatibility, and repeatable builds require a
reviewed baseline. Linux is the only supported runtime and deployment target;
Windows was used as a development environment, not as a supported target. The
Erlang core uses OTP and rebar3; the separately introduced management layer is
planned in Elixir.

## Decision

- Use Erlang/OTP 29, initially pinned to 29.1.2, and rebar3 3.28.0.
- Use Elixir 1.20.x, initially 1.20.2, for the management layer introduced by
  F15; it must not become a dependency of the Erlang core.
- Target 3GPP Release 19, or the latest earlier release when a specification
  has no Release 19 version. Follow IETF RFC 6733 and the applicable GSMA
  specifications.
- Treat newer OTP 29 patch builds as advisory compatibility checks only; they
  do not replace the exact shipping pin.

## Consequences

The committed toolchain pins define required local/release verification.
Updates are reviewed and must keep the supported platform and standards
compatibility explicit. See the [project plan](https://github.com/bertuola/OpenDSC/blob/main/docs/project-plan.md) and
[toolchain specification](https://github.com/bertuola/OpenDSC/blob/main/specs/002-governance-ci/spec.md).
