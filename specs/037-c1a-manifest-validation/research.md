# C1a Manifest and Build Validation Research

## Decision: OTP-native JSON parsing with a platform-owned schema

- **Decision**: Store the schema as `apps/core/necto_core/priv/necto.manifest.schema.json` and implement structural validation in an Erlang build escript using OTP's `json` module.
- **Rationale**: It avoids introducing an unapproved JSON-Schema dependency, keeps build validation available under the pinned OTP toolchain, and gives application-specific diagnostic control.
- **Alternatives considered**: Add an Erlang JSON-Schema package (dependency and pin cost); Elixir-only validation (would omit the quick OTP build); runtime-only validation (too late to catch missing source-tree manifests).

## Decision: Source discovery and declaration indexing

- **Decision**: A build escript enumerates project applications under `apps/*`, `apps/core/*`, `apps/stacks/*`, and `apps/nf/*`, discovers Erlang source `ets:new(...)`, named DETS opens, catalogue provider data, and manifest declarations, then compares sets.
- **Rationale**: This implements FR-008 through FR-011 and produces deterministic application-name diagnostics.
- **Alternatives considered**: Compile-time AST instrumentation (coupled to compilation order); runtime discovery (too late to fail builds; test-only stores may be mistaken for ownership).

## Decision: Test-only stores are excluded

- **Decision**: Named store discovery excludes paths under `test/`, `_build/`, dependencies and test helpers.
- **Rationale**: Only application-owned persistent or in-memory stores are in scope; synthetic tables used by tests are not ownership declarations.
- **Alternatives considered**: Include every `ets:new` regardless of path (false test declarations); accept only globally-known names (not maintainable).

## Decision: Manifest provider fallback

- **Decision**: Manifest providers are preferred; existing `application:get_env/3` keys remain fallback inputs for one release. Fallback use emits a warning through the existing compatibility warning event path.
- **Rationale**: This preserves M2/M4 runtime provider behavior while introducing the static contract.
- **Alternatives considered**: Immediate provider replacement (violates compatibility); reject legacy keys (violates one-release fallback).

## Decision: Core test provider seam

- **Decision**: Add or adapt a test support provider in `necto_core` that supplies configuration, catalogue and backup behavior without loading DRA modules.
- **Rationale**: Core tests must prove the manifest/provider split without DRA code in the test path.
- **Alternatives considered**: Mock an application manifest (does not prove provider replacement); load the DRA with excluded modules (violates SC-006).

## Decision: No C1b lifecycle implementation

- **Decision**: C1a resolves metadata and providers only. Existing assembly and supervisor startup remain untouched.
- **Rationale**: FR-020 and C1a/C1b separation prevent startup, drain and partial-catalogue behavior from changing in this increment.
- **Alternatives considered**: Manifest-driven startup in C1a (adds lifecycle behavior and violates the compatibility gate).

## Decision: Management contract format

- **Decision**: Management entries declare `{method, path_prefix}` pairs and are checked by set membership but do not change route registration.
- **Rationale**: It represents existing HTTP resources for later management discovery without changing Phoenix or CLI routes.
- **Alternatives considered**: Parse route modules automatically (framework-coupled); omit management declarations (violates FR-012).
