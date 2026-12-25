# Feature Specification: Application Catalogue Split

**Feature Branch**: `main`

**Created**: 2026-12-12

**Status**: Draft

**Input**: User description: "Let each application register its own log events and alarm types instead of keeping one mixed catalogue. Define nexgen_log_events (events/0) and nexgen_alarm_defs (alarms/0). Platform events (node.*, alarm.*) and alarm types (memory_high, disk_almost_full, configuration_persistence_failed, configuration_last_known_good) stay in the platform. Diameter events (diameter.*, backend.*, topology.*) and the ten Diameter alarm types move to Diameter modules. Event names, fields, levels, alarm types, severities and clear rules do not change. A duplicate registration is a startup error."

## Clarifications

### Session 2026-12-12

- Q: When duplicate event or alarm registrations make startup fail, what information should the startup error identify? → A: Identify the duplicate kind, identifier, and both owner names, without including the full definition payload.
- Q: Should the new behavior-module and application-environment design supersede the existing provider API and configuration constraint? → A: Yes; `nexgen_log_events` and `nexgen_alarm_defs` are behavior contracts, owner-local fixed application-environment lists name concrete providers, and those internal lists are not operator-editable settings.
- Q: How should provider loading preserve the platform/Diameter boundary? → A: Each owner loads only its own providers and submits plain definition data to platform table builders; platform code does not invoke Diameter providers.
- Q: How should the split preserve existing logging and alarm suite calls? → A: Keep existing lookup functions as merged compatibility views and use separate provider callbacks for owner-only definitions.
- Q: Which callback should behavior providers use while keeping existing lookup functions intact? → A: Each behavior defines `definitions/0`; legacy `events/0` and `catalogue/0` remain merged lookup views.
- Q: How can unchanged suites use merged compatibility views without a platform-to-Diameter call before application startup? → A: Generate a checked, immutable compatibility snapshot from all owner providers; runtime table registration still uses owner-submitted data, and accessors never invoke provider modules.

## User Scenarios & Testing

### User Story 1 - Register definitions by application (Priority: P1)

Platform and Diameter maintainers can define the events and alarm types owned by their application without editing a shared mixed definition list.

**Why this priority**: Clear ownership lets each application evolve its own operational definitions while preserving the platform/Diameter boundary.

**Independent Test**: Start with non-overlapping platform and Diameter definitions, register both sets, and verify that each definition is available under its owning application and the node starts successfully.

**Acceptance Scenarios**:

1. **Given** platform event and alarm definitions, **When** the platform loads its owner-local provider modules, **Then** `opendsc_log_events` and `opendsc_alarm_defs` implement the `nexgen_log_events` and `nexgen_alarm_defs` behaviors through `definitions/0` and contribute only platform-owned definitions.
2. **Given** Diameter event and alarm definitions, **When** the Diameter application loads its owner-local provider modules, **Then** `opendsc_diameter_events` and `opendsc_diameter_alarms` implement those behaviors through `definitions/0` and contribute only Diameter-owned definitions.
3. **Given** a valid definition owned by either application, **When** an operator or maintainer consults the generated catalogue, **Then** its owner is identifiable and the definition is present.

### User Story 2 - Preserve operational meaning (Priority: P1)

Operators continue to receive the same event and alarm behavior after ownership is separated.

**Why this priority**: Catalogue organization must not alter operational alerts, event searches, or established handling.

**Independent Test**: Compare the registered definitions with the existing catalogue and exercise representative event and alarm transitions before and after registration is split.

**Acceptance Scenarios**:

1. **Given** an existing event, **When** it is registered by its owning application, **Then** its event name, fields, field meanings, level behavior, and trigger remain unchanged.
2. **Given** an existing alarm type, **When** it is registered by its owning application, **Then** its type, severity, raise condition, and clear condition remain unchanged.
3. **Given** the same runtime inputs as before the split, **When** the node emits events and alarm transitions, **Then** their observable behavior is unchanged.
4. **Given** the existing logging and alarm test suites, **When** the split is implemented, **Then** those suites pass without source changes.

### User Story 3 - Reject conflicting registrations (Priority: P1)

The node does not start with ambiguous event or alarm ownership.

**Why this priority**: Choosing one of two definitions silently can make emitted events or alarm interpretation depend on registration order.

**Independent Test**: Register two definitions with the same event name, then repeat with the same alarm type; in each case verify startup fails visibly before the node reports ready.

**Acceptance Scenarios**:

1. **Given** two applications register the same event name, **When** startup validates registrations, **Then** startup fails and identifies the duplicate event name.
2. **Given** two applications register the same alarm type, **When** startup validates registrations, **Then** startup fails and identifies the duplicate alarm type.
3. **Given** duplicate definitions whose metadata is identical, **When** startup validates registrations, **Then** startup still fails rather than deduplicating or selecting by order.
4. **Given** a required owner provider list or provider callback is missing, **When** startup builds the catalogue tables, **Then** startup fails visibly before readiness instead of silently using an empty or partial table.
5. **Given** duplicate or missing registrations, **When** the new registration suite runs, **Then** it verifies explicit startup failure and confirms the node does not report ready.

### Edge Cases

- A duplicate registration is an error even when both definitions have identical fields, levels, severity, or clear rules.
- A duplicate with conflicting metadata must fail in the same way as an identical duplicate.
- Event families whose names do not share the `diameter.*`, `backend.*`, or `topology.*` prefixes still have an explicit owner; protocol overload events belong to Diameter.
- Definition order must not affect ownership, generated catalogue contents, or duplicate detection.
- Existing event definitions with conditional levels retain their current level rules.
- A missing optional event or alarm must not be fabricated as a default definition.
- A missing required owner provider list, listed module, behavior callback, or provider result must fail startup visibly before readiness.

## Requirements

### Functional Requirements

- **FR-001**: The platform and Diameter application MUST register their log-event and alarm definitions independently; adding a definition to one owner MUST NOT require editing the other owner's definition list.
- **FR-002**: The platform-owned event set MUST retain `node.*`, `alarm.*`, configuration, management, authorization, audit, and capture events. The Diameter-owned event set MUST contain `diameter.*`, `backend.*`, and `topology.*` events, along with the existing `overload_report_received`, `overload_report_sent`, `abatement_applied`, and `abatement_ended` events. No existing event may be omitted or assigned to both owners.
- **FR-003**: The platform MUST define behavior contracts in `nexgen_log_events` and `nexgen_alarm_defs`, each with a `definitions/0` callback. `opendsc_log_events` and `opendsc_alarm_defs` MUST implement the corresponding contracts for platform-owned definitions; `opendsc_diameter_events` and `opendsc_diameter_alarms` MUST implement them for Diameter-owned definitions.
- **FR-004**: Splitting event ownership MUST preserve every existing event name, trigger, field, field meaning, field sensitivity, common-field contract, and level rule. It MUST NOT change emitted event behavior.
- **FR-005**: The platform MUST retain exactly these four platform alarm types, with their existing severity and raise/clear rules:

  | Alarm type | Severity | Raise condition | Clear condition |
  | --- | --- | --- | --- |
  | `memory_high` | major | `os_mon` reports high system memory | A valid measurement is at or below the memory clear threshold |
  | `disk_almost_full` | major | `os_mon` reports a nearly full disk | A valid measurement is at or below the disk clear threshold |
  | `configuration_persistence_failed` | major | A required active-configuration or recovery artifact remains pending after persistence failure | Every required pending artifact is durably published |
  | `configuration_last_known_good` | major | Startup selects the standalone last-known-good configuration because the primary source is unusable | A subsequent successful startup selects a valid primary configuration |

- **FR-006**: Diameter modules MUST own exactly these ten existing Diameter alarm types, retaining their current severity and raise/clear rules:

  | Alarm type | Severity | Raise condition | Clear condition |
  | --- | --- | --- | --- |
  | `pseudonym_resolution_failing` | major | Unresolvable pseudonyms exceed the configured rolling threshold | Unresolvable pseudonyms fall below the configured clear threshold |
  | `peer_down` | major | A configured peer is down beyond startup grace and raise debounce | The peer is up beyond stable-up debounce |
  | `peer_overloaded` | major | At least one authorized overload condition is active for the peer | All overload conditions for the peer have ended |
  | `local_overload` | major | Local in-flight request pressure reaches the configured high watermark | Local pressure reaches the clear watermark or local reporting is disabled |
  | `realm_unreachable` | critical | No usable route remains beyond startup grace and raise debounce | A route is usable beyond stable-up debounce |
  | `capabilities_exchange_failed` | major | An identifiable capabilities exchange is rejected, times out, or has no common application | A successful exchange occurs with the configured peer |
  | `backend_failing` | major | At least five backend failures or timeouts occur in a rolling 60-second window | Fewer than two backend failures or timeouts remain in that window |
  | `duplicate_peer_connection` | minor | A duplicate inbound connection is rejected | No further duplicate rejection occurs during the quiet interval |
  | `sctp_path_down` | minor | A path of a live SCTP association is inactive, including at connect time | The path becomes active or its association closes |
  | `sctp_parameters_inconsistent` | warning | Association maximum retransmissions exceed the sum of path maximum retransmissions | The parameter set is corrected and the peer is restarted |

- **FR-007**: Moving alarm definitions MUST preserve all existing alarm types, managed-object identity rules, severity, probable cause, specific problem, operator action, raise condition, and clear condition. No new alarm behavior is introduced.
- **FR-008**: Startup MUST fail visibly if more than one application registers the same event name or alarm type, regardless of whether the duplicate definitions are identical. Startup MUST NOT silently select, merge, or override duplicate registrations, and the node MUST NOT report ready with an ambiguous catalogue. The startup error MUST identify the duplicate kind, identifier, and both owner names, without including the full definition payload.
- **FR-009**: Generated event and alarm catalogues MUST derive from the application-owned registrations, include each existing definition exactly once with its owner identifiable, and remain complete and deterministic. Their public meaning and contents MUST remain unchanged apart from ownership attribution.
- **FR-010**: This feature MUST NOT introduce operator-editable configuration settings, change security or privacy policy, or alter protocol, routing, alarm-transition, logging, or other runtime behavior beyond establishing registration ownership and rejecting invalid registrations. Fixed owner-local application-environment provider lists are permitted.
- **FR-011**: Implementation documentation MUST describe the behavior contracts, provider ownership, and startup registration. Generated catalogues and project documentation MUST follow the existing process. No new log event or alarm type is introduced.
- **FR-012**: `opendsc_log` and, on Linux, `opendsc_alarm_store` MUST build their lookup tables from registered owner data at startup. Each application MUST load only provider modules listed in its own application environment and submit plain definition data; platform code MUST NOT invoke Diameter provider modules.
- **FR-013**: Existing logging and alarm suites MUST pass unchanged. One new registration suite MUST cover duplicate and missing provider registrations and verify failure before readiness.
- **FR-014**: Legacy merged accessors MUST remain usable before application startup and MUST NOT invoke Diameter provider modules. Their complete data MUST be generated and checked from owner provider callbacks; runtime event and alarm behavior MUST use the validated registered tables, not the compatibility snapshot.
- **FR-015**: When event providers share a field identifier, its path, meaning and sensitivity MUST agree exactly. Their ordered common-field lists and meanings MUST also agree. Incompatible shared metadata MUST fail registration before publication; identical shared metadata is permitted.
- **FR-016**: On the existing non-Linux compatibility path, startup MUST validate both owners' alarm definitions without starting or fabricating an alarm store; alarm management remains disabled.
- **FR-017**: `application:ensure_all_started(opendsc)` MUST synchronously reject invalid registration or child startup and preserve its existing successful-start behavior. `application:stop(opendsc)` MUST stop the composed tree, preserving bounded shutdown and logger restoration. The Diameter owner is an OTP included application, not an independently started application; composition-only code MUST remain outside the platform/Diameter ownership boundary.

### Key Entities

- **Event definition**: An existing named operational event, its trigger, fields, field meanings, sensitivity classifications, and level behavior, registered by one owning application.
- **Alarm definition**: An existing alarm type, its managed-object identity rules, severity, probable cause, specific problem, operator action, and raise/clear conditions, registered by one owning application.
- **Application registration**: The owner-local provider modules listed in application environment and the plain event/alarm data they contribute at startup.
- **Duplicate registration**: An event name or alarm type present in more than one application registration; it makes startup fail.

## Success Criteria

### Measurable Outcomes

- **SC-001**: 100% of existing event definitions are registered exactly once by their assigned owner, with event names, fields, field meanings, sensitivity classifications, triggers, and level behavior unchanged.
- **SC-002**: All 14 existing alarm types are registered exactly once: four platform types and ten Diameter types, with their existing severity and raise/clear rules unchanged.
- **SC-003**: 100% of duplicate event-name and alarm-type startup scenarios fail visibly before readiness; zero duplicate registrations are silently resolved.
- **SC-004**: With unique registrations, the node starts and existing event emissions and alarm transitions remain behaviorally equivalent to the pre-split baseline.

## Assumptions

- The platform owner and included Diameter application are the two registration owners addressed by this feature. The primary `opendsc` application hosts a composition-only boundary; inclusion does not mean OTP independently starts the Diameter application. This feature does not otherwise change runtime behavior.
- Existing non-Diameter operations events (configuration, management, authorization, audit, and capture) remain platform-owned. The unprefixed `overload_report_received`, `overload_report_sent`, `abatement_applied`, and `abatement_ended` events are Diameter-owned because they describe Diameter overload handling.
- `nexgen_log_events` and `nexgen_alarm_defs` are behavior contracts; the concrete module names and owner split are specified in FR-003. The owner-local provider lists are fixed application-environment data, not operator configuration.
- Generated operator-facing catalogue documents may display definitions from both owners together, provided ownership is clear and the authoritative registrations remain separate.
- This split does not change logging privacy rules, alarm behavior, or any configuration contract.
