# Implementation Plan: Alarm Project Roots

**Branch**: `tooling-after-m2` | **Date**: 2026-12-23 | **Spec**: [spec.md](spec.md)

## Summary

Recognise a development project using a regular `rebar.config` and an
`apps/core` directory, independently of any network-function path. Preserve
fail-closed validation and bundled-runtime behaviour.

## Technical Context

- **Language/runtime**: Erlang/OTP 29.1.2.
- **Dependencies**: OTP `filelib` and the existing alarm path validator.
- **Storage**: Existing alarm history; no format or state changes.
- **Testing**: EUnit fixture and separate-VM supervisor tests; full checks.
- **Target**: Linux development trees and bundled releases.
- **Scope**: `necto_alarm_roots`, its existing root tests and operator docs.
- **Upgrade class**: Rolling restart; no persisted data migration.

## Constitution Check

- Core remains independent of network-function paths (principle I).
- Existing fail-closed history protections remain (principles VI and XI).
- Operator-visible discovery changes are listed in the specification.
- Tests precede implementation; run `scripts/check.sh full` after the commit.
- No protocol, persistent-format, state-owner or supervision changes.

Post-design: these gates remain satisfied. No new external interface or
architectural element is introduced.

## Design

1. Update existing fixtures to build `apps/core`, and add negative marker
   combinations and nearest-ancestor coverage. Confirm the new tests fail.
2. Replace the DRA-specific marker check with `filelib:is_dir/1` for
   `apps/core`, retaining the existing regular-file and ancestor checks.
3. Update the operator guidance and run focused tests before committing.

## Project Structure

- `apps/core/necto_core/src/alarms/necto_alarm_roots.erl`: discovery.
- `test/alarms/core/opendsc_alarm_roots_tests.erl`: fixtures and tests.
- `test/diameter/opendsc_catalogue_registration_SUITE.erl`: root fixture.
- `docs/installation.md`: operator-visible development-root requirements.
- `specs/035-alarm-project-roots/`: behaviour and implementation artifacts.

## Phase Gate Check

The change follows the existing safety-validation pattern and adds no owner,
supervisor, protocol or trust boundary. Formatting, compile, xref and tests
are exercised through the existing full-check script. No later-phase gates
are introduced.
