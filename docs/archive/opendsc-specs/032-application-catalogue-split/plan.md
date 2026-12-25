# Implementation Plan: Application Catalogue Split

**Branch**: `main` (feature slug `032-application-catalogue-split`) | **Date**: 2026-12-12 | **Spec**: [spec.md](spec.md)

**Input**: [Feature specification](spec.md), refined by [P1](../../docs/increments/P1.md)

## Summary

Split event and alarm definitions into behavior-conforming, owner-local
providers selected from each application's fixed environment list. Each
owner loads only its own modules and submits plain data to the platform table
builders; the platform never calls a Diameter provider. The existing lookup
functions remain merged compatibility views backed by a checked, generated
snapshot, so existing logging and alarm suites can use them before startup
without a platform-to-Diameter call. Runtime event and alarm behavior uses
the validated registration tables. Duplicate or missing registrations fail
visibly before readiness.

The platform behaviors are `nexgen_log_events` and `nexgen_alarm_defs`, each
with a `definitions/0` callback. Platform providers remain
`opendsc_log_events` and `opendsc_alarm_defs`; Diameter providers are
`opendsc_diameter_events` and `opendsc_diameter_alarms`.

## Technical Context

**Language/Version**: Erlang/OTP 29.1.2; rebar3 3.28.0.

**Primary Dependencies**: Existing OTP `logger`, `sasl`, `os_mon`, and
`diameter` applications; no new external dependencies.

**Storage**: No durable storage or new operator-editable configuration.
Provider lists are fixed per-application environment data. The event lookup
table is an atomic, versioned, data-only snapshot; the alarm table is part of
the versioned `opendsc_alarm_store` state. Neither table stores callbacks.

**Testing**: Preserve all existing logging and alarm suites unchanged. Add
one Common Test suite covering duplicate and missing provider registration.
Write parity cases before changing definitions. A test-profile-only harness
initializes owner-registered tables for unchanged standalone tests without
starting the complete node; it isolates and cleans up its state and never
adds a production fallback. Run the Build fast tier.

**Target Platform**: Supported Linux runtime; retain the existing defensive
non-Linux path that disables alarm management.

**Project Type**: Erlang/OTP release with `opendsc` as the public primary
application and `opendsc_diameter` as an included application. The latter is
loaded but not independently started by OTP.

**Performance Goals**: No new runtime event/alarm semantics. Lookup tables
are built during startup registration; event lookups remain in-memory and
provider modules are not called on event/alarm hot paths.

**Constraints**: Preserve every event and alarm contract; reject duplicates
and missing required providers before the node reports ready; no new
platform-to-Diameter call or dependency; no protocol behavior, operator
configuration, privacy policy, or durable format change; retain exact
dependency and toolchain pins.

**Scale/Scope**: Two registration owners; all current events and 14 alarm
types. This increment does not refactor ADR 0023's 19 existing
platform-to-Diameter debt pairs.

## Constitution Check

**Pre-research gate: PASS.** The accepted P1 recovery and reconciliation are
recorded in `docs/increments/P1.md` and the feature specification. This plan
adds no Diameter protocol behavior, external dependency, configuration
setting, security action, or persisted application data.

- **Principles II–IV, VII–IX**: Reuse OTP Diameter; preserve routing,
  configuration, logging and alarm behavior. Application-environment lists
  are fixed module wiring, not operator configuration. Owners load only
  their own providers and pass data to platform table builders.
- **Principles X–XII**: The specification inventories event ownership and all
  14 alarms, including severity and raise/clear conditions. Tests and generated
  catalogues preserve the definitions; public provider docs and project
  documentation are updated with implementation.
- **Principle XIII**: P1 refinement is reconciled and explicitly accepted by
  Stefano Bertuola on 2026-12-12; ordering recovery is documented.
- **Principles XIV, XIX–XX**: Exact pins and Build-phase gates remain in force;
  no later-phase gate is added.
- **Principles XV–XVI, XXI**: No new trust boundary, sensitive-data path, or
  security-relevant action is introduced. Existing allowlists, field
  sensitivity, masking, and audit rules remain unchanged.
- **Principle XVII**: No wire behavior changes; local startup and catalogue
  tests are the relevant acceptance. Existing synthetic-peer suites remain
  required by the fast tier.
- **Principle XVIII**: `opendsc_alarm_store` gains a versioned catalogue field
  and a `code_change/3` conversion from its current state shape. The release
  application/startup change requires a rolling restart; no durable format
  changes.

No constitution violation is introduced or requires a complexity exception.

## Project Structure

### Documentation (this feature)

```text
specs/032-application-catalogue-split/
├── plan.md
├── research.md
├── data-model.md
├── contracts/
│   └── catalogue-registration.md
└── quickstart.md
```

### Source Code (repository root)

```text
apps/
├── opendsc/
│   └── src/
│       ├── platform/nexgen_log_events.erl      # behavior contract
│       ├── platform/nexgen_alarm_defs.erl      # behavior contract
│       ├── platform/nexgen_catalogue_staging.erl # data-only startup handoff
│       ├── logging/opendsc_log_events.erl      # platform provider + legacy view
│       ├── alarms/opendsc_alarm_defs.erl       # platform provider + legacy view
│       ├── platform/opendsc_catalogue_compat.erl # generated merged snapshot
│       ├── assembly/opendsc_assembly_app.erl   # composition only; not platform
│       ├── assembly/opendsc_assembly_sup.erl   # composition only; not platform
│       ├── opendsc_app.erl
│       └── opendsc.app.src                    # primary app; includes Diameter
└── opendsc_diameter/
    └── src/
        ├── opendsc_diameter.app.src
        ├── opendsc_diameter_sup.erl
        ├── opendsc_diameter_events.erl
        └── opendsc_diameter_alarms.erl

test/
├── logging/                         # provider and registry EUnit tests
├── alarms/core/                     # alarm ownership/metadata tests
└── diameter/                        # application startup and readiness CT

scripts/gen_catalogues.escript       # generate compatibility snapshot and docs
docs/operations/                     # generated event and alarm catalogues
rebar.config                          # umbrella apps and release ordering
```

**Structure Decision**: Follow the P1 multi-application layout. The behavior
contracts live under the platform application's `src/platform/`; platform
providers are `opendsc_log_events` and `opendsc_alarm_defs`, and the Diameter
application owns `opendsc_diameter_events` and `opendsc_diameter_alarms`.
Each application's `event_providers` and `alarm_providers` environment
entries list only its own provider modules. The owner-local loader loads and
validates those modules, then submits plain definition data to
`opendsc_log` or `opendsc_alarm_store`; platform code never loads or invokes
Diameter modules. Relocate the current root `src/` tree, preserving its
subdirectories and module names, under `apps/opendsc/src/`; its existing
runtime modules remain owned by `opendsc`. The new Diameter supervisor and
providers live in `apps/opendsc_diameter/src/`. Preserve current `opendsc`
application environment, include, `priv`, test and build inputs.

The new `apps/opendsc/src/assembly/` directory is a composition-only
boundary, not platform code: only its modules join platform and Diameter
child specifications. Platform modules do not import, invoke or depend on
assembly or Diameter modules. The primary `opendsc.app.src` declares
`opendsc_diameter` as an OTP `included_application` and names the assembly
application callback. OTP loads the included application's environment but
does not independently start its application callback; the assembly
supervisor starts `opendsc_diameter_sup` explicitly as a child. ADR 0024
must record this new composition boundary without reclassifying the
existing platform facade or excusing the 19 existing ADR 0023 debt pairs.

Startup remains one synchronous `opendsc` application start:

1. The assembly callback asks the platform loader for platform definitions
   and the Diameter-owned loader for Diameter definitions. Each loader reads
   only its own environment lists. It submits both plain-data contributions
   to a platform-owned, versioned data-only staging snapshot; validate and
   seal both sets before platform bootstrap can emit any event. `opendsc_log`
   builds its event table from that data. No provider callback or function is
   stored in the snapshot.
2. The callback invokes the existing platform bootstrap. The composition
   supervisor supervises the included Diameter registration owner and the
   current platform and runtime children in one `rest_for_one` order, with
   the Diameter owner before all pre-existing children. The Linux alarm
   store initializes its own lookup table from the sealed staging data when
   it starts. Existing children retain their relative order; in particular
   the service cannot run before registration. On registration-owner
   restart, replace its previous contribution as part of the same serialized
   lifecycle, revalidate the complete snapshot, and restart later children;
   this is not an additional duplicate registration.
3. Keep existing dependency ordering under that single supervisor: a restart
   of a prerequisite restarts all later dependent runtime children. A
   registration or child-start failure
   aborts `application:ensure_all_started(opendsc)`, cleans up already-started
   children, staged data and logger changes, and never reports ready.
   Existing asynchronous readiness confirmation still waits for public
   `opendsc` startup; it must not block the application callback.
4. `application:stop(opendsc)` and `opendsc:stop/0` stop the complete
   composed tree and retain the existing bounded shutdown and logger
   restoration behavior, including cleanup of the staging snapshot. The
   release and `opendsc:start/0` continue to
   start `opendsc`; neither separately starts the included application.

On the existing non-Linux compatibility path, validate both owners' alarm
contributions as plain data before readiness but do not start an alarm store,
fabricate an active alarm service, or publish a store-backed alarm table.
Continue to report alarm management disabled. Linux remains the supported
target.

Missing lists, modules, or callbacks, conflicting field metadata and any
duplicate event name or alarm type abort startup before readiness.
`opendsc_log_events` and `opendsc_alarm_defs` retain their existing
merged read APIs as compatibility views backed by the generated
`opendsc_catalogue_compat` snapshot; provider contributions use the behavior
callback and do not replace those APIs. The generator compiles and reads
each owner provider and emits the snapshot and operator documentation.
During Build, snapshot freshness is checked by comparing the saved
pre-regeneration file with newly generated bytes; the existing documentation
check remains unchanged and is not extended. Compatibility accessors never
load or invoke providers. Runtime event and alarm operations use registered,
validated tables only.

## Phase Gate Check (active phase: Build)

**Lane**: Full. This introduces an application ownership boundary and public
registration contracts, so it is not a pattern-only Light-lane change.

| Build gate | How this feature meets it | Status |
|---|---|---|
| fmt, compile with warnings as errors, xref clean | Keep the exact project pins; run formatter, compile, and xref after app/provider wiring. No new reverse platform-to-Diameter edge is allowed. | Required |
| Protocol behavior tested with EUnit/CT and synthetic peers, failure paths included | No protocol behavior changes. Focused startup CT covers duplicate failures and readiness; existing synthetic-peer CT suites remain part of the fast tier. | Protocol-specific acceptance not applicable; fast tier required |
| Every protocol behavior cites RFC 6733 / 3GPP TS / IR.88 | No protocol behavior is added or changed. | Not applicable |
| Part A invariants respected (OTP diameter reuse, state ownership, admission, privacy masking) | OTP remains the protocol owner; tables store data only; the alarm-store state change is versioned and converted; existing event privacy rules remain authoritative. | Required |
| ADR written only if a new architectural element is introduced | Record the new owner-registration/startup contract in ADR 0024, linked to ADR 0023. | Required |
| README feature-status row and CHANGELOG entry updated | Update the P1 platform-track status and CHANGELOG when implementation lands; do not add a false F27 product-interface row. | Required at implementation/merge |

**Not planned in this phase**: making nightly coverage, catalogue staleness,
strict ExDoc/doctest, dependency inventory/audit, SBOM, release verification,
or later-phase gates blocking; tests that inspect CI workflow files, tool pins,
or documentation line numbers; broad refactoring of the 19 existing boundary
violations.

**Post-design gate: PASS subject to implementation and lifecycle tests.**
The included Diameter application loads only its own providers and submits
plain data to the platform table builders; no new platform-to-Diameter
dependency is added. The composition-only boundary is documented in ADR
0024. Existing
ADR 0023 violations remain debt and out of scope. Tables contain no functions;
the alarm-store state change has a versioned `code_change/3` conversion.
Required lists and duplicate checks complete before readiness. No external
dependency, operator-editable configuration, protocol behavior, security
action, or later-phase gate is added. P1's explicit maintainer acceptance and
order-recovery remain recorded in the increment.
