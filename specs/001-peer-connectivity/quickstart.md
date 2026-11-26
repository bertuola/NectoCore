# F1 Quickstart and Validation Guide

Implementation and local acceptance, including T051, are complete. T051 passed on
2026-11-09 on Linux with OTP 29.1.2 in the shell and plain release. Its temporary
test configuration redirected only the F5 history path to private storage because
the default `/var/lib/opendsc` path was unavailable during that run. A subsequent
configured-path release smoke and all five external TCP F1 cases passed on
2026-11-13; see the [interop report](../../docs/interop/mme-hss.md#packaged-tcp-two-peer-wire-evidence-on-2026-11-13).
The release was built from an uncommitted worktree, and startup alarm sampling
reported an unresolved error. This does not establish production deployment
acceptance. Windows interactive shell startup and the supplied 2026-11-06
inbound loopback CER/CEA handshake were also user-verified as historical
compatibility/development checks, not supported-platform evidence.
F1 is not tagged/released.
Current task-ledger progress as of 2026-11-23: **63 completed, 0 skipped, 0 pending tasks**.

## Prerequisites

- Exact Erlang/OTP 29.1.2 and rebar3; loopback IPv4 and IPv6 enabled.
- Ports/addresses available to the test runner; no live network peers needed.
- [Configuration and API contracts](contracts/interfaces.md) and [state model](data-model.md).

Development is performed on Windows; local validation has been run on Windows and
Linux. Build a Linux release on Linux for the server's architecture before deployment.
The T051 Linux run does not establish production deployment or service-manager support.

## Build and Focused Validation

From repository root:

```text
rebar3 compile
rebar3 ct --suite=test/diameter/opendsc_compat_SUITE
rebar3 eunit --cover
rebar3 ct --cover --suite=test/peer/opendsc_peer_SUITE,test/diameter/opendsc_compat_SUITE
rebar3 cover
rebar3 cover --min_coverage=80
rebar3 xref
rebar3 dialyzer
rebar3 release
```

On Windows, use backslashes in suite paths. Configure warnings-as-errors in rebar.
Do not install/replace runtime dependencies merely to make a failed compatibility test pass.
The coverage report must combine EUnit/CT and exclude only justified generated modules.

On Linux, build and run the plain release from its root directory. Stop it from a
second terminal in the same directory:

```sh
cd _build/default/rel/opendsc
./bin/opendsc foreground
# In another terminal:
cd _build/default/rel/opendsc
./bin/opendsc stop
```

Expected: compatibility tests prove the selected delegation and race ordering; A1-A21
pass over both families; logs parse as JSON with truthful context and no sensitive payload.
Timer assertions use configured Tc/guard and Tw jitter bounds with a documented
monotonic-clock tolerance; do not force sub-6000ms Tw or disable standard recovery counters.
Run foundation G1/G2/socket-observation G3 before US1, timer/lifecycle G3 with US3,
and disconnect/shutdown G3 with US4. All subsets are required for release.
Foundation includes the complete configuration parser/file policy; US5 verifies
additional diagnostics and end-to-end cases rather than supplying a late prerequisite.

## Run Locally

The implementation delivers sample `config/sys.config`, `config/vm.args`,
`config/diameter.json` using loopback identities/addresses and no credentials.
Set bootstrap and valid inbound/outbound peers according to the configuration contract.
Then:

```text
rebar3 shell --config config/sys.config
```

In the Erlang shell, call `opendsc:start().` only if shell configuration did not already
start it. Observe JSON `config.peers_loaded`, outbound `connecting` and admitted `up`.
Logs are the only F1 peer-state view; no management/status query exists.

Use test peers from the CT suites for the following demonstrations:

1. Admit matching inbound/outbound identities; inspect CER/CEA capabilities.
2. Wrong source/identity/direction returns 3010; duplicate closes without CEA while
   original remains usable. A claimed configured Host-IP-Address must not authorize.
3. Withhold CER/CEA and watchdog responses; inspect capx timeout, suspect/down and
   retry events using applicable timing bounds.
4. Send application request: correlated E-bit 3002, no forwarding, payload-free rejection.
5. Call `opendsc:stop().` with multiple silent peers: cause 2 DPR to peer-FSM Open connections
   (including still-open suspect peers), independent DPA timeouts/closure, no reconnect/admission after stop.
6. Restart with missing file, invalid entries, malformed JSON and unknown fields:
   missing file warns/starts empty; invalid entries skip; whole-file errors fail.

Repeat stop with dpa_timeout_ms=6000 through both the public API and direct
supervisor teardown. Confirm no default 5000ms outer timeout interrupts the peer
waits or final events, repeated stop does not renew the deadline, and total duration
fits the documented [shared budget](contracts/interfaces.md#shutdown-budget) rather
than summing peer DPA waits. Document and test finite signaling/join/outer allowances.

## Documentation and Release Evidence

Update README with current F1 capability/status, exact runtime requirements, these
startup commands, sample configuration and links. Deliver `docs/configuration.md` with
types, defaults, file failure policy, retry timing and compatibility limitation.
Record local quality/coverage results before merge. F2 back-fills full docs/CI/threat
model/fuzzing; F7 independently verifies earlier features.

## Local implementation evidence

Executed on the Windows development host with OTP 29.1.2, Diameter 2.7.2, ERTS 17.1.1 and rebar3 3.28.0. These results are not Linux runtime validation.
PowerShell build setup used:

```powershell
$env:PATH = 'C:\Program Files\Erlang OTP\bin;' + $env:PATH
& 'C:\Apps\Common\rebar3.cmd' eunit --cover
& 'C:\Apps\Common\rebar3.cmd' ct --cover
& 'C:\Apps\Common\rebar3.cmd' cover --min_coverage=80
& 'C:\Apps\Common\rebar3.cmd' xref
& 'C:\Apps\Common\rebar3.cmd' dialyzer
& 'C:\Apps\Common\rebar3.cmd' release
```

The latest full run passed **41 EUnit tests and 99 Common Test cases**, with
**91% combined core coverage** (threshold 80%). Warnings-as-errors compilation,
xref, Dialyzer and release assembly all passed on the final source. Earlier focused
failures exposed missing modules, callback-evaluable/identity decoding integration,
asynchronous listener readiness and test isolation; these were fixed and rerun.
Further regressions exposed malformed Unicode/NUL filenames, retained listeners
after exhausted cleanup, missing subscription joins and inaccurate REOPEN up logs.
Each demonstrated defect has a passing regression.
Phase 10 extends the application-request matrix to valid P-set/P-cleared/retransmitted
requests (3002), invalid R+E with either P setting (3008), and unsupported version
(5011), each with and without Proxy-Info. Session-Id and Proxy-Info are retained in
answers but absent from logs. Exactly one event records each request's actual result:
`diameter.request.rejected` for 3002 or `diameter.request.invalid` for validation failure.
The user explicitly confirmed this standards boundary, rather than applying 3002
to malformed requests. Documented callback/reply controls and explicit RFC 6733 base
selection keep OTP encoding, transport and protocol validation intact.
Both timeout directions now assert `direction`, deadline, warning level, local
identity and actual endpoint context over IPv4/IPv6; inbound pre-CER identity/id
remain null, while outbound configuration provenance remains available.
The rebuilt bundled runtime separately passed IPv4/IPv6 valid P-set/P-cleared 3002,
invalid R+E 3008, unsupported-version 5011, one corresponding event per request,
inbound/outbound 200ms timeout direction/context, cause-2 DPR/DPA/closure and shared
dependency preservation (`PHASE10_PACKAGED_REQUEST_TIMEOUT_STOP_OK`).
All 67 packaged log events parse as JSON objects.
The final configuration-direction change also passed a focused 11-test unit run.
At the time of this validation, **59 tasks were complete**; subsequent convergence work
is recorded in `tasks.md`. All locally executable
A1-A21/G1-G3 connectivity, admission, lifecycle, shutdown, configuration and privacy
gates pass. T051 is complete; production deployment acceptance remains open.

Verified coverage includes IPv4/IPv6 inbound/outbound capabilities and source/bind
content, shared-IP admission order, eight competing inbound connections per family
(one winner, seven discard/no-CEA losers, winner remains usable), registry restart,
capabilities deadlines, healthy/silent watchdog, outbound Tw recovery and DPR causes
0/1/2 with Tc restart, correlated private-payload-free 3002, startup file policy and
no reload. Sixteen simultaneous registry reservations also produce exactly one winner.
Both-family forged Host-IP tests reject the actual unconfigured source despite a
claimed configured address. Default/6000ms DPA waits, mixed silent/responding peers,
still-Open suspect stop, pending CER/CEA/retry cancellation and concurrent stop callers
pass in both families. Public stop and direct supervisor teardown each exercise three
peers (two silent, one responding) with default 2000ms and configured 6000ms deadlines.
Each fixture keeps one outbound silent peer, one inbound silent peer and one inbound
matching-DPA responder simultaneously established before stopping. It checks all
cause-2 DPRs, responder closure, exactly three final down events, removed owned
service/transports/registry, and no new outbound accept/up/connecting/retry after stop.
Every timeout is measured from its own actual DPR send: no earlier than D-20ms,
less than D+1500ms, with all sends within 1000ms and the shared total budget preserved.
Diameter, SASL and os_mon remain started. Fault injection verifies public worker death and budget exhaustion,
direct supervisor budget exhaustion, closed sockets, no fabricated outgoing DPA timeout
and exactly one listener after same-port restart.

Timing assertions currently allow 200ms early observation tolerance and up to
1000ms late scheduler tolerance for Tw recovery; Tc checks allow 200ms early and
1000ms late tolerance. Capabilities tests allow 100ms early and bounded late waits.
Silent inbound/outbound watchdog cases measure each first-DWR, suspect and down
interval separately: Tw=6000ms gives nominal 4000..8000ms intervals, asserted as
3800 <= elapsed < 9000ms with those tolerances. Production anchors are peer-up
(inbound JSON timestamp; outbound system time after the up helper), actual wire DWR
receipt, and emitted suspect/down JSON timestamps; physical closure must follow down
within 1000ms (allowing 200ms observation skew). Pinned cases use monotonic observations
of actual peer-up, wire DWR and watchdog subscriptions. Silent outbound closure-to-next
TCP acceptance uses the same interval bounds, then requires all three DWAs for REOPEN:
neither of the first two restores peer-up/okay. Each production silent failure emits
one final down with peer context, previous suspect state and at least 11400ms uptime.
The registry publishes null for the unavailable private timer-rearm anchor and a
separate monotonic `observed_at_ms`. Bounds describe timer durations, not remaining
time from publication. A 2200ms registry suspension test measures physical retries
independently. Failed attempts within a surviving watchdog remain Tw; a 100ms
capabilities deadline exercises OTP's rapid-restart guard. Standard REOPEN is verified:
the first two DWA responses do not restore peer-up; the third does, with attempt 2
and previous state `reopen`. Reordered generation observations preserve context,
Tw classification and exactly one final down/retry.

Successful teardown now joins both physical monitors and the subscribed service-stop
boundary, forwarding subscription events during direct/failure worker waits. Failed
cleanup remains bounded and explicit; startup stops any old owned Diameter service
and removes retained transport configuration before service creation so expired cleanup
or abrupt service-only death cannot strand an active service or revive extra listeners.
The completed public stop supplies the old-service boundary to the registry; documented
`{monitor,self()}` Diameter ownership protects abrupt owner death.
Terminal records are no longer evicted merely 1000ms after physical death: accepted
and recovering attempts retain known context until terminal subscription observations
join, then cleanup runs on the bounded cycle. Units delay terminal events beyond the
old eviction window and verify complete context followed by eviction. Both physical-first
and subscription-first ordering now produce one up/down/retry per generation, with
Tw classification even when the peer-up callback follows physical termination.
Repeated up/watchdog observations are deduplicated, while real suspect restoration
continues to emit its transition. Logical peer-down at suspect is not a terminal fence:
final owner-keyed watchdog-down is. Failed initial exchanges use closed for matching
dead/non-admitted owners, without erasing live/new ownership. Repeated real
post-reservation failures verify cleanup to the one fresh listener owner in both families.
Outgoing timeout classification joins owner death and TCP termination so late synchronous
matching-DPA observations cannot produce false timeouts. Nonmatching wire identifiers
still produce outgoing timeouts. Incoming DPR grace closes after at least 4800ms,
produces no outgoing sent/timeout event, and evicts joined context on the 1000ms cycle.

The pinned compatibility suite now has **22 cases**: both-family cases exercise
16 competing accepts with one winner, three fresh inbound reaccepts, outbound capx
timeout, Tw recovery and standard REOPEN counters, received-DPR Tc restart, and
three-peer concurrent shutdown with matching DPA/two nonmatching-DPA peers plus a pending
CER, inbound TCP-acceptance capx deadlines, default incoming-DPR grace, and real registry
then service crash/restart with renewed admission and exactly one listener.
Both families also measure silent watchdog failure intervals and surviving-watchdog
retry/three-DWA recovery, rather than substituting deliberate socket closure.
The production suite has 77 cases. Endpoint-first/attachment-first unit coverage
checks 12 IPv4/IPv6 combinations with absent, explicit or wildcard local bind,
preserving actual socket endpoints and configured/claimed peer-up identity provenance.
Actual successful DPR timestamps precede their independent 200ms timeout events;
send intent/ack false does not fabricate a sent event. The compatibility harness uses
documented `which_watchdogs/1`, not private FSM state or socket introspection.

After the convergence fix, the rebuilt bundled runtime separately passed real
IPv4/IPv6 inbound/outbound CER/CEA, outbound peer-up local address/port checked against
the peer's socket observation, CEA identity provenance, concurrent cause-2 DPR/matching
DPA, closed sockets and preserved shared dependencies
(`CONVERGENCE_PACKAGED_ENDPOINTS_STOP_OK`), with 59 valid JSON events.
At the time of this 2026-11-02 validation, this did not reopen or pass T051.

Release assembly passed with installed OTP Diameter object/source timestamp
warnings ("Object code ... out of date"); the shared OTP installation was not
modified. The bundled runtime successfully booted the real release start script
with shipped bootstrap/peer file, an owned dynamic listener-port override and
boot-time JSON formatter, then stopped (`PACKAGED_BOOT_OK`). The final rebuilt
release also exchanged a real successful CER/CEA using the shipped inbound peer,
verified repeated start/stop, and retained JSON formatting after stop
(`PACKAGED_WIRE_OK`). Earlier bundled clean-boot smoke passed (`RELEASE_SMOKE_OK`).
The latest rebuilt bundled runtime again exchanged CER/CEA and retained JSON formatting
after stop; missing-file startup produced an empty rejecting listener, an invalid entry
was skipped while its valid successor connected, and malformed JSON failed startup
(`PACKAGED_WIRE_FILE_POLICY_OK`). This controlled smoke used the real shipped
`start.boot`/`sys.config`, release-root working directory and a test-owned listener-port
override; it is not a claim that an interactive shell matrix is complete.
The current rebuilt runtime passed this matrix again, including preservation of
the shared Diameter/SASL/os_mon dependencies (`RUNTIME_WIRE_FILE_STOP_OK`).
The final rebuilt bundled boot/wire/file/crash/stop matrix passed
(`FINAL_PACKAGED_WIRE_FILE_RESTART_STOP_OK`), validating 126 JSON events, no leaked
synthetic private invalid-entry value, service-only crash recovery, repeated correlated
DPR/DPA shutdown and preservation of Diameter/SASL/os_mon.
Actual `rebar3 shell --script ... --eval ...` validation was attempted, but OTP's
Windows interactive driver fails with `ReadConsoleInputW` invalid-handle errors in
this non-console runner. Environment noinput/noshell and the documented provider
noshell mode do not resolve it.
On 2026-11-01 the user supplied real-terminal `rebar3 shell` output showing compilation,
Eshell V17.1.1, booted Diameter/SASL/os_mon/OpenDSC, structured startup logs and
outbound connect-failure/retry events. Earlier supplied terminal evidence also verifies
the strict OTP 29.1.2 check. These records verify actual interactive shell startup, not the complete T051 matrix.
The Windows transcript has no graceful stop/DPR, socket cleanup/restart, retained
shared dependency, changed peer-file or `F1_INTERACTIVE_SHELL_MATRIX_OK` evidence.
Those Windows-specific results remain unverified; the Linux T051 run below verifies
the corresponding lifecycle/configuration behavior. The non-console runner limitation
is not an application startup failure.
Windows os_mon's native port prints a final shutdown line directly to stderr;
this is outside OTP logger and is not JSON.

### User-supplied interactive handshake: 2026-11-06

The [original packet export](evidence/2026-11-06-windows-loopback-cer-cea.json)
is preserved byte-for-byte from the user's `OpenDSC_CER_CEA.json` attachment.
It contains two Diameter frames captured on the Windows loopback adapter
(`\Device\NPF_Loopback`), TCP stream 7. Together with the supplied terminal
context, this verifies a successful Windows interactive inbound IPv4 loopback
handshake, not a Linux deployment, an IPv6 check or the complete T051 matrix.

| Observation | CER (frame 98) | CEA (frame 100) |
| --- | --- | --- |
| UTC timestamp | 2026-11-06T06:08:33.997786900Z | 2026-11-06T06:08:34.002682500Z |
| Source -> destination | 127.0.0.1:8569 -> 127.0.0.1:3868 | 127.0.0.1:3868 -> 127.0.0.1:8569 |
| Origin-Host | in.example.net | opendsc.example.net |
| Origin-Realm | example.net | example.net |
| Command / application | 257 / 0 | 257 / 0 |
| Hop-by-Hop / End-to-End | 0xd4641202 / 0xd4641202 | 0xd4641202 / 0xd4641202 |
| Request / error flags | 1 / 0 | 0 / 0 |
| Vendor-Id / relay Auth-Application-Id | 10415 / 4294967295 | 10415 / 4294967295 |
| Result-Code | Not applicable | 2001 (DIAMETER_SUCCESS) |

CEA `answer_to=98` and CER `answer_in=100` correlate the exchange; the reported
response time is 0.004895600 seconds (4.8956 ms). CEA also advertises Product-Name
`OpenDSC`, Supported-Vendor-Id 10415 and Host-IP-Address 127.0.0.1.
This matches the current local bootstrap identity `opendsc.example.net`, realm
`example.net`, listener 127.0.0.1:3868 and the inbound peer `in.example.net` in
realm `example.net` at 127.0.0.1. The capture records that local configuration;
it does not require changing the peer file or adding an outbound self-connection.
The earlier self-loop result 3010 was expected identity/direction-mismatch
rejection, not an implementation defect.

The export preserves Wireshark's repeated JSON member names (including AVP
trees); consumers must retain duplicate members or decode `tcp.payload` to inspect
all AVPs. Ordinary map-based JSON parsing may retain only the last AVP tree.
This capture contains no DPR/DPA, socket-close/restart or peer-file failure-policy
evidence. Shared dependencies booting does not prove they remain running after stop.
At the time of this historical capture, **59 tasks were complete**.

### T051 shell and plain-release validation

The user reopened the 2026-11-01 T051 waiver on 2026-11-09. On Linux with OTP 29.1.2,
`rebar3 compile`, `rebar3 as test compile`, `rebar3 release` and the following focused
peer suite cases passed (5/5):

```text
rebar3 ct --suite=test/peer/opendsc_peer_SUITE --case=start_missing,configuration_files,configuration_snapshot,configured_inbound,responding_stop
```

The actual shell lifecycle/configuration run verified OTP 29, OpenDSC/Diameter/SASL/
os_mon startup, inbound CER/CEA (2001), graceful cause-2 DPR/DPA and socket closure,
restart, retained shared applications, missing-file behavior, a mixed invalid/valid
peer file, malformed-file startup failure and valid recovery. The run emitted
`T051_SHELL_LIFECYCLE_CONFIG_OK` with no `T051_SHELL_FAILURE`.

The plain OTP release was started in the foreground; `ping` returned `pong`, and the
running application list included OpenDSC, Diameter, SASL and os_mon. `opendsc:stop()`
returned `ok`, left the shared applications running and closed listener port 3868;
`opendsc:start()` returned `ok`, and the release shutdown command exited successfully.

The initial shell attempt with the checked-in `config/sys.config` could not start
because its F5 history path `/var/lib/opendsc/alarm-history.bin` is inaccessible on
this host. No system-level path was created. The passing shell and release runs used
a temporary copy of `config/sys.config` with only that history path redirected to
private temporary storage. This closes T051's local shell/release checks, not
production storage, deployment or service-manager acceptance.

Because coverage is globally enabled, a focused CT run replaces `ct.coverdata` even
without `--cover`. Run full CT before final aggregate coverage; never infer a regression
from aggregating a focused suite with old unit data.

Only wholly completed tasks are checked in [tasks.md](tasks.md). No extension hook
file is registered. T051 is complete; F1 has not been tagged or released, and
production deployment acceptance remains open.

### Production-path attempt on 2026-11-13

On Linux with OTP 29.1.2 and rebar3 3.28.0, compile, test compile and release
assembly passed. The five focused peer cases listed above passed, but Common
Test could not export coverage because `_build/test/cover/ct.coverdata` was
owned by root. The release's `sys.config` matched the working-tree
`config/sys.config` byte-for-byte; that working tree contained uncommitted changes.

The history directory `/var/lib/opendsc` and configuration state directory
`/var/lib/opendsc/config` were provisioned as `opendsc:opendsc`, mode `0700`.
A transient sampler using the bundled launcher and configured history path
reached active/running with the required systemd properties, then was stopped
after the attempt. The foreground release did **not** start: it reported
`config.bootstrap_invalid` for `diameter_file`, reason `inaccessible`, because
`/etc/opendsc` was absent. The configured peer document must be provisioned
before rerunning. This is not a production-path acceptance pass; no shell,
listener, history persistence or release lifecycle result was established.

After `/etc/opendsc/diameter.json` was provisioned from `config/diameter.json` with
mode `0600`, a second foreground release run used the same working-tree
`sys.config` and the configured paths without overrides. A transient sampler
for `/var/lib/opendsc/alarm-history.bin` was active with the required systemd
properties. The release returned `pong`, reported ready, listened on
`127.0.0.1:3868`, and created the history file as `opendsc:opendsc`, mode
`0600`. The configured loopback peer exchanged CER/CEA with result 2001.
`opendsc:stop()` closed the listener while Diameter, SASL and os_mon remained
running; `opendsc:start()` restored readiness and the listener. The release
then stopped successfully and the transient sampler was stopped. The history
file remained present. This is a local configured-path release smoke, not
persistent sampler, reboot, independent interoperability, or production
deployment acceptance.

### F1 convergence follow-up and current worktree verification (2026-11-23)

The F1 clarification now accepts case-insensitive `cx`, `sh`, `s6a`/`s6d` and
`s13` aliases, decimal numeric strings and legacy numeric IDs for
`advertised_applications`; normalization occurs before duplicate checks.
`relay` remains distinct from this application-specific list. The focused
configuration EUnit selection passes 70/70, including 5/5 alias tests.

The F15 peer-view test now seeds an administrator and uses the audited F10
command path; the two IPv4/IPv6 cases run in a separate F15 suite and pass 2/2.
Registered negotiated Application-Ids display as aliases, while unknown IDs
remain numeric. The F1 peer suite passes 81 tests with one Windows-only skip.
Pinned compilation, formatting and `rebar3 xref` pass; the inherited Cx
dictionary is generated into the existing production source directory so xref
can resolve the Sh dictionary call without an exclusion.

The full documentation suite has not been rerun in this follow-up. Its earlier
run encountered local generated SLG/SLH modules absent from the source
inventory; that result is not passing documentation-suite evidence.
