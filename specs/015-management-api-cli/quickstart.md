# F15 Quickstart and Validation

This guide covers implemented management component checks and the remaining acceptance sequence. The Mix application and lock file exist; resource routes, CLI and release integration remain gated. Use the repository-pinned OTP 29.1.2, Rebar3 3.28.0, and Elixir 1.20.5-otp-29.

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

1. Validate `management/openapi.json` as OpenAPI 3.1 JSON and compare every route/method with the router's operation inventory and `contracts/management.openapi.json`; compare every CLI command and core mapping with `contracts/cli.md` and `contracts/operations.md`.
2. With test TLS credentials and a fresh test configuration, create viewer, operator, and administrator tokens. Confirm a raw token is delivered only once to the authenticated administrator over TLS and subsequent reads expose no digest or token material. CLI issuance/rotation requires `--token-output` with exclusive new mode-0600 file creation, rejects existing files/symlinks, and prints no token.
3. Execute every operation in the role matrix through REST and the escript CLI using the same starting configuration. Compare state transitions, status/result, RFC 9457 problems, audit events, and configuration version.
4. Confirm stale `If-Match`, invalid input, cold changes, core unavailability, and failed alarm/backup/restore operations return explicit errors without success-shaped responses.
5. Confirm the audit stream is readable only to administrators, has its independent journald retention configuration, and contains synchronized actor/action/time/version/result records without secrets or payloads. Inject journal-write and sync failures; verify the operation is not reported as successful and pending audit operation IDs remain reconcilable.
6. Exercise capture authorization with the core API available. Until F17 provides that API, verify explicit unsupported behavior rather than successful capture; successful start/stop/unmasked-capture acceptance is a cross-increment gate.
7. Attempt operator rollback to a version with different users, roles, enabled states, or credential records. Confirm manager-serialized denial without a version change; an administrator may perform the same effective rollback subject to the enabled-administrator invariant and normal F10 validation.
8. Run generated malformed-input tests with recorded reproducible seeds over every new JSON/header/precondition/identifier/cursor/credential/CLI validation path; assert bounded rejection, no unauthorized effects, and secret-free diagnostics.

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
acceptance remain pending; no public resource route is enabled.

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
