# Implementation Plan: Reusable Platform Logging

**Branch**: `main` | **Spec**: [spec.md](spec.md) | **Increment**: [P2](../../docs/increments/P2.md)

**Lane**: Full. The new OTP application and application-supplied policy
introduce an architectural element and a trust boundary; P2 is not a
Light-lane change.

## Summary

Extract owner-neutral catalogue, filtering, masking and JSON formatting
mechanisms into the `plat_log` OTP application. OpenDSC retains its existing
public logging and formatter modules as compatibility adapters and supplies
its own validation, privacy, identity and trace policy. Composition remains
responsible for validating and publishing one combined event/alarm snapshot.
Preserve observable logging, privacy, lifecycle and registration behavior;
prove parity and isolated reuse before considering the increment complete.

## Technical Context

- **Language/runtime**: Erlang/OTP 29.1.2; rebar3 3.28.0; management uses
  Elixir/Mix 1.20.5 on OTP 29. Retain the existing lock and dependency pins.
- **Storage**: Runtime catalogue snapshot in `persistent_term`; no new durable
  format. No funs in project-owned ETS, `persistent_term` or replicated state.
- **Testing**: EUnit and Common Test, synthetic isolated-owner runtime,
  management tests and existing release/packaging checks. The blocking Build
  tier is `.github/workflows/fast.yml`; use one `REBAR_BASE_DIR` for EUnit and
  CT and never mix OTP versions in it.
- **Deployment**: Existing rebar3/relx release and Mix management packaging.
  Upgrade class: **rolling restart**, because runtime application packaging
  changes; no hot-code upgrade is promised.
- **Constraints**: No new operator configuration, event/alarm types, protocol
  behavior, durable formats, audit framework or management framework. Preserve
  P1 registration, pre-start compatibility and explicitly reported catalogue
  failure. `plat_log` has no OpenDSC, Diameter or alarm implementation
  dependency; platform code must not call Diameter code.

## Constitution Check

| Principle | Design and gate |
| --- | --- |
| I, II, III, IV | Preserve existing Diameter and operational semantics; reusable logging does not assume a protocol or call Diameter. |
| VI, XVIII | Use OTP application conventions; version any changed server state or ETS records and supply conversions where required. New application packaging requires a rolling restart. |
| VII, VIII, XV, XVI, XXI, XXII | Preserve configuration, allowlists, masking, safety filter and audited management path; owner policy is an internal contract, not operator input. No payloads or sensitive values in diagnostics. |
| IX | Keep alarm implementation outside `plat_log`; composition alone coordinates the event/alarm handoff. |
| X–XIII, XVII | P2 is specified and independently buildable. Capture parity evidence and add focused tests before extraction; use synthetic data and a genuinely isolated owner. Document public APIs, add an ADR and update README status. Record an authorized tag of the exact merged commit at merge. |
| XIV, XIX, XX and Part B | Use exact pins, existing Build fast tier and current release process; do not introduce Harden/Operate gates or tests of CI configuration. |

**Pre-design:** no exception identified. **Post-design:** no exception
identified; implementation must demonstrate the privacy, boundary, isolation
and lifecycle gates rather than treating this plan as evidence that they pass.

## Design and Ownership

1. `apps/plat_log/` is a standalone OTP application. Its `plat_log_` modules
   compile owner-neutral event contributions and supply reusable allowlisting,
   value/masking and JSON mechanisms. Its dependency manifest and import graph
   must exclude OpenDSC, Diameter and alarm implementation. It accepts
   validated owner contributions, policy and the relevant event table through
   an internal contract; it does not hardcode `platform` or `diameter`.
2. OpenDSC owns the unchanged public `opendsc_log` and
   `opendsc_json_formatter` signatures and behavior, including all exported
   catalogue functions. It supplies event-specific field rules, service
   identity, trace context, masking choices, runtime-report classification,
   normalized-report trust and explicit unavailable-catalogue fallback. The
   existing filter/formatter module and filter function identities remain
   observable where existing integrations inspect them.
3. Composition owns P1's required-owner validation, alarm compilation and
   publication. For normal startup and owner replacement, construct both
   tables from the same sealed staging value and install **one** complete
   snapshot in one atomic `persistent_term` write. The legacy public
   `publish_table/2` retains its existing behavior: for inputs accepted by
   its existing guards, publish the caller-supplied event table unchanged and
   derive alarms from staging, even if the table was not derived from that
   staging. Preserve its failures without introducing new validation. Both
   paths publish a single snapshot, never independent event and alarm terms.
   The OpenDSC catalogue compatibility functions may
   forward to a composition-owned coordinator; `plat_log` neither imports
   that coordinator nor knows about alarms. Event and alarm readers project
   their tables from the same snapshot. A failed stage, build or owner
   replacement retains the prior complete snapshot; absent registration remains
   an explicit error.
4. Preserve current pre-start compatibility views without querying Diameter.
   Keep exact OpenDSC duplicate/missing/conflict validation and owner-restart
   behavior in P1 composition, while generic event registration accepts
   owner-neutral plain data and reports invalid/conflicting inputs explicitly.
   Trust only internally supplied policy callbacks or module/function/arguments,
   never callbacks selected by event data. No funs are stored in project-owned
   ETS, `persistent_term` or replicated state.
5. Preserve the private normalized-report marker and its verification,
   including rejection of forged reports and the narrowly authorized session
   hash path. Preserve the exact sensitive-key filter and owner validation;
   never weaken it for a synthetic owner. Formatter fallback on
   `catalogue_not_registered` remains the existing explicit
   `catalogue_unavailable` report, not a generic success-shaped fallback.
6. Preserve `opendsc_app` logger setup and its saved formatter, filters, level
   and audit-handler restoration on start failure and stop, and
   `opendsc_assembly_app` catalogue cleanup. OTP Logger configuration is global:
   installation does not confer automatic process-exit restoration. Preserve
   error reporting and existing conflicts rather than silently replacing other
   writers' configuration. See [research.md](research.md).

Detailed interfaces and invariants: [contract](contracts/logging-composition.md)
and [data model](data-model.md).

## Project Structure

- `apps/plat_log/src/`: new generic application, public modules and callbacks.
- `apps/opendsc/src/logging/`: compatibility adapters and OpenDSC-owned policy;
  retain audit implementation and existing public module names.
- `apps/opendsc/src/assembly/` and `apps/opendsc/src/platform/`: P1
  composition and coordinated catalogue mechanisms; preserve supervisor
  ordering and registration failure semantics.
- `apps/opendsc_diameter/`: existing owner contributions; no platform import of
  its modules.
- `test/logging/`, `test/diameter/`, `test/lifecycle/`, `test/support/` and an
  isolated synthetic-owner fixture: focused parity, privacy and lifecycle
  evidence, followed by existing suites.
- `rebar.config`, application manifests, `management/mix.exs`, management
  bootstrap and existing release/staging paths: wire app discovery, format,
  dependency, compilation and packaging without introducing a new runtime
  dependency outside the existing toolchain.

## Execution Sequence

1. **Test-first baseline**: record representative current event/formatter
   outputs and return/error behavior, using synthetic data and normalizing only
   variable time/identifiers. Add focused regression cases for pre-start
   views, forged markers, sensitive input, absent catalogue, duplicate/missing/
   invalid/conflicting contributions, concurrent readers, the supplied-table
   legacy publication case, owner replacement and lifecycle cleanup.
   Run them against the unextracted implementation before changing behavior.
2. **Dependencies and publication boundary**: test and wire OTP, Mix and
   release dependencies before the OpenDSC event path uses `plat_log`. The
   fast CT test assembles an isolated minimal runtime from the compiled
   application's declared dependency closure, without Mix or a prebuilt
   production release; verify the actual release separately.
   Separate composition's joint event/alarm
   construction and atomic snapshot publication from generic event mechanisms.
   Preserve the legacy wrappers and their exact return/error contracts. Exercise
   paired snapshot consistency, the caller-supplied legacy table, failed
   replacement, actual owner restart and cleanup before proceeding.
3. **Extract mechanisms**: move generic catalogue, allowlist, masking and JSON
   mechanics to `plat_log`; inject OpenDSC policy and trace context through the
   internal boundary. Preserve caller-facing APIs, filter identity, timestamp,
   nested JSON and fallback. Run focused logging and catalogue tests and
   exercise the extracted event path from a clean packaged runtime before the
   US1 checkpoint.
4. **Prove isolation**: compile and run a synthetic non-Diameter owner with
   only OTP, `plat_log` and the fixture on the runtime code path; assert
   OpenDSC, Diameter and alarm implementation are not installed or started.
   Verify successful registration/logging, its own privacy policy and explicit
   invalid/conflicting registration failures. Do not treat an unstarted but
   available OpenDSC application as isolation.
5. **Integrate and document**: verify app discovery, formatting, bootstrap,
   management staging and release packaging. Record the new architectural
   boundary in an ADR and update existing platform-track README status,
   public module documentation and changelog; register new documentation in
   ExDoc extras and the documentation inventory when applicable.
6. **Validate**: compare baseline cases, run focused suites and packaging
   checks, then the pinned Build fast tier. Record exact commands, toolchain,
   outcomes and rolling-restart class. Full nightly checks remain report-only.
   See [quickstart.md](quickstart.md). At merge, tag the exact merged commit
   only with the required authorization and under project policy; do not
   create or move a tag beforehand.

## Complexity Tracking

No constitution exception or new dependency is planned. The extra composition
boundary is necessary to retain one atomic event/alarm publication while the
reusable logger remains independent of alarm implementation.
