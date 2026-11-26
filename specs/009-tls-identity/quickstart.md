# F9 TLS Validation Quickstart

This guide defines validation evidence required during implementation. It
does not claim F9 is implemented or interoperable yet. Run all checks with the
repository-pinned OTP 29.1.2 and rebar3 3.28.0. Use synthetic identities and
runtime-generated test certificates; do not commit private keys or copy
production certificates into fixtures.

**Platform scope update (2026-11-12):** All required deployment acceptance is
Linux-only. Windows rejection/mixed-file checks referenced here and in the
plan, tasks and contracts are optional compatibility validation, not required
deployment evidence. Preserve the design's explicit rejection and unaffected
plaintext behavior; do not interpret it as Windows support. See the
[platform policy](../../docs/installation.md#supported-platform-policy).

## Revised-plan validation: 2026-11-10

This is a Phase 1 design revision, not a new integration pass. Actual Git
branch remains `main`; the Spec Kit identifier is `009-tls-identity`.
The configuration contract now defines `tls_allow_tls12=false` by default
and explicit TLS 1.2 compatibility alongside TLS 1.3. See the
[TLS profile](contracts/tls-configuration.md#tls-profile) and
[bounded reload contract](contracts/certificate-reload.md#timing-and-serialization).

The pinned runtime probe reports SSL 11.7.8 with OpenSSL 3.0.13. Its default
group list starts with `x25519` and lacks `x25519mlkem768`. Available TLS 1.2
ECDHE/AEAD suites exist; SSL accepted disabled-session-reuse/ticket options
on an immediately closed ephemeral loopback listener. No handshake was
performed by that option probe. These observations neither resolve the
session-to-owner blocker nor prove hybrid fallback or TLS 1.2 interoperability.

Reproduce the capability probe using the existing exact runtime:

<!-- example: manual; reason: requires the pinned OTP runtime and reports backend-specific capabilities -->
```sh
export PATH=/home/opendsc/.kerl/29.1.2-sctp-tls/bin:$PATH
export ERL_FLAGS='+S 2:2'
erl -noshell -eval 'application:ensure_all_started(ssl), io:format("~p~n~p~n~p~n", [ssl:versions(), ssl:groups(default), crypto:info_lib()]), halt().'
```

Keep production default group ordering. For independent hybrid/default and
classical-fallback tests, arrange a hybrid-capable crypto backend with the
approved exact OTP pin; do not rebuild or replace shared tools without review.
Record backend version, effective defaults, peer implementation/version,
actual negotiated group and outcome. Missing hybrid capability leaves that
lab evidence open rather than becoming a successful fallback result.

The Common Test implementation must generate its private CA and certificates
at suite start, keep private material out of logged Common Test configuration,
protect temporary files and clean them at teardown. Cover mutual
authentication, untrusted/expired/missing
certificates, exact SAN matching, CN/wildcard rejection, wrong CER/CEA, and
simultaneous owners. At this planning checkpoint, the existing fixed
P-256/TLS 1.3 profile still needed extension to default-profile and opted-in
TLS 1.2 handshakes; the later T003 checkpoint below records that test-only
extension. Prove TLS 1.2 `ecc` and
TLS 1.3 `selected_group` mapping from each actual owner, plus rejection of
earlier versions and no pre-rotation session resumption.

Validate 5-second monitoring, 250-ms paired-read stability, bounded worker/
retry/activation/compensation behavior, retained inbound sessions and
unaffected plaintext peers against the reload contract. Test expiry at
activation, each threshold, periodic checks and near-expiry replacement.
An optional Windows compatibility check may assert TLS entries are explicitly
rejected while valid plaintext entries in the same file remain usable.

Task regeneration reconciled the contracts into 48 current tasks, preserving
the then-verified T001-T002 completions. The
[legacy mapping](tasks.md#legacy-task-reference-map) preserves earlier
references without duplicate convergence aggregates. T003 is now verified
test-only fixture/profile work; T004-T009 remain a blocked implementation
gate. No public API exception, toolchain change, F10 config manager or
production TLS implementation is authorized by task generation.

Earlier profile-planning validation passed on the pinned runtime:

| Check | Result |
| --- | --- |
| `rebar3 ct --suite=test/governance/opendsc_docs_SUITE --case=markdown_examples,guide_links` | Exit 0; 2/2 checks passed |
| Revised-artifact link/anchor, annotated-fence and whitespace checks | 8 documents and 19 local links passed |
| SHA-256 comparison of `spec.md` and `tasks.md` | Both byte-for-byte unchanged |

These are documentation/capability checks, not new feature acceptance,
coverage, optional external interoperability evidence or metadata-owner proof.

## T003 test-only fixture implementation: 2026-11-10

T001-T003 are verified complete; 45 of 48 tasks remain open. No production
module, version pin or public-interface approval changed. The T004-T009
STOP gate remains in force, as do the prior analysis findings.

The transport cases now reuse private CA/certificates generated during suite
startup. Common Test configuration contains file references, not PEM/private
DER; the suite checks 0700 directory and 0600 file permissions and verifies
that private-key bytes do not occur in its serialized configuration.
Suite teardown and exceptional fixture cleanup remove the generated files.
The successful run's private directories contain no remaining PEM files or
`tls-*` fixture directories after teardown.

Both roles use TLS 1.3 by default with tickets disabled and no group override.
The explicit compatibility profile additionally enables TLS 1.2 with available
ECDHE/AEAD suites and `reuse_sessions=false`. OTP rejects `reuse_sessions`
on a TLS-1.3-only profile, so that TLS-1.2-specific option is omitted when
TLS 1.2 is disabled. A TLS-1.2-only synthetic client likewise omits the
TLS-1.3-specific ticket option. This is version-appropriate disabling, not
permission for resumption. Full rotation/no-resumption proof is still T008.

Recorded test-first evidence:

| Check | Result |
| --- | --- |
| New `suite_credentials` and `fixture_profiles` cases before helper changes | Exit 1; intended assertions failed for absent suite fixtures and the existing forced P-256 group |
| Full `opendsc_tls_spike_SUITE` after implementation | Exit 0; 11/11 cases passed in `ct_run.nonode@nohost.2026-11-10_18.23.37` |
| Default TLS 1.3 with P-256 certificate keys | Actual client session: `x25519`, `aes_256_gcm`, `key_exchange=any` |
| Compatibility listener with default client | TLS 1.3 remains negotiated |
| Compatibility listener with TLS-1.2-only client | Actual client session: TLS 1.2, `ecdhe_ecdsa`, `aes_256_gcm`, `{ecc,{named_curve,x25519}}` |
| TLS-1.2-only client against default listener | Rejected before capabilities admission |
| Original mutual-authentication, invalid-certificate, plaintext and metadata-boundary cases | Passed; the required server-owner evidence is still absent |
| Touched-file `rebar3 fmt --check`, one file per invocation | Exit 0 for both the support module and spike suite |
| `rebar3 ct --suite=test/governance/opendsc_docs_SUITE --case=markdown_examples,guide_links` | Exit 0; 2/2 checks passed |

Reproduce the focused checks using the pinned environment defined above:

<!-- example: manual; reason: requires the pinned runtime and an exclusively available loopback port 5658 -->
```sh
export REBAR_BASE_DIR=/home/opendsc/workspace/OpenDSC/_build/f9-tls-validation
rebar3 ct --suite=test/transport/opendsc_tls_spike_SUITE
rebar3 fmt --check test/support/opendsc_tls_test_support.erl
rebar3 fmt --check test/transport/opendsc_tls_spike_SUITE.erl
```

These are fixture/stock-transport characterization results, not F9 acceptance,
hybrid interoperability, full repository coverage, production rotation or a
passed public session-to-Diameter-owner gate.

## Reviewed-upgrade qualification

The accepted clarification permits a separately reviewed platform upgrade,
not immediate pin changes. The
[release assessment](research.md#reviewed-platform-upgrade-assessment-2026-11-10)
found no published OTP 29 release newer than the existing 29.1.2 baseline.
No candidate has been installed, tested or adopted by this planning pass.

When a concrete candidate is available, first cite its published exact
release and documented evidence interface. Obtain separate approval for its
qualification worktree/build and proposed pins; do not install it over the
shared runtime or bypass the strict OTP check in the active checkout.
Use a distinct `REBAR_BASE_DIR` for the approved build and record exact
OTP/SSL/Diameter, crypto library, rebar3 and interface versions. Never mix
baseline and candidate coverage or PLTs.

Run the mandatory spike with newly generated private CA/certificates and
require positive same-owner certificate/endpoints/protocol/cipher/group
evidence before capabilities admission. Cover simultaneous inbound owners,
TLS 1.3, explicit TLS 1.2 compatibility, wrong SAN/CER/CEA, and no rejected
application traffic. A missing-evidence characterization is still not a pass.
Then prove targeted DPR/DPA teardown, listener replacement, preserved inbound/
plaintext sessions and compensation under the unchanged deadlines.

Record each candidate gate's command, status and privacy-safe evidence.
Require full baseline repository acceptance before platform adoption, plus
the F9 local synthetic test and repository gates before feature acceptance.
The [qualification plan](plan.md#platform-qualification-and-adoption) defines
the review boundary. A failed or unavailable candidate leaves implementation
blocked; do not weaken the existing contracts or invent an upgrade target.

Before task regeneration, validation of the upgrade-planning revision passed:
the two documentation
Common Test cases above passed again, and all eight design/contract/ADR
documents passed local-link/anchor, annotated-fence and whitespace checks
(27 local links). SHA-256 checks confirmed the clarified spec, all 61 tasks,
`.tool-versions` and `config/tooling.lock` remained unchanged. No candidate
handshake, lifecycle, interoperability or full-acceptance run was performed.

## Implementation checkpoint: 2026-11-10

Task IDs and inventory counts in this historical implementation/convergence
checkpoint refer to the former list, not the regenerated 48-task inventory.
Use the [legacy mapping](tasks.md#legacy-task-reference-map) for current
equivalents; no old unpassed gate becomes complete through renumbering.

**Blocked at the public-API integration gate; F9 is not implemented or
deployable.** T001-T002 are complete. T003 proves stock direct TLS, but not
adapter endpoint observation; T004 cannot establish the required
certificate/session-to-owner association. T005 and production tasks were not
started. Passing characterization tests below reproduce the limitation;
they are not an F9 acceptance pass.

### Baseline and isolation

- Revision: `a1f49fda35057768eaad0e4b3ac13a8cc752023f`, branch `main`.
- Runtime: existing `/home/opendsc/.kerl/29.1.2-sctp-tls/bin`, activated only
  through the command environment; no global installation or toolchain change.
  `escript scripts/check_otp.escript` reports strict OTP 29.1.2; `rebar3
  version` reports rebar3 3.28.0 and ERTS 17.1.1.
- Isolated build directory:
  `/home/opendsc/workspace/OpenDSC/_build/f9-tls-validation`.
  Initial compilation also passed in the existing default build.
- Tests use a uniquely named Diameter service, `127.0.0.1:5658`, and
  ephemeral loopback client ports. A bind probe rejects an occupied listener;
  no existing service or external peer is stopped. Sockets have bounded
  waits and each network test has a 30-second timetrap.
- Synthetic P-256 certificates/keys are generated in memory. Temporary PEM
  files use a unique test-private directory with mode 0700 and files with
  mode 0600; both normal and exceptional cleanup are tested. No temporary
  credential directories remain after the run.
- The pre-existing worktree was dirty. Modified files were `.gitignore`,
  `CHANGELOG.md`, `README.md`, `docs/interop/README.md`,
  `docs/project-plan.md`, `rebar.config`, `scripts/ex_doc_strict.escript`,
  `specs/007-interop-lab/spec.md`, and
  `test/fixtures/documentation-inventory.config`; `rebar3.crashdump` was
  already deleted. Untracked content included `.github/copilot-instructions.md`,
  F7/F9 increments, F7 design artifacts and interop documentation/scripts,
  and this F9 feature directory. These changes were preserved. Only ADR
  registration entries are added to the already-modified `rebar.config`
  and documentation inventory.
- `.gitignore` already covers Erlang/build artifacts, temporary files,
  local environment configuration, and captures. No other ecosystem ignore
  file was required.

### Commands and evidence

Commands use the runtime and build directory above, with `ERL_FLAGS=+S 2:2`
to bound scheduler use on the shared host. Script execution uses `escript`
because the checkout's script executable permission is not set.

| Command | Result |
| --- | --- |
| `escript scripts/check_otp.escript` | Exit 0; strict OTP 29.1.2 |
| `rebar3 version` | Exit 0; rebar3 3.28.0 |
| `rebar3 compile` | Exit 0; warnings-as-errors baseline compilation |
| `rebar3 fmt --check test/support/opendsc_tls_test_support.erl` | Exit 0 |
| `rebar3 fmt --check test/transport/opendsc_tls_spike_SUITE.erl` | Exit 0 |
| `rebar3 fmt --check rebar.config` | Exit 0 |
| `rebar3 ct --suite=test/transport/opendsc_tls_spike_SUITE` | Exit 0; 7/7 characterization/fixture tests passed |
| `rebar3 ct --suite=test/governance/opendsc_docs_SUITE --case=source_inventory,public_api_docs,markdown_examples,guide_links` | Exit 0; 4/4 focused documentation checks passed |
| `rebar3 fmt --check` | Exit 1; formatting warning in untouched `src/opendsc_config.erl`; not repaired as unrelated work |

The final successful spike run at `2026-11-10T17:03:19Z` is under
`_build/f9-tls-validation/test/logs/ct_run.nonode@nohost.2026-11-10_17.03.19/`.
It verifies TLS 1.3, the actual selected cipher and `secp256r1` group on the
test client's SSL socket, successful CER/CEA, rejection of plaintext and
missing/expired/not-yet-valid/untrusted/mismatched client credentials, SAN/CN
fixture contents, private file permissions, and cleanup after exceptions.
Diameter transport configuration contains protected file references rather
than raw private keys, so a failed capabilities callback cannot dump those
keys as transport options. The focused documentation run is retained under
`_build/f9-tls-validation/test/logs/ct_run.nonode@nohost.2026-11-10_17.00.38/`.

`public_metadata_boundary` verifies the blocker rather than hiding it:
`diameter:service_info(Service, transport)` in the capabilities callback and
`diameter:service_info(Service, connections)` after establishment do not
return the peer certificate, endpoints, or negotiated TLS metadata on this
pinned implementation. The callback's own pid is known, but a public
association to its SSL socket and authenticated evidence is not demonstrated.
See [research.md](research.md) and
[ADR-0010](../../docs/adr/0010-f9-tls-identity.md).

T006 has a recorded **STOP** decision, not a passed integration gate.
Simultaneous-owner identity binding, targeted rotation, full acceptance,
coverage and dependency audit remain open; external interoperability is
optional and is not an acceptance gate.
No production TLS behavior, application dependencies, or feature acceptance
status was changed.

At the Phase 7 checkpoint, `/speckit-converge` inspected all 23 FR/SC items,
10 story acceptance scenarios, and 45 original tasks. It appended Phase 7 tasks
T046-T053 for the remaining work, with T048 identifying the supported-API/
design unblock. Outcome: `tasks_appended`, **not converged**. There are
53 tasks, 2 verified complete and 51 open at that checkpoint. Phase 8 later
carried the same gaps forward to 61 tasks, 2 complete and 59 open. Repeating
implementation cannot advance safely until the mandatory evidence gate is
resolved.

### Resumed implementation verification

On the next `/speckit-implement` invocation, all 16 checklist items still
passed and the exact OTP check passed again. The focused command
`rebar3 ct --suite=test/transport/opendsc_tls_spike_SUITE
--case=public_metadata_boundary` exited 0, reproducing the missing-evidence
boundary in
`_build/f9-tls-validation/test/logs/ct_run.nonode@nohost.2026-11-10_17.19.38/`.
No temporary credential directories remained.

The documented `verify_fun` and `sni_fun` alternatives were inspected;
neither supplies the complete authenticated session-to-Diameter-owner
association. The socket-module substitution option found in the pinned
Diameter implementation is not a documented public integration option.
See the T048 follow-up in [research.md](research.md). T048 and all dependent
production tasks remain blocked; this pass changes only these evidence
records, with no additional completed tasks. No implementation hooks are
configured.

## 1. Pass the OTP integration spike first

Before feature code, use the existing transport and a loopback Diameter peer
to demonstrate on OTP 29.1.2:

- direct TLS on port 5658 occurs before CER/CEA using public APIs;
- existing endpoint observation still works with TLS;
- the capabilities callback can obtain validated certificate identity and
  actual protocol, cipher, and key-exchange group without private OTP state;
- default TLS 1.3 and explicitly enabled TLS 1.2 obey the profile, reject
  older versions, and provide actual group metadata for each protocol;
- a configured peer can be rotated with bounded outbound DPR/DPA while an
  established inbound session remains connected; and
- failed replacement rolls back without changing active credentials.

Stop implementation if any item cannot be demonstrated through public OTP
interfaces. Record the OTP version, API calls, observed callback data, and
failure behavior in the plan/research artifacts before revising the design.

## 2. Focused F9 tests

After the spike passes, generate a temporary local CA and test certificates
at test runtime. Cover valid identity, wrong DNS SAN, CN-only, wildcard,
untrusted/expired/missing peer certificate, mismatched local certificate,
malformed files, key mismatch, and certificate expiry boundaries. Assert
payload-free events, full peer context where available, and no secret/path
leakage.

<!-- example: manual; reason: focused F9 EUnit modules are added by the implementation phase -->
```sh
rebar3 eunit --module=opendsc_tls_tests
rebar3 eunit --module=opendsc_alarm_tls_tests
```

Run the loopback integration suite for inbound and outbound TLS, 5658
direct-TLS negotiation, mutual certificate authentication, SAN/CER identity
binding, negotiated metadata, automatic file rotation, invalid-candidate
rollback, outbound graceful reconnect, inbound-session preservation, and
plaintext regression.

<!-- example: manual; reason: TLS Common Test suite is added by the implementation phase -->
```sh
rebar3 ct --suite=test/transport/opendsc_tls_SUITE
```

Expected: valid TLS peers complete the existing Diameter lifecycle; invalid
identity or trust is rejected before application traffic; plaintext peers
remain unchanged; reload uses new credentials without a node restart.

## 3. Optional external interoperability

Local synthetic TLS peers provide the required acceptance tests. If an
external interoperability run is performed, use the optional F7 profile and
add an F9 TLS case to
[`docs/interop/runbook.md`](../../docs/interop/runbook.md) and record the
implementation and version, local/remote configuration, TLS version and
group, result, and privacy-safe evidence there. The interoperability
result is optional and must be kept separate from local test evidence.

Use an unchanged default-group local profile and an independent classical-only
peer to prove secure fallback on a hybrid-capable backend. Also test a
hybrid-capable peer to observe the preferred hybrid where supported. Record
TLS 1.2 separately with compatibility enabled; never infer a negotiated
group from the offer, OTP version or configured preference.

## 4. Required repository acceptance

Run the required local checks in the order documented in
[`docs/development/testing.md`](../../docs/development/testing.md), including
formatting, compilation, xref, Dialyzer, EUnit and Common Test in the same
`REBAR_BASE_DIR`, the fresh coverage checker, the 80% coverage threshold,
catalogue and README checks, and strict ExDoc. Add no new test source roots
without updating `rebar.config` individually.

The final F9 evidence must include the pinned OTP version, exact commands and
exit statuses, coverage result, local synthetic interoperability result, and
any remaining open acceptance gate. An unavailable independent peer is not
an acceptance failure; an unproven OTP integration spike remains an open gate.
