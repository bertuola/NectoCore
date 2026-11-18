# F15 Quickstart and Validation

As of 2026-11-18, 83 of 100 F15 tasks are checked. F15 is not accepted: native REST/core/CLI parity, release supply-chain and host-audit acceptance, OpenAPI 3.1 schema validation, and real F14/F17 capability acceptance remain open. The latest local Mix checks pass, but the ordered native sequence stops at EUnit; see the final checkpoint below. Use the repository-pinned OTP 29.1.2, Rebar3 3.28.0, and Elixir 1.20.5-otp-29. Later checkpoints below supersede earlier historical status.

## Mix application checks

From `management/`:

```sh
mix deps.get
mix hex.audit
mix format --check-formatted
mix compile --warnings-as-errors
mix test --cover --warnings-as-errors
mix dialyzer
mix docs
mix deps.audit
```

Expected: no formatter/compiler/test/Dialyzer/docs errors; HTTP role tests prove allowed operations succeed and forbidden operations do not invoke the core; JSON log assertions use the OTP formatter; coverage meets the 80% floor; dependency audits fail on findings or unavailable scanners.

## Contract and role validation

The CLI builds with `bash scripts/build_management.sh .` from the repository
root and runs as `_build/management/opendsc-management`. See `contracts/cli.md`
for stdin bodies, safe credential files and exit codes. Exact Mint 1.11.0
preserves encoded identifiers, prefixes and queries on the actual TLS wire;
the former skipped regression now runs and passes. The verified Mix checkpoint
is 318 passing checks (20 properties, 298 tests), seed 152483, 89.64% coverage
and no skipped tests; formatting, strict compile, forced-PLT Dialyzer and
strict ExDoc pass. Plug 1.20.4 resolves the existing pin's newly published
advisory; both dependency scanners pass. These are not whole-feature or
deployed-release inventory acceptance results.

Version, health and audit routes now use the shared authenticated boundary.
Real F10 rollback and lifecycle owners are tested through REST and the HTTPS
CLI. Inspect the health body's readiness field even on HTTP 200; unavailable
lifecycle state is 503. Audit-history tests use a controlled reader with native
synchronized admission, not a deployed journal query. Alarm/backup test groups
and full service parity remain open; the shared-host transport proof was not
rerun.

1. Validate `management/openapi.json` as OpenAPI 3.1 JSON and compare every route/method with the router's operation inventory and `contracts/management.openapi.json`; compare every CLI command and core mapping with `contracts/cli.md` and `contracts/operations.md`.
2. With test TLS credentials and a fresh test configuration, create viewer, operator, and administrator tokens. Confirm a raw token is delivered only once to the authenticated administrator over TLS and subsequent reads expose no digest or token material. CLI issuance/rotation requires `--token-output` with exclusive new mode-0600 file creation, rejects existing files/symlinks, and prints no token.
3. Execute every operation in the role matrix through REST and the escript CLI using the same starting configuration. Compare state transitions, status/result, RFC 9457 problems, audit events, and configuration version.
4. Confirm stale `If-Match`, invalid input, cold changes, core unavailability, and failed alarm/backup/restore operations return explicit errors without success-shaped responses.
5. Confirm the audit stream is readable only to administrators, has its independent journald retention configuration, and contains synchronized actor/action/time/version/result records without secrets or payloads. Inject journal-write and sync failures; verify the operation is not reported as successful and pending audit operation IDs remain reconcilable.
6. Exercise capture authorization with the core API available. Until F17 provides that API, verify explicit unsupported behavior rather than successful capture; successful start/stop/unmasked-capture acceptance is a cross-increment gate.
7. Attempt operator rollback to a version with different users, roles, enabled states, or credential records. Confirm manager-serialized denial without a version change; an administrator may perform the same effective rollback subject to the enabled-administrator invariant and normal F10 validation.
8. Run generated malformed-input tests with recorded reproducible seeds over every new JSON/header/precondition/identifier/cursor/credential/CLI validation path; assert bounded rejection, no unauthorized effects, and secret-free diagnostics. Reproduce the input, CLI, and protected-precondition properties with `cd management && mix test --seed 119386 --max-cases 1 test/input_property_test.exs test/cli_property_test.exs test/operations_test.exs`.

The isolated transport proof is runnable as
`bash scripts/check_audit_namespace.sh` from the repository root. It uses
rootless Podman and pinned systemd 255 fixture packages; no host journal settings
are changed. It verifies receipt-before-sync, persistent namespace storage,
namespace isolation, bounded sync failure/recovery and a least-privilege
synchronization broker. See ADR-0016 for the protocol and its limitations.
Production audit ownership, bounded history/reconciliation, dormant lifecycle
and namespace/broker permissions are now implemented and tested. The isolated
production-unit proof also verifies independent automatic age/space expiry and
native expired-cursor rejection while default-journal records survive.
It also injects an outcome-write failure, then admits a public history read:
the earlier operation has persisted reconciliation and its effect ran once.
Reconciliation shares the next admission deadline and failure blocks its effect.
Cold HTTPS startup is now component-verified: invalid settings/TLS, unavailable
authority/auditing, prerequisite timeouts and bind failures leave no listener.
Actual TLS tests use trusted in-process prerequisite providers; they do not
constitute deployed-release/native-journal integration acceptance. The listener
still returns the foundation-not-ready response for every resource path.

The latest management run passes 222 checks (11 properties, 211 tests), seed
152426, with 93.82% coverage, plus formatting, warnings-as-errors compilation,
Dialyzer and strict docs. The foundation checkpoint passed 184 focused EUnit tests,
55 configuration/audit/documentation CT cases, formatting/compile/xref/
Dialyzer, catalogue parity and strict ExDoc. T022 is complete (24/81 tasks).
After explicit user approval, a fresh isolated fixture run against the current
audit owner passes. Its supervised-owner check now starts a real prepared F10
authority and validates the non-default audit budget before and after restart;
it does not assert confirmed full-node startup or management readiness.
The fixture removes its container and private socket directory. No shared-host
settings are changed. REST resource/CLI implementation, full deployed-release
integration and T073 end-to-end audit acceptance remain open.

Native peer-view tasks T023/T025 are also complete (26/81 tasks overall).
`opendsc:peers/0` returns version-bound configured/live observations, not an
enabled REST route. The focused registry/backend selection passes 94 EUnit
tests, including 1000 malformed records with seed `{1523,25,1000}`; IPv4
management/inbound regression passes two CT cases, IPv6 management passes one,
and documentation passes nine. Native formatting/compile/xref/Dialyzer and
strict ExDoc pass. T024 configuration endpoint tests, resource adapters,
JSON address projection and pagination remain pending. Query semantics and
explicit consistency/outage errors are documented in `docs/configuration.md`.

Peer administrative enable/disable is now implemented in F10 and recorded as
T082/T083 (28/83 tasks overall). `enabled` defaults to true for legacy peer
documents and is persisted as an F10 configuration field; disabling keeps the
peer configured, retires active transports through OTP, blocks outbound
reconnect and peer-specific inbound admission, and exposes `administrative_state`
separately from observed connectivity. The administrator-only operation is
version checked and audited in the F15 contract; REST/CLI handlers remain
pending. The focused F10 EUnit selection passes 159 tests and both targeted
peer CT cases pass: inbound retirement observes OTP-owned DPR/DPA and
re-enable, exported versions preserve the state, and rollback restores the
prior disabled configuration; a disabled outbound peer makes no connection
attempt. `Configuration.set_peer_enabled/5` forwards the actor and versioned
F10 operation without building a replacement candidate. That checkpoint's Mix
suite passed 219 checks (11 properties, 208 tests) at 92.82% coverage; REST
route and CLI handlers remain pending, so full F15 acceptance remains open.

Resource construction T026 is now verified (29/83 tasks overall).
`Configuration` reads selected fields from an exact retained F10 version and
submits only resource fields through `update/3`. Peer edits bind the captured
version to the final manager compare-and-swap and preserve unedited definitions.
F10 keeps credential authority, validation, persistence and compensation;
the helper does not publish files or reconstruct a full redacted candidate.
The new tests exercise the real HTTP security/audit boundary with trusted test
bindings and substituted resource providers, including 200 malformed-envelope
trials at seed 152426. The latest full Mix result above also covers the
preserved peer-administrative additions. T024's complete endpoint cases,
T027-T031 handlers/registration, pagination/projection and real-provider
acceptance remained pending at that checkpoint; T026 enabled no resource route.

Peer REST task T027 is now verified (30/83 tasks overall). HTTPS peer
list/add/remove/enable/disable operations use the existing authentication,
role, version and synchronized-audit boundary. Lists return canonical
configured JSON plus public administrative/live state at one version, with
bounded version-bound pagination and no private native fields. Other resource
routes remain unimplemented; unknown HTTPS routes authenticate before 404,
and plaintext invocation stays closed. Management still defaults disabled.
The complete Mix suite passes 235 checks (12 properties, 223 tests), seed
152430, at 93.60% coverage, including 200 generated query/cursor trials.
Formatting, strict compilation, forced-PLT Dialyzer and strict docs pass.
Registered-route providers are substituted; live F10 acceptance, T024's full
configuration cases, T028-T031 integration, CLI and release remain open.

Configuration REST MVP T024/T028-T032 is now verified (36/83 tasks overall).
Routing, screening and backend reads/replacements are registered; GETs return
strong version ETags without changing their resource body schemas. Topology
returns explicit unsupported capability after the role/audit boundary.
Native F10/private-store tests cover persistence, validation, concurrent CAS,
cold backend rejection and warm compensation with the real registry and an
injected transport failure. They also fixed active-version selection to use
native history's sole active `versions` entry. Alarm, transport-fault and journal
boundaries remain controlled test doubles, not deployed-release proof.
The full Mix suite passes 243 checks (12 properties, 231 tests), seed 152438,
at 92.99% coverage. Formatting, strict compile, forced-PLT Dialyzer, strict docs
and nine documentation CT cases pass. Remaining credential/capability/service,
CLI, release and full acceptance tasks are not complete; T072 cannot pass
without the missing documented F14/F17 providers.

## Release integration

Once the pending release-integration tasks provide the staging script, build
and stage the Mix runtime apps from the repository root, then build the Rebar3 release:

```sh
scripts/build_management.sh
rebar3 release
release_dir="${REBAR_BASE_DIR:-_build}/default/rel/opendsc"
escript scripts/dependencies.escript check --profile default --release-dir "$release_dir"
escript scripts/dependencies.escript audit --profile default --release-dir "$release_dir" \
  --output _build/dependency-audit-default.json
```

Expected: the release includes the management OTP application and its locked runtime dependencies exactly once; `opendsc_management` starts after `opendsc`; F11's backup escript remains buildable; dependency/SBOM checks account for Rebar and Mix packages. Start the release with test TLS material and verify HTTPS works, plaintext is not listening, and the health routes report the core's distinct liveness/readiness values.

## Credential/role checkpoint

T034/T036-T038/T041-T043 are verified: 43/83 tasks overall. User listing and
role assignment plus token create/rotate/revoke are registered with native F10
authority, strong mutation preconditions and synchronized audit admission.
Bounded user pages share the peer continuation helper. Issuance preserves
native applied/persistence fields and delivers its token only through the
approved one-time TLS response.

Native tests cover immediate role/revocation/disabling, unique users/token
ownership, final-administrator protection, manager-atomic rollback denial for
historical administrator and revoked credentials, and safe operator rollback.
A real encrypted F11 backup/restore and manager restart verify restored
credential authority; live restore remains rejected. These use private fixture
files and controlled alarm/journal boundaries, not deployed host acceptance.
Captured structured logs verify no bearer, issued secret or digest disclosure.
Failed outcome synchronization suppresses delivery and reports uncertainty
without replaying issuance.

Capture/key routes report explicit missing-provider outcomes after security
and audit checks; operator stop fails closed without authoritative ownership.
T035/T039/T040 and T072 retain positive F14/F17 behavior and acceptance.
The full Mix suite passes 262 checks (14 properties, 248 tests), seed 152450,
at 92.03% coverage. Formatting, strict compile, forced-PLT Dialyzer, strict
ExDoc and nine documentation-governance CT cases pass. Service REST, CLI,
release integration and full acceptance remain incomplete.

## Latest local checks (2026-11-18)

The pinned management checks pass: `mix format --check-formatted`,
`mix compile --warnings-as-errors`, `mix test --cover --warnings-as-errors`
(357 checks: 26 properties and 331 tests, latest full-suite seed 375133,
87.54% coverage),
`mix dialyzer`, and `mix docs --warnings-as-errors`. `mix deps.audit` reports
no vulnerabilities, and `mix hex.audit` reports no retired or advisory
packages. The focused F10 configuration schema/manager selection passes 82
EUnit tests. These results do not complete the ordered native acceptance,
release inventory/SBOM, full REST/core/CLI parity, host-audit acceptance, or
the unavailable F14/F17 capability gates; F15 remains incomplete.
`bash scripts/build_management.sh . && rebar3 release` successfully assembled
the current management-enabled release, and the gated release inventory
selection passes 12 tests against it. The packaged CLI `--help` smoke test
passes using `escript _build/management/opendsc-management --help`. The
complete dependency-tools audit remains unverified. A fresh isolated
`REBAR_BASE_DIR` now contains the pinned CycloneDX scanner, and the focused
dependency suite passes 2 tests there. The inventory command parses the Mix
lock and builds native SBOMs, then rejects the incomplete check without a
release directory as designed; with a release directory it reaches the
required clean-source gate. The shared worktree is dirty, so a complete
clean-source release/SBOM audit remains unrun. The first inventory attempt
also exposed an atom-vs-binary key mismatch in Mix metadata parsing, fixed in
`scripts/dependencies.escript`.
Formal OpenAPI 3.1 validation remains unverified: `openapi_spec_validator` is
not installed, and invoking Redocly CLI 1.34.5 through `npx` was blocked by the
execution-permission gate. The ExUnit contract suite is not a substitute for
schema validation.

The real-F10 HTTPS-CLI/REST integration now exercises token issuance,
rotation, role changes and revocation through both paths, including denied
viewer effects and exclusive mode-0600 CLI token delivery. It also compares
F12 screening changes, stale-version and invalid-configuration outcomes, and
F13 cold backend rejection, and confirms that absent F14/F17 providers remain
explicitly unsupported through both interfaces without changing configuration.
Peer add, remove and administrative-state writes also
compare viewer/operator denials across REST and CLI, including synchronized
audit attribution and unchanged F10 state. Its focused
`mix test test/core_services_integration_test.exs --warnings-as-errors` run
passes 11 tests (latest seed 72258). Added role-aware matrices compare REST
and HTTPS CLI status/problem codes and successful response bodies for health,
peers, routes, screening/topology, backends, versions, alarms, backups, users,
and key metadata. Capture/key/topology cases also verify role denials, explicit
missing providers, owner-required capture stop, and unchanged configuration
versions. Capability intent/outcome assertions correlate operation IDs and
verify actor, role, applicable version and result across both interfaces.
Backup create/list/view/restore now exercises both directions and compares the
REST and CLI result for an offline-only restore rejection.
Alarm acknowledgement is exercised in both directions against native alarm
state with the authenticated operator recorded as acknowledger.
Configuration rollback is now exercised through each interface with native
version and synchronized-audit results checked after both mutations.
The F10 peer administrative-state warm-failure/compensation result is also
compared over REST and HTTPS CLI with a clearly labeled synthetic service
adapter; both attempts preserve the same F10 version, disk snapshot and audit
outcome. Peer add/remove persistence and audit parity are exercised through
both interfaces with a successful substituted service adapter; this does not
claim live transport acceptance. The focused
`mix test test/native_configuration_resources_test.exs --warnings-as-errors`
run passes 17 tests (latest seed 634503).
The CLI now supplies the required bounded `--from`/`--until` interval for
alarm-history queries. This extends, but does not complete, the all-operation
parity matrix.

The pinned native sequence passed OTP verification, formatting, compile,
xref, and Dialyzer, then stopped at EUnit. The shared `_build` run had 8
failures among 1,100 tests: seven dependency/tooling checks found a stale
`_build/default/lib/src` entry, and one alarm-disk discovery restart case
failed with `noproc`. A fresh `REBAR_BASE_DIR` run had 15 failures among 1,100
tests, including missing locked CycloneDX tooling and the same alarm-disk
failure. Neither run proceeded to Common Test or combined coverage; do not
claim the native acceptance sequence passed. Preserve the shared build
artifact and stage the locked scanner through its approved build path before
retrying.

The F15 dependency inventory now records the management application's
path-core identity, Elixir runtime source pin, and exact Mix package scopes and
checksums. `scripts/dependencies.escript` reconciles those values against the
live Mix lock and adds scoped Mix package identities and dependency edges to
the resolved inventory; release inspection also models the staged management
and Elixir applications with source attribution and checks the exact staged
app set. Focused Mix inventory tests pass (2 tests), the management mismatch
regression passes (1 EUnit test), and the gated release-artifact inventory
passes (12 EUnit tests), including staged management/Elixir component
enumeration and source attribution. This test exposed and fixed binary
source-attribution handling in `stage_release_component/6`. The complete
clean-source release/SBOM and advisory audit has not been run, so T068/T085
and F15 acceptance remain open.
