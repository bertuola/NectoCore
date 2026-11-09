# Deployment

**Status:** F1 supports a plain OTP release; operating-system service
integration is not implemented. F11 completes this page.

Linux is the primary deployment target; Windows remains supported as a
secondary platform. This policy does not imply identical feature or release
guarantees, and platform-specific acceptance remains separate.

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

Windows remains a supported secondary application platform, but F5 is
explicitly disabled there with a diagnostic. No F5 handlers, timers or
environmental policy are installed, and durable history is not claimed.
This is a feature-specific limitation, not a withdrawal of Windows
application support. A pinned Linux release completed a full application
startup and shutdown against a transient sampler unit with the required
systemd properties; the runtime confirmed the F5 supervisor, store and manager
were running. No persistent user unit was installed or enabled, so
operator-provisioned persistent-unit and reboot acceptance remain open, as do
overall feature acceptance and general Linux alarm-source acceptance. The
project still does not provide an OpenDSC application service unit or general
OS service integration.

The sampler uses `/bin/df`, `/bin/sh`, GNU coreutils `timeout` and `head`,
util-linux `flock`, and a working systemd user manager and user bus for the
OpenDSC identity. Its managed service owns its subprocesses in a cgroup. The
runtime does not claim bounded termination during an uninterruptible kernel
wait. No persistent user unit was installed during development validation.

## Deferred to F11

F11 will document the delivered service-manager integration, readiness and
drain behavior, backup/restore, upgrades, and rollback. Those capabilities must
not be inferred from this page or from the current foreground release command.
