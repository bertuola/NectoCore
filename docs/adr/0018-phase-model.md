# ADR 0018: Phase model for quality gates

Status: accepted (2026-11-20)

## Context

OpenDSC started as a learning project, but its constitution applied production-grade
evidence (coverage gate, strict documentation builds, dependency inventories, SBOM,
release verification, tests of CI files) to every change. The blocking pipeline slowed
development without improving protocol correctness, and agents generated large amounts
of governance code to enforce it.

## Decision

The constitution is split into invariant principles (Part A) and phase-scoped quality
gates (Part B). The active phase is Build. CI runs in three tiers: a fast blocking tier
(`fast.yml`), the full pipeline as a nightly report-only tier (`ci.yml`), and the release
tier on tags. Spec Kit plans and task lists receive the active phase's gates through the
`phase-build` preset (`tools/speckit-phases/presets/`). No enforcement is added ahead of
the phase, and no test inspects CI files, tool pins or documentation line numbers.

## Consequences

Merges need only the fast tier. Nightly failures are reviewed but do not block. Moving
to Harden or Operate is a constitution amendment that switches the preset and moves the
gates listed in Part B into the fast or release tier.
