# Deployment

**Status:** F1 supports a plain OTP release; operating-system service
integration is not implemented. F11 completes this page.

## Supported platform policy

Linux is the only supported deployment target. Build and validate releases on
Linux for the target architecture with the pinned toolchain. Windows
deployment, Windows release assets, Windows-specific installation/runbooks
and cross-platform feature parity are not acceptance requirements.

This policy supersedes earlier secondary-platform support wording in feature
artifacts. Historical Windows validation records and existing compatibility
code or defensive unsupported-platform diagnostics are retained; they do not
establish supported deployment or replace Linux evidence. Optional Windows
development checks are not release blockers. Linux feature, interoperability,
service/reboot and release gates still require their own evidence; narrowing
platform scope does not complete any of them.

## Current F1 behavior

Build a release on Linux for the target architecture. Start the generated
release in the foreground with its `bin/opendsc foreground` command. The F1
application stops its peer activity within a bounded shutdown path and sends
the configured stop disconnect cause to connected peers.

This is not a systemd unit or a production deployment recipe. The project is a
learning project and is not intended for production networks. Use the
[configuration reference](configuration.md) for the current startup settings.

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

## Deferred to F11

F11 will document the delivered service-manager integration, readiness and
drain behavior, backup/restore, upgrades, and rollback. Those capabilities must
not be inferred from this page or from the current foreground release command.
