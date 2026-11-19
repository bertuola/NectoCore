# Quickstart: F8 validation

F8 acceptance uses local synthetic SCTP peers and the required repository
gates. Dated references below to an independent F7 lab describe historical
external-evidence plans; external interoperability is optional and does not
block local acceptance.

Prerequisites: SCTP-enabled OTP 29.1.2 and rebar3 3.28.0 on `PATH`.

On 2026-11-16 the owner approved removal of `_build/f8-convergence`,
`_build/f8-t053-20261115-r2` and `_build/f8-t053-20261115-r3`. References to
logs in those directories below are historical paths, not retained artifacts.

Phase 13 T063 focused validation: 67 registry EUnit tests and the two real
SCTP lifecycle/admission and capabilities-deadline Common Test cases passed.
Inbound association-up is delayed until admission, rejection, or pre-admission
closure; only an admitted connection reports peer identity.

Phase 13 T064: strict ExDoc, the catalogue and README checks, and repository
formatting passed after adding F9 to the documentation extras. The requested
documentation governance suite could not be run because permission was denied;
T064 remains open pending that validation.

On 2026-11-19 the F9 README link and anchor resolved in strict ExDoc. The
F18 brief's link to a Spec Kit file outside the ExDoc extras was changed to a
repository URL. The public-API check was repaired by documenting the test-only
`test_endpoint_observer/1` hook and updating the expected missing-test inventory
for it and `opendsc_registry:sctp_accepted/1`. Two F17 refinement prompts in
pre-existing modified content were annotated as illustrative and added to the
example inventory. Documentation CT passed **9/9**; strict ExDoc, catalogue,
README, formatting and diff checks passed. T064 is complete.

On 2026-11-16 the owner resolved the T067/T074 conflict in favor of F10:
unassigned SCTP endpoints remain inactive spares, with no SCTP availability
requirement until an SCTP peer is selected. T077 records the decision;
T067/T074's opposite requirement is superseded, not implemented. T084's
listener suite passed 6/6 cases, including empty and TCP-only configurations
with unavailable SCTP and an inactive spare. Two focused warm-configuration
cases passed: a real loopback SCTP assignment accepted its configured identity
and rejected wrong-endpoint identities; duplicate assignment and unavailable
SCTP were rejected or rolled back without changing the active snapshot or
existing TCP listeners. These tests are not full F8 acceptance.

T069/T076 rejection-event regressions reproduced the missing diagnostics in
two real SCTP cases. The subsequent combined registry and SCTP validation was
denied before execution, so the unvalidated draft was removed and both tasks
remain open.

1. Enable SCTP (needs root): `sudo modprobe sctp`; check `/proc/net/sctp`.
2. Default run (loopback multihoming 127.0.0.1/127.0.0.2):
   `rebar3 ct --suite test/transport/opendsc_sctp_SUITE` — tcp and sctp groups
   pass; SCTP cases skip with a reason if the module is unavailable.
3. Full gate: follow `docs/development/testing.md` in its required order,
   including coverage begin/check and combined coverage >=80%; use the same
   isolated `REBAR_BASE_DIR` for EUnit and Common Test.
4. Root on-demand group (three veth pairs, two VRFs per side): run as root with
   `REBAR_BASE_DIR=_build/f8-root-convergence OPENDSC_RUN_NETNS=1 rebar3 ct --suite test/transport/opendsc_sctp_SUITE --group netns`;
   expect six cases. It is excluded from the default run and coverage gate.
   Record the revised result before F8 local acceptance.
5. Expected: a path unreachable at connection time raises `sctp_path_down`;
   a link-down on one path raises the alarm while the association stays up,
   traffic continues over the surviving path, and restoring the path clears it.
   Association loss clears outstanding path alarms.
6. Migration check: a pre-F8 peer file without local addresses logs each entry
   as skipped.

## Verification record (2026-11-10, OTP 29.1.2, Linux, non-root)

- `rebar3 eunit`: 465 tests, 0 failures.
- `rebar3 ct`: 129 passed, 0 failed, 1 skipped (legacy Windows-only F5 compatibility case; not a target-platform gate); `opendsc_sctp_SUITE` runs 5 cases over real loopback SCTP, including `sctp_relay` (relay, answer return and unreachable-peer error answer; T027).
- `rebar3 dialyzer`: no warnings.
- `rebar3 cover --min_coverage=80`: total 80% (`opendsc_sctp_params` 95%, `opendsc_sctp_transport` 75%).
- Not run (needs root, unavailable here): the opt-in netns/VRF group (T037).
- T018/T021: the netns group now creates two veth paths and VRFs, fails one
  interface, checks the path alarm/event, verifies Diameter watchdog traffic
  over the surviving path, and checks recovery. The group is compiled but its
  privileged run remains outstanding.
- T035 SCTP peer fields and named parameter-set shapes/ranges are fuzzed by the
  `sctp_peer_fields` property in `opendsc_fuzz_SUITE`.
- 2026-11-12 follow-up on pinned OTP 29.1.2: formatting passed,
  `opendsc_fuzz_SUITE` passed 6/6 and `opendsc_sctp_SUITE` passed 13/13.
  The root-only netns/VRF group was implemented afterward; this non-root host
  safely skips it, so the required root run remains outstanding.
- 2026-11-12 F8 convergence follow-up on pinned OTP 29.1.2: formatting passed;
  the transport groups passed 28/28 (4 TCP, 24 SCTP), including both mixed
  TCP/SCTP relay directions, SCTP timeout/connection/result-code failover,
  concurrent relay correlation, Application-Id and Destination-Host selection,
  hot-route apply, and retryable missing-device failures with structured
  device diagnostics over both transports.
  `opendsc_registry_tests` and `opendsc_sctp_transport_tests` passed 63/63
  combined, and xref and dialyzer passed. The opt-in netns group was selected and
  safely skipped (4 cases skipped) because this host is non-root. A noninteractive
  `sudo -n` retry reported that a password is required, so the privileged test
  command did not run. The netns group includes two-VRF TCP/SCTP binding with
  overlapping addresses, correct-listener inbound SCTP admission, and
  TCP/SCTP missing-device checks. These privileged cases compile but are not
  executed here. Registry tests cover simulated wrong-local and wrong-device
  rejection. T039/T040 coverage is implemented; full root-run evidence remains
  outstanding.
  T037/T041 and the privileged run remain open.

## Privileged verification record (2026-11-12)

The owner ran
`OPENDSC_RUN_NETNS=1 rebar3 ct --suite test/transport/opendsc_sctp_SUITE --group netns`
as root on Linux with the strict OTP 29.1.2 pin. Common Test reported
**4 passed, 0 failed, 0 skipped**:

- `netns_path_down_up`: connect-time unreachable path, continued Diameter
  watchdog traffic on the surviving path, path alarm/event raise and recovery,
  kernel association loss after both paths fail, path-alarm cleanup, and
  durable raised/cleared history.
- `netns_vrf_bindings`: TCP and SCTP binding in distinct VRFs with overlapping
  addresses.
- `netns_vrf_inbound_admission`: SCTP admission through the configured VRF listener.
- `netns_missing_bind_device`: explicit missing-device failures over TCP and SCTP.

This closes T037, T041 and SC-008, superseding the outstanding privileged-run
notes above. Independent SCTP interoperability remains pending under F7.

The run exposed and led to fixes for fixture resource collisions and cleanup,
namespace loopback setup, remote-peer code paths and SCTP receive metadata,
association-specific endpoint discovery/polling, transport-to-peer diagnostic
lookup, configured path-alarm objects, durable SCTP reason decoding, and
asynchronous event assertions. Supporting pinned-runtime validation passed:
78 alarm/registry/transport EUnit tests, 12 history codec/projection EUnit tests,
29 TCP/SCTP transport Common Test cases, formatting, xref and Dialyzer.
These focused reruns do not constitute a fresh full-suite coverage measurement.
The source/API/configuration documentation and reader-inventory checks passed
4/4 after updating the path-alarm reader and transport-API inventories.
Repository-wide documentation checks still encounter the existing
`opendsc_diameter_cb:begin_drain/2` doctest inventory omission, and the README
checker encounters the existing F11 README/roadmap status disagreement.

The root shell also required its own systemd user manager for the alarm
sampler: `systemctl start user@0.service`,
`XDG_RUNTIME_DIR=/run/user/0`, and
`DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/0/bus`.
Use a dedicated privileged runner and a separate build directory to avoid
mixing root-owned build artifacts with normal-user validation.

## Phase 11 convergence verification (2026-11-12)

This record describes the uncommitted, shared worktree based on
`e2ea88d0d26bcf41ea6c29dcab3d39303ea51817`, including concurrent F10/F11
changes; it is not evidence for a clean commit. The original four-case root
result above does not validate the revised six-case group.

The owner clarified FR-031/SC-004: the two-second bound begins when the kernel
reports inactive/active, not at the physical fault or repair. Existing defaults
remain unchanged. The revised privileged test measures physical-to-kernel
detection separately and uses one shared event/alarm deadline. It exercises
60 correlated application responses across secondary and actual-primary path
loss/recovery, retained associations, outage/reconnect negatives, and real
wrong-listener admission over SCTP and TCP.

Verified local results on exact OTP 29.1.2 and rebar3 3.28.0:

- Non-privileged transport suite: **36/36 passed**, including default/named
  inbound/outbound kernel parameter readback, duplicate and identity/local
  admission rejection, concurrent cause-2 DPR/DPA shutdown, and native relay
  fixtures. Configuration schema EUnit: **23/23 passed**, including simulated
  Windows/macOS device-binding rejection.
- Formatting, compile, xref and Dialyzer passed. The complete documentation
  suite passed **9/9** after the final configuration/migration edits and ADR-0009
  ExDoc/inventory registration; strict ExDoc passed. Generated catalogues and
  the README checker passed, superseding the earlier documentation/README
  blocker observations above.

Full acceptance was attempted in `_build/f8-convergence`. The missing locked
CycloneDX validator was restored with `scripts/prepare_validator.sh`; this did
not resolve the separate plugin inventory mismatch. Results remain failing:

- EUnit: **658 passed, 0 failed, 3 cancelled**, exit 1. Cancellation occurred
  during alarm-marker loss/recovery with `unrelated_sasl_state_unrecoverable`
  and alarm supervisor restart intensity exhaustion.
- Common Test: **242 passed, 4 failed, 1 skipped**, exit 1. Failures were
  `opendsc_config_SUITE:late_start_result`,
  `opendsc_compat_SUITE:restart_ipv6`,
  `opendsc_systemd_SUITE:notification_and_watchdog`, and
  `opendsc_systemd_SUITE:managed_stop_notifies_and_joins_peers`.
  The transport suite passed all 36 cases within this run.
- Combined handwritten-core coverage: **77.15% (7086/9185 executable lines)**;
  both coverage gates rejected the required 80% threshold.
- Dependency check and audit both exited 1: the resolved default plugin
  inventory expected four packages but found eleven. Audit is blocked, not
  clean. Unrelated acceptance failures were not rewritten as passes or fixed
  as part of the SCTP changes.

Logs are retained under `_build/f8-convergence/evidence/`; full CT reports and
combined coverage remain under its `test/logs/` and `test/cover/` directories.
T049/T050 assertions completed in the third privileged run before its separate
final cleanup failure. This is not a case or group pass.
The six-case root run passed both T051 wrong-listener cases, but failed in the
path-loss relay batch. The remote fixture now applies the fast SCTP parameters
on both endpoints; rerun the privileged group to verify the remaining fix.
On 2026-11-12, T049 was tightened to check for peer-down and
realm-unreachable alarms immediately after each single-path-loss relay batch,
not only after the full recovery sequence. `rebar3 fmt --check` passed;
`rebar3 eunit --module=opendsc_sctp_params_tests` passed **4/4**, and
`rebar3 ct --suite=test/transport/opendsc_sctp_SUITE --group=sctp` passed
**31/31** on pinned OTP 29.1.2. The opt-in netns group contains six cases and
was safely skipped because this run is non-root; it does not provide fresh
privileged evidence for T049-T051.
The wrong-listener negatives now use the same configured peer identity and
local/remote addresses for both attempts, isolating the listener/VRF mismatch.
The fixture applies SCTP socket parameters with `inet:setopts/2` and excludes
`unordered`, which is not an `inet` socket option; the rebuilt SCTP group then
passed **31/31**.

A separate fresh-base `rebar3 eunit --cover` run in
`_build/f8-acceptance-20261112` completed **841 tests with 16 failures**. The
failures were in governance/tooling checks: the locked CycloneDX executable
was absent, the resolved plugin inventory contained 11 entries instead of
the four locked entries, and the identifier-confusion test lacked its
Dialyzer PLT. A separate Dialyzer attempt in that base failed because the
configured OTP installation lacks `erl_bif_types.beam`. This is not a passing
T053 acceptance run; no SCTP EUnit failure was reported.
T053 remains open for a passing full ordered acceptance run. T054 remains the
separate independent F7 lab gate; neither native fixtures nor historical root
results replace that interoperability evidence.

### Revised privileged run and follow-up

The owner ran the six-case command in `_build/f8-root-convergence`:
**4 passed, 2 failed, 0 skipped**. The connect-time unreachable path remained
kernel `unconfirmed`, so the test incorrectly waited for `inactive`.
The TCP wrong-listener rejection returned 3010 correctly but its diagnostic
protocol field was null.

The test now explicitly expects `unconfirmed` only at connection time;
subsequent forced losses still require `inactive`, and recovery requires
`active`. The shared two-second deadlines are unchanged. TCP endpoint
registration now publishes its actual protocol, with an existing admission
regression extended to reproduce the missing field before the fix.
Follow-up validation passed **73 registry/transport/event EUnit tests**,
**36 non-privileged transport CT cases**, formatting, xref and Dialyzer.
The revised privileged group still needs a passing rerun. The full-suite
counts and 77.15% coverage above precede these fixes and do not constitute
fresh post-fix acceptance evidence.

The owner's next privileged run passed **5/6**: both wrong-listener cases
passed with complete protocol/device/address context, completing T051.
The path test passed its connect-time, secondary loss/recovery and primary
loss event/alarm checks, then received a 3002 `answer_timeout` during
primary-path-loss application traffic. The synthetic remote peer still used
its default 3000 ms initial RTO and 30-second heartbeat, beyond the route's
one-second answer deadline.

The remote fixture can now receive explicit kernel options. This path test
applies the existing fast set to both endpoints; other fixture callers retain
their defaults. A native relay regression reads back all seven applied
parameter values from the accepted remote association. It passed, and the
complete non-privileged transport suite again passed **36/36** with formatting.
No response assertion, relay timeout, or event/alarm deadline was relaxed.
That run did not yet verify the complete revised privileged path test.

The third privileged run delivered all **60 successful correlated responses**
and passed all six kernel-state event/alarm deadlines, stable-association and
no-outage/reconnect assertions. It nevertheless finished **3 passed, 3 failed**:
the final total-outage assertion queried routing ownership before the registry's
deferred eviction completed; the SCTP negative hit the outer five-second RPC
timeout, and the TCP negative reported connection refusal.

The fixture now waits for the actual routing-owner state within the existing
eight-second loss deadline instead of treating Diameter watchdog state as
registry cleanup evidence. The negative cases inspect actual kernel listening
sockets and their device bindings before and after admitting the valid peer,
and their RPC timeout exceeds the fixture worker's ten-second startup limit.
A non-root two-listener TCP regression verifies 3010 rejection on the other
listener while retaining the valid connection. It passed, and all **36**
non-privileged transport cases and formatting passed after these changes.
The next supplied run again passed **3/6**. Its kernel socket checks proved that
only the valid listener existed for each protocol: the forbidden listener was
unassigned, and the service intentionally starts only assigned endpoints.
The fixture now assigns a separate placeholder peer to that endpoint, following
the passing non-root two-listener regression. Both connection attempts still
send the original valid peer's identical identity and addresses; the wrong
endpoint must reject it without displacing the valid owner.

The path case failed its primary-loss alarm deadline. The log also records
association loss 886 ms after the kernel reported the primary inactive, so this
was not just a delayed alarm. The test-only fast set no longer reduces path and
association retransmission budgets to one and two: it retains the existing
defaults of five each on both endpoints while keeping its fast heartbeat/RTO
values. Production defaults, relay deadlines, the shared two-second alarm/event
deadline and total-outage deadline are unchanged. This adjustment still needs
privileged validation; no passing path case or six-case group is claimed.
T053 remains open for that rerun and full ordered acceptance; T054 remains the
independent F7 interoperability gate.

At that point, T049-T051 were reopened pending privileged validation.
After these latest changes, pinned OTP 29.1.2 validation passed **36/36**
non-privileged transport cases and **9/9** documentation cases, formatting,
strict ExDoc, catalogue and README checks, and `git diff --check`.

The owner's subsequent run of the same six-case command passed **6/6** on
pinned OTP 29.1.2, with no skipped cases. This verifies all 60 correlated
application responses, association preservation during single-path loss,
shared two-second kernel-to-event/alarm deadlines, final owner/alarm cleanup,
and TCP/SCTP forbidden-listener rejection without displacing the valid owner.
T049-T051 are now complete. The supplied result is retained at
`_build/f8-convergence/evidence/opendsc-f8-root-six-case-passing.log`.
T053 remains incomplete because the repository-wide acceptance failures,
77.15% coverage and dependency inventory/audit blockers recorded above have
not been resolved by these fixture fixes. T054 still requires the independent
F7 lab. The passing privileged group does not replace either gate.

### T053 acceptance retry, 2026-11-12

In the fresh `_build/f8-acceptance-final-20261112` base, pinned OTP validation,
formatting, compilation and xref passed before the changes described below.
The documented direct invocation of `scripts/check_otp.escript` initially
returned permission denied because that file is not executable; invoking it
through `escript` passed without changing the file's permissions.

Default Dialyzer failed because the shared base PLT retained paths to the
removed `29.1.2-sctp-tls` installation. Retrying with the supported
`--base-plt-location` option under the isolated build base passed. The actual
current runtime contains `erl_bif_types.beam`; this is stale PLT state, not a
missing module in the pinned installation. The acceptance instructions now
use the interpreter invocation and an isolated base PLT.

The fresh build reproduced the extra development-plugin inventory. The
pinned `enough` dependency declares `rebar3_lint`, `erlfmt`, `rebar3_hex` and
`covertool` in its own `plugins` configuration. Their resolution introduced
the unapproved lint/publishing/coverage closure into the downstream build.
`rebar.config` now has a scoped override disabling that dependency's
development plugins; project tools and runtime dependency pins are unchanged.

Verification of this override in another clean build was denied by the
command permission gate. The subsequent read-only configuration/pin
validation and diff/whitespace checks were also denied. The override therefore
remains unverified, and no
passing corrected inventory, fresh EUnit/CT/coverage or audit is claimed.
T053 remains blocked; its historical full-suite failures still require
resolution. Logs from the completed retry are under
`_build/f8-acceptance-final-20261112/evidence/`.

### T053 bounded failure reproduction, 2026-11-12

Subsequent independent targeted tests in the existing `_build/f8-validation`
base passed on pinned OTP 29.1.2:

- `opendsc_systemd_SUITE`: **2/2**, including both historically failing cases.
- `opendsc_config_SUITE` case `late_start_result`: **1/1**.
- `opendsc_compat_SUITE` cases `restart_ipv4,restart_ipv6`: **2/2**.
- EUnit module `opendsc_alarm_marker_tests`: **24/24**, with no cancellation.

These runs successfully compiled the current configuration, but do not verify
the clean resolved package inventory. No production change was made to
silence the historical failures. Their failure to reproduce in isolation
leaves suite-order and timing effects unresolved; targeted passes do not
replace full-suite evidence.

A full `rebar3 eunit --cover` diagnostic in the existing validation base was
also denied by the command permission gate and was not retried. The earlier
clean-build and read-only configuration/pin/diff denials remain in force.
T053 is still incomplete: fresh full EUnit/CT, combined coverage >=80%, and a
passing dependency inventory/audit remain outstanding. The passing marker
log is retained at
`_build/f8-convergence/evidence/opendsc-f8-t053-alarm-marker-targeted.log`.

### T053 clean ordered acceptance, 2026-11-12

Interactive execution allowed the required acceptance commands to proceed.
No permission policies were changed or disabled. This run supersedes the
earlier permission-blocked retry and historical suite/coverage failures above.
The shared worktree was preserved at HEAD
`e2ea88d0d26bcf41ea6c29dcab3d39303ea51817`; these results describe the dirty
worktree, not a committed revision.

All commands used pinned OTP 29.1.2 and rebar3 3.28.0 with
`REBAR_BASE_DIR=_build/f8-acceptance-clean-20261112`. The clean resolved plugin
inventory contains exactly `erlfmt`, `jsone`, `rebar3_ex_doc` and `rebar3_sbom`,
verifying the scoped `enough` development-plugin override without changing
pins. OTP validation, formatting, compilation, xref and isolated-PLT Dialyzer
passed before the covered suites.

The initial governance prerequisite run reported 17 tests with 10 failures
because the clean base lacked the locked validator asset. The previously
verified validator was installed from
`_build/f8-convergence/tools/cyclonedx-linux-x64`. The standard
`dependencies.escript tools` command verified its locked integrity and
embedded attribution and wrote a schema-valid 19-component tool-asset
inventory. This is not a complete release or tool-build provenance claim.
Both governance prerequisite modules then passed: **17 tests, 0 failures**.

The coverage marker was started before full EUnit and Common Test, which ran
serially in the same clean base. The remaining gates ran in documented order;
after the dependency failures, independent documentation gates were still
executed diagnostically, without treating the overall sequence as successful.

| Gate | Exit | Result |
|------|------|--------|
| `escript scripts/check_coverage.escript begin` | 0 | Fresh coverage marker |
| `rebar3 eunit --cover` | 0 | **841 tests, 0 failures**, no cancellations |
| `rebar3 ct --cover` | 0 | **246 passed, 0 failed, 1 legacy Windows-only F5 compatibility skip** |
| `escript scripts/check_coverage.escript check` | 0 | **80.36%**, 7381/9185 handwritten executable lines; both fresh exports verified |
| `rebar3 cover --min_coverage=80` | 0 | Combined threshold passed |
| `escript scripts/dependencies.escript check` | 2 | Complete release/tool inventory not implemented |
| `escript scripts/dependencies.escript audit --output "$REBAR_BASE_DIR/evidence/dependency-audit.json"` | 2 | Same incomplete-inventory error; no clean advisory audit claimed |
| `escript scripts/gen_catalogues.escript --check` | 0 | Generated catalogues current |
| `escript scripts/check_readme.escript --check` | 0 | README consistency passed |
| `rebar3 ex_doc --ex_doc scripts/ex_doc_strict.escript` | 0 | Strict documentation passed |

Package, bundled ExDoc and validator recipe/bundle reconciliation now pass.
Both dependency commands still fail closed on incomplete native/shipping
attribution, build-toolchain/source provenance and full inventory integration
and proof. No fixture-only resolved inventory was substituted, no pin or
completeness guard was relaxed, and no clean audit or release-ready SBOM is
claimed.

The revised privileged SCTP group remains **6/6**, as established in the
owner's recorded run above; this acceptance retry changed no SCTP behavior
and did not rerun the root-only group. T053 remains unchecked solely because
the dependency inventory/audit gates are not green. T054 remains a separate
pending independent F7 lab gate.

Logs and the audit error report are retained under
`_build/f8-acceptance-clean-20261112/evidence/`, including
`governance-prerequisites-restored.log`, `validator-tools.cdx.json`,
`plugin-inventory-green.log`, `dialyzer.log`, `eunit-full.log`, `ct-full.log`,
`coverage-fresh.log`, `coverage-threshold.log`, `dependencies-check.log`,
`dependencies-audit.log`, `dependency-audit.json`, `catalogues.log`,
`readme.log` and `exdoc.log`.

### Phase 12 implementation attempt, 2026-11-13

The requirements checklist remained fully checked (16/16). Implementation
started at T056 with focused runtime-provenance and startup-fallback test
drafts. The required targeted command,
`rebar3 eunit --module=opendsc_sctp_params_tests`, using the pinned runtime
and `_build/f8-acceptance-clean-20261112`, was denied by the command permission
gate before execution. No test result or command exit status is claimed.

The denied effect was not retried or bypassed. Only the test drafts introduced
in this attempt were removed, restoring their prior contents; existing shared
worktree changes were preserved and no production implementation was changed.
T056-T062 remain unchecked. This new validation denial blocks the current
implementation attempt; the earlier passing acceptance evidence above remains
historical evidence, not completion of Phase 12. No implementation extension
hooks were registered.

### Phase 12 authorized resumption, 2026-11-13

The owner subsequently confirmed that validation permission had been enabled.
The newly authorized T056 red run reproduced two missing-runtime-guard
failures. Runtime provenance is now checked before the SCTP availability probe
and directly before transport startup: the OTP major and native patch metadata
must identify exact OTP 29.1.2, otherwise the existing structured integration
event reports `sctp_requires_otp_29_1_2`. Unknown, malformed and differently
pinned runtime metadata fail closed. TCP-only plans remain unaffected and F10
can still select a valid TCP last-known-good source. No toolchain pin changed.

T056 is complete. Pinned validation passed **158 EUnit tests** across
`opendsc_sctp_params_tests,opendsc_config_tests` and **36 real TCP/SCTP Common
Tests**. A subsequent malformed-metadata focused run passed **6/6**.
The complete EUnit output is retained at
`_build/f8-acceptance-clean-20261112/evidence/t056-green.log`.

T057's red run reproduced two missing path-eligibility failures. The current
code checks serialized admission, peer/transport liveness, generation and
observed-address state before applying a path observation. Ignored observations
preserve transition history and clear retained alarms for invalid or closed
owners, using an allowlisted, deduplicated debug event,
`diameter.sctp.path_ignored`; an initially unavailable path can still
produce its first down event after the peer becomes live. Post-termination
observations cannot produce normal path-up/down events or new alarm raises.
The transport/registry EUnit modules now pass **67 tests, 0 failures**, including
existing alarm-store recovery and failed-clear retries. Red/green logs are
retained as `evidence/t057-red.log` and `evidence/t057-green.log` under the same
build base. The project formatting check also passes.

The next required actions, `escript scripts/gen_catalogues.escript` and
`rebar3 ct --suite test/transport/opendsc_sctp_SUITE`, were denied for lack of
interactive approval. A request for explicit authorization could not be
answered because the owner was unavailable. Neither denied action was retried
or bypassed. The generated catalogue has therefore not yet been updated for
the new debug event, and no passing real-SCTP validation is claimed for T057.
T057 remains unchecked and implementation halted before T058-T062.

The earlier 841-test/246-test/80.36% full-acceptance evidence predates these
runtime/path changes; it is not current Phase 12 acceptance. T060 still needs
fresh combined validation and complete dependency inventory/audit evidence,
and T054/T061 still need the independent F7 lab. No implementation extension
hooks were registered.

### T057 validation resumed, 2026-11-13

After the owner confirmed changed authorization, prerequisites passed through
Bash (the prerequisite script lacks its executable bit). Catalogue regeneration
completed and real TCP/SCTP Common Test passed **36/36**. The documentation
suite initially failed because T056/T057's new public/test APIs were missing
from the example inventory; after adding those entries it passed **9/9**.
Xref and the generated catalogue check passed. T057 is now complete.
Evidence is retained in the same clean build base as `evidence/t057-ct.log`,
`evidence/t057-docs.log` and `evidence/t057-docs-green.log`.

The current user is non-root and `sudo -n true` requires a password. The
privileged six-case group has not been rerun against the Phase 12 path gate;
T060 must obtain that fresh evidence before final local acceptance. Historical
coverage and privileged results remain historical, not current acceptance.

### T058 monitoring recovery, 2026-11-13

Path monitors now start before initialization succeeds and retry initialization
and per-address reads on the existing one-second interval. Initialization/query
failures emit payload-free `diameter.integration.error` diagnostics once per
failure episode (`sctp_monitor_initialization_failed` / `sctp_path_query_failed`).
Successful reads reset query diagnostic suppression. Failed or malformed reads
preserve prior path/alarm state; owner death still performs alarm cleanup.
Unexpected programming exceptions are no longer hidden by a catch-all.

Four focused regressions cover repeated initialization failure followed by
recovery, owner death during failed initialization, query failure/recovery and
malformed kernel-state results. Transport/registry EUnit passed **71/71**;
after strengthening the repeated-initialization assertion, the transport module
passed **7/7**. Real TCP/SCTP plus documentation CT passed **45/45**.
Formatting, xref and isolated-PLT Dialyzer passed. T058 is complete.
Logs are retained as `evidence/t058-red.log`, `evidence/t058-green.log`,
`evidence/t058-retry-green.log`, `evidence/t058-ct.log` and
`evidence/t058-dialyzer.log` in the same build base. These focused checks are
not a fresh combined-coverage or privileged-acceptance run.

### T059 transport scenario parity, 2026-11-13

The shared routing fixture now runs the same nine F3/F6 cases over TCP and
SCTP, preserving the original protocol, negative-target, AVP, log-privacy and
telemetry assertions. TCP may coalesce PDUs; the SCTP fixture submits each PDU
as one native message and filters kernel notifications against an absolute
receive deadline. The full routing suite passed **25/25**, including the
existing TCP/F10/F11 cases and the nine SCTP cases.

| Scenario | TCP evidence | Real SCTP evidence | Assertion parity |
|---|---|---|---|
| F1 CER/CEA, identity/address admission and duplicate preservation | `opendsc_peer_SUITE:production_capabilities`, `admission_matrix`, `concurrent_duplicates`; compatibility inbound/outbound/lifecycle | `inbound_cer`, `outbound_cer`, `lifecycle_admission`, `concurrent_duplicate_admission`, `rejected_outbound_identity`, `rejected_local_address`, remote-address negatives | Accepted peers complete 2001 CER/CEA; identity/address mismatches are rejected; duplicate attempts produce reason-bearing rejections while one admitted peer and routing owner remain, and the winner still answers DWR. |
| F1 capabilities deadlines and endpoint-safe logs | Peer `capabilities_timeout`, `outbound_capx_timeout`; compatibility `failed_exchange`, `inbound_timeout` | `capabilities_deadlines`, inbound/outbound, IPv4/IPv6 | Both directions close within the bounded deadline, emit context-safe timeout events, and leave zero live connections and routing owners. |
| F1 watchdog suspect, recovery, failure and reopen | Peer `healthy_watchdog`, `watchdog_failure`, `outbound_watchdog_failure`; compatibility silent-watchdog cases | `watchdog_suspect_recovery`, `watchdog_failure_reopen`, IPv4/IPv6 | DWA preserves a healthy peer; missed watchdogs produce bounded suspect/down transitions, alarms clear on recovery, and reopen retains bounded Tw plus three-DWA recovery. |
| F1 remote DPR/DPA, causes 0/1/2 and reconnect | Peer `outbound_dpr_retries`, `remote_disconnect`; compatibility incoming-disconnect cases | `inbound_dpr_disconnect`, `outbound_dpr_reconnect`, IPv4/IPv6 | DPA/result and cause are checked; inbound disconnect does not schedule reconnect, outbound reconnect uses bounded Tc, and the existing association remains distinct from reconnect attempts. |
| F1 concurrent cause-2 shutdown | Peer `concurrent_stop`; compatibility `concurrency_ipv4/6`, `disconnect_ipv4/6` | `concurrent_sctp_stop` | Each live peer receives cause-2 DPR and shutdown respects the shared DPA deadline without serially extending it. |
| F2 input/property validation | Shared schema/fuzz boundary, independent of sockets | `opendsc_fuzz_SUITE:sctp_peer_fields`; SCTP schema/runtime/parameter EUnit cases | Invalid transport, address, listener and parameter shapes are rejected with bounded reasons; generated inputs do not bypass validation. |
| F3/F6 opaque forwarding, typed AVP selection, mandatory-error negatives, concurrency and all failover policies | Original routing cases | Shared routing `sctp` group: `forwarding`, `s6a_forwarding`, `failures`, `concurrent`, `watchdog_suspect`, `avp_selection`, `timeout_failover`, `result_code_failover`, `connection_failover` | Original identifiers and AVPs are preserved; selected targets and result codes match policy; forbidden targets receive no request; retries stay bounded. |
| F4 safe routing logs and telemetry | Original routing privacy assertions | The same assertions in the shared SCTP routing cases | Event counts, bounded fields and privacy checks are identical; payload and private marker values are absent. |
| F5 peer/realm outage, stable recovery and history | Existing alarm/registry boundary tests and TCP routing cases | `watchdog_failure_reopen` and parameter/alarm-store cases | Peer/realm conditions raise and clear on the expected transitions; durable history retains both raised and cleared records. |
| Mixed transport and live routing replacement | TCP routing/configuration cases | `mixed_tcp_to_sctp_relay`, `mixed_sctp_to_tcp_relay`, `sctp_hot_apply_routes` | Both relay directions select the configured opposite-transport peer, preserve request correlation, and use the replacement route after apply. |
| Dual-path continuity and wrong VRF/listener rejection | Privileged TCP fixture cases | Revised six-case netns group; historical owner pass only, fresh Phase 12 rerun still required | Path loss preserves the association and request answers over the surviving path; wrong listener/device cannot admit or displace the valid peer. |

The F3/F6 shared cases retain their legacy component fixture boundary; they
are not F10 managed-document acceptance. Production F10 validation still
rejects the complete invalid document; superseded F8 skip-invalid-entry rules
are not restored. Native OTP Diameter still owns handshake, watchdog, timers,
correlation and disconnect behavior. Protocol assertions retain the existing
Tw/Tc/capabilities bounds. The alarm fixture uses 100 ms clear debounce and
restores its previous environment; production defaults are unchanged.

The initial protocol run exposed missing endpoint context on CEA timeout before
any Diameter message arrived. A transport-monitored early observer now records
actual association endpoints independently of traffic; outbound one-to-many
sockets use their association-specific endpoint query. Registration rejects
closed owners and refreshes a live socket without repeating association-up.
The one-time observer retries every 20 ms until ready/transport death; path
state still polls once per second.

Transport/registry EUnit passed **72/72**. Complete non-privileged transport
validation passed **48/48**: five TCP, 36 IPv4 SCTP and seven IPv6 SCTP cases.
The first combined run passed all 73 transport/routing cases but failed the
documentation reader inventory; a subsequent run passed all 48 transport
cases but exposed a documentation-table header mismatch. Reader metadata and
the table were corrected rather than weakening the documentation gate.
Evidence includes `evidence/t059-unit.log`, `evidence/t059-routing-sctp.log`,
`evidence/t059-combined-ct.log`, `evidence/t059-final-sctp-docs.log` and
`evidence/t059-docs-green.log` in the existing pinned build base.

The final expanded EUnit selection (transport, parameters, registry and schema)
passed **101/101**. Preserved TCP protocol checks passed **5/5** and the
complete TCP compatibility suite passed **22/22**. The SCTP peer-field
property case passed its **1,000 trials**. Documentation passed **9/9**
after the reader/header fixes and again after the evidence/threat-model edits.
Formatting, compile, xref, isolated-PLT Dialyzer, catalogue/README checks and
strict ExDoc passed; `doc/index.html` exists. Additional logs are
`evidence/t059-final-unit.log`, `evidence/t059-tcp-protocol.log`,
`evidence/t059-compat.log`, `evidence/t059-fuzz.log`,
`evidence/t059-dialyzer.log`, `evidence/t062-docs.log` and
`evidence/t062-exdoc.log`. T059 and T062 are complete. These focused results
do not constitute T053/T060's fresh full-suite combined acceptance.
No implementation extension hooks are registered. No code fences moved in
the indexed guides, so their example line-number inventory is unchanged.

### Phase 12 remaining acceptance gates

The current normal pinned dependency check exited **2** after package,
bundled-ExDoc and validator reconciliation: native/shipping attribution,
build-toolchain/source provenance and complete release/tool inventory proof
remain unimplemented in F2. `evidence/t060-inventory-check.log` records the
fail-closed result. Fixture inventory acceptance is not release evidence,
and no clean audit or release-ready SBOM is claimed.

The current UID is **1000** and passwordless sudo is unavailable. Fresh
privileged netns execution remains owner-operated; the earlier six-case pass
is not acceptance of Phase 12. T053/T060 still require fresh ordered full
acceptance and combined coverage; external F7 lab runs are optional and do
not gate F8. Local tests establish only the behaviors they exercise; runtime
patch metadata does not establish cryptographic runtime/source provenance,
and synthetic results do not establish independent interoperability.

### T053/T060 acceptance retry, 2026-11-13

The requirements checklist remained **16/16**. A fresh ordered run used
`_build/f8-t060-20261113-0644` with OTP 29.1.2 and the current dirty worktree
at base revision `e2ea88d0d26bcf41ea6c29dcab3d39303ea51817`. OTP, formatting,
compile, xref and isolated-PLT Dialyzer passed. EUnit stopped the sequence at
**851 tests, 16 failures**; CT and combined coverage were not run for this
attempt. The complete output is `evidence/ordered-acceptance.log`.

Fourteen failures were caused by the absent CycloneDX validator in the fresh
base. Its source-built binary was copied from the earlier build base only after
checking its SHA-256 against the unchanged tooling lock, and the copy was
checked again. The event-registry contract also lacked the T057
`diameter.sctp.path_ignored` event; its expected list was corrected. A focused
recheck of the event, tooling, tool-inventory and dependency tests passed
**35/35** (`evidence/tooling-events-recheck.log`).

The remaining native-closure test correctly rejects host drift: installed
`libc6` is `2.39-0ubuntu8.12`, while the existing native lock specifies
`2.39-0ubuntu8.9`; the loader digest also differs. The lock was not silently
updated and no host packages were changed. The combined event/native recheck
reported **12 tests, 1 failure**, the native closure
(`evidence/events-native-recheck.log`). A new full ordered run and fresh
coverage are required after resolving this drift.

With the validator restored, the actual dependency `check` and `audit` both
exited **2** at the unchanged complete-inventory guard; their outputs and the
error report are in `evidence/dependencies-check.log`,
`evidence/dependencies-audit.log`, and `dependency-audit.json` under this
base. Missing native/shipping attribution, build-tool/source provenance and
full inventory integration remain open; the audit is not clean. T053/T060
remain unchecked.

### Phase 12 privileged netns rerun, 2026-11-13

The owner ran the opt-in netns group as root on OTP 29.1.2 in
`_build/f8-root-phase12-20261113`. The initial attempt from `/root` did not
locate the suite. A second attempt in the repository skipped all six cases
because the root systemd user bus was unavailable. After starting
`user@0.service` and setting `XDG_RUNTIME_DIR` and
`DBUS_SESSION_BUS_ADDRESS`, another attempt stopped at the CT build hook
because the supplied PATH omitted pinned Elixir/Mix. With the pinned Elixir
directory added, the owner reran the group: **6 passed, 0 failed, 0 skipped**.

The actual Common Test suite log in
`_build/f8-root-phase12-20261113/test/logs/ct_run.nonode@nohost.2026-11-13_07.11.28/`
confirms those counts and successful group cleanup. This is current Phase 12
privileged evidence, not a substitute for the still-blocked ordered full
acceptance, fresh combined coverage, or complete dependency inventory/audit.
The root systemd user manager was started for the test and may remain running.

### Fresh full-suite diagnostic run, 2026-11-13

The pinned OTP 29.1.2/rebar3 3.28.0 sequence was repeated in the new
`_build/f8-acceptance-20261113-0714` base, with the lock-verified validator
installed before the run. The tested worktree was dirty at base revision
`e2ea88d0d26bcf41ea6c29dcab3d39303ea51817`; its tracked diff SHA-256 was
`bc6ed2cf5881856a433397d1c038c3020bcd5204ea43802faa3231b550e617d7` before
this evidence update. This fingerprint does not include untracked files.

OTP verification, formatting, compile, xref and isolated-PLT Dialyzer passed.
EUnit ran **851 tests with one failure**: the native-closure test correctly
rejected the host loader digest drift described above. To collect independent
diagnostic results despite that failure, CT and the remaining commands were
run in order in the same base. CT passed **267 tests** with one legacy
Windows-only F5 compatibility skip; Windows is not a target platform. The
freshness check passed and measured **80.48%** combined handwritten
core coverage (7505/9325 executable lines), above the 80% threshold. This
coverage is not a successful acceptance run because EUnit failed.

Dependency check and audit each exited **2** at the complete-inventory guard;
catalogue and README checks and strict ExDoc passed. Per-command logs and
exit statuses are retained in `evidence/` under the new base, with the audit
error report at `dependency-audit.json`. The separate Phase 12 privileged
netns group passed **6/6** as recorded above. T053/T060 remain unchecked until
the native lock is safely reconciled, the complete F2 inventory/audit gate is
resolved, and the ordered acceptance sequence passes in full.

### T060 native-package investigation, 2026-11-13

The installed `libc6` package is Ubuntu `2.39-0ubuntu8.12` on amd64,
associated by dpkg with source `glibc` at the same version; `dpkg --verify
libc6` returned zero. The configured APT metadata lists this version as the
installed candidate and supplies package SHA-256
`d821b41fc59cb4978ecd53bc83e5c964ac15d305c8d2ac4c8a35aebe55010fb9`.
An `apt download` of that exact package matched the metadata digest and
reported the expected package, version, architecture and source name. It was
not installed. Source-package records were unavailable through `apt-cache
showsrc` because no `deb-src` entries are configured.

The command to compare package-member library bytes against the installed
loader, libc and libm was denied by the command permission gate before it
ran. No comparison or original build/source provenance is claimed. The
existing native lock remains unchanged; archive metadata alone does not
reconcile the entire runtime/build native closure or the complete F2 graph.
T053/T060 remain blocked, and the independent F7 gate remains separate.

### T060 authorized package-byte comparison, 2026-11-13

After the owner confirmed that interactive approval was enabled, the exact
package was downloaded again and rechecked against the APT metadata digest.
Its `ld-linux-x86-64.so.2`, `libc.so.6` and `libm.so.6` member bytes matched
the corresponding installed files, respectively:

| File | SHA-256 |
|---|---|
| `ld-linux-x86-64.so.2` | `5fc0940888e9d2e1a00e66d6b1a559c36364ee867683652e1074fa576952cc3f` |
| `libc.so.6` | `755a371e86cc9f564ab54f66140747700fb0a103f698f659f2060f707897e09a` |
| `libm.so.6` | `5dcc4d25466e29ca390ed6fabb371c69b65dff6fa4e91c34561057a020d6994a` |

`dpkg --verify libc6` again returned zero. These observations identify the
installed bytes with the current binary package, not the original OTP build
environment, authenticated source/build provenance, or every required native
and tool component. The reviewed native lock still specifies `2.39-0ubuntu8.9`;
it was not edited from these three samples. Safe closure requires authoritative
regeneration and validation of the whole affected native/source/tool graph,
an accepted source revision and truthful complete audit outcomes. T053/T060
remain open.

### F8 focused revalidation, 2026-11-15

On the shared dirty worktree at base revision `5259b6b`, with OTP 29.1.2 and
rebar3 3.28.0, `scripts/check_otp.escript`, `rebar3 fmt --check`,
`rebar3 compile`, `rebar3 xref`, `scripts/gen_catalogues.escript --check` and
`scripts/check_readme.escript --check` passed. The focused
`rebar3 eunit --module=opendsc_sctp_params_tests,opendsc_sctp_transport_tests`
passed 13 tests; `rebar3 ct --suite=test/transport/opendsc_sctp_SUITE` passed
50 tests. These runs used the existing build directory and are not the fresh
combined coverage or full ordered acceptance required by T053/T060.

The default-profile dependency check with the release directory and pinned OTP
source archive exited 2 because the project source worktree is not clean. F2
has since recorded complete default/test inventory checks on a synthetic clean
revision, but its latest all-group audit reported active findings; this is not
a clean F8 audit. Noninteractive sudo was unavailable, so the privileged
netns group was not rerun. Free disk space was approximately 909 MiB; no fresh
full build was attempted. T053/T060 remain open, as do the separate T054/T061
commercial interoperability gates.

### T053/T060 fresh acceptance retry, 2026-11-15

On the shared dirty worktree at base revision
`5259b6bbd0a0cbdddab93a505048dc97b32e18b1`, the tracked diff SHA-256 before
this evidence update was
`24ee386d3b0e69633fef8c17583b72ed27105b7e0a69b3e8264316e68e5dcc4e`.
It does not include untracked files or the later fixture fix. OTP 29.1.2 and rebar3 3.28.0 were used
with `REBAR_BASE_DIR=_build/f8-t053-20261115-r2`. The fresh ordered OTP,
format, compile, xref and isolated Dialyzer checks passed, followed by coverage
marker creation, `rebar3 eunit --cover` (**901 passed, 0 failed**) and
`rebar3 ct --cover` (**320 passed, 0 failed, 1 skipped**: the
Windows-only `opendsc_peer_SUITE:windows_f5_disabled` platform gate).
The fresh coverage check passed at **80.81% (7950/9838)** handwritten-core
executable lines, and `rebar3 cover --min_coverage=80` passed. The release
assembled successfully with generated-dictionary source warnings.

The default-profile complete dependency check exited 2 because the project
source worktree must be clean; the subsequent complete test inventory and
audits were not run as accepted ordered evidence. Diagnostic catalogue and
README checks passed, but strict ExDoc exited 1 on its unresolved
`docs/increments/F9.md#acceptance-and-readiness` reference warning. The
privileged group was subsequently run by the owner as root in the separate
`_build/f8-root-20261115-r2` base. It exited 1: **5 passed, 1 failed, 0
skipped**, with successful group cleanup. `netns_path_down_up` received an
error answer instead of a successful relay answer in its first batch, while
one SCTP path was down. The log shows path-inactive followed by association
and peer down, then Diameter 3002 delivery-failed/peer-unavailable responses.
The failure reproduced on a second root run. An isolated non-root fixture
regression then exposed an `undef` crash in `opendsc_routing:header/1`: the
remote test node did not have the application beam directory on its path.
The fixture now adds the application and generated S6a dictionary paths; the
new isolated relay regression and the full 50-case non-root SCTP suite passed,
as did `rebar3 fmt --check`. After that fix, the owner reran the privileged
group with **6 passed, 0 failed, 0 skipped** and successful cleanup. A
preceding attempt skipped all six cases because the opt-in environment
variable was absent and is not passing evidence. The first failure log is under
`_build/f8-root-20261115-r2/test/logs/ct_run.nonode@nohost.2026-11-15_16.08.32/`.
The successful run is under
`_build/f8-root-20261115-r2/test/logs/ct_run.nonode@nohost.2026-11-15_16.25.54/`.
The root test hook also wrote the shared generated `_build/cli/opendsc-backup`;
the owner restored its non-root ownership.
Free disk was approximately 2.77 GiB after the non-root checks; their isolated
build occupied approximately 238 MiB.

After the fixture fix, the ordered sequence was restarted in the fresh
`_build/f8-t053-20261115-r3` base. OTP, formatting, compile, xref and isolated
Dialyzer passed; fresh EUnit passed **901/901**, and CT passed **320** with
one Windows-only platform skip. Fresh combined handwritten-core coverage
passed at **80.82% (7951/9838)**, the 80% threshold passed, and the release
assembled with generated-dictionary source warnings. The default complete
dependency check again exited 2 on the dirty-source precondition; the test
inventory and audits were not run as accepted ordered evidence. Diagnostic
catalogue and README checks passed, while strict ExDoc again exited 1 on the
F9 reference warning. The tracked diff SHA-256 before this evidence update was
`4d46e996d5c0a2b1ded3d66a8206bfcf2181271a1c6f5419e2d654917c498822`;
it excludes untracked files. Free space was about 2.46 GiB and the r3 build
occupied about 238 MiB. T053/T060 remain open; the independent commercial
T054/T061 gates remain pending.

### Phase 15 T078 inbound association observation race

The accepted SCTP transport now records association establishment when its
transport process owns the peeled-off association, before publishing endpoint
data. If that association closes in the interval, the registry emits one
anonymous up/down pair and leaves unknown endpoint fields null. A deterministic
registry regression verifies this lifecycle, and a gated real loopback SCTP
case closes before CER and before endpoint publication without fabricated
addresses or peer attribution.

On OTP 29.1.2, `rebar3 eunit --module=opendsc_registry_tests` passed **81/81**,
the real immediate-close regression passed **1/1**, and the full default SCTP
group passed **39/39**. Formatting, xref and generated-catalogue checks passed.
This focused evidence does not close T081's ordered acceptance, fresh combined
coverage, dependency audit or privileged rerun.

### Phase 15 T069/T076/T083 SCTP admission diagnostics

The registry now compares every observed SCTP remote address with the
configured address set for the candidate inbound peer. Rejections with a
matching Diameter identity and an address-set mismatch use the distinct
`sctp_remote_address_mismatch` reason; identity mismatches retain their
existing reason. The allowlisted `offending_remote_addresses` event field
contains every configured-set violation and is absent when there are none.
Real loopback SCTP cases assert both a known-plus-foreign set and two wholly
foreign addresses; existing identity-mismatch assertions continue to cover the
separate diagnostic.

On OTP 29.1.2, `rebar3 eunit --module=opendsc_registry_tests` and
`rebar3 ct --suite=test/transport/opendsc_sctp_SUITE` passed. Formatting,
xref and generated-catalogue checks also passed. This focused evidence does
not close T081's ordered acceptance, fresh combined coverage, dependency
audit or privileged rerun.

On 2026-11-19, a fresh default-profile dependency check against
`_build/default/rel/opendsc` exited **1** before inventory validation: the
build library directory contained an unexpected `src/opendsc.app.src` package
directory in addition to the four expected packages. No dependency audit was
run or claimed; T066/T072/T080 remain open, and no fixture inventory was
substituted.

The 2026-11-19 isolated acceptance rerun used
`REBAR_BASE_DIR=_build/f8-local-acceptance-20261119`. OTP pin, formatting,
compile, xref and Dialyzer passed after correcting the endpoint observer's
handling of `missing_sctp_accept_owner`; the focused registry/transport EUnit
selection passed. Full EUnit ran **1,107 tests with 20 failures** in governance
tooling tests because the pinned `cyclonedx-linux-x64` validator was absent from
the isolated base. The pinned restoration script was denied permission before
execution. The ordered command chain stopped there: Common Test and the
coverage check/threshold were not run, so no combined coverage result is
claimed. Independent post-failure checks on the current working tree passed:
the documentation governance suite (**9/9**), the SCTP suite (**53/53**),
strict ExDoc, generated-catalogue check and README consistency check. These
results do not replace the skipped ordered stages, combined coverage,
dependency audit or privileged netns run. Retry the ordered acceptance in a
fresh isolated base after the validator can be restored.
