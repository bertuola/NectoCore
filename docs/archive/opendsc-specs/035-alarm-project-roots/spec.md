# Feature Specification: Alarm Project Roots

**Feature Branch**: `tooling-after-m2`

**Created**: 2026-12-23

**Status**: Draft

**Input**: Recognise the project root using `rebar.config` and `apps/core`,
without depending on the DRA's location.

## User Scenarios & Testing

### User Story 1 - Protect the development project (Priority: P1)

An operator running from the NectoCore development tree must not place alarm
history inside the project, even when the network function is relocated.

**Why this priority**: Alarm history must remain outside protected runtime and
development trees.

**Independent Test**: Exercise root discovery and history validation using
isolated development-tree fixtures.

**Acceptance Scenarios**:

1. **Given** a development application beneath a tree containing a regular
   `rebar.config` file and an `apps/core` directory, **When** protected roots
   are derived, **Then** that project and the runtime root are protected.
2. **Given** a development application outside the runtime root without both
   project markers, **When** protected roots are derived, **Then** discovery
   fails closed.
3. **Given** an application already inside the runtime root, **When** protected
   roots are derived, **Then** that runtime root remains sufficient.

### Edge Cases

- A file named `apps/core` is not a directory and does not qualify.
- A directory named `rebar.config` is not a regular file and does not qualify.
- Unsafe path components and unsupported platforms retain their existing
  rejection behaviour.
- When several ancestors qualify, the nearest qualifying ancestor is selected.

## Requirements

### Functional Requirements

- **FR-001**: Development root discovery MUST require both a regular
  `rebar.config` and an `apps/core` directory in the same ancestor.
- **FR-002**: Discovery MUST NOT require a particular network-function path.
- **FR-003**: Unverified development roots MUST continue to fail closed, and
  history beneath either protected root MUST remain rejected.
- **FR-004**: Bundled-runtime discovery, platform handling and unsafe-path
  rejection MUST remain unchanged.

### Operator-visible changes

- A development tree with both new markers is recognised regardless of the
  DRA location.
- A legacy development tree that has an application source marker but lacks
  `apps/core` is no longer recognised and fails closed.
- No configuration keys, event names, alarms, metrics or peer-visible
  behaviour change.

## Success Criteria

### Measurable Outcomes

- **SC-001**: All four marker combinations produce the specified discovery
  outcome in isolated tests.
- **SC-002**: History inside a recognised project is rejected and existing
  bundled-runtime and invalid-path tests continue to pass.

## Assumptions

- The repository layout identifies NectoCore development roots through
  `rebar.config` and `apps/core`.
- Production releases continue to use the bundled-runtime path.
