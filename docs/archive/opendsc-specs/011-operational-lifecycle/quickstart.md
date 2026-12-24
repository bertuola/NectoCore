# F11 Lifecycle Validation Quickstart

This guide is the end-to-end validation plan for an F11 implementation. It
requires the pinned OTP 29.1.2/rebar3 3.28.0 toolchain, Linux, and an isolated
systemd test host. F10's local configuration acceptance and F11's local
synthetic-peer tests are required; F7 external interoperability is optional.
Older dated execution notes below may refer to independent F7 peers as open
requirements; those references are historical and superseded by this policy.
F11 does not imply F10 or systemd-host acceptance has passed.

## Build and focused tests

From the repository root:

```sh
rebar3 compile
rebar3 eunit --module=opendsc_lifecycle_tests
rebar3 ct --suite=test/lifecycle/opendsc_lifecycle_SUITE
rebar3 release
```

Expected: compilation has no warnings, focused tests pass, and the release
contains the notify-enabled systemd unit and Elixir backup CLI. The focused
Common Test suite checks startup, readiness transitions, priority control
delivery under mailbox load, bounded drain, cause-2 disconnect, DPA timeout,
events, and no new alarms. The exact alarm-catalogue assertion also runs:

```sh
rebar3 eunit --module=opendsc_alarm_defs_tests
```

## systemd readiness and shutdown

Install the candidate release and unit only on the isolated Linux test host.
Use a temporary service configuration with `Type=notify`, `NotifyAccess=main`,
`WatchdogSec`, and `TimeoutStopSec` set above the drain plus DPA/teardown
budget. Attach synthetic loopback peers with both immediate and delayed
responses, including peers that acknowledge DPA and peers that do not.

1. Start the unit while delaying a required local listener. Verify systemd
   does not report it active and `opendsc:status/0` is not ready.
2. Allow configuration commit and listener startup. Verify `READY=1`, unit
   active state, and core readiness occur only after local readiness; leave a
   remote peer disconnected and verify local readiness is unaffected.
3. Start fast and delayed application requests, then run `systemctl stop`.
   Verify new work is refused, answers completed before the drain deadline
   are retained, pending requests receive 3002 at the deadline, and only then
   are connected peers sent cause-2 DPR.
4. Withhold DPA from one peer. Verify stop remains within
   `TimeoutStopSec`, emits a bounded timeout outcome, and does not report
   graceful DPA completion for that peer.

Expected events: startup/ready, shutdown-started, peer-disconnect-sent for
open peers, and a drain outcome. No new alarm is created.

Local synthetic peers run the shutdown sequence: hold an application request
through the drain, verify a completed answer is preserved, verify
deadline-pending requests receive 3002, then observe cause-2 DPR/DPA and
bounded teardown. An external run may be recorded as optional evidence in
`docs/interop/f11-lifecycle.md`.

## Backup and restore

Use a disposable node with distinct durable and pending-persistence
configurations, protected key material, and a test credential file containing
exactly 32 cryptographically random bytes, owned by the service account with
mode `0600`. The output directory must be service-account-owned mode `0700`,
outside release/repository roots; the published artifact must be mode `0600`.

```sh
_build/default/rel/opendsc/bin/opendsc-backup create --mode offline --output /var/lib/opendsc/backups/f11-offline.bak --key-file /run/credentials/f11-backup.key
_build/default/rel/opendsc/bin/opendsc-backup create --mode online --node opendsc@127.0.0.1 --output /var/lib/opendsc/backups/f11-online.bak --key-file /run/credentials/f11-backup.key
_build/default/rel/opendsc/bin/opendsc-backup restore --input /var/lib/opendsc/backups/f11-online.bak --key-file /run/credentials/f11-backup.key
```

Expected: offline backup contains durable state only; online backup waits for
the current F10 generation for a fixed, non-configurable maximum of 30 seconds
and fails without a final artifact if persistence remains pending. Before
implementation, establish finite supported size bounds for every source,
including external certificates and keys, then derive finite archive-byte and
chunk-count limits consistent with AES-GCM usage limits. The fixed limits are
1 MiB for bootstrap, 4 MiB for operational/version/LKG files, 1 MiB per
certificate/key file, 10 retained versions, 12 external files, 64 MiB
plaintext, 65 MiB encrypted artifact, 64 chunks, and 32 archive members
(including the manifest and bounded directory entries). Verify backup succeeds
within each limit and fails without publication above it. Verify manifest
digests, file modes, configuration history/LKG, bootstrap and key/certificate
contents after restore. Verify runtime peer/session state is absent. Verify
that disallowed output paths and a certificate/key source whose identity or
metadata changes during capture fail without publishing an artifact. A wrong
key, corrupt archive, incompatible schema, unsafe member, or injected publication failure
must fail without reporting success or allowing a partial node to start.

## Side-by-side upgrade and rollback

Run the lifecycle interoperability scenario on the isolated lab node:

```sh
bash scripts/interop/f11-lifecycle.sh
```

The scenario records the original release identity and canonical configuration
digest, creates a verified pre-upgrade backup, upgrades to a version with a
supported schema migration, waits for readiness, then performs rollback.
Expected: the previous release identity and configuration digest match exactly
after rollback, the service is ready, and upgrade/rollback events record
bounded outcomes. Keep the report and independent-peer version in
`docs/interop/f11-lifecycle.md`.

## Final acceptance gates

After focused scenarios pass, run the repository's ordered acceptance
sequence from `docs/development/testing.md`, including the combined
EUnit/Common Test coverage gate. Do not record F11 as accepted while F10,
required local synthetic scenarios, or repository acceptance gates remain
open. Optional external interoperability does not block acceptance.

## Acceptance evidence

Pinned OTP 29.1.2 acceptance was run with
`REBAR_BASE_DIR=_build/f11-acceptance-20261112`. The OTP check, formatting,
compile, and xref passed; Dialyzer could not start because the OTP installation
is missing `dialyzer-6.0.4/ebin/erl_bif_types.beam`. The focused backup and
release suites passed 7/7 and 5/5, respectively; the documentation suite
passed 9/9 after fixing its lifecycle example inventory. The explicit alarm
definition gate passed 5/5.

The full EUnit run reported 650 tests, 0 failures, and 3 cancelled, then
returned an error after `opendsc_alarm_sup` reached its maximum restart
intensity. After correcting the late-start fixture's action budget, allocating
IPv6 fuzz listener ports concurrently, and isolating pre-existing systemd app
state, full Common Test passed 246 tests with 1 skip and no failures. Focused
reruns also passed the config suite 42/42, fuzz suite 6/6, and systemd suite
2/2. The earlier full-CT failures and the earlier combined handwritten-core
coverage result of 76.67% (7057/9204 executable lines) are superseded by these
runs and must not be used as fresh acceptance evidence. An earlier
`rebar3 cover --min_coverage=80` run reported 51.59% overall and failed; later
same-base coverage results are recorded below.

The dependency check and audit previously failed because the build-base plugin
inventory contained unexpected `covertool`, `elvis_core`, `hex_core`,
`rebar3_hex`, `rebar3_lint`, and `verl` directories. The same inventory mismatch
reproduced after compiling in a fresh isolated build base, so it is not merely
stale contents in the original build directory. Generated-catalogue, README,
and strict ExDoc checks passed. A prior systemd-host attempt did not reach READY
because the required F5 disk-sampler service was unavailable; the service-start
request was denied and was not retried. Dialyzer remains blocked by the missing
OTP `erl_bif_types.beam`. Optional external F7 evidence was not collected;
broader F10 acceptance remains open. These results do not constitute F11
acceptance.

On 2026-11-13, pinned Elixir 1.20.5/OTP 29 CLI validation passed
`mix format --check-formatted` and `mix test` (6 tests, 0 failures). The new
invalid-command regression failed before the fix and passed afterward; the
`parse/1` return type and diagnostic now both include `verify`. This focused
local result does not close the optional external F7 evidence, systemd-host,
F10, coverage, or ordered-acceptance gates.

On 2026-11-13, `escript scripts/check_otp.escript` passed for the exact
29.1.2 pin. A fresh `REBAR_BASE_DIR=_build/f11-acceptance-20261112 rebar3
dialyzer` attempt failed because the Erlang root selected by rebar3
(`29.1.2-sctp-tls`) lacks
`dialyzer-6.0.4/ebin/erl_bif_types.beam`. The shell's default OTP 29
installation reports the pinned release and contains that beam, so the
rebar3-selected OTP root still needs reconciliation. No Dialyzer pass is
claimed; T043 remains open. In the same acceptance base,
`rebar3 eunit --module=opendsc_lifecycle_tests` passed 15/15 and
`rebar3 ct --suite=test/lifecycle/opendsc_systemd_SUITE` passed 2/2.

On 2026-11-13, the full Common Test rerun in the same base passed 267 tests with
one platform skip and no failures. During that rerun, the stale testing-guide
example line inventory was corrected; the documentation EUnit module passed
3/3 and documentation CT passed 9/9. The online-backup test's fixed peer name
collided with an already registered local Erlang node; it now uses a unique
peer name, and the backup suite passed 7/7. The SCTP suite's TCP netns fixture
failed once with `eaddrinuse`, then passed in isolation and in the successful
full CT rerun.

The latest full EUnit run reported 857 tests and 17 failures, without the
previous cancellation or `opendsc_alarm_sup` restart-intensity error. The
remaining failures are governance/tooling blockers, including the unresolved
dependency/plugin inventory, a missing CycloneDX executable in the isolated
build base, and the expected PLT not being present after Dialyzer failed. The
stale F1 README-status assertion was then updated; `opendsc_catalogue_tests`
passed 10/10. The full EUnit suite has not been rerun after that final
test-only correction.

From the current same-base EUnit and CT coverage exports,
`rebar3 cover --min_coverage=80` passed and
`scripts/check_coverage.escript check` reported 80.60% (7516/9325 executable
handwritten-core lines). The marker was not reset before these reruns, so the
strict fresh-marker sequence still needs to be repeated. Rebar3 was also
invoked through the shell-pinned OTP with
`erl -noshell -eval 'escript:start().' -extra /home/opendsc/.local/bin/rebar3
dialyzer`; although that runtime reports the standard pinned OTP root and
Dialyzer library, the Dialyzer task still selects the separate
`29.1.2-sctp-tls` root and fails on its missing `erl_bif_types.beam`. The
previous user-level cache/plugin-metadata inspection request was denied and was
not retried. T043 remains open; F7, systemd-host, and F10 acceptance also
remain open.

On 2026-11-13, the latest isolated run used
`HOME=_build/f11-isolated-home` and `REBAR_BASE_DIR=_build/f11-isolated`.
Formatting, compile, xref, Dialyzer with a project-local PLT, and release
assembly passed. Full EUnit passed 857/857; Common Test passed 267 tests with
one platform skip. The fresh-marker coverage check and
`rebar3 cover --min_coverage=80` both passed at 80.60% (7516/9325 executable
handwritten-core lines). The explicit alarm-definition gate passed 5/5, and
catalogue, README, and strict ExDoc checks passed. The bundled-metadata test
fixture now declares its Hex ecosystem identity and the full EUnit rerun passes.

The complete dependency check stopped before inventory validation because
`dependencies.escript` requires a clean source worktree; this worktree contains
uncommitted changes from multiple increments and was not staged or committed.
The audit was therefore not run, and T010 remains open. A validator build in
the isolated base ran out of filesystem space during NuGet restore; the
previously digest-verified validator binary was reused and its tool-asset
inventory validated, but this is not a complete release inventory or audit.
T039 remains open after the earlier denied service-start request (not retried),
and local synthetic test runs T040/T041 and broader F10 acceptance T042 remain
open.
These results do not constitute F11 acceptance; T043 remains open.

On 2026-11-13, a focused rerun passed `rebar3 eunit
--module=opendsc_lifecycle_tests,opendsc_backup_tests` (38 tests, 0 failures)
and `rebar3 ct --suite=test/lifecycle/opendsc_systemd_SUITE` (2/2 cases).
The default-base Common Test run reported a coverage-data export failure with
`eacces` for `_build/test/cover/ct.coverdata`. Rerunning both focused suites
with `REBAR_BASE_DIR=_build/f11-isolated` passed (38 EUnit tests, 0 failures;
2/2 Common Test cases), including coverage export. This focused rerun is not
full acceptance evidence. The user systemd manager and system manager both
reported `running`, but neither `opendsc-disk-sample.service` nor
`opendsc.service` was installed. Inspection of user-level systemd paths was
denied by the runtime authorization gate and was not retried; no OpenDSC
service was started. T039 and T043 remain open.

### Dependency inventory and audit recheck (2026-11-13)

To pass the dependency script's clean-source requirement without committing the
mixed worktree, validation used a temporary, unpublished clean snapshot of the
current files. With OTP selected explicitly from
`/home/opendsc/otp/29.1.2`, release assembly passed. The generated release
reported a new root-file digest, so `config/tooling.lock` was reconciled from
`9380d6b2daf33b396bbae22f89ab0d8427ec8bc0117a15749c0b97976be090f3` to
`73c44c08c8195a4c7db5cfb83f586d66bf99afcd48b0ae1874c3898f31de2b8d`.
`dependencies.escript check` then passed for both default and test profiles,
each validating 128 components including 12 shipped components.

Both profile audits completed with scanner status `success` and returned
`vulnerable` (128 components checked per profile; the same 11 identities and
26 advisory references were reported):

| Component identity | Advisory IDs |
|---|---|
| `Microsoft.NETCore.App.Runtime.linux-x64@10.0.14` | `GHSA-3g4v-f5gv-c7xf` |
| `bsdutils@1:2.39.3-9ubuntu6.6` | `UBUNTU-CVE-2026-76642`, `UBUNTU-CVE-2026-78410` |
| `coreutils@9.4-3ubuntu6.3` | `UBUNTU-CVE-2016-2781` |
| `dash@0.5.12-6ubuntu5` | `UBUNTU-CVE-2026-102473`, `UBUNTU-CVE-2026-102474` |
| Elixir source `d33fd8e413fe98e0e54dde7ef94fadb272b1ef67` | `CVE-2026-109821`, `CVE-2026-115274`, `CVE-2026-75758`, `EEF-CVE-2026-115274`, `EEF-CVE-2026-75758` |
| `libacl1@2.3.2-1build1.1` | `UBUNTU-CVE-2026-54369`, `UBUNTU-CVE-2026-54370` |
| `libc6@2.39-0ubuntu8.12` | `UBUNTU-CVE-2016-20013`, `UBUNTU-CVE-2026-100290`, `UBUNTU-CVE-2026-115819` |
| `liblz4-1@1.9.4-1build1.1` | `UBUNTU-CVE-2025-62813` |
| `libnss-systemd@255.4-1ubuntu8.18` | `UBUNTU-CVE-2026-121876`, `UBUNTU-CVE-2026-40228` |
| `libssl3t64@3.0.13-0ubuntu3.16` | `UBUNTU-CVE-2026-107496`, `UBUNTU-CVE-2026-88822`, `UBUNTU-CVE-2026-88823`, `UBUNTU-CVE-2026-95691`, `UBUNTU-CVE-2026-95692` |
| `libsystemd0@255.4-1ubuntu8.18` | `UBUNTU-CVE-2026-121876`, `UBUNTU-CVE-2026-40228` |

These are failed audit gates, not a clean result; T043 remains open. An earlier
validator rebuild exhausted filesystem space during NuGet restore. Runtime
authorization also denied inspection of filesystem-space details and
user-level systemd paths; neither inspection was retried. The verified
validator binary was reused for the successful inventory checks. T039 still
requires an authorized systemd host with the F5 disk sampler, T040/T041 are
local synthetic test runs, and T042 requires broader F10 acceptance.
