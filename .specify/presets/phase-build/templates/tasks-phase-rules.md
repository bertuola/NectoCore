
## Phase Rules (active phase: Build)

> Added by the `phase-build` preset.

- Generate tasks for product behaviour and its tests first; every protocol task has a
  test task that exercises the failure path.
- Documentation tasks are limited to: `-moduledoc`/`-doc` for new public modules, the
  configuration reference for new settings, README status row, CHANGELOG entry, and an
  ADR only for a new architectural element.
- Do NOT generate tasks that add or extend: coverage gates, catalogue or README
  consistency checkers, documentation inventories, dependency/tool inventories, SBOM or
  release-verification steps, CI workflow jobs, or tests that assert the content of CI
  files, pins or docs. These belong to the Harden/Operate phases.
- Light-lane features: at most one Setup task; no research/contract tasks.
- Done = fast CI tier green (fmt, compile, xref, EUnit, CT, management tests).
