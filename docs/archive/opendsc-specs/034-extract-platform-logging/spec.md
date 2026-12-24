# Feature Specification: Reusable Platform Logging

**Feature Branch**: `main` (unchanged; no branch hook installed)

**Feature Directory**: `specs/034-extract-platform-logging`

**Created**: 2026-12-13

**Status**: Draft

**Input**: The specification input in the [P2 refinement](../../docs/increments/P2.md):
extract reusable platform logging while preserving OpenDSC logging and privacy,
existing interfaces, catalogue registration and coordinated publication; prove
parity and independent use by a synthetic owner.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Preserve operational logging (Priority: P1)

An operator diagnoses a node using existing logs. Existing OpenDSC callers
continue to produce the same events, fields, levels and privacy protections
before and after the logging extraction.

**Why this priority**: Operators and existing callers must not experience a
logging or privacy regression during the split.

**Independent Test**: Compare preserved representative output and existing
caller behavior before and after the extraction, including pre-start access,
normal startup and failure diagnostics.

**Acceptance Scenarios**:

1. **Given** an existing caller and event, **When** the event is emitted,
   **Then** its level, structured fields, timestamp behavior and permitted
   values match the baseline.
2. **Given** sensitive or invalid input, **When** it is handled, **Then**
   existing masking, redaction and payload-free diagnostics are preserved.
3. **Given** a consumer before node startup, **When** it reads the existing
   catalogue view, **Then** the same public view remains available without
   introducing a platform dependency on Diameter.
4. **Given** a missing runtime catalogue, **When** existing fallback behavior
   applies, **Then** the failure remains explicitly reported as before.

### User Story 2 - Reuse logging independently (Priority: P1)

An application owner uses the generic logging capability with its own event
definitions and policy, without needing OpenDSC, Diameter or alarm
implementation.

**Why this priority**: Independent reuse is the purpose of the extraction.

**Independent Test**: Run a synthetic owner in isolation without OpenDSC or
Diameter, emit a permitted event, verify privacy enforcement and reject an
invalid registration.

**Acceptance Scenarios**:

1. **Given** a valid synthetic owner, **When** it registers and logs in
   isolation, **Then** its event is emitted under its own supplied policy.
2. **Given** an invalid or conflicting registration, **When** the owner
   registers, **Then** the failure is explicit and no partial registration is
   treated as successful.
3. **Given** a synthetic owner with sensitive data, **When** its events are
   emitted or rejected, **Then** the owner's privacy policy is enforced.

### User Story 3 - Preserve coordinated lifecycle (Priority: P1)

An operator starts, stops or restarts the node and receives the existing
logging and alarm catalogue behavior, including safe cleanup on failure.

**Why this priority**: Partial publication or lost logger state can hide
operational failures and weaken privacy.

**Independent Test**: Exercise normal startup and stop, failed startup, owner
restart and duplicate or missing registrations; inspect publication and
restored logger behavior.

**Acceptance Scenarios**:

1. **Given** both existing catalogue owners, **When** startup succeeds,
   **Then** event and alarm publication remains coordinated and complete.
2. **Given** duplicate, missing, invalid or conflicting required data,
   **When** startup is attempted, **Then** it fails visibly before readiness
   without a partial publication or fabricated successful registration.
3. **Given** normal stop, failed startup or an owner restart, **When** the
   lifecycle completes, **Then** logger state, failure handling and privacy
   protections follow the existing rules.
4. **Given** an existing installation or management workflow, **When** the
   node is built or packaged, **Then** the extracted capability is present
   and existing management integration remains usable.

### Edge Cases

- Unknown events, fields and malformed metadata retain their current outcomes
  and do not disclose credentials, subscriber identifiers, AVP values or
  payloads.
- Identical as well as conflicting duplicate registrations retain their
  existing rejection behavior.
- Startup failure after partial preparation restores prior logger state and
  does not expose a partially published event/alarm catalogue.
- A provider or owner restart cannot weaken field sensitivity or leave stale
  registrations treated as current.
- Variable timestamps and other inherently variable values are normalized for
  parity comparison without masking meaningful differences.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The reusable `plat_log` capability MUST provide generic event
  cataloguing, allowlisting, JSON formatting and masking without depending on
  OpenDSC, Diameter or alarm implementation.
- **FR-002**: Application owners MUST supply their own event definitions,
  identity, field-validation and masking policy through an internal
  composition contract; these are not operator-editable settings.
- **FR-003**: Existing `opendsc_log` and `opendsc_json_formatter` public
  interfaces and the pre-start catalogue view MUST remain compatible, without
  introducing a platform-to-Diameter dependency.
- **FR-004**: Existing OpenDSC event names, triggers, levels, structured
  fields and meanings, emitted values, RFC 3339 timestamp behavior, masking,
  redaction, sensitivity handling and payload-free diagnostics MUST be
  preserved.
- **FR-005**: Existing application-owned catalogue registration and explicit
  duplicate, missing, invalid and conflicting registration failures MUST be
  preserved. Composition MUST retain coordinated event/alarm publication and
  startup ordering without making logging depend on alarm implementation.
- **FR-006**: Existing logger setup, safety filtering, failure handling and
  restoration MUST be preserved for startup, normal stop, failed startup and
  restart. Missing required provider data MUST NOT create partial publication
  or success-shaped startup; the explicitly reported runtime
  catalogue-unavailable fallback remains unchanged.
- **FR-007**: A synthetic non-Diameter owner MUST be able to use the extracted
  capability in isolation without OpenDSC or Diameter, including successful
  logging, privacy enforcement and explicit registration failures.
- **FR-008**: Representative output, accepted and rejected inputs, lifecycle
  cleanup, registration failures and privacy behavior MUST be compared with
  pre-extraction evidence and existing logging and catalogue tests.
- **FR-009**: Existing builds, management integration and release packaging
  MUST include the extracted capability. Its contract, compatibility and
  relevant operational impacts MUST be documented; the upgrade class is a
  rolling restart.
- **FR-010**: This feature MUST NOT introduce operator-facing settings,
  event or alarm types, protocol behavior, durable-format changes or a new
  audit or management framework.

### Key Entities

- **Event definition**: An owner-supplied event identity, level and permitted
  field and sensitivity metadata.
- **Owner policy**: The application-supplied identity, validation and masking
  rules governing its definitions and emitted values.
- **Catalogue publication**: The coordinated, validated availability of
  event and alarm definitions to the running node.
- **Parity evidence**: Representative pre-extraction inputs and expected
  output, lifecycle and failure outcomes used for comparison.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: All preserved representative event cases retain their baseline
  event identity, fields, levels, privacy behavior and observable outcomes.
- **SC-002**: All existing public logging and pre-start catalogue scenarios
  exercised by the parity cases remain usable without caller changes.
- **SC-003**: The isolated synthetic owner successfully logs and enforces
  privacy without OpenDSC or Diameter; every exercised invalid registration
  is rejected explicitly.
- **SC-004**: Every exercised duplicate, missing, invalid and conflicting
  registration fails without a successful partial publication, and every
  exercised lifecycle cleanup preserves the prior logger state as required.
- **SC-005**: Existing logging and catalogue suites, packaging checks and the
  Build-phase fast tier pass on the pinned toolchain.

## Assumptions

- P1's application-owned catalogue registration is merged and tagged; release
  acceptance is separate from this prerequisite.
- Existing definitions and behavior, not a new event catalogue or privacy
  policy, are the parity baseline. The audit trail remains outside this scope.
- The [P2 refinement](../../docs/increments/P2.md) defines the agreed scope and
  acceptance scenarios. Pinned-OTP logger ownership and restoration details
  remain a planning-time verification, not permission to change behavior.
- P2 is one independently buildable increment; extracting alarm management
  remains P3 and the management framework remains P6.
