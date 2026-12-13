# Research: Reusable Platform Logging

## Single coordinated publication

**Decision**: The OpenDSC composition coordinator validates both owners,
constructs the event and alarm tables from the same sealed handoff for normal
startup and owner replacement, and publishes one snapshot with one
`persistent_term` write. The existing public `publish_table/2` compatibility
path preserves the supplied event table unchanged and derives alarms from the
supplied staging, including when those inputs do not correspond. Both paths
use a single snapshot. Existing compatibility functions forward publication
operations to the coordinator. Generic
`plat_log` accepts event data and does not import the coordinator or alarm
implementation.

**Rationale**: Today `opendsc_log:publish_table/2` creates
`#{staging => Staging, events => Table, alarms => Alarms}` in one write,
using the caller's sealed `Table` without checking its origin.
`nexgen_alarm_catalogue` and alarm store read through
`opendsc_log:registered_snapshot/0`. Separate event and alarm publication
would expose partially updated catalogues; moving the existing function
unchanged into `plat_log` would couple reusable logging to alarms and OpenDSC.
The existing OpenDSC facade preserves its exported return/error behavior.

**Alternatives considered**: Rebuild or reject the supplied legacy event table
(reject: changes an existing exported API); two separately published tables (reject: visible
partial state); keep alarm construction inside `plat_log` (reject: dependency
violation); have a platform module call Diameter to obtain definitions
(reject: boundary violation).

## Owner-neutral event mechanisms and policy

**Decision**: Generic event compilation consumes an explicit set of owner
contributions; application composition supplies the required owners. Supply
owner identity, field validation, masking decisions and context through a
trusted internal policy contract. Preserve OpenDSC wrappers and the current
pre-start view.

**Rationale**: `opendsc_log:build_table/1` and P1 staging currently require
`[platform, diameter]`; P1 staging also validates alarms. Neither can be the
generic owner's registration API unchanged. OpenDSC-specific validation,
`opendsc_trace` and sensitivity policy belong to the OpenDSC adapter, not
`plat_log`.

**Alternatives considered**: Hardcode current owner names (reject: isolated
reuse fails); make policy operator-configurable (reject: out of scope and
expands the trust boundary); store closures in the snapshot (reject: upgrade
and state-safety rules).

## Normalization and privacy

**Decision**: Preserve the existing OpenDSC normalization token and safety
filter contract, including trusted normalized reports and session hash
handling; apply generic mechanisms only with the supplied owner policy.
Keep the existing explicit unavailable-catalogue formatter report.

**Rationale**: Merely looking for the marker key would let a forged report
bypass filtering. Moving the token or formatter without preserving trust,
filter identity and the `catalogue_not_registered` path can alter behavior or
leak data. Compare actual emitted output and failure cases using synthetic
inputs before and after the extraction.

**Alternatives considered**: Trust any marked report (reject: privacy
regression); silently drop reports when no catalogue exists (reject:
operational regression); broaden allowed fields for reuse (reject: changes
OpenDSC policy).

## Pinned OTP Logger semantics

**Decision**: Preserve explicit setup, restoration and error handling owned by
OpenDSC; do not assume installed global handlers or filters are tied to the
installing process. Continue to restore only according to existing ownership
and conflict semantics, with focused tests on pinned OTP 29.1.2.

**Rationale**: OTP documents ordered filter behavior, registration/removal
results and global configuration APIs in the pinned
[`logger` source](https://github.com/erlang/otp/blob/OTP-29.1.2/lib/kernel/src/logger.erl#L729-L856).
The [Logger guide](https://github.com/erlang/otp/blob/OTP-29.1.2/lib/kernel/doc/guides/logger_chapter.md#L798-L810)
describes removal of crashing filters or handlers, not automatic cleanup when
their installer exits. Configuration replacement and update differ; a
handler's `filter_config/1` can omit internal state, so a handler
configuration is not necessarily a complete reversible snapshot. See the
[configuration API](https://github.com/erlang/otp/blob/OTP-29.1.2/lib/kernel/src/logger.erl#L860-L1089)
and [handler callbacks](https://github.com/erlang/otp/blob/OTP-29.1.2/lib/kernel/src/logger_handler.erl).
Tests must cover the existing saved formatter, filters, primary level and
native audit-handler behavior, including failure and concurrent replacement
where applicable.

**Alternatives considered**: Rely on process termination for cleanup (reject:
not documented); blindly replace full Logger configuration (reject: may
overwrite unrelated configuration and cannot reconstruct hidden handler state).

## Packaging and acceptance

**Decision**: Add `plat_log` as an OTP application discovered by the existing
rebar project, wire actual OTP, Mix and release dependencies and include its
source in the existing formatter scope. Validate management runtime staging
and release contents as well as startup. Run the synthetic owner in a separate
runtime whose code path does not contain OpenDSC, Diameter or alarm code.

**Rationale**: `project_app_dirs` discovers `apps/*`, but formatter globs and
`management/mix.exs` explicitly list current applications.
`scripts/build_management.sh` compiles Mix and stages its runtime; discovery
alone does not demonstrate packaging or standalone use.

**Alternatives considered**: Test only that OpenDSC is not started (reject:
still permits hidden code-path dependencies); rely only on rebar discovery
(reject: does not prove Mix or release inclusion).
