# ADR-0006: Governance and merge policy

- Status: Accepted
- Date: 2026-11-02

## Context

The repository is initially maintained by one person. Changes need auditable
pull-request review and required validation without assuming a second reviewer
or imposing an automated DCO/CLA gate.

## Decision

- Integrate changes to `main` through pull requests with required checks green
  and a branch current with its base.
- While there is one maintainer, require zero approving reviews. When a second
  maintainer becomes active, require one maintainer approval.
- Permit any merge method configured by repository policy; block direct pushes,
  force pushes, and branch deletion on protected `main`.
- Require DCO 1.1 `Signed-off-by:` trailers, reviewed manually. Do not add a
  blocking automated sign-off check or a CLA.
- Keep publication credentials out of untrusted pull-request validation and
  scope hosted write permissions to the operation that needs them.

These are the accepted policy requirements. Their hosted enforcement and
settings must be inspected separately before F2 is accepted.

## Consequences

The policy supports solo maintenance while retaining a defined review change
when another maintainer joins. Required checks, branch freshness, and review
settings remain observable acceptance gates; this ADR does not claim that
hosted protection has already been enabled. See the
[F2 governance requirements](https://github.com/bertuola/OpenDSC/blob/main/specs/002-governance-ci/spec.md#governance-and-participation)
and [contribution policy](../../CONTRIBUTING.md).
