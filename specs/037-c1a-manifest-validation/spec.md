# Feature Specification: C1a Manifest and Build Validation

**Feature Branch**: `c1a-manifest`

**Created**: 2026-12-25

**Status**: Draft

**Input**: User description: "C1a — manifest and build validation"

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Validate Every Application Manifest (Priority: P1)

A release builder must be able to prove that every application included in the source tree declares complete, valid static metadata. Missing or malformed application metadata stops the build before a release can be produced.

**Why this priority**: A manifest is the common application contract required for all later platform runtime, redundancy, management, observability, and state-replication features.

**Independent Test**: Run the build validation in a source tree containing one valid application and one application with a missing or invalid manifest; the build accepts the first case and rejects the second with an application-specific failure.

**Acceptance Scenarios**:

1. **Given** every application under `apps/` has a complete, schema-valid manifest, **When** the quick build checks run, **Then** validation succeeds.
2. **Given** an application under `apps/` has no manifest, **When** the quick build checks run, **Then** the build fails and identifies that application.
3. **Given** an application manifest does not match the platform schema, **When** the quick build checks run, **Then** the build fails and identifies the manifest field or validation rule that failed.

---

### User Story 2 - Prevent Undeclared Observable Contracts (Priority: P1)

A maintainer changing an application must not be able to add an event, alarm, metric, state store, or provider contract that is not declared and verified. This keeps catalogue and state ownership visible for operators and future runtime features.

**Why this priority**: Undeclared observable names or storage would make releases inconsistent and prevent later automation from discovering ownership safely.

**Independent Test**: Add an event, alarm, or named storage declaration to an application without updating its manifest, then run the build and verify that validation rejects the change.

**Acceptance Scenarios**:

1. **Given** an application emits an event or alarm not declared in its manifest, **When** build validation runs, **Then** the build fails and identifies the undeclared name.
2. **Given** a manifest declares an event or alarm that is absent from the application's catalogue provider, **When** build validation runs, **Then** the build fails and identifies the missing catalogue entry.
3. **Given** an application creates a named persistent or in-memory store without declaring it in the manifest, **When** build validation runs, **Then** the build fails and identifies the undeclared store.
4. **Given** a store is declared in the manifest with an invalid or missing ownership class, **When** build validation runs, **Then** the build fails and identifies the invalid class.

---

### User Story 3 - Preserve Existing Runtime Behaviour (Priority: P1)

An operator or application user must see no change to startup order, catalogue contents, backup contents, configuration loading, names, routes, or test outcomes while the static manifest replaces environment registrations.

**Why this priority**: C1a introduces a second source of application metadata; changing release behavior during that migration would violate the increment's compatibility requirements.

**Independent Test**: Compare existing application startup, catalogues, backup sources, configuration behavior, routes, and test outcomes before and after manifest introduction.

**Acceptance Scenarios**:

1. **Given** an application manifest is available, **When** its providers are resolved, **Then** the existing provider registrations and runtime outcomes remain unchanged.
2. **Given** legacy application-environment keys are used during the compatibility release, **When** those keys supply a provider, **Then** the existing behavior is preserved and a warning event is emitted.
3. **Given** core test support replaces the manifest provider configuration, **When** core tests run, **Then** no DRA module is required and the tests pass.

---

### Edge Cases

- What happens when a manifest references a provider module that cannot be loaded?
- How does the build distinguish a missing manifest from a malformed manifest?
- What happens when catalogue providers disagree about the same event or alarm name?
- What happens when an application declares a metric or management resource but no implementing source is discoverable?
- How does validation handle a store that is declared but is never created?
- What happens when a manifest uses legacy fallback fields with the compatibility period already active?

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Every application under `apps/` MUST contain a static manifest at `priv/necto.manifest.json`.
- **FR-002**: Each manifest MUST identify the application name, kind, version, redundancy modes and default redundancy mode, and network-function group where applicable.
- **FR-003**: Supported application kinds MUST be limited to core, stack, and network function.
- **FR-004**: Supported redundancy modes MUST be limited to A, B, and C, and the declared default MUST be one of the modes supported by that application.
- **FR-005**: The network-function manifest MUST declare a function group; applications of other kinds MUST NOT require one.
- **FR-006**: Each manifest MUST identify platform provider modules for configuration, catalogue compatibility, events, alarms, and backup items.
- **FR-007**: The manifest format MUST be validated against a platform-owned JSON Schema before build or release acceptance.
- **FR-008**: Every event and alarm emitted by an application MUST be declared in that application's manifest.
- **FR-009**: Every event and alarm declared in a manifest MUST exist in the application's catalogue provider data.
- **FR-010**: Every metric name reported by an application MUST be declared in its manifest.
- **FR-011**: Every named ETS table or persistent store owned by an application MUST be declared in its manifest with one of replicated, rebuildable, or local.
- **FR-012**: Every HTTP management resource contributed by an application MUST declare its method and path prefix without changing the existing route contract.
- **FR-013**: The quick build mode and CI build SHALL run all manifest and declaration validation checks.
- **FR-014**: A missing, malformed, or inconsistent manifest SHALL fail the build with the application name and affected declaration in the diagnostic.
- **FR-015**: Application kind and function group SHALL replace the build's layer lookup table for layer classification, while preserving the existing layer rule that core calls neither, stacks call only core, and network functions may call stacks or core.
- **FR-016**: Existing application-environment provider keys SHALL remain readable as a fallback for one release.
- **FR-017**: Use of an application-environment provider fallback SHALL emit a warning event while preserving the same provider behavior.
- **FR-018**: Core test support SHALL provide a test configuration provider that replaces the manifest provider and permits core tests to run without DRA modules in the code path.
- **FR-019**: C1a SHALL preserve startup order, catalogue contents, backup contents, configuration loading, operator-visible names, routes, and existing test outcomes.
- **FR-020**: C1a SHALL not implement application runtime start, drain, or stop behavior from manifests; that behavior is reserved for C1b.

### Key Entities *(include if feature involves data)*

- **Application Manifest**: Static application metadata containing identity, kind, redundancy, providers, declarations, and management resources.
- **Platform Schema**: The platform-owned JSON definition that determines valid manifest structure and field values.
- **Provider Set**: Modules supplying configuration, catalogue compatibility, event, alarm, and backup behavior for an application.
- **Observable Declaration**: An event, alarm, metric, or management resource name owned and declared by an application.
- **Owned Store**: A named ETS table or persistent store with a replicated, rebuildable, or local ownership class.
- **Catalogue**: The application-owned source of currently emitted event and alarm names.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: 100% of applications under `apps/` have present, schema-valid manifests.
- **SC-002**: 100% of emitted application events and alarms are declared and match a catalogue entry.
- **SC-003**: 100% of named ETS tables and persistent stores are declared with a valid ownership class.
- **SC-004**: A missing manifest, invalid schema field, undeclared event or alarm, or undeclared named store produces a failed build every time in validation tests.
- **SC-005**: Existing full-suite test outcomes remain unchanged after manifest adoption.
- **SC-006**: Core tests execute with DRA modules absent while retaining catalogue, configuration, and backup behavior in the test provider.

## Assumptions

- The existing application catalogue providers remain the authoritative source of catalogue contents during C1a.
- The DRA manifest uses the existing DRA routes and declares redundancy mode A.
- The two DRA applications share the `dra` function group.
- Legacy application-environment provider keys continue to be valid for one release and are not removed in C1a.
- C1b separately owns application runtime lifecycle behavior, ordering dependencies, drain timing, and partial-catalogue publication.
