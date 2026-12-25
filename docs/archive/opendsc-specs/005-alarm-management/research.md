# F5 OTP research

The installed runtime reports OTP 29.1.2, matching `.tool-versions`; installed
sources are SASL 4.4 and os_mon 2.12.

- Linux persistence path pre-wiring investigation: in a disposable WSL user
  and mount namespace, a bind mount of a release subdirectory had the same
  device/inode as that subdirectory, not the release root, and `readlink -f`
  still resolved to the external mount path. The current root-identity and
  symlink checks therefore cannot prove release separation; the private
  namespace was destroyed after the probe. OTP 29.1.2's Unix file NIF uses
  pathname `open()` and `rename()`, without public `openat2`, `O_NOFOLLOW` or
  conditional replace options. A separate disposable-directory probe showed
  that `file:open/2` in read/write mode follows a substituted symlink, and
  `file:rename/2` replaces a history file introduced after validation. The
  probes did not alter the release or persistent operator history. A private
  0700 directory restricts other user IDs, but does not stop another process
  with the same effective UID, nor privileged mount changes. The implementation
  user approved an OTP-only boundary: the operator must exclude other
  same-UID directory mutations and keep privileged mount topology fixed during
  operation. Linux mountinfo validation must still reject release bind aliases
  and ambiguous topology. This is not a guarantee against out-of-contract
  mutations, and implementation and failure tests remain open.
- `alarm_handler` is a `gen_event` manager. Its default handler receives
  `{set_alarm, {Id, Description}}` and `{clear_alarm, Id}`; swap transfers the
  default handler's list via `{alarm_handler, Alarms}`. It stores repeated
  sets as distinct list entries and clears only the latest matching entry.
  `get_alarms/0` works only with the default handler installed.
  A local OTP 29.1.2 probe verified transfer, forwarding and restoration with
  an empty list. The default handler's `init/1` ignores swap input: restoring
  a nonempty snapshot requires explicit replay and ordering tests.
- `os_mon` memory uses `system_memory_high_watermark` with default 0.80;
  memory set and clear use the same threshold in `memsup.erl` lines 615-622.
- Disk uses `disk_almost_full_threshold` with default 0.80 and IDs
  `{disk_almost_full, Mount}`; `disksup.erl` uses the same threshold for
  setting and clearing. `disk_space_check_interval` defaults to 30 minutes.
- The user approved GNU coreutils `timeout` as an additional Linux dependency
  for F5 disk sampling. A disposable WSL probe using GNU timeout 9.4 in
  foreground mode terminated and reaped a direct TERM-resistant child after
  escalating to KILL; a second probe found its owned child exited after the
  Erlang port owner died. These observations do not cover uninterruptible
  kernel waits, packaging, arbitrary descendants, or node-restart races.
  Integration remains gated on subprocess ownership and failure tests.
- After a guard-death probe demonstrated overlapping commands, the user
  approved investigating util-linux `flock` as an additional dependency.
  On pinned WSL, util-linux 2.39.3 retained a lock in an orphaned child and
  across an abrupt Erlang VM exit, then released it after the command exited.
  `/proc` showed the lock descriptor in `flock`, GNU timeout and their direct
  `/bin/sleep` child. A separate `strace` of GNU df 9.4 showed that it inherited
  the descriptor and made no close or close_range call on it during that run.
  These are experiments, not a production protocol: the stable private lock
  file, filesystem locking failures, executable provenance, process failure
  cases and integration still require implementation and verification.
  The user subsequently approved retaining a permanent stable lock inode in
  the private history directory across restarts, with operator verification
  that old samplers have exited before relocation or replacement. The
  prototype prepares that file and executes timeout and df under flock;
  deterministic tests now exercise lock contention after guard death,
  abrupt VM exit, and combined timeout-supervisor and guard death. These
  do not yet prove packaged dependencies, all executable and filesystem
  assumptions, arbitrary descendants or full environmental acceptance.
- The prototype's Erlang collector accepted 8 MiB of queued output while
  suspended despite its 1 MiB collection cap. The user approved investigating
  a shell and GNU head wrapper; an isolated version limited queued output to
  1,048,577 bytes. A process-group test also showed a TERM-resistant child
  could survive if its parent shell exited before timeout's KILL escalation;
  ignoring TERM in the wrapper kept it alive until escalation in a later
  test. Neither technique handles a killed timeout supervisor independently.
- The user approved investigating independent supervision and then chose
  systemd user supervision with cgroup v2 as an F5-specific Linux prerequisite.
  Pinned WSL's systemd 255 user manager cleaned up and reaped a TERM-resistant
  shell and child after runtime expiry, after the `systemd-run` client was
  killed, and after the service main process was killed. A private flock
  blocked a retry until the cgroup had been cleaned up. These probes are not
  implementation: service submission races, client ownership, dependency and
  manager unavailability, output caps, release packaging and integrated
  fault cases remain open.
- The isolated supervisor now derives the code-server OTP root and, when the
  application is outside that tree, a development project root with both
  project markers. It checks each root with the existing symlink and
  mountinfo validator and uses the derived OTP root for later operations.
  Windows logic tests, pinned-WSL root tests and a separate-VM development
  project rejection test passed. The fixed-mount and exclusive-directory
  preconditions remain necessary; packaged bootstrap is not yet accepted.
- An isolated managed sampler now uses one deterministic unit name per stable
  lock path, nonblocking flock, bounded head output and systemd cgroup cleanup.
  Focused pinned-WSL tests exercise main-process SIGKILL, simultaneous caller
  and guard death, Erlang VM exit, lock contention, service-manager outage
  without fallback, and process disappearance. The isolated supervisor runs
  a managed startup preflight. The combined environmental selection passed
  70 tests before the startup-preflight addition; full application, release,
  extreme systemd/DBus submission failure and uninterruptible-wait guarantees
  remain unaccepted.
- Pinned-WSL regressions also exercise a TERM-resistant submission client and
  SIGKILL of its timeout supervisor while a transient service is running.
  The caller times out, repeated work stays blocked until the observed client
  and service processes disappear, and a later sample succeeds. These
  deterministic failures do not establish all D-Bus submission outcomes.
- A bundled VM using current production-compiled alarm and configuration
  modules rejected history inside its own release root even when given an
  unrelated caller root. This injected-module probe does not establish a fresh
  packaged build or application bootstrap acceptance.
- A later pinned-WSL fault test simulates an unresponsive `systemd-run`
  client and kills its timeout parent before a transient service exists.
  The client survives beyond the bounded deadline, while the Erlang guard
  conservatively blocks retries. A transient service cannot supervise a
  submission client that has not reached it; an independent pre-existing
  owner or a changed contract is needed before claiming bounded cleanup.
  The failing regression cleans up only its own recorded PID. Application
  wiring remains blocked.
- The approved replacement is a pre-existing, independently systemd-supervised
  sampler service, using private authenticated local IPC. A prototype checks
  Linux peer credentials and the expected service cgroup before exchanging a
  fixed-size request and bounded response. Pinned-WSL tests exercise real
  sampling, a hung sample and service-main SIGKILL with cleanup and restart.
  The earlier transient path remains in use by the isolated supervisor until
  additional lifecycle, unit-property, packaging and integration gates pass.
- The user resolved the native-clear conflict: retain OTP raise thresholds,
  require lower configurable clear thresholds, defaulting to 60% memory and
  70% disk. A native clear alone cannot clear the OpenDSC alarm without a
  valid measurement below the applicable clear threshold.
- `memsup:get_memory_data/0` returns the latest `{Total, Allocated, Worst}` used
  by the memory checker; zero totals mean no valid measurement.
  `disksup:get_disk_data/0` returns the latest per-mount `{Id, TotalKiB,
  Capacity}`; unavailable returns `{"none",0,0}` and is not evidence of
  recovery. `memsup:get_system_memory_data/0` invokes a fresh check and returns
  an empty list on failure; `disksup:get_disk_info/0` immediately fetches disk
  information and uses zero totals for unavailable readings. A Windows OTP
  probe on 2026-11-07 returned real memory and disk data from both APIs.
  Confirm the memory fields' equivalence to the regular alarm measurement on
  the target Linux platform before accepting Linux behavior. Never use cached
  measurements without an explicit freshness strategy.
- In the published OTP 29.1.2
  [`memsup.c`](https://github.com/erlang/otp/blob/OTP-29.1.2/lib/os_mon/c_src/memsup.c),
  `get_basic_mem` selects the `sysconf` path first when
  `_SC_AVPHYS_PAGES` is defined; the extended Linux path prefers `/proc/meminfo`.
  Their exact equivalence is platform-dependent and is not established by the
  Windows probe. The existing WSL kerl build source confirms that the
  alternate Linux basic path uses `MemAvailable` when present, otherwise
  `MemFree`. Extended `free_memory` alone therefore cannot safely represent
  the basic alarm measurement on every possible Linux OTP build. A clear
  implementation must not assume these samples match.
- WSL reports Ubuntu 24.04 with a Linux kernel. The initial unactivated shell
  did not find `erl`, but an existing kerl installation activated in a single
  shell reports OTP 29.1.2, ERTS 17.1.1, SASL 4.4 and os_mon 2.12; rebar3
  is also present. No WSL packages or system settings were changed.
  Linux acceptance needs a Linux environment running the pinned OTP 29.1.2
  and os_mon 2.12 with working `memsup` and `disksup`, plus the repository's
  pinned rebar3 and existing dependencies. It must compare a fresh basic
  memory-alarm sample with the candidate fresh reading under controlled
  memory pressure and verify per-mount disk readings and recovery. Availability
  of a fresh extended sample alone does not establish that it measures the
  quantity used by the basic memory alarm.
- A process-scoped WSL probe on OTP 29.1.2 obtained nonzero basic and extended
  samples and 14 nonzero-total disk records. On this host, basic total minus
  used differed from extended `free_memory` by 1,032,192 bytes before and
  32,768 bytes after a 64 MiB allocation in the probe process; extended
  `available_memory` differed from `free_memory`. The probe triggered the
  internal `time_to_collect` message only to characterize the cached basic
  sample, not as a proposed production API. These observations do not prove
  cross-platform equivalence or production sample freshness.
- `alarm_handler` notifications are asynchronous. Replacing the default
  handler removes its queryable state, and forwarding cannot guarantee
  recovery across lost handler events merely by restarting the consumer.
  Test handler lifecycle, shutdown restoration, snapshot ordering and recovery.
  An isolated adapter test now exercises an alternative mirror handoff: keep
  the default handler installed, add the forwarding handler, fetch its
  snapshot, then send that snapshot through the forwarding handler. It ignores
  snapshot identities touched since the mirror was installed, so a clear or
  newer set between snapshot and handoff is not overwritten by stale state.
  Removing the mirror leaves the default handler's pre-existing state intact.
  This is a local adapter test, not yet supervised lifecycle integration or
  proof of reconciliation after event-manager failure. The default handler
  retains every repeated set as another list entry; while it remains installed,
  repeated OpenDSC notifications can therefore grow that list, and one clear
  deletes only one entry. Resolve and test this before wiring the mirror into
  the application; bounded OpenDSC transition history alone does not bound
  SASL's separate state.
- The approved marker/private-update prototype serializes OpenDSC calls in
  the store and passes basic duplicate, concurrent caller, pre-existing
  collision and event-manager restart tests. The user reserved
  `{opendsc_alarm, Type, Object}` exclusively for F5; repository source
  search found no other application producer of this namespace. This policy
  does not prevent arbitrary BEAM processes from violating it. A post-set
  collision check now detects the tested insertion and quarantines the
  identity, but a deterministic clear-window test still fails on Windows and
  WSL OTP 29.1.2: a same-identity foreign set between `get_alarms` and
  `sync_notify` is removed by the default handler's subsequent clear.
  The user confirmed that preservation of this violating identity is not
  required, but violation diagnosis is. The isolated test now checks the
  emitted diagnostic, retained F5 condition and quarantine. These are
  separate public `gen_event` operations, so callers cannot atomically
  reserve an identity against other producers. The subsystem remains unwired;
  broader recovery and failure windows remain to be verified. Under the
  exclusive namespace contract, startup reconciliation now clears a single
  recognized marker without committed store ownership before the manager
  accepts raises. The deterministic crash-after-set test passes on Windows and
  WSL OTP 29.1.2, as does a test preserving a distinct unrelated alarm.
  Duplicate markers are diagnosed rather than silently removed. This does not
  establish recovery of active source conditions or cover every fault window.
- A default `alarm_handler` can be removed while the event manager and F5
  mirror remain alive; OTP does not notify the mirror of that removal and
  discards the default handler's state. The adapter checks for the default
  handler every 1,000 ms while responsive. It emits
  `alarm_handler_lost` with `unrelated_sasl_state_unrecoverable`, then
  asks the serialized F5 store to add the missing default handler without
  replacing other handlers and reconcile only F5 markers. It cannot recover
  unrelated entries lost by OTP or observe a removal and reinstallation
  entirely between polls. This is not a lossless-replay guarantee.
- On the pinned WSL build, a fresh independent invocation of the very same
  bundled `memsup` helper with its basic `SHOW_MEM` command uses the native
  alarm's `get_basic_mem` implementation. A 64 MiB process allocation
  increased one fresh measurement from 735,711,232 to 801,959,936 bytes
  out of 25,025,200,128 bytes. This confirms the algorithm for that build,
  not temporal equality between samples or support for the helper's private
  protocol. The isolated sampler gates Linux, OTP 29.1.2 and os_mon 2.12,
  validates the helper packets and times out. It has not been integrated into
  alarm recovery; integrated retry behavior remains unverified. A relx release initially omitted
  `OTP_VERSION` and its
  sampler correctly returned `{error, unsupported_runtime}`. The Linux release
  post-hook now validates the exact build OTP pin and compares bundled ERTS and
  os_mon helper bytes with the build runtime before writing `config/otp-version`.
  The sampler accepts this release metadata only when the native OTP version
  file is absent. A pinned WSL release produced a real sample and rejected
  missing and mismatched metadata. Two native-filesystem builds produced the
  same updated release-root digest, accepted by the F2 root inventory code.
  A broader WSL inventory selection still fails the existing native-library
  digest check for `/usr/lib/x86_64-linux-gnu/libpcre2-8.so.0.11.2`.
  The same test fails on the same library in a separate clean export of HEAD;
  this is a pre-existing F2 host mismatch, not an F5 change. The native-closure
  lock remains unchanged and this is not complete F2 or release acceptance.
  A real failing child process and a partial-response timeout were tested;
  the child exited and a subsequent real sample succeeded. Separately, making
  only the scratch release's bundled `memsup` non-executable caused an
  explicit helper failure; restoring its mode allowed the next sample to
  succeed. Integration, scheduled retries and no-clear-on-error recovery
  remain unverified.
