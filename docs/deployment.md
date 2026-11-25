# Deployment

**Status:** The release includes the F11 Linux systemd unit and lifecycle
integration. F10 acceptance and F7 local synthetic shutdown/upgrade
verification remain open; independent-stack interoperability is optional.
Do not infer general production readiness from local evidence.

## Supported platform policy

Linux is the only supported deployment target. Build and validate releases on
Linux for the target architecture with the pinned toolchain. Windows
deployment, Windows release assets, Windows-specific installation/runbooks
and cross-platform feature parity are not acceptance requirements.

Native release deployment requires glibc 2.43 or newer on the target host;
check `getconf GNU_LIBC_VERSION` before installation. This minimum does not
establish compatibility with every Linux distribution or replace the other
native-library and systemd prerequisites.

This policy supersedes earlier secondary-platform support wording in feature
artifacts. Historical Windows validation records and existing compatibility
code or defensive unsupported-platform diagnostics are retained; they do not
establish supported deployment or replace Linux evidence. Windows is not a
target for deployment or platform acceptance; compatibility checks are
non-target diagnostics, not release gates. Linux feature, interoperability,
service/reboot and release gates still require their own evidence; narrowing
platform scope does not complete any of them.

## Current F1 behavior

Build a release on Linux for the target architecture. Start the generated
release in the foreground with its `bin/opendsc foreground` command. The F1
application stops its peer activity within a bounded shutdown path and sends
the configured stop disconnect cause to connected peers.

The foreground command remains useful for development. The project is a
learning project and is not intended for production networks. Use the
[configuration reference](configuration.md) for startup settings.

## F5 alarm management

The application supervisor now includes the F5 alarm supervisor on Linux.
Before any F5 child starts, it validates the required absolute alarm-history
path against the release roots and Linux mount topology, prepares the stable
sampler lock, and probes the independently supervised sampler service. Startup
fails closed if these checks fail; there is no volatile-history or
unsupervised-sampler fallback. The sample `config/sys.config` path is
`/var/lib/opendsc/alarm-history.bin`; provision its parent directory for the
OpenDSC effective user with mode `0700` before startup.

The operator must prevent other processes under the OpenDSC OS identity from
mutating the history directory and keep privileged mount topology fixed while
OpenDSC runs. These are operational preconditions, not restrictions OTP can
enforce. The sampler service must already be independently supervised and
authenticated before OpenDSC starts. Its required systemd user unit uses
cgroup v2, `KillMode=control-group`, `Restart=on-failure`, and
`TimeoutStopSec=250ms`; the running sampler checks these settings and rejects
other values. Linux releases package `bin/opendsc-disk-sampler` and
`bin/install-opendsc-disk-sampler`. After provisioning the history directory
and configuring the same absolute history path, install the per-history
service with:

<!-- example: manual; reason: installing a persistent per-history unit is an operator procedure. -->

```sh
bin/install-opendsc-disk-sampler /var/lib/opendsc/alarm-history.bin
```

The installer refuses to replace a different existing unit. Do not move the
history directory or replace its permanent `.opendsc-disk-sample.lock` inode
until all previous sampler processes have exited. Non-systemd Linux
deployments do not run the F5 sampler.

Existing Windows compatibility behavior disables F5 with a diagnostic. No F5
handlers, timers or environmental policy are installed, and durable history
is not claimed. This behavior is unchanged, but Windows deployment is outside
the supported platform contract. A pinned Linux release completed a full
application startup and shutdown against a transient sampler unit; the runtime
confirmed the F5 supervisor, store and manager were running. On 2026-11-13,
local T025 acceptance also verified a separately installed per-history user
unit and durable history across a full Ubuntu-24.04 WSL VM restart. The unit
started in the user's systemd cgroup after the user manager/session started,
with the required restart, kill-mode and stop-timeout settings. The private
history record retained its checksum and reloaded; the focused persistence,
privacy, capacity and fault selection passed 78/78 tests on pinned OTP 29.1.2.
This is local feature acceptance; production-deployment, hosted and release
acceptance remain open. WSL user lingering was not enabled, so startup before
a user manager/session is not established. The project still does not provide an
OpenDSC application service unit or general OS service integration.

The sampler uses `/bin/df`, `/bin/sh`, GNU coreutils `timeout` and `head`,
util-linux `flock`, and a working systemd user manager and user bus for the
OpenDSC identity. Its managed service owns its subprocesses in a cgroup. The
runtime does not claim bounded termination during an uninterruptible kernel
wait. No persistent user unit was installed during development validation.

## F11 systemd lifecycle

Linux releases include `config/systemd/opendsc.service`, packaged with the
release and configured for `Type=notify`, `NotifyAccess=main`, and watchdog
notifications. Install the release under `/opt/opendsc`, provision the
`opendsc` account and its protected state directories, and point
`/opt/opendsc/current` at an immutable versioned release directory. Review the
unit before enabling it; its defaults include `WatchdogSec=30s` and
`TimeoutStopSec=360s`. The stop timeout must remain longer than the configured
drain maximum plus peer-disconnect and teardown budgets. Configure
`drain_timeout_ms` in the release application environment; it defaults to
30000 ms and is bounded to 1000..300000 ms.

The node sends `READY=1` only after committed configuration and required local
services/listeners are operational. Readiness does not depend on remote peer
connectivity. During stop, the node becomes unready, refuses new work, drains
requests, fails only deadline-pending requests with 3002, then performs
cause-2 DPR/DPA teardown. `opendsc:status/0` is a local core interface, not a
network health endpoint.

Backup credentials and artifacts are service-account owned. The key file
contains exactly 32 random bytes with mode `0600`; the output directory has
mode `0700` and resides outside both the release and repository; artifacts
have mode `0600`. The release-local `opendsc-backup` CLI creates online or
offline archives, verifies them without extraction, and restores them while
the application is stopped. Online backup waits no more than a fixed,
non-configurable 30 seconds for durable F10 state. Explicitly map external
certificate/key files with repeated `--external` options and preserve those
mappings for rollback. See [application lifecycle](operations/lifecycle.md)
and the [F11 validation quickstart](https://github.com/bertuola/OpenDSC/blob/main/specs/011-operational-lifecycle/quickstart.md).

Side-by-side upgrade and rollback use `scripts/interop/f11-lifecycle.sh`.
Keep release directories immutable and retain the prior release until
acceptance. The procedure records the verified backup and release versions in
a private state file, runs the supplied migration executable, waits for systemd
readiness, and restores the previous release/configuration on migration or
startup failure. Exercise this procedure only on a disposable node until the
F7 local synthetic shutdown/upgrade checks and F10 acceptance are recorded.

The delivered unit and local tests are not evidence of a real systemd-host
acceptance run. Independent-stack interoperability is optional. F11 remains
gated on the F7 local synthetic shutdown/upgrade scenarios and the F10
snapshot/restore boundary.

## F15 management service

The separately built management application is disabled by default and binds
plain HTTP unless `OPENDSC_MANAGEMENT_SCHEME=https` (release `scheme`) selects
HTTPS, which needs `OPENDSC_MANAGEMENT_CERTFILE` and `OPENDSC_MANAGEMENT_KEYFILE`;
enable with `OPENDSC_MANAGEMENT_ENABLED=true`. The default bind is loopback on
port 8443. Every plain HTTP bind is restricted to IPv4 loopback (127/8) or
IPv6 `::1`; non-loopback binds require HTTPS. Plain HTTP rejects all
Authorization headers and is limited to tokenless anonymous viewer reads;
use HTTPS for bearer credentials and privileged operations. Authentication is
optional by default (`OPENDSC_MANAGEMENT_AUTH=none`). With
`OPENDSC_MANAGEMENT_AUTH=token`, HTTPS,
F10 credential authority, and durable audit readiness are required before the
listener starts. Invalid TLS material always prevents startup. Listener and
adapter settings are cold and take effect only after management restart.

Provision initial administrator authority through the trusted local F10
bootstrap procedure. Use the CLI with a protected token file and the HTTPS
server certificate's trusted CA; do not pass tokens on command lines or use
bearer credentials over HTTP. Viewer, operator and administrator permissions are enforced by the
same operation boundary for REST and CLI. Configuration writes carry the
current version precondition. A cold candidate is reported as requiring a
restart and is not represented as active; uncertain outcomes must not be
blindly retried.

The F15 health routes report core liveness and readiness, independently of
remote peer connectivity; HTTP 200 readiness responses still require checking
the readiness field. Use `alarms active`, `alarms history` and the audited
operator acknowledgement command for alarm workflows. Configuration-version
inspection and rollback, backup listing/viewing, and administrator backup
creation are described in [application lifecycle](operations/lifecycle.md).
Management backup paths and keys are server-owned cold settings: provision the
configured key file with exactly 32 random bytes and mode `0600`, and the
protected backup directory with mode `0700`. REST never accepts filesystem
paths or key material. Management restore preserves F11's offline-only rule
and reports an incompatible running state without publishing files.

The management audit view is administrator-only and itself audited. Configure
retention for the dedicated journal independently of alarm history, and use
the native audit owner's reconciliation procedure for pending operation
outcomes; neither retention nor reconciliation is replaced by the HTTP API.
The repository's `specs/015-management-api-cli/contracts/operations.md` and
`specs/015-management-api-cli/quickstart.md` record the current provider
boundaries and acceptance status. Management release staging and deployed-host
acceptance remain incomplete.

For Ubuntu Server 26.04 lab host preparation, see the
[Ubuntu 26.04 guide](deployment-ubuntu-26.04.md).

For a fresh installation with administrator provisioning, durable auditing and
authenticated HTTPS, follow the
[first-installation HTTPS runbook](first-installation-https.md).
It also explains the Relx external-configuration requirement and the current
limitation on provisioning an administrator into existing managed state.
