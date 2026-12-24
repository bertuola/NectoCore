# F15 Research

## Decisions

### Separate Mix application with a Rebar3 path dependency

- **Decision**: Add `management/` as a Mix application with `{:opendsc, path: "..", manager: :rebar3}`. Preserve `cli/` and its F11 backup escript. Build/stage the Mix runtime applications before the root release, expose the staged directory through relx `lib_dirs`, and let OTP application dependencies start `opendsc_management` after `opendsc`.
- **Rationale**: The repository is a Rebar3 OTP project and the core must never depend on Elixir. The existing `cli/` project has its own backup purpose and release hook. Rebar3/relx supports additional application library directories; staging avoids a second copy of the root core in the release.
- **Alternatives considered**: Convert the root project to Mix (changes the Erlang build authority); merge into `cli/` (risks F11 behavior); add a Rebar Mix compiler plugin (more build coupling than an explicit stage).
- **Evidence**: The Elixir v1.20.5 Mix dependency implementation supports local path dependencies with a Rebar3 manager. Rebar3's relx code and `rebar_release_SUITE` exercise `lib_dirs` for additional applications.

### HTTP, JSON, OpenAPI, and errors

- **Decision**: Use Plug routes served by Bandit over HTTPS, Elixir's built-in `JSON` module, a checked-in OpenAPI 3.1 JSON contract, and `application/problem+json` errors per RFC 9457. Use the existing `If-Match` configuration-version semantics as an HTTP precondition for mutations.
- **Rationale**: These are the specified dependencies and preserve core validation/conflict semantics. Elixir 1.20 includes `JSON` (since 1.18), backed by OTP's `:json`; no additional JSON package is needed. Use explicit response maps/allowlists rather than deriving arbitrary structs to avoid data leakage.
- **Alternatives considered**: A third-party JSON codec adds unnecessary supply-chain surface; ad hoc status/error bodies make REST/CLI behavior drift; plaintext or opportunistic TLS is prohibited.
- **Evidence**: Elixir v1.20.5 `lib/elixir/lib/json.ex` documents `JSON.decode/1`, `JSON.encode!/1`, and the `:json` implementation. Bandit's HTTPS setup uses an HTTPS scheme with certificate/key configuration.

### Core ownership and operation parity

- **Decision**: The Elixir `Core` adapter calls only documented `opendsc`, `opendsc_config`, `opendsc_alarm`, and `opendsc_backup` public APIs. Add documented safe queries for configured peers/live status and audit history where no existing public API exists. Peer snapshots are serialized through the registry and use public Diameter status; no ETS reads.
- **Rationale**: Configuration writes, alarms, backup, lifecycle, and status already have core owners. The management surfaces must preserve their result semantics and must not invent status or apply changes themselves.
- **Alternatives considered**: Direct registry/ETS inspection violates ownership; duplicating F10 validation or file publication creates a second configuration authority.
- **Evidence**: `src/opendsc.erl` exposes lifecycle/status/request APIs; `opendsc_config`, `opendsc_alarm`, and `opendsc_backup` provide the relevant documented core operations. `opendsc_registry` owns private ETS and currently has no public operator peer-list operation.

### Tokens, role policy, and audit history

- **Decision**: Keep user IDs, roles, token IDs, and one-way token digests in F10 operational configuration. Approved 2026-11-17: deliver a raw token once over TLS to the authenticated administrator at creation/rotation; the CLI writes it only to a new mode-0600 output file, never stdout. Credential-changing rollback requires administrator authorization checked atomically by F10. Enforce roles centrally in the server. Administrator-only audit history is retained as a separate structured event stream in a dedicated journald namespace with a host-managed retention policy. Use OTP logger handlers and the shared JSON formatter; no application file sink. Add a documented core audit-history query with bounded pagination. Privileged actions write and synchronize an intent before invoking the core and write/synchronize the result before returning success; an incomplete outcome is explicit and reconciled by operation ID rather than reported as success.
- **Rationale**: This preserves F10 as the versioned authority, makes each credential attributable, allows independent journal retention, and honors the constitution's journald-only destination. The audit stream remains distinct from management request diagnostics; audit-history reads are audited as privileged actions. The existing journal logger handler is asynchronous, so an explicit journald synchronization barrier is required before an action is acknowledged.
- **Alternatives considered**: Plaintext tokens are recoverable; keeping roles only in Elixir creates a second operational authority; a rotating audit file violates the logging principle; general management logs alone do not satisfy the durable audit-history requirement.
- **Evidence**: The pinned `systemd` Erlang dependency provides an OTP logger-to-journald handler; systemd supports named journal namespaces, per-namespace journald configuration, and a Journal `Synchronize` operation that waits for pending messages to be written. The existing handler targets the default socket, so F15 needs a namespace-aware handler using the same formatter and strict event allowlist.
- **Implementation gate**: Verify a bounded, supported journald durability/synchronization mechanism for the pinned Linux/systemd baseline. If a durable result cannot be confirmed, fail visibly and do not claim success. Do not silently fall back to an application file.
- **Local probe (2026-11-17)**: OTP 29.1.2 and Elixir 1.20.5 are installed. The host reports systemd 255. `varlinkctl introspect /run/systemd/journal/io.systemd.journal io.systemd.Journal` fails with permission denied; `journalctl --namespace=opendsc-audit --disk-usage` finds no journal files. The existence of `journalctl --sync` is not proof of namespace durability, ordering, or successful access. No shared-host journal configuration was changed.
- **Isolated proof (2026-11-17)**: Rootless Podman is available, so the shared-host limitation does not prevent an isolated transport test. `bash scripts/check_audit_namespace.sh` uses a digest-pinned Ubuntu fixture and systemd `255.4-1ubuntu8.18`. It observes a native OTP datagram in the namespace before requesting synchronization, checks persistent namespace storage and default-journal isolation, and exercises failed/stalled synchronization and recovery. Direct non-root synchronization is rejected even when the control socket permits access. A fixed-purpose, group-restricted root broker successfully synchronizes for the unprivileged service identity; an unrelated identity is denied. The broker reads no client commands and emits an acknowledgement only after the fixed namespace's synchronization succeeds. The daemon-stall test verifies termination without acknowledgement within the fixture deadline. See [ADR-0016](../../docs/adr/0016-f15-management.md). Production units and the native audit owner now exist and are exercised in isolation; no shared-host service was installed.

The native-client follow-up to the audit proof runs the production Erlang
codec and synchronization client inside an unprivileged transient service,
using read-only mounts of the pinned OTP installation and compiled modules.
It validates real trusted sender metadata and exact-message observation in the
persistent directory before synchronization. Three records verify oldest-first
`--lines=+N`, inclusive `--cursor`, and exclusive `--after-cursor` behavior.
This closes the earlier host/container peer-UID testing limitation without
weakening production root-peer checks.

The production audit owner/handler and bounded command/reader path are now
implemented and exercised by that fixture, including owner restart and public
history pagination. Unresolved intents receive synchronized reconciliation at
startup and before subsequent admission, under the new request's original
deadline and before its intent. Failed reconciliation blocks the next effect;
already uncertain records are not repeatedly written. No effect is replayed
and configuration versions alone never establish completion. Exact cursor
checks before and after continuation detect vacuumed anchors. Bounded query
processes require protected, readable persistent journals and warning-free
integrity verification. The corrupt-store experiment demonstrated that a zero
journalctl exit status alone is insufficient: it can ignore a corrupt file
while printing diagnostics. These now cause explicit failure.
Dormant supervision/logger lifecycle has separate EUnit/Common Test evidence.
The isolated production-unit fixture verifies permissions across restart and
rotation and actual independent age/space expiry using test-only limits.
Native history rejects expired cursors and becomes empty while a default
journal sentinel survives. Expiry is automatic; no manual vacuum or host clock
changes are used. Complete deployed-release and role/HTTP integration remain
pending.

The common management boundary now binds one reviewed operation inventory to
role, version-precondition and audit policy. Trusted resource adapters must
supply documented-core effects; client JSON cannot choose callbacks, providers
or capture ownership. Authority is rechecked inside admitted effects.
Anonymous authentication failures are audited for every route class, including
unknown routes, so journal availability does not disclose protected existence.
The 33-operation/three-role effect matrix passes; resource registration remains
gated. TLS validation and actual verified encrypted connections to the closed
router are tested; the cold listener component is described below.

The trusted HTTP helper now joins this boundary to explicit success projections
and RFC 9457 core-error mapping. Built-in JSON encoding enforces exact byte and
depth budgets, rejects ambiguous atom/string object keys, and normalizes core
nulls without a second codec. A definite audited success whose projection or
encoding fails retains its operation ID and an applied outcome; delivery failure
does not imply cancellation or authorize a blind retry. F10 restoration failure
is uncertain, not a definite failed outcome.

The common request helper now prepares optional/required object bodies on the
HTTP process, never inside an admitted effect. Deferred input errors pass through
authentication, role, precondition and audit checks before becoming responses;
body content selects none of that trusted context. Duplicate decoded object
keys, including escaped duplicates, are rejected with built-in decoder callbacks
using map accumulators rather than repeated linear duplicate scans.
Adapter exceptions become explicit input errors without payload-bearing runtime
exceptions. Built-in numeric decoding limits are retained.

F10 rejection problems now retain only provider-owned symbolic field/reason
labels and optional nonnegative indexes. Strings cannot masquerade as those
labels; arbitrary extra fields and rejected values are never projected.
Oversized reason lists fail explicitly with operation correlation and a
not-applied outcome, not truncated diagnostics. Cold rejections remain distinct
from applied changes. The common HTTP foundation is verified; concrete resource
bindings and the final exposure gate remain incomplete.

Cold listener bootstrap now validates all documented management settings,
literal binds and protected matching TLS material. Before binding, it checks
F10's credential-free provisioning status and synchronized native audit
recovery. An ordered management-only supervisor starts prerequisites before
Bandit; invalid/failed/timed-out preparation leaves no listener. The public
router remains closed. Readiness rechecks current authority/audit availability
without requiring remote peers or redefining the core's Diameter health.
The native core validates `audit_timeout_ms` as cold bootstrap and caps
recovery, transaction and history budgets independently of adapter settings.
Production startup reads that budget from F10 once; only a recovered owner's
PID-bound immutable budget is published, not transaction state. Stale and
recovering owners fail closed.
Optional runtime environment overrides are explicit, typed, value-redacted
and apply only to cold management settings; release-provider staging remains
pending. Real TLS tests use substituted prerequisites, separate from real F10
and isolated journal evidence, not full deployed-release acceptance.
After explicit user approval, a fresh proof against the changed owner passes.
The supervised native-owner fixture now supplies a real prepared F10 authority
and verifies its non-default budget across owner restart, without asserting
confirmed full-node startup or management readiness. The initial missing-F10
fixture failure was reproduced before this update; production prerequisites
were not weakened. T022's component gate is verified, not full deployed-release
or REST/CLI acceptance.

### CLI and dependency audits

- **Decision**: Build a thin `opendsc-management` escript that sends HTTPS requests to the REST API; use `OptionParser`, never accept tokens as command-line arguments, and keep server-side authorization authoritative. Run Mix format, compile, ExUnit/coverage, Dialyzer via Dialyxir, docs, `mix deps.audit`, and `mix hex.audit` in CI. Extend release inventory checks to include `management/mix.lock` and staged Mix applications.
- **Rationale**: One HTTP contract keeps CLI and REST outcomes aligned. Elixir 1.19+ OptionParser errors include the available options. `mix deps.audit` (MixAudit) and `mix hex.audit` cover distinct advisory/retirement checks; both are required. The existing release inventory must not omit newly staged runtime packages.
- **Alternatives considered**: Calling core APIs directly from the CLI bypasses the common REST authorization/error contract; relying on only one audit task leaves a different dependency-check gap.
- **Evidence**: MixAudit provides `mix deps.audit`; Hex provides `mix hex.audit`. The existing repository dependency checks explicitly fail on incomplete runtime/build/docs/test inventories.

### CLI URI preservation follow-up (2026-11-17)

- **Evidence**: A real TLS request for `/v1/users/%2E%2E` reached `/v1/` using pinned OTP 29.1.2. Installed `httpc` abstract code confirms unconditional `uri_string:normalize/2` before request construction; its public API offers no disabling option.
- **Decision**: Use Mint's public HTTP/1 API with a single passive TLS connection and no retry or redirect layer. Send the encoded target directly; do not normalize, double-decode identifiers or implement an HTTP codec. Connect, send and receive share one monotonic deadline; parser/header and accumulated-body limits bound responses. Always close the connection.
- **Verified replacement**: Mint 1.11.0, Apache-2.0, Elixir `~> 1.15`, HPAX `~> 1.1` (already locked at 1.1.0). Official release checksum: `c6279ba2d6aa3a383a1d4cfbe7b59f42e6efd400f58d8e2acfeac48a438693ab`. Both dependency inventories now record the exact pin. System roots plus optional additional certificates, peer verification, HTTPS hostname matching and TLS 1.2/1.3 remain mandatory.
- **Resolution**: The initial fetch was denied when approval was unavailable; the ordinary fetch succeeded on resumption. The retained real-TLS wire test is no longer skipped: encoded dot segments, reserved characters, prefixes and queries arrive unchanged. T044/T045/T047 pass; full native-provider and deployed-release parity remain separate gates.
- **Audit follow-up**: Hex reported [CVE-2026-120287](https://osv.dev/vulnerability/EEF-CVE-2026-120287) for existing Plug 1.20.3 while MixAudit reported no findings. The advisory and official Hex metadata identify 1.20.4 as the fixed patch. Plug 1.20.4 is now pinned/checksummed without unrelated upgrades; both scanners pass. This does not substitute for the unfinished release inventory/audit integration.

### Mix coverage gate

- **Decision**: Use Mix's built-in coverage tool with `test_coverage: [summary: [threshold: 80]]` and the requested `mix test --cover --warnings-as-errors` command.
- **Rationale**: Verified against the installed pinned `mix help test`: native coverage exits with status 1 when total coverage falls below the configured threshold. It provides the constitution's 80% gate without another coverage dependency; the earlier assertion that native coverage was report-only was incorrect.
- **Alternatives considered**: ExCoveralls adds an unnecessary tool and a JSON dependency. MixAudit already requires Jason and yaml_elixir as development-only advisory tooling; these are explicitly inventoried and must never become runtime API codecs. StreamData supplies the newly required generated-input tests.

### Capabilities not yet implemented

- **Decision**: F12/F13/F14 core capabilities must be present for their corresponding API operations. Capture start/stop and key operations are delegated to their documented core owners; return explicit unsupported/unavailable errors if those APIs do not exist. F17 is the identified owner of capture infrastructure, so capture success is an explicit cross-increment acceptance dependency.
- **Rationale**: F15 is an adapter and must not create protocol, capture, or key-management behavior outside the owning feature.
- **Alternatives considered**: Mocking successful capture responses or reading private state would create false acceptance and unsafe behavior.
- **Evidence**: `docs/project-plan.md` sequences F17 after F15; the F15 spec explicitly delegates underlying capture/key capabilities and requires unsupported capabilities to be reported.

## References

- [Elixir v1.20.5 built-in JSON module](https://github.com/elixir-lang/elixir/blob/v1.20.5/lib/elixir/lib/json.ex)
- [Elixir Mix dependency handling](https://github.com/elixir-lang/elixir/blob/v1.20.5/lib/mix/lib/mix/dep.ex)
- [Rebar3 relx configuration and release tests](https://github.com/erlang/rebar3/tree/master/apps/rebar)
- [Bandit HTTPS configuration](https://github.com/mtrudel/bandit)
- [systemd journal namespaces and retention configuration](https://github.com/systemd/systemd/blob/main/man/journald.conf.xml)
- [systemd `LogNamespace` service setting](https://github.com/systemd/systemd/blob/main/man/systemd.exec.xml)
- [systemd Journal synchronization method](https://github.com/systemd/systemd/blob/main/src/shared/varlink-io.systemd.Journal.c)
- [MixAudit task](https://github.com/mirego/mix_audit)
- [Hex `mix hex.audit`](https://github.com/hexpm/hex/blob/main/lib/mix/tasks/hex.audit.ex)
