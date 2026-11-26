# Ubuntu Server 26.04 host preparation

This guide is for an **isolated lab** on bare metal or a VM. OpenDSC is a
learning project, not intended for production networks. Ubuntu 26.04 amd64 is
the initial native-build target, not an accepted deployment: no 26.04 release,
complete native inventory or clean all-group audit is established. F10
acceptance and F11 systemd-host and shutdown/upgrade evidence remain open.
Do not interpret these instructions as production certification. See
[release status](development/releasing.md) and [deployment](deployment.md).

## Install and prepare the host

1. Obtain the Ubuntu Server 26.04 LTS amd64 image from Ubuntu and verify it
   using Ubuntu's published checksums and signature. Follow the
   [Ubuntu Server installation tutorial](https://ubuntu.com/server/docs/tutorial/basic-installation/)
   for bare metal or mount the verified image in a VM. Select the intended
   disk, hostname, administrative account, time zone and networking. Enable
   SSH only if required and retain physical or hypervisor console access.
2. Log in using the administrator account, apply Ubuntu security updates,
   reboot if required and verify the host and service clock. The following
   is host administration practice, not an OpenDSC acceptance test:

   <!-- example: manual; reason: host updates change the operator's installed system. -->
   ```sh
   sudo apt update
   sudo apt upgrade
   cat /etc/os-release
   uname -m
   getconf GNU_LIBC_VERSION
   systemctl --version
   ```

3. Confirm Ubuntu 26.04, `x86_64` for the initial amd64 native-builder target,
   systemd as the service manager, and glibc **2.43 or newer**. The glibc
   minimum is necessary but does not prove that the remaining native
   libraries, runtime helpers, package inventory or release are compatible.
   Record the host and artifact versions and investigate any missing library
   or failed prerequisite instead of treating startup as proof of support.
4. As recommended host practice, use a dedicated network, restrict
   administration and peer traffic to known sources, protect SSH keys and
   console access, keep packages patched, configure time synchronization and
   monitor free space. Plan persistent storage for configuration, alarms,
   audit and protected backups. Apply firewall changes only after confirming
   console recovery.

## Networking

Use Ubuntu's [network configuration guidance](https://ubuntu.com/server/docs/explanation/networking/configuring-networks/)
to assign the lab's addresses, routes and DNS. Verify interface names, address
assignment and route selection with `ip address` and `ip route` before
starting OpenDSC. TCP listener port 3868 is the sample default, not an
instruction to expose it publicly; allow only the actual configured TCP/SCTP
ports and trusted peers. Keep the sample loopback address for a local test.
The sample also contains an illustrative SCTP listener address: remove or
replace it with an actual local address before starting, or use an empty
`global.sctp_listeners` in `diameter.json` when SCTP is unused. It requires an OTP
build and Linux kernel support. See [configuration](configuration.md).

OpenDSC peer admission is not a substitute for a network security boundary.
Review the [threat model](security/threat-model.md) and the configured peer
identities and source addresses. The optional management listener is disabled
by default, uses HTTPS, and defaults to loopback; management release staging
and deployed-host acceptance remain incomplete.

### Optional: nmstate

[nmstate](https://nmstate.io/) is operator tooling for declarative **host**
network configuration. OpenDSC does not invoke it and does not require it.
Upstream requires a running NetworkManager 1.40 or newer; additional features
can have further dependencies. Check which tool owns each interface first:
Ubuntu Server commonly uses Netplan with systemd-networkd, and changing the
renderer or bringing an interface under NetworkManager can disrupt networking.
Avoid competing managers and do not assume nmstate manages interfaces outside
NetworkManager. Establish and test the ownership transition on a disposable
host before applying it to an existing one.

Ubuntu's [resolute package-name search](https://packages.ubuntu.com/search?keywords=nmstate&searchon=names&suite=resolute&section=all)
returned no `nmstate` package. Recheck the enabled repositories and current
availability; do not assume `apt install nmstate` works. Upstream describes
[installation options](https://nmstate.io/user/install.html), including
source installation, but an Ubuntu 26.04 installation or integration has not
been validated by OpenDSC. Assess provenance, dependencies, maintenance and
the impact on existing network management before installing anything.

If an operator has independently provisioned a suitable nmstate installation:

1. Ensure out-of-band console access and back up the existing Netplan,
   NetworkManager and other relevant network configuration to protected
   storage. Record `nmstatectl show`, addresses, routes and DNS; observed
   state is not a substitute for those configuration backups.
2. Prepare and review a desired-state file using the upstream
   [API and examples](https://nmstate.io/devel/yaml_api.html). Check interface
   ownership, addresses, routes and DNS against the intended topology. Try
   the change on a disposable host first; do not disable verification.
3. Follow the upstream [CLI transaction procedure](https://nmstate.io/cli_guide.html):
   use `nmstatectl apply --no-commit --timeout <seconds> <state-file>` with
   appropriate privileges, capture the returned checkpoint, and verify
   connectivity, routes and DNS from the console and a separate session.
   Commit the checkpoint only after verification, or roll it back explicitly.
   Uncommitted checkpoints time out and roll back; a checkpoint is not a
   replacement for a tested backup or console recovery.

## Prepare an OpenDSC lab release

There is no published accepted release to download. On Linux for the target
architecture, build a reviewed checkout using the exact OTP and rebar3 pins
and the procedure in [installation](installation.md). The release is assembled
under `_build/default/rel/opendsc` and includes ERTS; a local build is not an
accepted release or a substitute for native inventory and audit evidence.
Do not build a Linux deployment artifact on Windows.

For an isolated host, copy the reviewed release tree to a new versioned
directory under `/opt/opendsc`, verify its provenance and integrity against the
build evidence, and keep it immutable after staging. Point
`/opt/opendsc/current` to that directory. Do not copy release files into
mutable state directories or overwrite a previous release in place. The
packaged unit expects `bin/opendsc foreground` at the `current` path.

Provision a dedicated `opendsc` system account and group; do not run the
application as root. The [configuration reference](configuration.md)
requires the peer file to be service-account-owned mode `0600`, and the
configuration state and alarm history parent directories to be owned by that
account with mode `0700`. Provision the sample paths outside the release,
including `/etc/opendsc/diameter.json`, `/var/lib/opendsc/config` and
`/var/lib/opendsc/alarm-history.bin`'s parent. Protect bootstrap and Erlang
distribution credentials and ensure the service can read its configuration.
Set the actual identity, addresses, peer file and state paths for the lab;
do not use example addresses unchanged.

The checked-in bootstrap defaults `backup_bootstrap_file` to
`/etc/opendsc/sys.config`. Ensure that it names the **same file actually
loaded by the service**. The repository's isolated management-release
fixture uses a systemd drop-in setting
`Environment=RELX_CONFIG_PATH=/etc/opendsc/sys.config`; validate that choice
for the candidate release before relying on backups. Follow
[configuration](configuration.md) for all required settings. For backup,
provision a service-account-owned directory mode `0700` outside the release
and repository and a service-account-owned key file containing exactly 32
random bytes with mode `0600`.

## Prepare systemd and start

The repository supplies the F11 `config/systemd/opendsc.service`, but
deployed-host acceptance is still open. Review it and its startup and stop
timeouts before installation. As root, install the unit and **all** audit
namespace and socket files in the locations specified by
[logging and audit installation](operations/logging.md); the main service
requires the audit namespace service and socket even when management is
disabled. Run `systemctl daemon-reload` after installing the files. Review
audit retention, permissions and available space.

F5 requires a private alarm-history directory and an independently supervised
per-history sampler **before** OpenDSC starts. As the `opendsc` identity, with
its working systemd user manager and user bus, run the release's
`bin/install-opendsc-disk-sampler` with the exact configured absolute history
path. It installs and starts a user unit and reports its name; check that
unit is active. The service must survive as long as OpenDSC requires it,
including after reboot if unattended operation is intended. User-manager
startup without an interactive session was not established by the documented
WSL test; validate that arrangement on the isolated target. See the
[F5 requirements](deployment.md#f5-alarm-management), including helper
programs, mount and lock restrictions. Startup fails closed if the sampler is
unavailable.

Only after these prerequisites and configuration are checked, start the unit
on the isolated host and inspect its state and logs:

<!-- example: manual; reason: starting a system service requires a prepared isolated host. -->
```sh
sudo systemctl start opendsc.service
systemctl status opendsc.service
journalctl -u opendsc.service -b --no-pager
```

The unit uses `Type=notify`; readiness follows committed configuration and
local listener startup, not remote peer connectivity. Check listener
addresses and ports, audit and sampler status, and test with authorized
synthetic peers. A disconnected peer does not alone imply local unready
status. Examine errors rather than repeatedly restarting or exposing ports.
Enable startup at boot only after separately validating the user-manager,
sampler, audit dependencies and startup ordering on the target.

## Backup, upgrades and recovery

Follow [application lifecycle](operations/lifecycle.md) for protected backup,
verification and offline-only restore. Map external certificate/key files
explicitly and preserve their mappings. Backups exclude live transactions and
peer state; protect the key separately and test recovery on a disposable host.
Retain the previous immutable release and a verified backup before attempting
a change. The repository's side-by-side upgrade and rollback procedure remains
an isolated-node exercise until the F7 local synthetic shutdown/upgrade
checks and F10 acceptance are recorded. Do not infer seamless upgrade, a
successful restore or general deployment support from this guide.
