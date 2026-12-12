# ADR 0023: Platform boundary and parity baseline

Status: Accepted

Date: 2026-12-11

## Context

OpenDSC is a single Erlang/OTP application and is preparing to split its
platform responsibilities from its Diameter protocol implementation. The split
must preserve the current behavior while making the permitted dependency
direction explicit.

At this baseline, the platform directories are:

- `management/` and `src/` platform/bootstrap modules;
- `src/config/`, `src/logging/`, `src/alarms/`, `src/lifecycle/`;
- `src/observability/`, `src/capture/`, `src/state/`;
- `src/routing/`, `src/peer/`, and `src/transport/`.

The Diameter responsibility is `src/diameter/`. This directory owns Diameter
callbacks and application validation, the service adapter, peer request
dispatch, screening integration, and Diameter-specific dictionary and overload
state. The root-level `opendsc` facade and `src/routing/` remain platform
modules: the facade is the application entry point, while routing is a pure
configuration and selection helper outside the Diameter implementation
directory.

## Decision

Platform code MUST NOT call or otherwise depend on code in `src/diameter/`.
This rule is effective immediately. Existing platform-to-Diameter dependencies
are recorded below as violations/debt and are not permitted to become a new
architecture exception. This baseline does not refactor or change them.

Diameter-to-platform dependencies are compliant because they preserve the
platform boundary. `src/diameter/` may use platform configuration, routing,
logging and state services; platform code may not reverse that dependency.

The source audit identifies 19 distinct platform-to-Diameter
source-module/target-module dependency pairs. A pair is counted once even
when it has multiple call sites or both a remote type reference and runtime
calls. Source comments and documentation are not dependencies. All 19 pairs
are existing violations/debt under the immediate rule:

| Source | Target | Direction | Evidence | Rule status |
|---|---|---|---|---|
| `opendsc` (`src/`) | `opendsc_backend` (`src/diameter/`) | Platform to Diameter | `src/opendsc.erl:38,374,686` uses the Diameter backend message type in public API types. | Violation/debt |
| `opendsc` (`src/`) | `opendsc_cx_validation` (`src/diameter/`) | Platform to Diameter | `src/opendsc.erl:588` calls Cx request validation. | Violation/debt |
| `opendsc` (`src/`) | `opendsc_diameter_cb` (`src/diameter/`) | Platform to Diameter | `src/opendsc.erl:653` dispatches a backend request through the Diameter callback. | Violation/debt |
| `opendsc` (`src/`) | `opendsc_s6a_validation` (`src/diameter/`) | Platform to Diameter | `src/opendsc.erl:583` calls S6a request validation. | Violation/debt |
| `opendsc` (`src/`) | `opendsc_service` (`src/diameter/`) | Platform to Diameter | `src/opendsc.erl:94,308,461` uses service lifecycle, peer-connection, and identity APIs. | Violation/debt |
| `opendsc` (`src/`) | `opendsc_slg_validation` (`src/diameter/`) | Platform to Diameter | `src/opendsc.erl:593` calls SLg request validation. | Violation/debt |
| `opendsc_app` (`src/`) | `opendsc_pseudonym_keys` (`src/diameter/`) | Platform to Diameter | `src/opendsc_app.erl:34` validates the Diameter pseudonym-key configuration. | Violation/debt |
| `opendsc_app` (`src/`) | `opendsc_service` (`src/diameter/`) | Platform to Diameter | `src/opendsc_app.erl:200,210` coordinates service shutdown. | Violation/debt |
| `opendsc_backup` (`src/lifecycle/`) | `opendsc_pseudonym` (`src/diameter/`) | Platform to Diameter | `src/lifecycle/opendsc_backup.erl:2361` validates Diameter pseudonym identity. | Violation/debt |
| `opendsc_backup` (`src/lifecycle/`) | `opendsc_pseudonym_keys` (`src/diameter/`) | Platform to Diameter | `src/lifecycle/opendsc_backup.erl:511` validates a Diameter pseudonym key. | Violation/debt |
| `opendsc_config` (`src/`) | `opendsc_pseudonym_keys` (`src/diameter/`) | Platform to Diameter | `src/opendsc_config.erl:4130` reads the current Diameter key ring. | Violation/debt |
| `opendsc_config` (`src/`) | `opendsc_screening` (`src/diameter/`) | Platform to Diameter | `src/opendsc_config.erl:5209,5294` compiles Diameter screening policy. | Violation/debt |
| `opendsc_config` (`src/`) | `opendsc_service` (`src/diameter/`) | Platform to Diameter | `src/opendsc_config.erl:1710,4402,4695` invokes Diameter transport and peer operations. | Violation/debt |
| `opendsc_config_store` (`src/config/`) | `opendsc_doic_sequence_store` (`src/diameter/`) | Platform to Diameter | `src/config/opendsc_config_store.erl:72,119,318` decodes, encodes, and validates Diameter overload state. | Violation/debt |
| `opendsc_registry` (`src/peer/`) | `opendsc_doic` (`src/diameter/`) | Platform to Diameter | `src/peer/opendsc_registry.erl:1896,1932,2132` validates and selects DOIC state. | Violation/debt |
| `opendsc_registry` (`src/peer/`) | `opendsc_screening` (`src/diameter/`) | Platform to Diameter | `src/peer/opendsc_registry.erl:1843,2640,2664` evaluates Diameter screening policy. | Violation/debt |
| `opendsc_sup` (`src/`) | `opendsc_pseudonym_keys` (`src/diameter/`) | Platform to Diameter | `src/opendsc_sup.erl:35` starts the Diameter pseudonym-key owner. | Violation/debt |
| `opendsc_sup` (`src/`) | `opendsc_service` (`src/diameter/`) | Platform to Diameter | `src/opendsc_sup.erl:18` reads the Diameter service shutdown budget. | Violation/debt |
| `opendsc_runtime_sup` (`src/`) | `opendsc_service` (`src/diameter/`) | Platform to Diameter | `src/opendsc_runtime_sup.erl:25` starts the Diameter service under the runtime supervisor. | Violation/debt |

Diameter-to-platform references are allowed by this decision and are not part
of the 19-pair violation count. The source reference in
`src/peer/opendsc_registry.erl:283` to `opendsc_service:peer_connections/0`
is documentation, not a call or module dependency, and is excluded.

## Consequences

- Future platform code must be extracted without an outgoing dependency on
  `src/diameter/`.
- The platform split can proceed one coupling at a time, replacing violation
  pairs with explicit contracts or moving them behind Diameter-owned adapters.
- The baseline does not change protocol behavior or ownership.
- Release parity evidence is separate from release acceptance.

## Alternatives considered

Refactoring the 19 platform-to-Diameter violations in this baseline was
rejected because it would change behavior and break the requested parity-freeze
scope. Treating those dependencies as exceptions was also rejected. Deferring
the rule until after extraction was rejected because it would permit new
reverse dependencies during the split.
