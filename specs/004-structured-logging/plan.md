# Implementation Plan: F4 - Structured Logging Completion

**Branch**: `main` | **Date**: 2026-11-06 | **Spec**: [spec.md](spec.md)

**Input**: Approved F4 refinement in [docs/increments/F4.md](../../docs/increments/F4.md).

**Status**: The user authorized isolated F4 implementation while F2 remains
open. This does not change F2 acceptance, main-integration, hosted or release
gates. Do not commit, push or open a PR.

## Summary

Add exactly-once route-outage events and migrate all structured logs at once
from flat fields/numeric `timestamp` to a nested context schema with UTC
RFC 3339 `ts` (six fractional digits). Keep event definitions authoritative
for their fields, meanings, sensitivity classes, levels and triggers.
Centralize safe normalization, partial masking and suppression of forbidden
data, retain safe OTP runtime reports in the same JSON stream, generate the
complete sensitivity-aware catalogue, and document host-managed journald
retention. The F3 routing contract and SHA-256 Session-Id hash remain intact.

## Technical Context

**Language/Version**: Erlang/OTP 29.1.2; rebar3 3.28.0.

**Primary Dependencies**: Existing OTP `logger`, `json`, Diameter service,
event registry and private registry. No dependency or runtime service is added.

**Storage**: Existing private ETS registry state. Route availability and
per-outage deduplication are connection lifecycle facts, not persistent data.

**Testing**: EUnit formatter/event/registry contracts; Common Test loopback
peer lifecycle and route-outage integration; generated catalogue/doc checks;
compile, xref, Dialyzer, full EUnit/CT and fresh combined coverage.

**Target Platform**: Linux application runtime only. Windows was used as a
development environment, not as a supported target; Windows test results are
not Linux deployment acceptance.

**Project Type**: Single Erlang/OTP application.

**Performance Goals**: No new logging hot-path work beyond bounded field
normalization and small allowlisted event maps; no throughput claim.

**Constraints**: No F3 routing behavior change; no raw Session-Id or AVP
payload; never log authentication material or subscriber profile; no unmasked
mode, rotating file, application retention timer, metrics, tracing or alarms.
Preserve the F2 gates; record the F1 T051 local Linux pass without implying
production deployment acceptance.

**Scale/Scope**: Existing bounded event registry, configured peers and F3's
single peer per realm route. No new route-selection model.

## Constitution Check

| Principle | F4 response | Gate |
|---|---|---|
| I-II: correctness and OTP reuse | No Diameter wire behavior changes; use OTP Logger/JSON and preserve OTP ownership | Pass |
| III-VI: layering and state | Erlang core only; route transition state stays in existing private registry; no new state owner | Pass |
| VII: configuration | No new bootstrap/operational setting or runtime config mutation | Pass |
| VIII: structured logging | One JSON object, stable event names, common peer context and safe OTP report classification | Required acceptance |
| IX: alarms | No alarms; route loss remains a log event | Pass; F5 deferred |
| X: requirements/events | Every event and field has definition, trigger/level and sensitivity metadata | Required acceptance |
| XI: tests/coverage | Test-first; EUnit/CT; fresh combined handwritten-core coverage >=80% | Required acceptance |
| XII: documentation | Update generated catalogue, guides, threat model, README and changelog with implementation | Required acceptance |
| XIII: refined increments | Approved F4 increment and Spec-Kit package precede implementation | Pass |
| XIV-XVIII: runtime/privacy/interoperability/lifecycle | No runtime-platform or Diameter behavior change; privacy rules enforced; no independent interop claim | Pass within scope |
| XIX: governance | F2 remains 58/76 and its gates unchanged; user explicitly approved isolated F4 work. No integration/release claim | Pass within authorized boundary |

No constitutional exception is required. Recheck after design: the same
disposition holds; no file sink, logging payload, unmasked mode, or F2 gate
waiver is introduced.

## Phase 0: Research

See [research.md](research.md). Existing source confirms the registry already
tracks uptime and retry attempts, while formatter output is flat and uses
numeric `timestamp`. No route-unreachable event or sensitivity taxonomy
exists. OTP runtime reports are already classified by logger domain, and the
formatter intentionally avoids serializing arbitrary report content.

## Phase 1: Design & Contracts

The event map accepted internally by `opendsc_log` is normalized to this
external JSON shape:

```json
{
  "ts": "2026-11-06T14:00:00.123456Z",
  "level": "warning",
  "event": "diameter.peer.down",
  "node": "opendsc@node",
  "service": "opendsc",
  "local": {"origin_host": "relay.example", "origin_realm": "example"},
  "peer": {"id": "hss-1", "origin_host": "hss.example", "origin_realm": "example"},
  "transport": {"protocol": "tcp", "local_address": "127.0.0.1", "local_port": 3868,
                "remote_address": "127.0.0.1", "remote_port": 45678},
  "state": {"from": "okay", "to": "down"},
  "reason": {"category": "connection_closed", "detail": null},
  "connection": {"uptime_ms": 1200, "reconnect_attempt": 2},
  "msg": {"route_peer_id": null, "session_id_hash": null},
  "impact": {"realms_without_route": []},
  "details": {}
}
```

The exact field inventory, null semantics and sensitivity taxonomy are in
[data-model.md](data-model.md); the formatted event contract is in
[contracts/log-events.md](contracts/log-events.md). The interface is internal
to the OTP logger stream; no OpenAPI or management API changes apply.

### Source layout

```text
src/
  opendsc_log_events.erl       # authoritative names, nested fields and sensitivities
  opendsc_log.erl              # event normalization and safe filtering
  opendsc_json_formatter.erl   # nested JSON and RFC 3339 timestamp
  opendsc_registry.erl         # route reachability transitions/deduplication
test/
  opendsc_log_tests.erl
  opendsc_events_tests.erl
  opendsc_registry_tests.erl
  opendsc_peer_SUITE.erl
  opendsc_routing_SUITE.erl
  opendsc_docs_SUITE.erl
scripts/gen_catalogues.escript
docs/operations/log-events.md  # generated
docs/operations/troubleshooting.md
docs/development/event-processing.md
docs/security/threat-model.md
docs/configuration.md
README.md
CHANGELOG.md
```

**Structure Decision**: Keep the existing single Erlang application and reuse
the current structured logger, private registry, test peers and catalogue
generator. Do not add a sink, app, setting, external dependency, or second
route-state owner.

## Complexity Tracking

No constitution violations or additional architectural components are
proposed.
