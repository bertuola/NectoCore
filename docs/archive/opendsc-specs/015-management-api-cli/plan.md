# Implementation Plan: Operator Management API and CLI (F15)

**Branch**: `main` | **Date**: 2026-11-17 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/015-management-api-cli/spec.md` and the implementation choices supplied with `/speckit-plan`.

## Summary

Add a separately built Elixir 1.20.5 Mix application under `management/`, with the root Rebar3 application as a path dependency. It serves a Plug/Bandit REST API and a thin escript CLI client over that API. Authenticated requests require HTTPS; plain HTTP binds only to loopback, rejects Authorization headers, and permits tokenless anonymous viewer access. The adapter uses only documented core APIs; F10 remains the sole configuration authority. The OpenAPI 3.1 JSON contract is checked against the router. OTP logger handlers use the core JSON formatter, with audit events sent to a separately retained systemd journal namespace rather than an application-managed log file.

The release build stages the Mix application and its runtime OTP applications for Rebar3/relx, without duplicating the root `opendsc` application. CI and release inventory checks must cover both `rebar.lock`/`config/tooling.lock` and the new Mix lock. F15 exposes only documented core capabilities: F14 topology-policy configuration is provided by the versioned F10 resource; when other F12–F14/F17 providers are absent, their REST/CLI operations return the reviewed unsupported result with the required authorization and audit behavior. Implementing those providers belongs to their owning increments and is not an F15 acceptance prerequisite.

## Technical Context

**Language/Version**: Erlang/OTP 29.1.2 and Rebar3 3.28.0; Elixir 1.20.5-otp-29, as pinned in `.tool-versions`.

**Primary Dependencies**: Root `opendsc` path dependency managed by Rebar3; Plug and Bandit for HTTP/TLS; Mint for the URI-preserving HTTPS CLI client; Elixir's built-in `JSON`; `dialyxir`, ExDoc, MixAudit, and StreamData for development checks. Use native Mix coverage with `summary: [threshold: 80]`; no ExCoveralls dependency is needed. Hex dependencies are locked in `management/mix.lock`. MixAudit's development-only JSON/YAML parsers are tooling dependencies, not runtime API codecs.

**Storage**: F10 operational configuration and version history for operational data and hashed token records; systemd journald namespace `opendsc-audit` for the separate structured audit stream and audit-history reads. Namespace retention is host-managed and configured independently; privileged operations require a durable audit intent and outcome with an explicit journald synchronization barrier before success is reported. No application-managed rotating-file sink.

**Testing**: ExUnit for HTTP, CLI, role matrix, OpenAPI/router parity, and JSON log assertions with `ExUnit.CaptureLog`'s `:formatter`; existing Erlang EUnit/Common Test remain authoritative for core behavior. Mix coverage floor matches the constitution (80%).

**Target Platform**: Linux systemd release. The management listener has its own bootstrap bind, scheme, and certificate settings. HTTPS is required for authenticated requests; plain HTTP is loopback-only, tokenless, and viewer-only. It does not alter F11's core liveness/readiness or Diameter readiness contract.

**Project Type**: Existing Rebar3 OTP release plus a new Elixir Mix management application and REST-backed escript CLI. The existing `cli/` F11 backup escript remains separate and unchanged.

**Performance Goals**: No new throughput target. Bound request bodies, core-call timeouts, audit-history page sizes, and CLI/API result sizes; do not make a remote Diameter peer's availability a management-readiness prerequisite.

**Constraints**: All operational writes and rollback use F10; use optimistic version checks; expose cold changes as restart-required; do not read registry ETS or call undocumented/internal core functions; do not log tokens, key material, subscriber data, or application payloads; do not use Elixir Logger backends or add alarms. Add events through `opendsc_log_events` and regenerate/check catalogues. Token issuance, role changes, and revocation are administrator-only and attributable. Keep Mix and Rebar dependency inventories complete and fail closed on missing audit tooling or unavailable security services.

**Scale/Scope**: One management service per OpenDSC node; viewer/operator/administrator roles; the operation inventory and unsupported-capability behavior are defined by the spec and `contracts/management.openapi.json`.

## Constitution Check

*GATE: checked before research and re-checked after design.*

| Principle | Gate |
|---|---|
| Erlang core owns protocol and configuration; Elixir is an adapter | PASS: management depends on `opendsc`; the core does not depend on Elixir. F10 remains the only configuration writer. |
| Private registry ownership and documented APIs | PASS with required core API additions: peer/live-status and audit-history queries must be documented public APIs; Elixir never reads ETS or calls internal registry functions. |
| Shared structured logging and journald-only destination | PASS: both applications use OTP logger handlers and `opendsc_json_formatter`. A dedicated namespaced journald stream provides independent audit retention; no file logger or application rotation is added. |
| Security, privacy, and least privilege | CONDITIONAL on the audit durability proof: HTTPS for authenticated requests, hashed tokens, central roles, and allowlists are required; plain HTTP is loopback-only, rejects credentials, and permits only anonymous viewer access. Do not enable privileged dispatch before T012 proves namespace delivery/synchronization. Approved one-time token delivery is restricted to administrator TLS issuance/rotation and protected CLI files; credential-changing rollback is atomically administrator-authorized by F10. |
| Test, coverage, documentation, and supply-chain gates | CONDITIONAL until implementation evidence: preserve the Erlang acceptance sequence; add generated malformed-input coverage for every new decoding/validation path, Mix format/compile/test/Dialyzer/docs/audit gates, enforce the 80% Mix coverage floor, and account for Mix dependencies in release inventory. |
| Increment refinement | PASS after adding `docs/increments/F15.md`; F10/F11 remain the core authority and lifecycle dependencies. Unsupported F12–F14/F17 operations are explicit F15 outcomes, not provider-implementation gates. |
| Capability ownership | PASS: F15 does not implement policy, topology, key, or capture engines. F14 topology-policy configuration is served through F10's public API; missing key/capture providers return explicit unsupported results through both interfaces. Do not fabricate success. |

The concrete management configuration inventory and bounds are in `spec.md`.
Journal durability additionally requires a supported host baseline, explicit
namespace permissions, and proof that the synchronization barrier covers the
emitted event. The current development host reports systemd 255, denies this
user access to `/run/systemd/journal/io.systemd.journal`, and has no visible
`opendsc-audit` records/namespace. This is not durability evidence; host audit
acceptance requires an appropriately configured isolated namespace rather than
reconfiguration of the shared host.
An isolated rootless Podman fixture now verifies the namespace transport on
systemd `255.4-1ubuntu8.18`; see ADR-0016 and
`scripts/check_audit_namespace.sh`. Direct non-root synchronization is rejected,
so production integration requires a narrowly scoped root-owned sync broker,
not broader journal-control access or running OpenDSC as root. The fixture
proves this mechanism without installing anything on the shared host.
The production owner, bounded history/reconciliation, dormant lifecycle and
namespace/broker permissions are now implemented and tested. The isolated
production-unit proof also verifies independent automatic age/space expiry
without affecting the default journal, plus request-time reconciliation before
an admitted public history read without repeating the original effect.
Bounded request preparation, response encoding, safe F10 reason projection and
the trusted HTTP operation helper are tested. Body I/O stays on the HTTP
process; input errors cannot bypass authentication, role checks or auditing.
No public resource is enabled. Validated cold bootstrap now checks TLS,
provisioned F10 authority and native audit recovery before binding HTTPS;
management readiness remains separate from core health. Native audit budgets
cap adapter deadlines. After explicit approval, the fresh isolated proof
passes against the current owner, including a real prepared F10 authority's
non-default budget across restart. T022's foundation gate is verified.
Complete deployed-release integration and REST/CLI acceptance remain pending.

## Project Structure

### Documentation (this feature)

```text
specs/015-management-api-cli/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
└── contracts/
    ├── management.openapi.json
    ├── cli.md
    └── operations.md
```

### Source Code (repository root)

```text
management/
├── mix.exs
├── mix.lock
├── openapi.json                 # canonical copy of the checked contract
├── lib/opendsc_management/
│   ├── application.ex
│   ├── router.ex
│   ├── auth.ex
│   ├── authorization.ex
│   ├── core.ex                  # documented opendsc API adapter
│   ├── audit.ex
│   └── cli.ex                   # escript entry point; REST client only
└── test/
    ├── router_test.exs
    ├── authorization_test.exs
    ├── cli_test.exs
    └── openapi_test.exs

src/opendsc.erl                  # documented peer/status and audit-history APIs
src/peer/opendsc_registry.erl    # serialized, allowlisted peer snapshot query
src/logging/opendsc_log_events.erl
src/logging/opendsc_json_formatter.erl
rebar.config                     # release app graph and staged lib_dirs
scripts/build_management.sh      # Mix build/stage helper; preserve backup CLI build
scripts/dependencies.escript     # reconcile Mix lock and staged release apps
docs/api/management.openapi.json # published contract path; validate against canonical copy
docs/increments/F15.md
docs/security/threat-model.md   # update for the management attack surface
README.md                       # update feature status and operator entry points
```

**Structure Decision**: Use a new `management/` Mix application rather than changing `cli/`, because `cli/` builds the F11 backup escript and has an existing release hook. The management app owns the HTTP service and REST-backed CLI. The canonical OpenAPI JSON is kept beside the router; the spec contract is copied/validated against it and the existing public `docs/api/management.openapi.json` path. `contracts/operations.md` is the authoritative REST/CLI/core-operation parity inventory.

## Complexity Tracking

Backend refinements follow the existing native collection/item query pattern
and manager-owned RFC 7396 commands. Collection GET is a bounded page rather
than a replacement envelope; bulk PUT retains its existing body. Runtime-only
PATCH preserves omitted settings and native cold rejection, audit and version
fencing. No state owner, process-state shape or persisted format is introduced;
deployment requires a rolling restart and offline correction of invalid IDs.

The topology refinement uses narrow `opendsc_config:management_topology/1`
reads and typed, manager-atomic commands instead of whole-document adapter
read/modify/write. Settings and peer policies are separate resources.
Application aliases normalize before RFC 7396 patches; canonical storage keeps
numeric application/command IDs while management presentation reuses the
registered dictionary catalogue. Optional command selectors change persisted
policy data (rolling restart), not gen_server state. Active selectors are
rejected both during mutation and snapshot/startup preparation until F14
implements scoped processing; no F14 algorithms are implemented by F15.

| Item | Why needed | Simpler alternative rejected because |
|---|---|---|
| Additional Mix application and release staging helper | The HTTP service and REST CLI need a real OTP app, while F11's backup escript must remain independently buildable. | Reusing `cli/` risks replacing or coupling its established backup executable and release build hook. |
| Namespaced journald audit stream | Audit retention and administrative history must be distinct from general logs while honoring the journald-only destination rule. | An application-managed audit file/rotator violates the constitution; a single default journal stream cannot have independent host retention. |
| Mix dependency inventory extension | Mix-built Hex applications enter the OTP release outside the existing Rebar dependency graph. | Ignoring them would make release SBOM, pin, and advisory checks incomplete. |
