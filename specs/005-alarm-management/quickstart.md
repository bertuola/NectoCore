# F5 verification guide

Status: Linux application wiring is present behind fail-closed history and
sampler preflight; Windows starts without F5. Implementation evidence is
partial, and feature acceptance remains open. T025 remains unchecked: wiring
presence does not waive its persistence, privacy, restart, fault and platform
acceptance gate.

**Platform scope update (2026-11-12):** Linux-only deployment support
supersedes earlier Windows acceptance requirements in this guide. Windows
records below describe historical checks and unchanged compatibility
behavior, not a remaining release blocker. T025's Linux persistence/privacy,
persistent-service/reboot, slow-storage and fault gates remain open. See the
[platform policy](../../docs/deployment.md#supported-platform-policy).

The validation records below predate the source-directory reorganization;
their test results remain historical, while source paths in this guide refer
to the current layout.

Use the pinned `.tool-versions` runtime and serialize expensive commands.
First run focused EUnit for alarm, configuration, event and registry tests and
the affected peer/routing Common Test cases. Then run compilation, formatting,
xref and Dialyzer. After a fresh coverage baseline, run full EUnit with
coverage followed by full Common Test with coverage and `rebar3 cover
--min_coverage=80`. Run catalogue staleness and documentation builds.

Record command lines, exit status, exact test counts, combined coverage and
platform here when executed. Verify separately that native os_mon clear without
a valid lower-threshold reading does not clear an environmental alarm.
Windows tests do not establish Linux support. F1 T051, F2, hosted and release
gates remain independent and open.

## Isolated peer and compatibility triage (2026-11-09)

The duplicate peer capability-timeout event was F5-introduced: the service-wide
`closed` callback classified one timeout for every owner sharing the transport
reference, while each owner monitor's `DOWN` callback also classified its own
timeout. Timeout classification now uses the owner-specific `DOWN` path only;
capability rejection handling remains on `closed`. The registry EUnit selection
passed **31/31**, including a regression test for one timeout event, and the
isolated `opendsc_peer_SUITE:capabilities_timeout` case passed **1/1**. The same
peer CT case passed on committed baseline `e49cd4dd6842ad6be21c13fac07028bb9fb4198d`
before the fix.

The outbound timeout discrepancy was caused by Linux startup ordering. The
supervisor started the Diameter service before the F5 alarm supervisor, so an
outbound connection's capability timer could start while the alarm supervisor
was still completing startup; the test's elapsed-time clock starts only after
`opendsc:start/0` returns. Temporary timing instrumentation measured five
pre-fix intervals of 737, 747, 747, 868 and 889 ms against the unchanged 900 ms
minimum. On the committed baseline, the same test measured 1002 ms. Linux
startup now starts the alarm supervisor before the Diameter service, after the
registry. With the original assertion intact, the isolated
`opendsc_peer_SUITE:outbound_capx_timeout` case passed **4/4** runs.

The compatibility IPv4 refusal also reproduced on committed baseline. Its
cause was a test-side listener readiness race: `inbound/3` released its
temporary free-port reservation, called `diameter:add_transport/2`, and
immediately connected before the asynchronous listener was confirmed ready.
Adding the existing registry `prepare_listener/0` / `await_listener/0`
handshake made the unchanged baseline case pass **1/1**; the same test-only
handshake is now in the F5 checkout and its isolated IPv4 case passed **1/1**.
This was a baseline test race, not an F5 runtime regression.

No task-owned sampler process or service unit remained after these isolated
runs; the WSL Erlang port mapper daemon (`epmd`) remained running. No persistent
sampler unit was installed or enabled. Full Common Test was not rerun after the
timeout-attribution and startup-order fixes.
The documentation suite passed **9/9**, and both event and alarm catalogue
freshness checks passed. Repository-wide `rebar3 fmt --check` still exits 1 on
formatting warnings across multiple files, including two test files touched in
this investigation; formatting acceptance is therefore not claimed.

## Latest full Linux validation (2026-11-09)

The last full pinned-WSL EUnit run, before the final history recovery-order
change, completed **435 tests with one failure**. The failure is the existing
locked SHA-256 mismatch for
`/usr/lib/x86_64-linux-gnu/libpcre2-8.so.0.11.2`; the native-library lock was
not changed. Full EUnit has not been rerun on the final tree; the focused
supervisor EUnit selection passed 8/8 after that change.

After the recovery-order and platform-skip fixes, the latest full Common Test
run completed **98 passed, 22 failed, and 1 skipped**. Its retry list contains
only `opendsc_peer_SUITE` and `opendsc_compat_SUITE` cases: peer
capability/watchdog/shutdown/admission timing and compatibility socket/restart
cases. Both fuzz admission cases now pass in the full run; the earlier
order-dependent `hardlink_path` startup failures are fixed by recovering
approved interrupted history links before ordinary path validation. The
Windows-only `windows_f5_disabled` case is now skipped during Linux setup,
before any sampler fixture is provisioned; it remains a Windows acceptance
case.

The focused `opendsc_alarm_sup_tests` selection passed **8/8**, including a
deterministic interrupted-create-link recovery test; the full fuzz CT suite
passed **5/5**. Formatter checks passed for the changed supervisor, peer suite
and supervisor tests. The final CT teardown left no task-owned sampler units,
processes or generated fixture directories. No persistent sampler unit was
installed or enabled. The focused documentation suite, including
`public_api_docs`, had previously passed 9/9; this does not close the
full-suite or coverage gate.

T020 remains open: full EUnit and Common Test did not pass, and fresh combined
coverage has not been run. T021 remains open for its complete documentation,
catalogue and Spec Kit convergence evidence. T025 remains open for persistence,
privacy, restart/fault, persistent-service and reboot acceptance. F1 T051, F2,
hosted and release gates remain independent and open.

## Earlier Linux validation attempt (2026-11-08)

On 2026-11-08, the locked CycloneDX validator was built from the pinned SDK
archive on WSL ext4 and installed in the ignored `_build/tools` directory.
The verified binary SHA-256 is
`d6787a10464b32c2c6a7d02ce0242b3505c8af6ba05cd91457b6640d9a1b7274`.
The locked rebar dependencies were restored, and the WSL executable path was
set to the pinned OTP and rebar3 tools.

The full EUnit run completed with **435 tests and 10 failures**. Five failures
were in F5 disk-service startup/recovery and native disk reconstruction; these
did not reproduce in focused runs: `opendsc_alarm_disk_service_tests` passed
10/10, and the combined service/discovery selection passed 15/15. The other five were in identifier/release/tooling tests, not F5 alarm
behavior: the identifier Dialyzer probe resolved a Windows OTP path,
release-root inventory accepted an invalid fixture, the native closure digest
for `libpcre2-8.so.0.11.2` differs from its existing lock, release
configuration modes exited unsuccessfully, and the tooling bundle-metadata
diagnostic differed. Their root causes are not all established. This does not
satisfy the full EUnit gate; do not treat the focused passes as a substitute.

After normalizing CRLF before extracting the workflow's shell loop, the
isolated `upload_failure_contract_test` passed 1/1. The dependency audit EUnit
module passed 2/2 after restoring locked packages. These checks do not resolve
the remaining full-suite failures. Common Test and fresh combined coverage
were not run after the EUnit gate failed, per the serialized acceptance order.
No persistent sampler unit was installed or enabled; a post-run user-systemd
check found no loaded `opendsc-disk*` units or unit files.

T020 remains open because the full-suite gate failed and Common Test/coverage
were not rerun. T021 remains open for its sequenced documentation/catalogue
checks and final evidence. T025 remains open for Linux persistence/privacy,
restart/fault, persistent-service and reboot acceptance. F1 T051, F2, hosted
and release gates remain independent and open.

### Follow-up failure triage

The later focused F5 run passed **295/295 EUnit tests**; the sampler-service
and discovery selection passed **15/15**. Catalogue checks and
`opendsc_docs_SUITE` also passed **9/9**, including `public_api_docs`. These
focused results do not replace T020's full-suite gate.

On pinned WSL OTP 29.1.2, `opendsc_release_inventory_tests` ran with temporary
fixtures on the Linux filesystem and passed 4/5 tests. Release-root inventory
and release configuration modes passed there. The latter fixture was updated
to include the newly required sampler helpers and to assert the script's
current success message; its isolated test passes. The remaining
`native_closure` failure is the existing locked digest mismatch for the host's
`libpcre2-8.so.0.11.2`; the lock was not changed. The previous release-root
mode failure does not reproduce on ext4, where POSIX mode changes are
available.

The identifier probe still fails when run from the shared checkout because
`_build/default/rebar3_29.1.2_plt` refers to
`c:/Program Files/Erlang OTP/lib/dialyzer-6.0.4/ebin/erl_bif_types.beam`,
which is unavailable to WSL. The isolated tooling bundle-metadata test passes
on the Linux filesystem with the cached validator present; the earlier
full-run diagnostic mismatch was not reproduced in that isolated case. The
full EUnit suite has not been rerun after this triage, so its status remains
the recorded **435 tests, 10 failures**.

T020 remains open: the full-suite gate has not passed and Common Test/combined
coverage have not been rerun. T021 remains sequenced behind T020, and T025
remains open for Linux persistence/privacy, restart/fault, persistent-service
and reboot acceptance.

## Partial local evidence

After the Windows platform clarification, the isolated marker suite passed
24 tests on Windows and 24 on pinned WSL OTP, with diagnostic logging enabled.

At this validation point, the approved marker contract and exclusive F5
namespace had an isolated prototype but was not wired. Startup reconciliation
now clears a recognized unowned marker before new raises, including when the
store dies after setting the marker and before committing ownership. The
focused memory, disk, marker,
adapter, handler, supervisor and API suite passed 58 tests on Windows and 59
tests on WSL with OTP 29.1.2. The changed source and
test modules were freshly compiled on WSL, while some project BEAM files came
from the Windows test build. The marker selection has 24 passing tests on
Windows, including marker creation and clear crash windows, both handler
losses, and event-manager replacement during set and clear. At that validation
point, the remaining environmental and integration gates prevented application
wiring.

The passing cases include deterministic set/clear-window collisions, idle foreign
set/clear diagnostics, distinct-identity preservation, concurrent OpenDSC
calls, and event-manager restarts. In the clear-window violation, OTP can
delete the violating producer's entry, while F5 retains its active condition,
emits a diagnostic and quarantines the identity. This is the explicitly
approved boundary, not a guarantee of atomic ownership against arbitrary
BEAM processes. This test selection predates application wiring and does not
cover every failure window, source-state reconciliation of live sources or
environmental recovery. The default-handler check runs every 1,000 ms while
responsive; it diagnoses loss of unrelated state and restores only F5 markers.
The polling
timer has a single reference-tagged schedule; tests exercise an actual tick
and confirm stale and unsolicited messages cannot create additional schedules.
It cannot observe removal and external reinstallation entirely between checks.

An isolated Linux memory sampler checks OTP 29.1.2 and os_mon 2.12 before
requesting the bundled helper's basic sample; Windows explicitly returns
unsupported. On pinned WSL, nine focused tests passed, including a real
failed child process, a partial response and timeout, child-process cleanup,
and a subsequent successful native-helper sample.

The isolated native-event classifier has five passing tests on both Windows
and pinned WSL OTP, including memory and two disk set/clear notifications
forwarded through a SASL mirror. It classifies native clear as a request for
fresh evidence, not an alarm clear. The state owner now schedules monitored
fresh-sample retries and diagnoses failures. Eight focused tests pass on
Windows and pinned WSL: failed and retained measurements cannot clear an
alarm, retries eventually clear on valid evidence, a newer observed set
invalidates an older sample, disk mounts recover independently, a timed-out
sample worker is killed and retried, a queued native set precedes the sample
barrier, a missing mirror cannot authorize a clear, and handler reinstallation
resamples an active condition. Samples from a stale event manager are also
ignored. The barrier serializes the sample through the
event manager rather than relying on ordering between different senders.
An owner-restart test also verifies reconstruction of a native memory alarm
still present in the event manager after an orphaned F5 marker is removed.
Reconstruction of conditions absent from the event manager after its restart
and broader environmental acceptance remain open.
An active environmental alarm also rejects an unmeasured public API clear
with `{error, measurement_required}`; this fail-closed guard is not a
replacement for the remaining supervised recovery validation.
Forwarded mirror observations now carry the event-manager PID; stale
observations from a prior manager are ignored by the state owner.

Persistent history and filtered time-range queries were subsequently added to
the approved scope and are now wired into Linux application startup behind a
fail-closed preflight. The required path is external to the release, disk
retention defaults to 100,000 separately from the 1,000-entry memory window,
and durable records omit operator identity and acknowledgement state. Pinned
WSL OTP can open and sync a
directory using `file:open/2` with `[read, raw, directory]`; the equivalent
Windows probe returned `{error, eacces}`. The user selected Linux-only
durable/private persistence, including WSL, with explicit unsupported-platform
reporting on Windows. Windows remains a supported secondary application
platform. A focused Windows Common Test starts the current application, checks
that no F5 processes or handlers are installed and os_mon settings are
unchanged, and verifies the explicit disabled diagnostic. The Linux startup
preflight and overall feature acceptance remain separate gates.
Forty-six isolated history-helper tests pass on Windows and 51 on pinned
WSL OTP:
they cover bounded SHA-256 framing and streaming scans, a 1,000-record scan
with a three-record memory window, corruption/truncation and sequence checks,
allowlisted JSON and privacy projection, historical node names, exact filters
and half-open time ranges. They also exercise copying the newest records to a
separate temporary file, including intervening gaps and a sequence checkpoint
when no transitions are retained. They also cover generated malformed inputs,
the explicit Windows platform rejection, Linux path rejection for a
hardlink into the release, bounded and coalesced gap metadata, and gap expiry
in the compaction copy. Isolated Linux path tests check private parent and file
modes, unprotected ancestors and mountinfo parsing. In a disposable WSL mount
namespace, real bind aliases of a release subdirectory and release file were
both rejected. Isolated Linux replacement tests exercise file and directory
sync ordering, target-change detection and injected failures, including
preserving a backup after an uncertain post-rename sync. This work assumes the
operator-enforced exclusive-directory and fixed-mount boundary; it is not
proof against a same-UID or privileged actor violating that boundary.
The replacement helper and bounded page helper are exercised by the history
worker. Separate Linux tests cover interrupted backup
recovery and killed installation workers. A later focused selection of 25
tests on pinned WSL OTP covers scanning, file append, gap retention and
uncertain-write reconciliation, including a killed serialized worker; the
corresponding Windows selection passed eight tests, including explicit
unsupported-platform behavior. The independent disk capacity is now
bootstrap-validated. An isolated configuration validator rejects missing,
relative, release-internal and insecure history paths and reports unsupported
platforms explicitly; at that validation point it was not yet invoked by
application bootstrap.
The history worker and retry state are connected to the alarm owner in an
isolated, explicitly configured test path. Application bootstrap and
supervision wiring, and node/system restart acceptance, remained incomplete
at that validation point.
Nine focused worker tests on pinned WSL OTP also cover an owner killed while
its writer is blocked: a separate monitor terminates that writer, then the
existing history can be reopened and the interrupted write reconciled. The
owner-level `history_writer_busy` retry and safe diagnostic are now covered by
the latest history-owner run recorded below. These tests do not guarantee
interruption of an indefinitely blocked kernel operation.
Four focused tests on both Windows and pinned WSL OTP also exercise an
isolated bounded waiting queue, oldest-first eviction and missing-count
reporting. Additional focused tests cover checked 64-bit sequence assignment
and a retry state machine that retains one uncertain operation, reconciles it
before later gaps or transitions, and returns evicted records for explicit
logging. The state machine was exercised with a killed Linux writer and a
persisted gap (20 combined tests on pinned WSL, 12 on Windows), including an
uncertain gap write. Eight additional pinned-WSL owner tests exercise bounded
outage recovery and gap reporting, restart loading, the public query,
sync-before-log ordering, a timed-out write, corrupt-file preservation and
shutdown logging. A streaming fixture of 100,000 retained records verifies
that the default disk capacity loads and can be filtered without assuming
that the scan finishes in one second. Partial owner persistence configuration
is rejected, but required-path validation was not yet integrated into
application bootstrap at that validation point. Environmental and platform
gates remain open.
The first one-million-record fixture repeatedly exceeded the original
60-second I/O deadline. With a capacity-scaled deadline of 60 to 300 seconds,
the same startup and filtered-query test passed on pinned WSL in 110 seconds;
this is not evidence for slow-storage acceptance.
The current 12-test isolated persistent-owner selection, including both
capacity fixtures, separate-VM restart and startup-sync failure, subsequently
passed on pinned WSL.
An additional injected startup-sync failure test confirms that history remains
unavailable until reopening and synchronization succeed, with existing bytes
preserved. The file-level selection also passed 15 tests, including a failed
reopen sync after an uncertain append.
An additional isolated Linux supervisor test verifies that manager restart
retains a live acknowledgement and that state-owner restart reloads the durable
history without restoring the active condition or operator metadata. Registry
source reconstruction and application wiring are not covered by that test.
Two separate pinned-WSL Erlang VM invocations also wrote and reloaded the
same history file, preserving binary historical node identity and omitting
operator and acknowledgement state. This is a node-process restart check,
not a server or system restart.
On pinned WSL OTP 29.1.2, a focused memory test confirms that the public
watermark getter returns 80 for both 0.805 and 0.809, while the internal
state retains the distinct values. The supported runtime setter can change
the value from 0.805 to 0.809 and back, so comparing state only before and
after a sample would not detect that change. The isolated memory discovery
path instead runs a fresh helper sample inside a pinned-version `memsup`
system-state callback, which returns the original state unchanged and
serializes the sample against watermark setters. A single in-flight guard
prevents retries from accumulating system requests if the monitor is stuck;
timed-out callers receive an error, and an expired queued request does not
sample. The guard remains until the monitor responds or exits.
Memory clear sampling uses the same serialization and refuses to clear when
the current effective raise watermark is not strictly above the configured
clear threshold, including after a runtime watermark change.
Focused tests cover fractional boundaries, concurrent setters, caller and
monitor death, retries, stale samples, manager restart and overlapping clear
measurements. A pinned WSL test also reconstructs a memory alarm after
removing its native SASL entry while `memsup` continues to deduplicate it.
This is not full environmental acceptance: fresh discovery of absent disk
conditions and the application integration gates remain open.
The pinned Linux `disksup:get_disk_info/0` executes a fresh `df` inside the
monitor without a bounded command timeout. A separate WSL probe showed that
closing an Erlang port did not terminate its `/bin/sleep` child; therefore
port close alone is not evidence that a timed-out external disk sampler has
been cleaned up. A bounded disk-discovery and cleanup protocol still needs
implementation and fault testing; memory recovery does not close that gate.
The user approved GNU coreutils `timeout` as a Linux runtime dependency. A
focused WSL experiment with `--foreground` and a kill-after deadline reaped
a directly owned TERM-resistant child; an isolated single-flight command
prototype also retained its retry gate after its caller was killed until the
timeout process exited. This does not yet verify the released command,
integration, node-restart races, or uninterruptible kernel waits.
The combined pinned-WSL environmental selection subsequently passed 56 tests
in one fresh VM after test-started `os_mon` instances were stopped by their
fixtures. A separate fault probe killed the Erlang single-flight guard while
its supervised `/bin/sleep` was running: the original `timeout` remained alive,
and a retry started a second `timeout` before the first exited. Both commands
were allowed to finish. Thus the current guard does not satisfy the required
no-overlap guarantee after guard death; a VM restart has the same missing
cross-process gate. This result blocked disk-sampler acceptance and subsequent
F5 wiring at that validation point.
The user approved investigation of util-linux `flock`. Pinned-WSL probes
demonstrated lock inheritance by the timeout process and a direct child, lock
retention after Erlang VM termination, and eventual release after the command
exited. A trace of the installed GNU df also showed that it did not close the
inherited descriptor during that run. These experiments do not establish a
production-safe stable lock-file lifecycle or close the integration gate.
The subsequent prototype prepares a permanent private lock file, uses
`flock -F -n` around GNU timeout and df, and fails closed if the lock context
is missing. Tests cover a killed guard, an abruptly exited Erlang VM, a killed
timeout supervisor followed by a killed guard, retries while the surviving
child holds the lock, and missing or unsupported flock. The user requires the
history directory and lock inode to remain stable across restarts; moving or
replacing them requires checking that all old samplers have exited. These
results do not prove packaging, executable and filesystem assumptions,
uninterruptible-wait termination, or complete F5 integration.
The collector's limit was subsequently found not to bound its mailbox: an
8 MiB producer queued 8 MiB when the collector was suspended. An experimental
shell/GNU head wrapper bounded the queued producer output to 1,048,577 bytes,
but it is not independently supervised. Killing both timeout and the Erlang
guard left its child running, with flock correctly blocking retries until it
exited. The user approved requiring a systemd user manager with cgroup v2.
Pinned-WSL probes show control-group cleanup on deadline, client death and
service-main death; at this validation point, production submission and
failure handling were not yet integrated.
The isolated sampler now submits the bounded wrapper to a transient systemd
user service with a stable unit name derived from the permanent lock path.
Focused WSL regressions cover killed service main, caller and Erlang guard,
and node exit, including a blocked retry and eventual process disappearance.
Manager unavailability fails without running the sample; an isolated
supervisor preflight runs before any F5 children start. The combined WSL
environmental selection passed 70 tests before the supervisor-preflight
addition. Release packaging, all extreme submission/manager failures and
full F5 acceptance remained open at that validation point.
The supervised-owner crash regression now passes: killing the state owner
after a transition frame is written but before synchronization and logging
produces a replayed `alarm.raised` event with the retained record's ID after
restart. The approved recovery policy allows duplicates; a history file and
journald cannot be atomically committed together.
New transitions now receive 128-bit IDs before logging, carry them in
versioned durable records and expose them in structured logs. Legacy records
remain readable and have deterministic IDs derived from their incarnation
and sequence; mixed-version compaction preserves both forms. Focused codec,
privacy, compaction and legacy-ID tests passed on Windows. The pinned WSL
sync-order regression passed with matching durable and logged IDs.
The targeted public API documentation check also passed after these changes.
A one-frame-at-a-time snapshot reader now bounds replay memory, excludes
appended frames, derives legacy IDs and detects truncated or malformed input.
Its Linux test also verifies that an open snapshot survives atomic file
replacement. The recovery worker now streams that snapshot separately from the
live state owner, retrying failed output and yielding to history I/O.

The pinned OTP 29 `logger_std_h` can discard messages in burst or overload
mode while `logger:notice/1` returns `ok`. A controlled probe configured a
one-message burst limit: both calls returned `ok`, but only the first appeared
after `logger_std_h:filesync/1`. Therefore calling the existing Logger API
alone cannot prove or diagnose per-event at-least-once delivery. The user
selected investigation of synchronous acknowledged output. Replay now applies
the F4 normalizer, safety filter and formatter and synchronously writes to the
same standard-output device, with explicit failure reporting and retry. A
separate pinned-Linux Erlang VM test verified the formatted output on that
device. This does not acknowledge journald receipt or persistence. A focused
39-test Linux replay, worker and owner-recovery selection passed, including
snapshot closure on retention compaction, as did scheduling and output-failure
tests. The 100,000-record query
passed concurrently with bounded replay after replay was made to yield during
history I/O; the 1,000,000-record query and bounded replay check also passed
in 170 seconds. These are isolated pinned-WSL checks, not slow-storage or
server-restart acceptance. Broader replay and application gates remain open.
Two further separate-VM crash tests passed: one killed the node after the
frame write and before sync, and another killed it after the original log.
Both recovered the same persisted ID, and the latter verified the original
and replayed event IDs match. These process crashes are not a system reboot.
The installed F4 safety filter had rejected normalized events because their
schema always contains `session_id_hash`; it now permits only the validated
lowercase SHA-256 field in a normalized envelope while still rejecting raw
Session-Id fields. Focused F4 privacy and event-filter tests cover this case.
The production alarm supervisor now rejects missing or invalid persistent
settings before installing F5 children; volatile marker fixtures use a
test-only entry point. This does not wire the supervisor into the application
or validate the release-root value supplied by a future bootstrap caller.
The Windows `windows_f5_disabled` application-startup Common Test also
passed after this supervisor guard was added.
The targeted configuration-documentation and reader checks pass. The
targeted `public_api_docs` check and its negative controls pass with F5
exports, callbacks and test-only helpers documented as unreleased. The public
history-query API is available in the isolated integration path; overall F5
API acceptance remains open until the application and restart gates pass.
The packaged relx launcher exports the physical release directory as `ROOTDIR`,
and its bundled VM with the release's `start_clean` boot reports that directory
as `code:root_dir()`. Development-mode root derivation and application use of
this value remain unverified; this probe does not establish a startup gate.
In a WSL development invocation, `code:root_dir()` instead identified the
separately installed OTP runtime and `code:lib_dir(opendsc)` returned a
relative build path. Treating the former as the project release root would
therefore leave the application tree unprotected.
The isolated production supervisor now independently derives the OTP root
and, for development mode, the project root containing the application build.
It validates history against both using the existing mountinfo and symlink
checks, rejects unverified paths, and no longer trusts the caller-supplied
release root for subsequent history operations. A separate-VM WSL test
confirmed that a private history directory inside a development project is
rejected before the supervisor or lock file is created. Packaged release and
application-bootstrap acceptance remain separate.
On pinned WSL OTP 29.1.2, a freshly compiled selection of roots, isolated
supervisor, managed disk command and lock, disk snapshot and discovery,
environmental recovery, and memory tests passed 71 tests together. On Windows,
`rebar3 eunit --module=opendsc_alarm_roots_tests,opendsc_alarm_sup_tests`
passed 8 tests; Linux-only tests are not included in that count.
The bundled release VM was also run with freshly production-compiled current
alarm and configuration modules injected on its code path. It derived the
bundled release as its protected root and rejected a private history directory
inside that release despite an unrelated caller-supplied root, before creating
history, the sampler lock, or any F5 process. This is a gate probe against an
existing release, not evidence that a newly built release or application
bootstrap has passed acceptance.
The focused managed disk-command selection passed 19 tests on pinned WSL.
New cases cover an unresponsive TERM-resistant submission client and a killed
client timeout supervisor while the service is running: retries remain blocked
until the owned processes disappear, then succeed. These cases do not prove
every delayed or failed D-Bus submission, nor termination in uninterruptible
kernel waits.
An additional deterministic WSL regression fails: a simulated unresponsive
submission client remains alive after its timeout supervisor is killed before
any service is created. The Erlang guard remains busy instead of permitting
overlapping work, but neither it nor the transient service bounds that orphan's
lifetime. The test explicitly kills its own recorded client PID during cleanup.
The preceding 19-test command result predates this failing regression; the
latest command selection has 19 passes and one failure. F5 remained unwired at
that validation point; the later persistent-service integration and application
wiring are recorded below.
The user subsequently approved an operator-provisioned persistent user service.
An isolated prototype now uses bounded binary requests and Linux Unix-socket
peer credentials, checks the credential ABI against the current process, and
verifies that the server PID is in the expected systemd user-service cgroup.
Four pinned-WSL service tests passed, including a real `df` sample, a
TERM-resistant sample timeout, and killing the service main process while a
sample is running; the latter two verify the owned test process exits and a
later probe succeeds. Windows IPC logic passed 10 applicable tests; production
compilation and `public_api_docs` also passed.
The isolated production sampling and supervisor preflight paths now call the
persistent service rather than submit transient services. On pinned WSL,
tests exercised a fresh sample and snapshot, absent-service rejection before
F5 children start, TERM-resistant sample cleanup, service-main death and
repeated retries after both caller and client-VM death. These tests are not
packaged-release or full application acceptance.

The first cleanup-property regression exposed that cgroup identity alone
accepted `KillMode=process`. The sampler now checks the current unit's
`KillMode`, `Restart` and `TimeoutStopUSec` through the systemd user manager
before every request, failing closed unless they are exactly
`control-group`, `on-failure` and `250ms`. The deterministic unsafe-unit
regression now passes and verifies that no sample command starts. The
systemd-backed service and protocol selection passed 14 tests on pinned WSL.
A deterministic backlog test holds the first sample open, lets a second
caller's 200 ms deadline expire while its request waits in the socket backlog,
then verifies the stale request does not launch a second command. Requests
with future wall-clock issue times are also rejected; a backward clock
adjustment therefore fails closed for queued requests.
A separate 20-test WSL environmental-retry, supervisor and disk-snapshot
selection passed, including retention and retry on service unavailability.

This runtime check does not provide or install a persistent service unit.
The relx release now packages both helper scripts with executable mode 0755.
A built Linux release was smoke-tested under pinned WSL OTP 29.1.2: the
bundled `start_clean` launcher validated an external private history directory,
the authenticated probe and `df` sample succeeded under a real systemd user
unit, and its properties matched the required values. The installer was also
smoke-tested with a mock `systemctl`: it generated the lock-path-derived unit
with mode 0600 and was idempotent for an identical unit. No real user unit was
installed or enabled during this check.

The transient-unit application startup path is now verified below. The
deterministic queued-request expiry test also passes, but the actual persistent
user-unit lifecycle, reboot behavior, broader lifecycle validation and
end-to-end alarm-source integration remain open. F5 Linux startup is wired
behind its required history and sampler preflight.
The isolated history, installation, replay, query and state-owner selection
passed 128 tests on pinned WSL when run from a private Linux filesystem
directory. A prior attempt from the Windows-mounted checkout failed path
validation because its Linux ancestor modes are world-writable. The affected
Linux-only fixtures now create exclusive, randomly named private directories
under `/tmp`; the same 128 tests passed when launched from the checkout.
This is not persistence acceptance for the Windows-mounted checkout. The five
affected test modules passed their four applicable Windows tests. System
reboot, slow storage and packaged application integration remain separate
gates.
The isolated path, supervisor and environmental selection subsequently passed
13 tests on pinned WSL OTP; the supervisor, environmental, marker and adapter
selection passed 37 tests on Windows.
After the environmental ordering changes, the combined isolated owner and
environmental suites passed 15 tests on pinned WSL OTP. The environmental,
handler, adapter and marker selection passed 41 tests on Windows; the targeted
configuration and public-API documentation checks passed four cases, and
`rebar3 xref` passed. These checks did not unblock application wiring at that
validation point; subsequent wiring evidence is recorded below.
T028's bounded generated malformed-header, frame, JSON, query and cursor tests
passed on Windows and pinned WSL, including oversized, truncated and
integrity-corrupt cases.

A Linux release initially omitted `releases/29/OTP_VERSION`, causing its
bundled sampler to fail closed. The Linux release hook now verifies the build
runtime's exact pin and the bundled emulator and memory-helper bytes, then
records the version in `config/otp-version`. Two focused WSL release-mode and
provenance tests passed; the bundled sampler produced a valid sample and
rejected missing and mismatched metadata. Two native-filesystem builds
produced the same 16-file release-root digest, and the F2 root inventory
implementation accepted the updated lock and rejected a bad digest. A separate
five-test WSL release-inventory run had four passes and one failure because
`/usr/lib/x86_64-linux-gnu/libpcre2-8.so.0.11.2` differs from its existing
F2 native-library digest lock. The same targeted test fails for the same
library in a separate clean export of HEAD, so the mismatch is not caused by
the F5 working-tree changes. The native-closure lock was not changed. This
does not establish a complete F2 inventory, release acceptance, or F5
acceptance and does not invalidate the separate F5 provenance check.
The isolated packaged `memsup` executable was temporarily made non-executable:
sampling returned `{error, helper_failed}`; after its original mode was
restored, a new bundled-runtime sample succeeded. No installed WSL runtime
or system files were modified.

On Windows with OTP 29.1.2 and rebar3 3.28.0,
`rebar3 eunit --module=opendsc_alarm_sup_tests,opendsc_alarm_adapter_tests,opendsc_alarm_handler_tests,opendsc_alarm_tests,opendsc_alarm_defs_tests,opendsc_alarm_conditions_tests,opendsc_alarm_disk_tests,opendsc_config_tests,opendsc_events_tests`
passed with 46 tests and no failures. This includes isolated OTP
characterization of repeated default-handler sets leaving an older entry after
one clear, and a default-handler swap discarding the transferred active state.
`rebar3 xref` passed, and both
`escript scripts/gen_catalogues.escript --check` and the
same command with `--alarms` passed after regeneration. The separate
alarm-definitions and catalogue test run passed ten tests, and the registry
and routing regression run passed 29 tests. This exercises the unfinished
foundation only; at that earlier validation point, the application did not
start the alarm manager or observe F5 conditions. Subsequent startup-wiring
evidence is recorded below; this historical test selection is not feature
acceptance.

The independent timing and disk-decision modules have nine focused tests
passing on both Windows and WSL OTP 29.1.2. A separate WSL probe checked a
fresh `disksup:get_disk_info/0` result and evaluated one valid mount against
the 70% threshold. These components are not integrated into the alarm manager;
the probe does not establish F5 environmental acceptance or memory equivalence.

Linux validation is still pending. WSL Ubuntu 24.04 has an existing kerl
installation which, when activated in one shell, reports OTP 29.1.2,
ERTS 17.1.1, SASL 4.4 and os_mon 2.12. The earlier unactivated PATH check
incorrectly suggested Erlang was absent; no WSL installation or configuration
was changed. The handler test module was also compiled in WSL and run using
the Windows-built project BEAM files: all five handler tests passed, including
both OTP default-handler characterizations above. Compiling the alarm, logger and adapter test modules with `erlc`
into an isolated session scratch directory and running
`eunit:test([opendsc_alarm_adapter_tests,opendsc_alarm_handler_tests,opendsc_alarm_sup_tests],[verbose])`
passed seven tests. A small os_mon probe is recorded in [research.md](research.md);
neither check is feature acceptance. The minimal independent validation setup is Linux with OTP
29.1.2, os_mon 2.12 and functioning
`memsup` and `disksup`, the pinned rebar3, and the repository's existing
dependencies. In particular, prove that the fresh memory measurement used for
clearing represents the same usage as the basic alarm measurement; see
[research.md](research.md). Linux, hosted and release gates remain open.

## Application supervision wiring

The Linux application supervisor now includes the production alarm supervisor
after the registry and Diameter service. Bootstrap preserves the configured
`alarm_history_path` for that child. Before creating any F5 child, the alarm
supervisor derives and validates protected roots, validates the persistent
history path and private sampler lock, and probes the independently
supervised service. Missing or unsafe history/service configuration fails
startup; there is no volatile or transient-service fallback. Windows retains
normal application startup with the F5 child omitted and the existing
`alarm.disabled` diagnostic.

On Windows with OTP 29.1.2, the focused configuration and supervisor EUnit
selection passed 23 tests, and `opendsc_peer_SUITE:windows_f5_disabled`
passed. The latter verifies Windows application startup without F5 processes,
handlers or environmental policy. On pinned WSL OTP 29.1.2, the alarm
supervisor and application supervisor selection passed seven tests.

The pinned Linux release assembled successfully and completed a full
application startup against a transient user unit configured with
`Restart=on-failure`, `TimeoutStopSec=250ms` and `KillMode=control-group`.
The runtime reported the alarm supervisor, store and manager processes alive;
the application and transient service then stopped cleanly. This validates
the packaged startup gate and running service lifecycle, but is not
persistent-unit or reboot acceptance. No persistent user unit was installed
or enabled. Actual Linux alarm-source integration, system reboot acceptance,
slow-storage acceptance and the full feature suite remain open.

The latest pinned-WSL OTP 29.1.2 run compiled the registry changes and passed
six focused tests for capabilities timeout context, unattributed rejection
diagnostics, configured-peer rejection alarm and recovery, peer/realm
recovery after service stop and owner termination, and duplicate quiet-time
reset. The expanded alarm-supervisor and condition-model selections passed
seven and six tests respectively. A full registry-module run reached 16 tests
with no assertion failures, then cancelled three when
`send_failure_and_timeout_test` timed out in `application:ensure_all_started(sasl)`;
this is not a clean full-module result. A separate direct EUnit invocation ran
the other 29 registry test functions, excluding only that test, and all 29
passed. The selection was rerun after extending the terminal-lifecycle
regression to invoke the real `opendsc_diameter_cb:peer_down/3` callback with
OTP's `{Owner, Caps}` peer shape; all 29 tests passed again. It verifies that
the callback preserves its state and the registry observes peer and realm
recovery. The changed registry and supervision modules pass `rebar3 xref` and
their targeted formatter checks; this does not establish full F5 acceptance.
A post-change `opendsc_docs_SUITE` run passed all nine tests, including
`public_api_docs`.
A full pinned-WSL `opendsc_routing_SUITE` run passed all seven tests. Linux
testcases provision a unique private history directory and a test-owned
transient sampler unit, then stop that exact unit and remove its temporary
files. `realm_unreachable` verifies active peer and realm alarms on the HSS
outage and their clearing after reconnection. This is not persistent-unit or
reboot acceptance. The same routing case also passed on native Windows, where
F5 remains disabled.
A repository-wide formatter check still reports these seven unrelated files:
`test/opendsc_sup_tests.erl`, `test/opendsc_routing_tests.erl`,
`test/opendsc_s6a_peer.erl`, `test/opendsc_log_test_helpers.erl`,
`test/opendsc_fuzz_SUITE.erl`, `test/opendsc_compat_SUITE.erl` and
`src/logging/opendsc_json_formatter.erl`.

The pinned-WSL environmental retry, memory/disk discovery, disk snapshot and
sampler-service selection passed 42 tests in one VM; the documentation suite
passed all nine tests, including `public_api_docs`, and `rebar3 xref` passed.
The native disk reconstruction regression uses a 1% disksup raise watermark
and a 0% F5 clear threshold, selecting a mount with at least 1% usage. The
previous 0% raise watermark was incompatible with the configured 70% clear
threshold: fresh sampling correctly rejected clearing because the clear
threshold was not below the effective raise watermark. This was a test-fixture
contract error, not evidence that missing or stale measurements can clear an
alarm. The regression verifies the authenticated sampler returns the selected
mount and that F5 reconstructs its alarm from the fresh sample after the native
SASL marker is cleared. These focused results do not close persistent-unit,
reboot, slow-storage, or full feature acceptance.

The combined alarm API, event and logging selection passed 26 tests after
isolating each test's captured asynchronous log messages by expected event
name; unrelated pending logger messages had previously caused cross-module
failures when these suites ran in one EUnit VM. The focused supervisor,
adapter and SASL handler selection passed 17 tests. These runs validate
in-memory occurrence behavior, event/privacy definitions and handler
lifecycle; persistent-history acceptance remains tracked separately.

The persistent-history owner EUnit module passed all 18 tests on pinned WSL
OTP 29.1.2 after adding an allowlisted `history_writer_busy` startup detail and
verifying that the owner retains and retries queued transitions until the
previous writer exits. The supervisor restart and owner-death history tests
use the test-only supervisor entry because they exercise state-owner recovery,
not sampler-service preflight; production preflight remains covered separately.
Separate-VM history and replay probes now inherit the test VM's application and
dependency code paths. The changed modules passed `rebar3 as test compile` and
their targeted formatter checks. Persistent-service/reboot, slow-storage and
full F5 acceptance remain open.

On Windows with OTP 29.1.2 and rebar3 3.28.0, the focused EUnit selection
passed 52 tests; `rebar3 eunit --module=opendsc_catalogue_tests` passed 9
tests; and `rebar3 ct --suite=opendsc_docs_SUITE` passed 9 tests, including
`public_api_docs`. The final `rebar3 compile`, `rebar3 as test compile`,
`rebar3 xref` and `rebar3 dialyzer` sequence exited successfully. Targeted
format checks pass for changed F5 Erlang files. Repository-wide
`rebar3 fmt --check` still exits 1 on seven unchanged files:
`test/opendsc_sup_tests.erl`, `test/opendsc_routing_tests.erl`,
`test/opendsc_s6a_peer.erl`, `test/opendsc_log_test_helpers.erl`,
`test/opendsc_fuzz_SUITE.erl`, `test/opendsc_compat_SUITE.erl` and
`src/logging/opendsc_json_formatter.erl`; these unrelated files were not reformatted.
This completes T019's focused F5 validation.

On pinned WSL OTP 29.1.2, separate focused selections passed: disk and memory
37 tests, persistent-history owner 18 tests, history storage/install/worker/
supervisor 45 tests, environmental retry/discovery/sampler 42 tests, and
routing Common Test 7 cases. A combined history/registry EUnit selection did
not pass: 78 tests included 3 failures and 3 cancellations. Three separate-VM
history probes timed out in that combined run, and the registry
`send_failure_and_timeout_test` timed out while starting SASL; the relevant
history groups and the other 29 registry tests passed in isolation. Do not
count the combined run as passing. An exploratory WSL `rebar3 xref` using the
shared Windows-mounted build directory reported valid OTP BIFs as undefined
and is not counted as a Linux xref pass.

Full EUnit/Common Test and fresh combined coverage remain open under T020;
Spec Kit convergence remains open under T021. T025 also remains open: Linux
persistent-history privacy, capacity boundaries, restart/fault and production
sampler-service acceptance have not all been demonstrated together, and no
persistent service was installed or enabled. The existing Linux wiring is not
accepted as complete while these gates remain open. Windows startup without
F5 remains the approved platform behavior. F1 T051, F2, hosted and release
gates remain independent and open.

## Earlier local WSL validation (2026-11-09)

Validation ran in the Linux-native scratch checkout on Ubuntu 24.04 with pinned
OTP 29.1.2 and rebar3 3.28.0. Repository-wide formatting, compilation, xref and
Dialyzer passed. The full EUnit run completed **437 tests with one failure**:
`opendsc_release_inventory_tests:native_closure` rejected the host's
`/usr/lib/x86_64-linux-gnu/libpcre2-8.so.0.11.2` digest against the inherited
F2 lock. The native PCRE2 lock entry was not changed.

The full Common Test run completed **109 passed, 11 failed, 1 skipped**. Failures
were `failed_exchange_ipv4`, `failed_exchange_ipv6`, `concurrency_ipv4`,
`restart_ipv4`, and `restart_ipv6` in `opendsc_compat_SUITE`, plus
`shutdown_budget_failure`, `shutdown_worker_failure`, `direct_budget_failure`,
and the corresponding three `ipv6_lifecycle` cases in `opendsc_peer_SUITE`.
The compatibility cases reported connection refusals/timeouts; the peer cases
failed while starting the Diameter service with `eaddrinuse`. These failures
were rerun as isolated selections from committed baseline
`e49cd4dd6842ad6be21c13fac07028bb9fb4198d` under the same pinned WSL runtime.
All 11 cases failed on baseline with the same failure signatures, so they are
inherited baseline/test-environment failures rather than regressions introduced
by F5. They still prevent the full CT acceptance gate from passing; assertions
were not weakened.

Fresh combined EUnit/Common Test coverage was **80%**, meeting the required
threshold. Focused F5 persistence, history recovery, sampler and environmental
retry tests passed **63/63**. The documentation Common Test suite passed **9/9**,
including `public_api_docs`; the generated alarm catalogue check passed.

No task-owned sampler units, sampler processes or `df` workers remained after
the tests. No persistent sampler service was installed or enabled, and no WSL
or host reboot was performed. Windows acceptance and production persistence
across service/system restart remain unverified. At this validation point
T020 and T025 remained open; see the fresh rerun below for the updated T020
result. T021's documentation, catalogue and convergence checks are complete.
T033 records the controlled baseline classification; the final validation
logs and exit files are retained in the isolated WSL builds' `evidence`
directories, not in the repository.

## Fresh full-suite and coverage rerun (2026-11-09)

The lockless disk-snapshot API edge-case tests passed **6/6**. The serial full
EUnit run with coverage passed **458 tests with zero failures**. A first full
Common Test run had one known baseline failure in
`opendsc_compat_SUITE:restart_ipv4` and one Windows-only skip; the serialized
full-suite rerun passed **124 tests with one Windows-only skip and no failures**.
No assertions were weakened.

Fresh combined EUnit/Common Test coverage was **80.03% (3880/4848 executable
lines)**. `scripts/check_coverage.escript check` and
`rebar3 cover --min_coverage=80` both passed. T020 is complete.

T025 remains open: the tests exercise transient Linux systemd sampler behavior,
but no persistent sampler unit was installed or enabled, no WSL/host reboot
was performed, and Windows acceptance was not run on Windows. Persistent
service/reboot, slow-storage and platform acceptance remain unverified.
