# Implementation Plan: Archive Check Cleanup

**Branch**: `fix-management-contracts` | **Date**: 2026-12-24 | **Spec**: [spec.md](spec.md)

## Summary

Separate the live design-document inventory from archived OpenDSC material,
preserving all 42 historical documents unchanged and retaining every live
contract and assertion.

## Technical Context

**Language/Version**: Erlang/OTP 29.1.2; repository shell scripts.
**Primary Dependencies**: EUnit and existing repository test tools.
**Storage**: Version-controlled files.
**Testing**: Focused governance and retained live readers; `scripts/check.sh full`.
**Target Platform**: Linux.
**Project Type**: Repository governance.
**Performance Goals**: No runtime impact.
**Constraints**: Preserve historical bytes and unrelated pending changes.
**Scale/Scope**: 42 fixture documents, five live design paths, three live fixture groups.

## Constitution Check

This is a test-observable behavior change: specify, plan, tasks and analyze
precede implementation. Update the inventory test first and observe it fail;
preserve the remaining assertions. There are no operator- or peer-visible
changes. Document the removed checks in the migration ledger. Layering,
protocol, state, upgrade and security contracts are unaffected.

Post-design: the same gates apply; no exception is needed.

## Project Structure

```text
specs/036-archive-check-cleanup/   Feature artifacts
docs/archive/opendsc-specs/       Historical documents
docs/ledger.md                    Migration note
test/governance/                  Live documentation contract
test/fixtures/                    Inventory and retained test fixtures
apps/nf/opendsc_management/       Retained management contracts
docs/interop/                     Retained interop fixture
```

**Structure Decision**: Keep each live contract beside its current consumer;
do not treat archived reference documents as live fixtures.
