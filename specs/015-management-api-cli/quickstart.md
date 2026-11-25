# F15 Quickstart and Validation

As of 2026-11-18, 96 of 100 F15 tasks are checked. The packaged TLS walkthrough, native/REST/CLI parity, and pinned native and Mix test and coverage gates passed. Clean-source supply-chain validation still blocks acceptance. OpenAPI 3.1 validation uses a pinned, hashed validator in the management test job. Absent F14/F17 providers are covered by explicit unsupported results and are not F15 acceptance blockers. Use the repository-pinned OTP 29.1.2, Rebar3 3.28.0, and Elixir 1.20.5-otp-29. Later checkpoints below supersede earlier historical status.

## OpenAPI contract validation

The management OpenAPI tests invoke the locked `openapi-spec-validator` 0.9.0
package. From the repository root, install its exact, hash-verified Python 3.12
dependencies into an isolated environment before running those tests:

```sh
python3 -m venv .venv-openapi
.venv-openapi/bin/python -m pip install --require-hashes \
  -r tools/openapi-validation/requirements.lock
export PATH="$PWD/.venv-openapi/bin:$PATH"
cd management
mix test test/openapi_test.exs
```

`tools/openapi-validation/requirements.in` declares the validator pin and
`requirements.lock` records the complete transitive dependency set and hashes.
The test validates the canonical document against the OpenAPI 3.1 specification
and verifies that a malformed version is rejected. It also compares all current
operation IDs, router methods/paths, policy metadata, CLI mappings and the
canonical/specification/published copies. No request, success or problem
examples are embedded in the current document; request and response schemas
are checked for every operation. The latest focused run passed 9 tests with
seed 820903; the validator reports `management/openapi.json: OK`.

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
6. Exercise capture and key operation authorization. When F14/F17 providers are absent, verify role-correct explicit unsupported results, synchronized audit behavior, REST/CLI parity, and no fabricated identifiers or secrets. These outcomes satisfy F15; successful provider behavior belongs to the owning increment.
7. Attempt operator rollback to a version with different users, roles, enabled states, or credential records. Confirm manager-serialized denial without a version change; an administrator may perform the same effective rollback subject to the enabled-administrator invariant and normal F10 validation.
8. Run generated malformed-input tests with recorded reproducible seeds over every new JSON/header/precondition/identifier/cursor/credential/CLI validation path; assert bounded rejection, no unauthorized effects, and secret-free diagnostics. Reproduce the input, CLI, and protected-precondition properties with `cd management && mix test --seed 119386 --max-cases 1 test/input_property_test.exs test/cli_property_test.exs test/operations_test.exs`.

The isolated transport proof is runnable as
`bash scripts/check_audit_namespace.sh` from the repository root. It uses
rootless Podman and pinned systemd 255 fixture packages; no host journal settings
are changed. It verifies receipt-before-sync, persistent namespace storage,
namespace isolation, bounded sync failure/recovery and a least-privilege
synchronization broker. The opt-in `isolated_systemd_acceptance` case in
`test/lifecycle/opendsc_audit_SUITE.erl` invokes this proof when run with
`OPENDSC_AUDIT_HOST_ACCEPTANCE=true`; see `docs/development/testing.md` for
prerequisites. The opt-in Common Test run passed all three
`opendsc_audit_SUITE` cases, including pending-owner recovery without effect
replay. This remains component evidence, not packaged-node HTTPS/CLI audit
acceptance or full-node restart recovery; T098 remains open. See ADR-0016 for
the protocol and its limitations.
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
CLI, release and full acceptance tasks were open at this historical checkpoint.
The 2026-11-18 acceptance clarification closes capability acceptance using
explicit unsupported outcomes; F14/F17 providers are not required.

## Release integration

From a clean source revision with the pinned validator staged, resolve the
locked Mix dependencies and build the Rebar3 release. The release hook stages
the management runtime and both CLI executables:

```sh
(cd management && mix deps.get --check-locked)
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
The revised T035/T039/T040/T072 scope verifies these boundaries; successful
F14/F17 behavior remains owned by those increments.
The full Mix suite passes 262 checks (14 properties, 248 tests), seed 152450,
at 92.03% coverage. Formatting, strict compile, forced-PLT Dialyzer, strict
ExDoc and nine documentation-governance CT cases pass. Service REST, CLI,
release integration and full acceptance remain incomplete.

## Latest local checks (2026-11-18)

The pinned management checks pass: `mix deps.get --check-locked`,
`mix format --check-formatted`, `mix compile --warnings-as-errors`,
`mix test --cover --warnings-as-errors` (360 checks: 26 properties and 334
tests, seed 956607, 87.60% coverage), `mix dialyzer --force-check`,
`mix docs --warnings-as-errors`, `mix deps.audit`, and `mix hex.audit`.
Dependency audits report no vulnerabilities or retired/advisory packages.
The focused F10 configuration schema/manager selection passes 82 EUnit tests.
These results do not complete the ordered native acceptance, release
inventory/SBOM, full REST/core/CLI parity, or packaged-node host-audit
acceptance; F15 remains incomplete. The absent F14/F17 providers are not gates.
An isolated `_build/f15-validation` release assembled successfully. With the
pinned CycloneDX validator staged, the focused dependency/release EUnit
selection passed 12 tests; the validator build artifacts were then cleaned.
The standalone release-inventory suite passes 11 tests, including rejection
of missing and extra staged management applications. The gated packaged
artifact test and packaged CLI `--help` smoke test were not run because they
execute the packaged CLI and require approval. The complete dependency-tools
audit remains unverified: the inventory command reaches its clean-source
gate, which refuses this dirty shared worktree. The existing
`_build/default/lib/src/opendsc.app.src` artifact is owned by an unknown
identity and could not be removed without permission, so it was left
untouched.
A one-off validation against the official OpenAPI 3.1 schema dated
2022-10-07 passed using host-installed `jsonschema`. This is not a locked,
repository-standard CI gate; T046/T094 remain open.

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
passes 11 tests (seed 794841, including operator read parity). Added role-aware
matrices compare REST and HTTPS CLI status/problem codes and successful response
bodies for health,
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

T071 is checked after adding `management/test/parity_test.exs`: every CLI
inventory entry is exercised for viewer, operator, and administrator over
direct REST and the HTTPS CLI. A resettable, explicitly substituted provider
compares resulting configuration state/version and core calls, problem
projections, cold-backend rejection, denied effects, and synchronized audit
actor/action/result/version. Its writer encodes each audit event through the
native audit codec and asserts an RFC 3339 event timestamp. This matrix is
provider-contract coverage, not live-provider acceptance; the existing real
F10 HTTPS integration suites separately cover available peer/configuration,
rollback, alarm, credential, and backup paths. The matrix test passes; the
focused core-services and native-configuration integration suites pass 28
tests, and the full Mix suite passes 358 checks at 87.60% coverage. T072,
T078/T079 and the other release/host acceptance gates remain open. T073 now
passes the opt-in isolated systemd component fixture; packaged-node audit
acceptance remains open under T098.

**Follow-up verification (2026-11-18)**: The latest full Mix run passes 358
checks (26 properties, 332 tests), seed 259540, with 87.66% coverage. The
core-services integration suite passes 11 tests, seed 969533; alarm
acknowledgements through both REST and CLI are now also compared with the
native alarm owner's acknowledged state and actor. The OpenAPI document
validates against the official OpenAPI 3.1 schema dated 2022-10-07 using the
host's installed `jsonschema`; this one-off check is not yet a locked,
repository-standard CI gate, so T046/T094 remain open.

A separate `_build/f15-validation` release assembled successfully, the pinned
CycloneDX validator built and validated its tool inventory, and the focused
dependency/release EUnit selection passed 12 tests. The complete dependency
inventory check still refuses the dirty shared worktree, as designed. The
existing `_build/default/lib/src/opendsc.app.src` artifact is owned by an
unknown identity and could not be removed without permission; it was left
untouched. T068/T085 and the clean-source release/SBOM audit remain open.

**Latest continuation verification (2026-11-18)**: The full management suite
passes 359 checks (26 properties, 333 tests), seed 646316, at 87.66% coverage.
Its real-core read parity now covers viewer, operator, and administrator over
the same available resources; the administrator set also includes user and
key metadata and audit history, while viewer and operator are explicitly
denied those administrator-only reads through both interfaces. The focused
administrator peer lifecycle test uses the real F10 manager with a test
transport to compare REST add/enable/remove and CLI disable/add/remove,
including persisted state and successful audit outcomes; this is not
production-transport acceptance. The focused core-services suite passes 12
tests, seed 358880. `rebar3 fmt --check` and the standalone release-inventory
EUnit suite pass, the latter with 11 tests. These checks do not close T097's
complete native parity requirement or any release, OpenAPI-schema, packaged
audit acceptance. The absent F14/F17 providers are not acceptance gates.

**Native EUnit rerun (2026-11-18)**: With the pinned CycloneDX validator
already staged in `_build/f15-acceptance-validation`, the full
`rebar3 eunit --cover` run completed 1,131 tests in 726.894 seconds with three
failures: `opendsc_backend_store_tests:evicts_oldest_completed_entry_at_global_capacity_test`,
`opendsc_tooling_tests:native_isolation`, and `opendsc_tooling_tests:native_lock`.
Each failure passed when run by its focused selector; the audit and
documentation-inventory failures from the prior full run also pass in focused
runs. The management inventory module passes 11 tests, and formatting and
`git diff --check` pass. The full-suite failures remain unresolved, so this is
not a passing EUnit gate; Common Test, combined core coverage, the clean-source
release/SBOM audit, and the TLS release walkthrough were not run. T068/T078,
T079/T085/T097/T098/T100 remain open.

**Release manifest follow-up (2026-11-18)**: The pinned Mix run passed 360
checks (26 properties, 334 tests), seed 432582, at 87.66% coverage with the
hash-locked OpenAPI validator. Mix formatting, strict compilation, Dialyzer,
strict docs, MixAudit and Hex audit also passed. The tagged release workflow
now installs the same locked OpenAPI validator as CI.

The pinned native format, compile, xref and Dialyzer stages passed. EUnit
stopped the ordered run (1,102 tests, 15 failures), including failures from
the missing locked CycloneDX binary and an alarm restart case that passed
in isolation. Rebuilding the validator ran out of disk space. Separately,
`rebar3 release` passed and two independent release builds produced the
same root manifest digest. The stale release lock omitted
`bin/opendsc-management`; the packaged manifest regression failed before
the lock update and the gated release inventory suite then passed all 13
tests, including both packaged CLI help commands. This does not substitute
for combined core coverage, a clean-source SBOM/advisory audit, or the
packaged-node TLS and journal walkthrough.

The follow-up packaged inventory checks also found four missing OTP
applications (`compiler`, `asn1`, `public_key`, `ssl`) and the ASN.1 NIF
missing from the native ELF lock. After correcting both, the combined
packaged inventory and Mix lock reconciliation selection passed all 14
tests. The native read-parity fixture now requires successful health, peer
and durable alarm-history reads instead of accepting matching unavailable
responses; all 12 core-services integration tests passed at seed 432582.
The isolated systemd 255 component proof passed again using a nondefault
`REBAR_BASE_DIR`, with no host unit or permission changes. It still does
not cover the packaged node's HTTPS audit path. The default complete inventory
check exited 2 with `Invalid project source worktree must be clean`; the
provenance gate was not bypassed.

**Packaged management startup and audit (2026-11-18)**: The packaged node
exposed a core/management startup race. F10 commits boot before the application
controller publishes core startup; management now waits only for that explicit,
unconfirmed state within `core_timeout_ms`. Missing authority and audit still
prevent HTTPS from binding. The two new TLS regression cases failed on the
old implementation and passed after the fix.

Under the pinned toolchain, the complete Mix suite passed 361 checks
(26 properties, 335 tests), seed `4597`, at 87.52% coverage. Strict compile,
format, forced-PLT Dialyzer, strict docs, MixAudit and Hex audit also passed.
The native configuration-manager selection passed 22 tests. Rebuilding the
release refreshed the root manifest; the gated packaged inventory selection
passed 14 tests.

The opt-in Common Test case exercises the packaged CLI through the real TLS
listener and retained journald namespace, not substituted provider callbacks:

```sh
# The component proof builds the pinned rootless systemd image.
bash scripts/check_audit_namespace.sh
OPENDSC_AUDIT_RELEASE_DIR="$PWD/_build/default/rel/opendsc" \
  rebar3 ct --suite=test/lifecycle/opendsc_audit_SUITE \
  --case=packaged_management_acceptance
```

The packaged case passed: viewer health and administrator token issuance
succeeded, viewer audit history was denied, and the same operation ID had
an intent at version 1 and a synchronized outcome at version 2 before and
after full node restart. Plaintext and mismatched certificate identity were
rejected. Isolated writer and query permission failures, a paused namespace
and a denied sync broker all failed explicitly. The retained intent from
the denied broker reconciled as uncertain after node restart; no rejected
mutation was applied or replayed. The four-case opt-in suite passed, and the
expanded packaged case passed separately. All settings and test credentials
were container-local. This closed T098 before the later full T079 walkthrough.

The expanded packaged case also passed viewer/operator/admin role checks,
explicit missing capture/key provider outcomes, a denied credential rollback,
stale and invalid input, and a cold backend change that left version 2 active
and the backend list unchanged. It created a verified encrypted backup through
HTTPS, listed and inspected it as viewer, rejected live restore, then revoked
the operator credential. With the node stopped, the packaged F11 CLI restored
the backup; restarting the node restored the version-2 operator credential.
The administrator then demoted the restored operator and rolled back the role
change. The CLI observed the authorization changes immediately, and F10 did
not reuse the version consumed before the offline restore.

The two Mix parity modules passed all 13 tests at seed `793904`. The native
backup case compares creation, listing and verified metadata across native
F11, REST and HTTPS CLI, and confirms that every live restore attempt leaves
the durable F10 snapshot unchanged. The integration fixture substitutes journal
I/O; the packaged case above uses the real journal.

For T097, the next parity run passed all 16 tests at seed `56062`. Fresh,
equivalent F10 fixtures exercise credential-role rollback through native
Erlang, REST and HTTPS CLI. Viewer and operator denials and a stale administrator
request leave the durable snapshot unchanged; an authorized rollback persists
the restored role at a new version. REST and CLI also match audit intent and
outcome records by operation ID, actor, role, requested/resulting version and
result at the substituted journal boundary. This covers credential-role
rollback, not the remaining all-operation native matrix.

The pinned native EUnit rerun passed all 1,102 tests. The subsequent full
Common Test run had 367 passes, 3 skips and 2 failures: fixtures still
expected a schema-4 backup and omitted the default-enabled peer field. Both
expectations now match the shipped format; all 16 cases in the focused backup
and fuzz suites pass. The fresh `rebar3 ct --cover` run in
`REBAR_BASE_DIR=_build/f15-pinned-rerun`, the same base as EUnit, passed 369
cases with zero failures and three skips: two opt-in systemd audit cases
(verified separately above) and the Windows-only F5 compatibility case.
`escript scripts/check_coverage.escript check` imported both datasets and
exited 1: combined handwritten-core coverage was **79.29%**
(10,466/13,200 executable lines), below the 80% floor. The subsequent
`rebar3 cover --min_coverage=80` step was not run; T078 and T100 remain open.

**Complete packaged TLS walkthrough (T079)**: The opt-in
`packaged_management_acceptance` case above passed on the rebuilt release.
This run used `REBAR_BASE_DIR=_build/f15-release-base` with
`OPENDSC_AUDIT_RELEASE_DIR="$PWD/_build/f15-release-base/default/rel/opendsc"`.
It exercised all 35 CLI command forms for 34 reviewed operations, using
viewer, operator and administrator credentials over the real TLS listener.
In addition to the earlier TLS, journal, rollback and restore cases, the
fixture verified that disabling a peer survives a full node restart,
accepted and denied peer/route/screening changes, credential rotation and
immediate invalidation, versioned configuration reads, and explicit
capture/key/topology provider absence. A synthetic backend alarm raised by
the release-local native API was visible to viewer; only the operator could
acknowledge it in that viewer/operator comparison, and both transitions
were present in durable alarm history.

The walkthrough exposed a missing backend alarm type/object mapping in the
native history codec; the new round-trip test failed before the fix. Backup
tests also found that an authenticated but malformed manifest could raise
instead of returning `invalid_manifest`. Verification and restore now
reject it without altering files, and a separate injected publication
failure verifies rollback of a newly created destination. The combined
focused codec, alarm-store and backup EUnit selection passed 58 tests, and
the F11 backup Common Test suite passed nine cases. Two release builds
matched root manifest digest
`c4024fa75261d1975719505f6ed8c742e5b7dca87adfbc7fce47d1963c5fd5c1`.
The gated release/Mix inventory selection passed all 14 tests with
`OPENDSC_REQUIRE_RELEASE_INVENTORY=1`. Clean-source SBOM/advisory audits,
fresh aggregate coverage and complete T097 parity are not replaced by
these results.

From `management/`, `mix test test/core_services_integration_test.exs test/parity_test.exs`
passed 25 tests at seed `672495`. Independently
reset native, REST and HTTPS CLI fixtures persisted the same nonempty route
replacement and version; viewer and operator denials left the durable
snapshot unchanged. Peer-add, removal and enable denials left an equivalent
durable snapshot untouched for both roles and caused no peer transport
calls. REST and CLI also agreed with native active and durable backend alarm
state after acknowledgement. Viewer requests were denied without an
acknowledgement transition; the native alarm API takes a trusted operator
identity and has no management role gate. The fixture checks correlated
audit intent and outcome at substituted journal I/O.

The next pinned native EUnit run with the locked CycloneDX validator
passed 1,135 of 1,136 tests. The eviction-log assertion still failed in
the full suite despite passing in isolation. Its test handler now matches
the specific event and tags deliveries with a per-test reference; the
next full EUnit run passed all 1,136 tests. Common Test passed 368 cases,
skipped three and failed one: the configuration recovery proof reported
exit status 0 without capturing its required success marker. Both coverage
commands passed against these exports (81.51%, 10,143/12,444 executable
lines), but this is diagnostic, not acceptance evidence from a passing
suite. The proof-node harness now waits for end-of-output as well as exit
status. The focused recovery case and all 22 configuration-guard tests
passed.

The fresh ordered run after that harness fix passed on OTP 29.1.2 and
Rebar3 3.28.0. With `REBAR_BASE_DIR=_build/f15-pinned-rerun`,
`escript scripts/check_coverage.escript begin`, `rebar3 eunit --cover`,
`rebar3 ct --cover`, `escript scripts/check_coverage.escript check`, and
`rebar3 cover --min_coverage=80` all exited 0. EUnit passed 1,136 tests;
Common Test passed 369 with no failures and three skips: two opt-in
systemd cases verified separately and one Windows-only case. Fresh
combined handwritten-core coverage was **81.52%** (10,144/12,444 executable
lines). This closes the native test and coverage portion of T078/T100,
not the entire tasks. The clean-source inventory and audit commands remain
open: the real source worktree is dirty, and the provenance check rejects it.

The latest `mix test test/core_services_integration_test.exs test/parity_test.exs
--warnings-as-errors` run passed 29 tests at seed `94210`. The native-backed
fixture now checks permitted resource projections against native state and
compares credential mutation denials from equivalent snapshots,
checks the native issuance/rotation/role-change/revocation sequence, verifies
operator rollback of a non-credential change, and compares native peer
writes, stale/invalid screening, cold backend rejection, backup authorization,
and explicit health/audit outages with the management interfaces. Denied
backup writes do not create files or change the durable configuration.
Audit assertions use substituted journal I/O here; the packaged test above
uses real journal I/O. The complete resettable native-backed role/outcome
matrix is still open.

The same packaged TLS case passed again after adding an exact comparison
of the credential mutation's intent and outcome from native
`opendsc:audit_history/1`, an independent request to the packaged REST
router, and the HTTPS CLI, including timestamps and configuration
versions. The REST router request runs in-process; the CLI independently
traverses the packaged TLS listener. The Mix integration fixture now runs both
the successful credential and peer lifecycles on independently reset
native, REST and HTTPS CLI state; viewer/operator screening and backend
write denials leave the native snapshot unchanged.

The full Mix run at this checkpoint passed **382 checks** (26 properties, 356 tests,
seed `955814`) at **87.52% coverage**. It used the existing hash-locked
OpenAPI validator environment with
`uv run --no-project --offline --python /tmp/opendsc-openapi-venv/bin/python mix test --cover --warnings-as-errors`.
Strict Mix formatting, compilation, forced-PLT Dialyzer, ExDoc, MixAudit
and Hex audit also exited 0. The native default-profile dependency
check still exits 2 with `Invalid project source worktree must be clean`;
the passing Mix audits do not substitute for the clean-source SBOM or
native advisory/retirement gates.

**Completed three-interface parity (T097)**: The final full Mix run used
the same offline validator command and passed **388 checks** (26
properties, 362 tests, seed `119275`) at **87.58% coverage**. Native,
REST and HTTPS CLI independently persisted a nonempty screening change
from equivalent fixtures. The six provider-less F14/F17 operations
returned the expected unsupported or denied result for all three roles
without changing durable F10 state. An injected outcome-sync error after
native F10 token creation left exactly one durable issuance; REST and
HTTPS CLI returned the same correlated uncertainty and neither delivered
the credential. The substituted writer captures ordering at the I/O
boundary; actual stored timestamps also matched across the three
packaged audit views. The packaged walkthrough passed again using the
standard `--` separator before alarm IDs that can begin with `-`.

The remaining native `dependencies.escript check` and `audit` commands
were tried with both `default` and `test` profiles and the rebuilt release.
All four exited 2 before scanning because the source worktree is dirty.
The audit reports in `_build/f15-pinned-rerun/` are error reports, not
clean scan results. T068, T078, T085 and T100 remain unchecked.

A separate clean checkout of `07c0a72` with the canonical `origin` reached
release verification on OTP 29.1.2: native compilation for both profiles,
locked Mix dependency resolution, and `rebar3 release` passed. The real
`dependencies.escript check --profile default` exited 1 because the
release-root check omitted transitive OTP applications. The packaged
inventory regression then exposed missing Elixir `lib/` and ASN.1 `c_src/`
file coverage and an incorrect rejection of Mint's declared optional
dependency, CAStore. The fixes passed all 16 selected release inventory,
dependency, and management inventory EUnit tests with
`OPENDSC_REQUIRE_RELEASE_INVENTORY=1` and the locked CycloneDX validator.
Those tests do not replace the real clean-source gates.

The corrected revision `d89bcc1` was checked out separately with the
canonical `origin` and an empty Git status. With OTP 29.1.2 and the locked
CycloneDX validator, `rebar3 release` passed. All four real
`dependencies.escript check|audit --profile default|test --release-dir
_build/default/rel/opendsc` runs advanced past application inventory and
exited 1 on the release-root file digest. The lock expects
`c4024fa75261d1975719505f6ed8c742e5b7dca87adfbc7fce47d1963c5fd5c1`;
the clean build produced
`f6253d4949e87b2df6a99e826efacb8d6787733754f10022b3647c719aaaabc8`.
Compared with the earlier build that matched the lock, the clean boot
files omit the stale generated `etsi` module; the management escript
also embeds checkout-specific absolute paths in its BEAM files despite
normalized archive timestamps. The audit JSON files are error reports,
not scanner results. The release-root lock was not changed: a replacement
digest needs to come from a reproducible clean build. T068, T078, T085
and T100 remain open.

On the rebased F15 revision `5f25fc6`, two independent builds at
`/tmp/OpenDSC` produced byte-identical release-root files under each of
two OTP 29.1.2 distributions. The local kerl distribution produced root
digest `9f9f9ba2185f1734fa1cd83697cdeb5b3b60d6d0b0e2e59e6cc3f309460766ea`;
the Ubuntu 24.04 prebuilt distribution from Hex Builds produced
`bdecc0da2e975e41e8c8f065e7f5eb5d48d18229af78013376c4a34a2c616b53`.
For each distribution, both `check` and both `audit` commands were run
from a clean diagnostic revision with only the corresponding reproduced
root digest changed. All eight runs exited 1 with
`Build OTP files differ from lock: asn1`, before advisory scanning.
The installed prebuilt ASN.1 manifest digest was
`01b7afb8b5e2637603924b3a8b7afabca780dc2e09a848262b5c90591ba199cc`;
the lock expects
`d5a5db2dca07e60aed954e192eb68677591834ad609e1ff88b37a77d91566fe4`.
Neither diagnostic digest was adopted. The acceptance run needs the
exact OTP distribution behind the existing file pins, or a separately
reviewed toolchain lock update, followed by both profile checks and audits.

The F2 acceptance record identifies the original installation as
`/home/opendsc/otp/29.1.2`. Its 51-file ASN.1 manifest matches the
existing lock exactly. With that installation first on `PATH`, default
and test compilation and `rebar3 release` passed from clean `5f25fc6`
at `/tmp/OpenDSC`. The default check exited 1 at the earlier release-root
gate: this build produced digest
`86506b6514c25fc0881fbdbf3582f641c438d010130dd9aed8e81c27712a2c14`.
The second independent build was blocked by command approval, so this
digest is not yet a replacement lock value. No advisory scan ran with
the recovered installation.

**F15 acceptance checkpoint (2026-11-24)**: On the dirty worktree based on
`68e75f74dd9e6dd1381962ffacc10534e306b303`, the strict OTP 29.1.2 check,
`rebar3 fmt --check`, `rebar3 compile`, `rebar3 xref`,
`mix format --check-formatted`, and `mix compile --warnings-as-errors`
exited 0. `rebar3 dialyzer --base-plt-location _build/isolated-plt`
exited 1 with 24 warnings in generated SLg/SLh dictionaries and core audit
and configuration modules, stopping the ordered native sequence.

`mix test --cover --warnings-as-errors --seed 151` exited 2: 423 of 424
checks passed (26 properties and 397 tests), and the OpenAPI validator test
failed because `openapi-spec-validator` was unavailable. The reported 86.33%
coverage is not passing suite evidence. Installation of the locked validator
in the session workspace was denied by the command approval environment;
the independent Mix Dialyzer, documentation and advisory audit commands
were likewise denied. The 36 uncommitted paths present before this checkpoint
also prevent the required clean-source inventory and audit. T068, T078, T085
and T100 remain open; earlier passing coverage and release walkthroughs do
not replace acceptance of this worktree.

The F15 audit and configuration command paths subsequently removed two
unreachable fallback branches: admitted audit fields always carry a sequence,
and both denial callers supply an error tuple. This is a hot-patch-class
change with no state or persisted-format change. Formatting, compilation,
xref and the combined audit/configuration-manager EUnit selection exited 0
(82 tests). The audit Common Test suite passed two cases and skipped the
two opt-in systemd and packaged-release cases; those skips are not new host
or release evidence. Dialyzer still exits 1 with 22 warnings in F10 migration
paths and generated SLg/SLh dictionaries. The four acceptance tasks remain
open.

The current F2 native-platform transition removed the previous Ubuntu-specific
release and runtime baselines; the earlier locked-root observations above are
historical, not the current gate. A diagnostic run of
`OPENDSC_REQUIRE_RELEASE_INVENTORY=1 rebar3 eunit --generator=opendsc_release_inventory_tests:management_release_artifact_test_`
on the existing build artifacts exited 1 with two failures. The packaged
management escript differed from the current build artifact, and the root
manifest test reported `verified_per_build_native_evidence_unavailable`.
These artifacts were not rebuilt from a clean source revision. Per-build
native evidence and a freshly built matching release are required before
the gated inventory can pass; neither a historical lock nor this diagnostic
run supplies that evidence. F2 task T280 remains open for independently
reconciled, revision-bound native/build/release manifests.

An isolated dirty-worktree build using
`REBAR_BASE_DIR=_build/f15-acceptance-20261124` subsequently passed
`rebar3 compile` and `rebar3 release`; relx reported missing Elixir source
warnings. The gated management release-artifact selection passed its
packaging/CLI check and failed its native-evidence check (one pass, one
failure), so the earlier executable mismatch was specific to stale build
artifacts. The default-profile dependency check exited 2 before provenance
or scanning because the isolated base lacked `tools/cyclonedx-linux-x64`.
Reusing the existing validator from another build base was denied by the
command approval environment. This diagnostic release is not clean-source
or independently verified native evidence.

After the audit-path cleanup, the management parity and native service
integration selection passed 42 tests with seed 151 using
`mix test --warnings-as-errors --seed 151 test/parity_test.exs test/core_services_integration_test.exs`.
This focused result does not replace the validator-dependent full Mix suite.
The product EUnit fast-tier selection in the isolated base was stopped by
its 240-second deadline (exit 124) without a final test summary. It is not
a pass or a fresh combined-coverage result. A subsequent diagnostic run
with a 1200-second deadline finished in 289.110 seconds: 1,316 tests ran
and 15 failed, all in the untracked SLh dictionary, backend, privacy and
validation test modules. This was not a coverage run and does not close
the fast-tier or ordered acceptance gates.

The F15 peer-management Common Test suite passed 2/2 on the current worktree.
The configuration Common Test suite passed 66 cases and failed
`fallback_untouched`: its proof node exited 0 without the required success
marker. The same case passed when rerun alone. The isolated pass does not
replace the failed suite result or establish why the marker was absent.

Inspection of the failed child output showed the completion marker split by
an interleaved JSON log. The configuration proof runner now uses an exclusive
file in its private fixture rather than searching mixed output. Regression
controls reject an early zero exit even if it prints the old marker, reject
failed children, and preserve a pre-existing completion file. The guard EUnit
selection passed 23 tests and the complete configuration Common Test suite
subsequently passed 67/67. Formatting and compilation passed in the isolated
base. Its xref run exited 1 on missing `opendsc_slh_r19:avp_arity/1` and
`avp_header/1` references from the separate untracked SLh work; the earlier
default-base xref pass does not establish a fresh-base pass.

The F11 backup Common Test suite initially passed 10 cases and failed the
online CLI case because its fixture resolved a relative `REBAR_BASE_DIR`
against Common Test's log directory. Resolving the base against the
repository root fixed the fixture. The suite then passed 11/11 using the
relative isolated base, and the online CLI case also passed with an absolute
base. Catalogue and README consistency checks exited 0.

The strict native ExDoc command exited 0 in the isolated base. The separate
documentation Common Test suite passed six cases and failed three:
`public_api_docs` reported undocumented test-only configuration exports,
`configuration_docs` reported schema documentation drift, and
`configuration_readers` reported a `tc_ms` reader mismatch. The ExDoc pass
does not replace this failing governance suite. The two missing API entries
are exported only under `TEST`. The configuration schema's documentation
lists `diameter_timer_sets` and `peers[].diameter_timer_set`, but its
`schema/0` metadata does not; the timer metadata also omits the
`opendsc_config` reader. These are configuration-feature governance gaps,
not evidence that F15's documentation gate passed.

**HTTP exposure boundary (2026-11-25)**: Plain HTTP is now restricted to
IPv4 loopback (127/8) and IPv6 `::1`; bootstrap rejects other bind addresses
before listener startup, while HTTPS remains available for validated literal
addresses. From `management/`, `mix test test/bootstrap_test.exs test/tls_test.exs test/openapi_test.exs` passed 33 checks (30 tests, three properties), seed 121009. This includes loopback/non-loopback bootstrap cases,
proof that a rejected non-loopback HTTP configuration leaves no listener, and
OpenAPI copy/contract validation. Existing tests continue to verify tokenless
loopback viewer access and rejection of Authorization headers over HTTP. This
closes T107 only; release inventory and full acceptance tasks remain open.

**F10/F15 implementation checkpoint (2026-11-25)**: F10 remains complete
(146/146 tasks); F15 is 101/107, with T107 closed and T068, T078, T085,
T100, T104 and T105 still open. The focused HTTP-boundary selection passed
33 checks (30 tests, three properties), seed `121009`. The full management
suite passed 435 checks (26 properties, 409 tests), seed `778179`, at
86.45% coverage. Mix formatting, warnings-as-errors compilation, strict
documentation, `mix deps.audit` and `mix hex.audit` passed. Forced Mix
Dialyzer exited 2 on one `pattern_match_cov` warning in
`resources/captures.ex:82`; the catch-all branch is unreachable according to
the inferred result type.

Native formatting, compilation and xref passed. Native Dialyzer exited 1
with 31 warnings, including existing service-module warnings and unresolved
SLg/SLh generated-dictionary references. In the repository-contained
acceptance base, the locked CycloneDX validator hash matched `config/tooling.lock`;
EUnit ran 1,459 tests and failed two: `production_identifier_confusion`
requires a PLT not created in that base, and `documentation_inventory_contract`
found the compiled application module inventory missing the expected
`opendsc_slg_r19` and `opendsc_slh_r19` modules. The ordered run stopped at
EUnit, so Common Test, combined coverage, release checks, native SBOM and
advisory scans were not reached in this run. The shared worktree remains
dirty; clean-source inventory/provenance acceptance is still blocked. These
results do not close any of T068, T078, T085, T100, T104 or T105.
