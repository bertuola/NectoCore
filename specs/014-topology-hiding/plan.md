# Implementation Plan: Topology Hiding

**Branch**: `014-topology-hiding` | **Date**: 2026-11-18 | **Spec**:
[spec.md](./spec.md)

**Input**: Feature specification from
`specs/014-topology-hiding/spec.md`

## Summary

Add policy-driven S6a/S6d host-identity hiding at the existing Diameter edge
pipeline. Preserve reversible partner-scoped pseudonyms across restart and
rotation, fail closed for unresolvable identities, and keep realms, unrelated
AVPs, OTP Diameter ownership, and F10 atomic configuration semantics
unchanged. Phase 0 selected HMAC-SHA-256 with durable mappings, verified OTP
crypto support and the TS 29.272 AVP inventory, and recorded the decision in
an ADR. Phase 1 defines the data model, transformation contract, and
acceptance guide. The policy is exposed by F15's REST and HTTPS CLI adapters,
which delegate versioned, audited changes to F10; the Erlang core owns policy
validation and publication.

## Technical Context

**Language/Version**: Erlang/OTP 29.1.2; rebar3 3.28.0.

**Primary Dependencies**: OTP `diameter` owns base protocol behavior;
OTP `crypto` supplies HMAC-SHA-256 and cryptographic randomness. No external
cryptographic dependency is needed.

**Storage**: F10 operational JSON and immutable configuration snapshots;
a durable pseudonym mapping namespace behind the existing state-store
abstraction; bootstrap-referenced protected key files. F11 protected
backup/restore captures the mappings and key files together. Existing F13
duplicate state stays volatile.

**Testing**: EUnit for pseudonym, transformation, schema, persistence, and
alarm behavior; Common Test with synthetic loopback Diameter peers for S6a/S6d
flows, restart, rotation, backup/restore, and wire-level host-leak checks.
Existing non-overlapping test roots in `rebar.config` are reused.

**Target Platform**: Linux release using pinned OTP 29.1.2; local development
may use other hosts, but only the pinned Linux run is required acceptance.

**Project Type**: Erlang/OTP Diameter signaling controller.

**Performance Goals**: None; correctness and bounded failure behavior take
priority, consistent with the project constitution.

**Constraints**: Initial scope is S6a/S6d only. Preserve Origin-Realm,
Destination-Realm, and other realm AVPs; do not reimplement framing, peer
state, transaction correlation, or per-attempt timers. Transform
specification-verified identity fields and the URI host components selected
in clarification. Publish policy atomically through F10, and never send a
partially transformed or unresolvable message. Use existing logging, alarm,
configuration, state-store, and backup boundaries.

**Scale/Scope**: Configured roaming partners and S6a/S6d application traffic;
configured for Application-Id `16777251`, finite validated key/mapping
retention, and rolling alarm windows. See [research.md](./research.md) for
the selected bounds and defaults.

## Constitution Check

*Gate: evaluated before research and re-evaluated after design. No protocol
behavior is left to assumption; the exact numbered GSMA IR.88 locator remains
an implementation documentation acceptance gate.*

| Principle | Gate result | Plan constraint |
|---|---|---|
| I. Correctness and standards traceability | Pass with a documentation gate | The F14 matrix cites RFC 6733 and TS 29.272/29.336/23.003 clauses. The official IR.88 DEA topology-hiding and path-validation text is verified; record its numbered locator from the source PDF before implementation acceptance. |
| II. OTP Diameter ownership | Pass | Use the public `diameter` callbacks and calls; do not implement protocol framing, peer FSM, correlation, or timers. |
| III. Hybrid architecture | Pass | Implement the core feature in Erlang; no Elixir dependency. |
| IV. One edge layer | Pass | Place hide/restore stages in the existing request/answer pipeline and cover relay, proxy, and local delivery paths. |
| V. Backend integration | Pass | Keep middleware and backend boundaries unchanged; locally originated requests also use configured egress policy. |
| VI. Explicit state and storage behavior | Pass | Add a durable pseudonym namespace behind the existing storage abstraction; preserve volatile F13 duplicate-state semantics. |
| VII. Configuration | Pass | Add schema-5 policy through F10 validation and atomic snapshot publication; keep key files bootstrap-referenced and activate rotation atomically. |
| VIII. Structured logging and XVI. Privacy | Pass | Extend event allowlists/catalogues; only approved internal-host/pseudonym diagnostics may be logged, never keys or payloads. |
| IX. Alarm management | Pass | Use the SASL-backed alarm manager with partner-level managed objects and tested raise/clear transitions. |
| X. Specification completeness | Pass | Data model, transformation matrix, config, events, alarm, privacy, and acceptance are recorded in the feature artifacts. |
| XI. Test-first and measured coverage | Pass | Add focused EUnit and synthetic-loopback CT tests; preserve combined coverage and build gates. |
| XII. Documentation with code | Pass | Deliver ADR, protocol matrix, key lifecycle/recovery guidance, configuration/catalogue/threat-model and project-status updates with implementation. |
| XIII. Refine before build | Pass | F14 has a refined increment and clarified specification; this plan precedes implementation. |
| XIV. Runtime | Pass | Respect pinned OTP/rebar toolchain and Linux release target. |
| XV. Security by default | Pass | Per-partner enablement, restrictive key permissions, fail-closed resolution, and protected backup/restore. |
| XVII. Synthetic protocol verification | Pass | Use project-owned synthetic loopback peers as required acceptance evidence. |
| XVIII. Operational lifecycle | Pass | Integrate key/mapping backup and restore with F11; restore and publish only a complete validated set. |

No constitution violations are accepted or require an exception.

## Project Structure

### Documentation (this feature)

```text
specs/014-topology-hiding/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/
│   └── s6a-topology-hiding.md
└── tasks.md                 # Created by /speckit-tasks, not this plan

docs/adr/
└── 0016-f14-topology-hiding-pseudonyms.md
```

### Source Code (repository root)

```text
src/
├── config/
│   └── opendsc_config_schema.erl
├── diameter/
│   ├── opendsc_diameter_cb.erl
│   ├── opendsc_topology_hiding.erl
│   ├── opendsc_pseudonym.erl
│   └── opendsc_pseudonym_keys.erl
├── logging/
│   └── opendsc_log_events.erl
├── alarms/
│   ├── opendsc_alarm_defs.erl
│   └── opendsc_pseudonym_health.erl
├── lifecycle/
│   └── opendsc_backup.erl
└── state/
    ├── opendsc_state_store.erl
    └── opendsc_pseudonym_store.erl

test/
├── config/
├── diameter/
├── alarms/core/
└── lifecycle/

docs/
├── configuration.md
├── operations/
├── security/
└── adr/
```

**Structure Decision**: Extend existing F10 configuration, Diameter callback,
logging, alarm, lifecycle, and state boundaries. Use a durable pseudonym
mapping namespace behind the existing storage abstraction; do not make generic
or F13 duplicate entries durable. F15 management adapters expose the
versioned policy resource and delegate all reads and replacements to F10;
they do not duplicate configuration state or contain topology-hiding logic.
The test directories shown already exist and are explicitly enumerated by the
test profile; no overlapping test roots will be added.

## Phase 0: Research

Phase 0 is complete. Research selects HMAC-SHA-256 plus a persistent mapping
table, verifies the pinned OTP primitive availability, records identity-length
constraints, and enumerates the base and S6a/S6d host-bearing fields. The user
clarified that known URI-valued fields rewrite only their host component.
Retention, alarm defaults, F10 schema version, F11 backup integration, and
pipeline placement are recorded in [research.md](./research.md). The scheme
decision is in
[ADR-0016](../../docs/adr/0016-f14-topology-hiding-pseudonyms.md).

The official GSMA IR.88 text confirms DEA/IPX topology hiding and preserving
path validation, but the available PDF extractor did not expose the numbered
paragraph locator. Recording that locator from the official PDF is an
implementation acceptance documentation gate; it does not leave protocol
behavior assumed.

## Phase 1: Design and Contracts

**Prerequisite**: Phase 0 research and ADR complete.

1. Define the configuration policy, key generation, key lifecycle, and
   pseudonym/mapping record in [data-model.md](./data-model.md).
2. Record the per-AVP and per-direction transformation contract in
   [contracts/s6a-topology-hiding.md](./contracts/s6a-topology-hiding.md).
3. Provide local validation scenarios in [quickstart.md](./quickstart.md),
   including leak assertions, restart, rotation, and backup/restore.
4. Re-evaluate the Constitution Check against the completed design.

**Outputs**: `data-model.md`, `contracts/s6a-topology-hiding.md`, and
`quickstart.md`.

**Result**: Phase 1 artifacts are complete. The post-design gate passes:
policy and persistent mapping ownership are explicit, F13 duplicate state
remains volatile, all forwarding failures are fail-closed, and tests are
specified at the peer send boundary. The exact numbered GSMA IR.88 paragraph
locator is retained as a documentation gate before implementation
acceptance—not as an unresolved behavior choice. No implementation code is
part of this planning phase.

## Complexity Tracking

No constitution violations or unjustified architectural complexity identified.
