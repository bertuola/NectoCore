# Feature Specification: Archive Check Cleanup

**Feature Branch**: `fix-management-contracts`

**Created**: 2026-12-24

**Status**: Draft

**Input**: Remove checks of archived OpenDSC specification documents while
retaining live contracts and preserving historical documents for reference.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Separate historical documents from live checks (Priority: P1)

Maintainers can retain historical specifications for reference without
requiring them in the current documentation inventory.

**Why this priority**: Historical material is not a live product contract.

**Independent Test**: Check the historical documents and the live inventory.

**Acceptance Scenarios**:

1. **Given** the historical fixture documents, **When** cleanup is complete,
   **Then** their contents are unchanged in the archive and absent from the
   duplicated documentation-design fixture.
2. **Given** the documentation inventory, **When** its contract is checked,
   **Then** its five live design documents remain required and historical
   specification documents are not required.

### User Story 2 - Preserve executable contracts (Priority: P1)

Maintainers can continue running management, Spec Kit and interop tests against
their live contracts and fixtures.

**Why this priority**: These files remain test dependencies.

**Independent Test**: Run the affected tests with their existing live fixtures.

**Acceptance Scenarios**:

1. **Given** the existing live fixtures, **When** their tests run, **Then**
   their paths and contents remain available and their assertions are retained.

### Edge Cases

- Historical documents absent from the current archive must not be deleted;
  preserve their contents there before removing their fixture copies.
- Unrelated pending changes and existing non-archived inventory checks remain
  untouched.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Preserve all 42 historical fixture documents byte-for-byte in the
  archive and remove their documentation-design fixture copies.
- **FR-002**: Remove only inventory checks requiring these historical
  documents; keep the exact-list and existence checks for five live documents.
- **FR-003**: Preserve the management contracts, Spec Kit and interop fixtures
  and their test assertions.
- **FR-004**: Record the removed checks and the requested migration ledger line.
- **FR-005**: No operator-visible or peer-visible behavior changes.

### Key Entities

- **Historical document**: Reference-only OpenDSC specification material.
- **Live contract**: Material current tests consume to verify product behavior.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: All 42 historical documents are preserved byte-for-byte in the
  archive and none remain in the duplicate fixture.
- **SC-002**: All five live design documents remain subject to both inventory
  membership and file-existence checks.
- **SC-003**: All three live fixture groups remain available to their readers.
- **SC-004**: The ledger identifies each removed category of check.

## Assumptions

- The existing fixture documents are the authoritative available copies when
  the target archive is missing them.
- Historical documents not part of the 42 fixture copies are outside this
  cleanup.
