# Implementation Plan: C1a Manifest and Build Validation

**Branch**: `037-c1a-manifest-validation` | **Date**: 2026-12-25 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `/specs/037-c1a-manifest-validation/spec.md`

## Summary

Add a static `priv/necto.manifest.json` contract to every Erlang and Elixir application under `apps/`. The platform-owned JSON Schema will validate identity, redundancy, providers, observable declarations, store ownership, and management resources. A build validator will join manifests with catalogue provider data and source scans, fail on missing or inconsistent declarations, and replace the layer check's path-based classification with manifest `kind` and network-function `function` values. Existing application-environment keys remain fallback inputs only for compatibility and emit a warning when used; no runtime lifecycle behavior moves into C1a.

## Technical Context

**Language/Version**: Erlang/OTP 29.1.2 for platform modules and build validation; Elixir 1.20.x for management and CLI applications.

**Primary Dependencies**: Rebar3 3.28.0, OTP `json` module, existing catalogue providers, ETS/DETS source discovery; no third-party JSON-Schema runtime is assumed.

**Storage**: Static JSON manifests and a platform JSON Schema; existing runtime catalogues, backup items, configuration providers, ETS tables and Dets stores remain unchanged.

**Testing**: EUnit, Common Test, mix test, and build fixtures for valid, missing, malformed, undeclared, and conflicting declarations.

**Target Platform**: Linux x86_64; Ubuntu 26.04.1 LTS.

**Project Type**: Monorepo build/platform validation with Erlang and Elixir applications.

**Performance Goals**: Quick build validation completes in the existing quick-check tier; validation scales linearly with applications and source files.

**Constraints**: Warnings as errors, rebar3 format, xref and layer boundaries, pinned OTP, no native code, no subscriber payload logging, and no runtime lifecycle implementation in C1a.

**Scale/Scope**: Five Erlang applications plus the management and backup CLI Elixir applications; later applications are covered by the common build rule.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- **Three-layer boundaries**: Manifest kind and function replace path classification; no application gains a cross-layer dependency.
- **Manifest contract**: The implementation is static metadata validation and compatibility fallback, not C1b runtime orchestration.
- **Stable contracts**: Event, alarm, metric, route, backup, configuration and route names remain unchanged.
- **No new native or unsupervised state**: Validation is build-time; state ownership declarations describe existing state only.
- **Privacy**: Diagnostics identify application and declaration names, not subscriber identities or payload values.
- **Standards traceability**: No new wire protocol behaviour; existing RFC 6733/3GPP behaviour documentation remains authoritative.
- **Upgrade safety**: Manifest adoption is a management/build format change; no ETS record shape or replicated state format changes in C1a.

## Project Structure

### Documentation

```text
specs/037-c1a-manifest-validation/
├── spec.md
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/
│   └── necto.manifest.schema.json
└── checklists/
    └── requirements.md
```

### Implementation areas

```text
apps/core/necto_core/
├── priv/necto.manifest.schema.json
├── priv/necto.manifest.json
└── test/support/

apps/core/necto_log/
└── priv/necto.manifest.json

apps/stacks/necto_diameter/
└── priv/necto.manifest.json

apps/nf/opendsc/
└── priv/necto.manifest.json

apps/nf/opendsc_diameter/
└── priv/necto.manifest.json

apps/nf/opendsc_management/
└── priv/necto.manifest.json

apps/nf/opendsc_backup_cli/
└── priv/necto.manifest.json

scripts/
├── check.sh
├── check_layers.escript
└── manifest validation escript

test/
└── governance/ and fixture applications
```

**Structure Decision**: Reuse the existing Rebar application layout and scripts entry points. Add manifests beside application source in `priv/`; keep schema ownership in `necto_core`; keep validation as a build tool rather than runtime application state.

## Complexity Tracking

No constitution exception is required. C1a must not introduce C1b lifecycle behavior or a new runtime supervision child.

## Phase Gate Check (active phase: Build)

**Lane**: Full

C1a is a cross-repository platform contract affecting build behavior, all applications, provider resolution and source declaration ownership, so it is not light.

| Build gate | How this feature meets it | Status |
|------------|---------------------------|--------|
| fmt, compile with warnings as errors, xref clean | Existing `scripts/check.sh` remains the entry point; manifest validation runs in quick mode before tests. | Planned |
| Protocol behaviour tested with EUnit/CT and synthetic peers | C1a preserves existing protocol behavior; negative build fixtures cover manifest failures and core tests prove no DRA module dependency. | Planned |
| Every protocol behaviour cites RFC 6733 / 3GPP TS / IR.88 | No new protocol behavior is introduced. Existing behavior citations remain unchanged. | N/A |
| Part A invariants respected | Manifest kind/function is used only for layer classification; existing core/stack/NF boundaries remain enforced. | Planned |
| ADR written only if a new architectural element is introduced | Record the manifest as the platform metadata contract and source discovery as build validation. | Planned |
| README feature-status row and CHANGELOG entry updated | Update only as required by the behavior-change workflow. | Planned |

**Not planned in this phase**: coverage thresholds, generated-catalogue staleness checks, strict ExDoc inventories, dependency inventories, SBOMs, release verification, and tests that inspect CI workflow files or documentation line numbers.
