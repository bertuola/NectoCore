# Installation and configuration

This is the single guide for local setup, first installation, HTTPS management,
host preparation, deployment prerequisites, configuration and audit operations.
OpenDSC is a learning project; these instructions are not a production-readiness
claim. Use a reviewed checkout and an isolated lab.

## Contents

- [Release status](#release-status) and [supported platforms](#supported-platform-policy)
- [Required build environment](#required-build-environment)
- [Ubuntu Server 26.04 host preparation](#ubuntu-server-2604-host-preparation)
- [First installation: manual HTTPS procedure](#first-installation)
- [Guarded first-installation script](#guarded-first-installation-script)
- [Development and CLI](#development-and-cli)
- [Configuration reference](#configuration-reference)
- [Deployment reference: alarms, lifecycle and management](#deployment-reference)
- [General logs and the F15 audit journal](#general-logs-and-the-f15-audit-journal)

For a new host, prepare its toolchain and operating system, then choose either
the manual first-installation procedure or the guarded script, not both.
Configuration and audit reference sections explain the same installation's
settings and failure boundaries; they are not alternative bootstrap procedures.

## Release status

No published accepted OpenDSC release is claimed here. A working branch or a
successful local build is not an accepted distribution. Consult the
[README status table](../README.md#status) and
[release evidence](development/releasing.md) for current scope and remaining
gates; dated feature evidence below is not a new whole-release acceptance claim.
Synthetic loopback tests do not establish external interoperability, deployed
systemd-host acceptance or production suitability. Independent-stack
interoperability is optional.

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

## Required build environment

Use the versions in `.tool-versions`:

- Erlang/OTP 29.1.2
- rebar3 3.28.0
- Elixir/Mix 1.20.5 for the separately built management application
- Linux for deployment and release builds, matching the target architecture

A source checkout needs network access only when dependencies must be restored.
Use an isolated loopback environment for development tests; no external Diameter
peer is needed. Native release/platform requirements are described above.

Verify the repository's exact OTP pin and inspect the rebar3/ERTS versions
before building. Run `rebar3 version` to inspect the installed rebar3 and ERTS
versions after the pin check:

<!-- example: shell; reason: verifies the pinned OTP and rebar toolchain -->
```sh
escript scripts/check_otp.escript
```

The first command must succeed with the pinned OTP 29.1.2. Rebar3's version
output includes its version and ERTS. Do not use a newer OTP runtime to produce
a release. The latest-29 compatibility lane is advisory and is not the shipping
baseline.

## Ubuntu Server 26.04 host preparation

This guide is for an **isolated lab** on bare metal or a VM. OpenDSC is a
learning project, not intended for production networks. Ubuntu 26.04 amd64 is
the initial native-build target, not an accepted deployment: no 26.04 release,
complete native inventory or clean all-group audit is established. F10
acceptance and F11 systemd-host and shutdown/upgrade evidence remain open.
Do not interpret these instructions as production certification. See
[release status](development/releasing.md) and [deployment](#deployment-reference).

### Install and prepare the host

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

### Networking

Use Ubuntu's [network configuration guidance](https://ubuntu.com/server/docs/explanation/networking/configuring-networks/)
to assign the lab's addresses, routes and DNS. Verify interface names, address
assignment and route selection with `ip address` and `ip route` before
starting OpenDSC. TCP listener port 3868 is the sample default, not an
instruction to expose it publicly; allow only the actual configured TCP/SCTP
ports and trusted peers. Keep the sample loopback address for a local test.
Inbound SCTP peers specify their own local addresses and port. SCTP requires an
OTP build and Linux kernel support. See [configuration](#configuration-reference).

OpenDSC peer admission is not a substitute for a network security boundary.
Review the [threat model](security/threat-model.md) and the configured peer
identities and source addresses. The optional management listener is disabled
by default and defaults to loopback. The first-installation procedure explicitly
selects HTTPS and mandatory tokens; plain HTTP is a separate, loopback-only,
anonymous-viewer mode, never a transport for credentials. Deployed-host acceptance
remains separate.

#### Optional: nmstate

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

### Service account and artifact preparation

Provision a dedicated `opendsc` system account and group; do not run the node
as root. Preserve an existing account's home and configuration. Protect bootstrap
and Erlang distribution credentials, and provide the account's working systemd
user manager/bus for the independent sampler. A service-only identity need not
be granted sudo: the manual procedure separates administrator and service-account
operations.

Verify release provenance and integrity against the build evidence. Keep versioned
release trees immutable and separate from mutable configuration, alarm history,
audit and backup storage. The numbered procedure below specifies the protected
paths, ownership, explicit external bootstrap and backup key. Do not copy release
artifacts into mutable state or overwrite a previous release in place.

## First installation

Follow this manual procedure in order, or use
[guarded automation](#guarded-first-installation-script) instead of its manual
provisioning. Do not run both installation paths.

**Scope: a genuinely new installation, before its first application startup.**
Do not use it to reset an existing node, recreate a missing audit counter, or
replace existing configuration/history. There is no supported procedure here
for adding an administrator to an already managed, credential-empty node.
Existing installations require a separate, reviewed recovery procedure;
do not reinitialize them using the fresh-install steps below.

Run sections in order and **stop at the first unexpected error**. Commands
with `sudo` change the host and require deployment-administrator review.
None of these commands should be run against the existing lab's state simply
to make a PUT succeed.

### 1. Prerequisites and example paths

Use the [required build environment](#required-build-environment) and review
the [supported platform policy](#supported-platform-policy). The verified audit
baseline is systemd 255.

Install the required host tools: OpenSSL, Python 3, curl, iproute2 (`ss`),
util-linux (`flock`), GNU coreutils, and the native helpers listed under
[F5 alarm management](#f5-alarm-management). SCTP additionally needs an SCTP-capable OTP
build and kernel support.

This guide assumes the `opendsc` OS user/group already exist, with a working
systemd user manager for the separate disk sampler. Use that account for
commands labeled **as opendsc**. Preserve its existing home directory and
account configuration. Do not run the Erlang node as root.

| Purpose | Example |
|---|---|
| Reviewed source checkout | `/home/opendsc/workspace/OpenDSC` |
| Installed release | `/opt/opendsc/releases/0.1.0-local` |
| Current-release symlink | `/opt/opendsc/current` |
| External bootstrap file | `/etc/opendsc/sys.config` |
| Initial seed, later manager-owned primary | `/etc/opendsc/diameter.json` |
| Managed configuration/history | `/var/lib/opendsc/config` |
| Separate token files | `/var/lib/opendsc/credentials` |
| TLS certificate/key | `/etc/opendsc/tls/management.crt`, `management.key` |
| Management URL | `https://localhost:8443` |

Use a different, new release directory for a different build. The examples
bind HTTPS to IPv4 loopback; clients below use `--resolve` to select that
address while validating the certificate's `localhost` name.

### 2. Establish that this is a fresh installation

Before provisioning anything:

1. Verify independently that this installation has no prior configuration,
   credential authority, audit counter or audit history to preserve.
2. Stop any existing `opendsc.service`, and gracefully stop any foreground
   OpenDSC/IEx instance. Installing systemd does not stop a foreground node.
3. If primary/history/last-known-good or audit state already exists, stop this
   runbook. Do not remove those files or initialize over them.

A missing file or empty journal is **not proof** of a fresh installation.
Initializing the audit sequence is not a recovery procedure.

### 3. Build and install the current release

As the build account, from the reviewed checkout:

<!-- example: manual; reason: builds and installs a reviewed local release. -->
```sh
cd /home/opendsc/workspace/OpenDSC
escript scripts/check_otp.escript
rebar3 version
mix --version
rebar3 compile
rebar3 release
```

Release hooks build/stage the management application and both CLI helpers.
Require a zero exit status, `Release successfully assembled`, and successful
post-hooks; a success message before a failed post-hook is insufficient.
`Source code not found` assembly warnings concern source packaging, not
necessarily missing runtime BEAM modules. Investigate other errors separately.
Do not reuse an old release merely because its launcher exists.

Install into a **new destination**; verify both destinations below are absent
first. These commands are not an upgrade procedure:

<!-- example: manual; reason: installs fresh release artifacts and a current-release symlink. -->
```sh
(
set -eu
sudo install -d -o root -g root -m 0755 /opt/opendsc/releases
sudo test ! -e /opt/opendsc/releases/0.1.0-local
sudo test ! -L /opt/opendsc/releases/0.1.0-local
sudo test ! -e /opt/opendsc/current
sudo test ! -L /opt/opendsc/current
sudo cp -a _build/default/rel/opendsc /opt/opendsc/releases/0.1.0-local
sudo chown -R root:root /opt/opendsc/releases/0.1.0-local
sudo ln -s /opt/opendsc/releases/0.1.0-local /opt/opendsc/current
)
```

Keep releases immutable after installation. Operational state belongs outside
the release directory.

### 4. Prepare protected directories

For the independently verified fresh installation only:

<!-- example: manual; reason: prepares private service-account directories. -->
```sh
sudo install -d -o opendsc -g opendsc -m 0700 \
  /etc/opendsc /etc/opendsc/tls \
  /var/lib/opendsc /var/lib/opendsc/config \
  /var/lib/opendsc/credentials /var/lib/opendsc/backups \
  /var/lib/opendsc/captures
```

The configuration manager must be able to publish files atomically in its
primary directory. A writable primary file inside a non-writable directory
is insufficient. Do not change ownership of `/etc` or `/var/lib` themselves.

### 5. Provision the first administrator in the initial seed

Do this **before the first OpenDSC start**. There is no default administrator.
An empty credential authority is valid for read-only access but cannot
bootstrap itself through authenticated REST operations.

The following offline Python example, **run as opendsc**, creates:

- A new random administrator token in an exclusive mode-0600 file.
- A schema-1 seed containing required Diameter globals and only the token's
  SHA-256 digest.
- A separate, exclusive 32-byte F11 backup key.

It intentionally starts with no peers. Add reviewed peer definitions through
the API after management is working. It refuses existing target files and a
nonempty configuration-state directory; those checks supplement, but do not
replace, the independent freshness assessment.

Review the example `global` identities and timers before running it.
All seven members are required, even with no peers; use JSON strings for
identities and integers for timers. These settings do not belong in `sys.config`.

<!-- example: manual; reason: creates initial credentials and seed only for a verified fresh installation. -->
```sh
python3 - <<'PY'
import base64
import hashlib
import json
import os
from pathlib import Path
import secrets
import time

os.umask(0o077)
primary = Path("/etc/opendsc/diameter.json")
token_file = Path("/var/lib/opendsc/credentials/admin.token")
backup_key = Path("/var/lib/opendsc/backup.key")
state = Path("/var/lib/opendsc/config")
targets = (primary, token_file, backup_key)
if any(p.exists() or p.is_symlink() for p in targets) or any(state.iterdir()):
    raise SystemExit("Refusing existing installation artifacts; do not reset them.")

token = base64.urlsafe_b64encode(secrets.token_bytes(32)).rstrip(b"=")
document = {
    "schema_version": 1,
    "global": {
        "origin_host": "opendsc.example.net",
        "origin_realm": "example.net",
        "vendor_id": 10415,
        "tc_ms": 30000,
        "tw_ms": 30000,
        "capx_timeout_ms": 5000,
        "dpa_timeout_ms": 2000,
    },
    "peers": [],
    "management_users": [{
        "user_id": "admin",
        "role": "administrator",
        "enabled": True,
        "tokens": [{
            "token_id": "initial-admin",
            "token_digest": hashlib.sha256(token).hexdigest(),
            "created_at": int(time.time()),
        }],
    }],
}
contents = (
    (token_file, token),
    (backup_key, secrets.token_bytes(32)),
    (primary, (json.dumps(document, indent=2) + "\n").encode()),
)
for path, data in contents:
    with path.open("xb") as output:
        output.write(data)
        output.flush()
        os.fsync(output.fileno())
for parent in {p.parent for p in targets}:
    fd = os.open(parent, os.O_RDONLY | os.O_DIRECTORY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)
print("Initial seed, protected token file and backup key created.")
PY
```

If interrupted, preserve any artifacts already created and investigate; this
example is not a transactional recovery tool. Never print the token, put it in
shell arguments/environment, paste it into chat, or commit it to source control.
Back up token files and backup keys separately under appropriate protection.

Do not put `version`, `history` or `sha256` publication metadata in this seed.
After startup the manager owns the primary, immutable versions and
last-known-good state. Never manually edit their digests or history metadata.

If an older copy of this example created a seed without `global`, stop rather
than rerunning provisioning. Renaming `peers.json` to `diameter.json` does not
add globals or migrate retained versions/LKG. Existing managed state requires
the [reviewed offline globals preparation](#authoritative-diameter-globals),
where applicable, not deletion or metadata editing. A new administrator seed
beside existing managed history is not a fresh installation; reconcile its
configuration and credential authority before attempting recovery.

### 6. Install HTTPS material

For a real deployment, use a certificate issued by your trusted CA. Its SAN
must cover the DNS name or IP used by clients. Install the leaf/chain and
matching **unencrypted** private key as regular, non-symlink, single-link PEM
files readable by `opendsc`; the private key must be mode 0600. Each PEM is
limited to 64 KiB and the chain to 16 certificates.

For a local lab only, generate a fresh self-signed certificate **as opendsc**.
Do not overwrite existing TLS material:

<!-- example: manual; reason: generates local-lab TLS material, not a production CA. -->
```sh
(
set -eu
test ! -e /etc/opendsc/tls/management.key
test ! -L /etc/opendsc/tls/management.key
test ! -e /etc/opendsc/tls/management.crt
test ! -L /etc/opendsc/tls/management.crt
(
  umask 077
  openssl req -x509 -newkey rsa:3072 -sha256 -nodes -days 30 \
    -keyout /etc/opendsc/tls/management.key \
    -out /etc/opendsc/tls/management.crt \
    -subj '/CN=localhost' \
    -addext 'subjectAltName=DNS:localhost,IP:127.0.0.1' \
    -addext 'basicConstraints=critical,CA:FALSE' \
    -addext 'keyUsage=critical,digitalSignature,keyEncipherment' \
    -addext 'extendedKeyUsage=serverAuth'
)
chmod 0600 /etc/opendsc/tls/management.key
chmod 0644 /etc/opendsc/tls/management.crt
)
```

Use this lab certificate as the explicit client trust anchor, not `curl -k`.
Distribute only its public certificate to clients that need it. Never distribute
the private key. The listener serves TLS 1.3 only.

### 7. Configure the external Erlang bootstrap file

Copy the reviewed source configuration as a starting point, without overwriting
an existing installation's file:

<!-- example: manual; reason: installs the fresh external bootstrap configuration. -->
```sh
(
set -eu
sudo test ! -e /etc/opendsc/sys.config
sudo test ! -L /etc/opendsc/sys.config
sudo install -o opendsc -g opendsc -m 0600 \
  releases/dra/sys.config /etc/opendsc/sys.config
sudoedit /etc/opendsc/sys.config
)
```

Preserve the other application entries, including the logger and systemd
configuration. Review `global` in `/etc/opendsc/diameter.json` for identities,
addresses, listeners and timers; `sys.config` retains these absolute paths:

| Core setting | Value used by this runbook |
|---|---|
| `diameter_file` | `/etc/opendsc/diameter.json` |
| `config_state_dir` | `/var/lib/opendsc/config` |
| `alarm_history_path` | `/var/lib/opendsc/alarm-history.bin` |
| `backup_directory` | `/var/lib/opendsc/backups` |
| `backup_key_file` | `/var/lib/opendsc/backup.key` |
| `backup_bootstrap_file` | `/etc/opendsc/sys.config` |
| `capture_directory` | `/var/lib/opendsc/captures` |

Keep the core's required capture quota and other validated settings.
For example, the lab's Diameter identity is
`dra01.epc.mnc001.mcc001.3gppnetwork.org`, not the sample `opendsc.example.net`;
its bind addresses must actually exist on that host.

**Replace** any existing `opendsc_management` application entry with the
following; do not add duplicate entries. This is one entry inside the outer
Erlang list, separated from adjacent entries with commas:

<!-- example: illustrative; reason: this is an application entry, not a complete sys.config file. -->
```erlang
{opendsc_management, [
    {enabled, true},
    {scheme, <<"https">>},
    {auth, <<"token">>},
    {bind_address, <<"127.0.0.1">>},
    {port, 8443},
    {certfile, <<"/etc/opendsc/tls/management.crt">>},
    {keyfile, <<"/etc/opendsc/tls/management.key">>}
]}
```

The binaries (`<<"...">>`) matter: Elixir string settings are not Erlang
character lists. Use a valid external bind IP and corresponding certificate
SAN if remote HTTPS access is required; also review the firewall and exposure.
There is no second plaintext listener on port 8443 after selecting HTTPS.

**Relx versus Mix:** `apps/nf/opendsc_management/config/runtime.exs` parses
`OPENDSC_MANAGEMENT_*` variables during Mix startup. The currently staged Relx
release does not run that provider. Setting those variables in a systemd unit
alone does **not** enable or configure this release. Use the explicit
`opendsc_management` entry and `RELX_CONFIG_PATH` below.

### 8. Install audit and application systemd units

Before starting OpenDSC, verify that `/`, `/var`, `/var/log` and
`/var/log/journal` are real root-owned directories with no group/other write
bits. Inspect them with `stat -c '%F %a %U:%G %n' / /var /var/log /var/log/journal`.
Some hosts create `/var/log` as `root:syslog` mode `0775`; native audit rejects
that writable ancestor even when the namespace itself is protected and
`journalctl --verify` succeeds. The deployment administrator must review other
logging services before removing its group-write bit (`sudo chmod g-w /var/log`
for that exact case). This changes host-wide directory permissions; do not
apply it blindly on a shared host, recursively chmod log files, or weaken the
native audit guard. Stop the application restart loop while correcting it.

Persist the reviewed permission correction before relying on reboot startup.
Ubuntu's `/usr/lib/tmpfiles.d/00rsyslog.conf` can contain
`z /var/log 0775 root syslog -`, which restores group-write at boot and undoes
a one-time chmod. Inspect the effective rules with
`systemd-tmpfiles --cat-config`. For this exact vendor rule, copy the complete
vendor file to `/etc/tmpfiles.d/00rsyslog.conf` and change only that rule to
`z /var/log 0755 root syslog -`; preserve every other rule. The local file must
be root-owned, mode 0644, and its directory protected. Do not overwrite an
existing local policy without review. A same-named `/etc` file takes precedence
over the vendor file; adding a differently named rule may not override it.
Apply with `sudo systemd-tmpfiles --create /etc/tmpfiles.d/00rsyslog.conf`,
then verify `/var/log` is 0755 and start OpenDSC. Confirm rsyslog can still
create/rotate its required log files and check both services after the next
reboot. The vendor deliberately grants syslog directory write access: this
host-wide change requires administrator review, not a blanket chmod.

As the deployment administrator, from the source checkout:

<!-- example: manual; reason: installs reviewed systemd units and starts audit infrastructure. -->
```sh
sudo install -o root -g root -m 0644 \
  releases/dra/systemd/opendsc.service \
  releases/dra/systemd/opendsc-audit-sync.socket \
  releases/dra/systemd/opendsc-audit-sync@.service \
  /etc/systemd/system/
sudo install -o root -g root -m 0644 \
  releases/dra/systemd/journald@opendsc-audit.conf \
  /etc/systemd/journald@opendsc-audit.conf
sudo install -D -o root -g root -m 0644 \
  releases/dra/systemd/systemd-journald@opendsc-audit.service.d/10-opendsc.conf \
  /etc/systemd/system/systemd-journald@opendsc-audit.service.d/10-opendsc.conf
sudo systemctl daemon-reload
sudo systemctl start systemd-journald@opendsc-audit.service
sudo systemctl enable --now opendsc-audit-sync.socket
```

The namespace drop-in preserves restricted group readability across journal
rotation. The broker grants only fixed-namespace synchronization through a
root-owned mode-0660 socket. Review the independent retention/space limits in
[Logging and audit operations](#general-logs-and-the-f15-audit-journal).

Do **not** add `LogNamespace=opendsc-audit` to `opendsc.service`; general logs
must remain separate. Do not broadly grant journal-control access or relax
permissions as an audit workaround.

Configure the main service:

<!-- example: manual; reason: opens the systemd override for the deployment operator. -->
```sh
sudo systemctl edit opendsc.service
```

The normal installed release uses the shipped `ExecStart` path. Add:

<!-- example: illustrative; reason: this is the installed-release systemd drop-in content. -->
```text
[Service]
Environment=RELX_CONFIG_PATH=/etc/opendsc/sys.config
```

For a **development checkout instead of the installed release**, use this
alternative drop-in, adapting the paths and rebuilding before each deployment:

<!-- example: illustrative; reason: alternative development-only systemd drop-in content. -->
```text
[Service]
Environment=RELX_CONFIG_PATH=/etc/opendsc/sys.config
WorkingDirectory=/home/opendsc/workspace/OpenDSC
ExecStart=
ExecStart=/home/opendsc/workspace/OpenDSC/_build/default/rel/opendsc/bin/opendsc foreground
```

The empty `ExecStart=` is required to replace the inherited command. Keep
`Type=notify`, `User=opendsc`, `Group=opendsc`, the watchdog and shutdown budget.
The launcher changes into the release root, so `WorkingDirectory` alone does
not select your source `sys.config`. The explicit absolute `RELX_CONFIG_PATH`
does. Do not start the main application yet.

### 9. Prepare the separate F5 disk sampler

F5 requires the independently supervised sampler before the application can
start. In a login session with a working `opendsc` systemd user manager,
**as opendsc**, run:

<!-- example: manual; reason: installs the independently supervised per-history disk sampler. -->
```sh
/opt/opendsc/current/bin/install-opendsc-disk-sampler \
  /var/lib/opendsc/alarm-history.bin
```

For checkout deployment, use that release's installer instead. The installer
refuses incompatible existing units; do not bypass that refusal. Ensure this
user service is available at boot if the main system service starts at boot.
An administrator may need to explicitly authorize lingering for the existing
account so its user manager starts without an interactive login:

<!-- example: manual; reason: enables boot persistence for the reviewed service account's user manager. -->
```sh
sudo loginctl enable-linger opendsc
systemctl status "user@$(id -u opendsc).service" --no-pager
```

Verify the user manager and per-history sampler are active before enabling the
main service. Running the installer through plain `sudo -u` without the correct
user bus/runtime environment is insufficient; use the working user session
described above. See [Deployment](#f5-alarm-management).
Do not replace an already active sampler or its permanent lock inode.

### 10. Provision the audit sequence once

This section is **only** for the independently verified fresh audit installation.
The main application and any other OpenDSC/audit owners must still be stopped.
The audit journal/broker services may be running.

As `opendsc`, use the **same current release** that the service will start:

<!-- example: manual; reason: provisions the fresh-only durable audit sequence while the application is stopped. -->
```sh
erl -noshell \
  -pa /opt/opendsc/current/lib/opendsc-0.1.0/ebin \
  -eval '
    {ok, _} = application:ensure_all_started(crypto),
    case opendsc_config_store:provision_audit_sequence(
        "/var/lib/opendsc/config",
        code:lib_dir(opendsc)) of
      ok ->
        io:format("Audit sequence provisioned.~n"),
        halt(0);
      Error ->
        io:format(standard_error, "Provisioning failed: ~p~n", [Error]),
        halt(1)
    end.'
```

Adapt the application-version directory if it is not `0.1.0`. For the checkout
alternative, replace `-pa` with the absolute path to its release's core `ebin`.
Use the pinned OTP runtime, not a different system Erlang.

Require successful completion. Never remove/reset an existing counter or retry
after a partial failure by recreating the file. Preserve it across restarts.
Configuration backup inventory does not include this counter; do not restore an
older counter or add it as an arbitrary external configuration-backup file.
Lost/rolled-back audit sequence recovery is not implemented.

### 11. Start and verify the HTTPS service

Only after all previous sections succeeded:

<!-- example: manual; reason: starts the configured application and checks host listeners. -->
```sh
sudo systemctl daemon-reload
sudo systemctl start opendsc.service
systemctl status opendsc.service --no-pager
ss -ltn 'sport = :8443'
```

Expect a listener on `127.0.0.1:8443`. Diameter listeners on 3868/3869 alone do
not prove that management started. With `auth=token`, missing credentials,
unhealthy auditing or invalid TLS material must prevent listener startup.

As `opendsc`, this read-only diagnostic returns no tokens or digests:

<!-- example: manual; reason: checks public readiness metadata on the running release. -->
```sh
/opt/opendsc/current/bin/opendsc eval \
  '#{authority => opendsc_config:management_status(), audit_budget => opendsc_audit:timeout()}.'
```

Expect `provisioned => true` and a successful audit budget result. The budget
result identifies a recovered audit owner; it is not proof that the journal
can never fail later.

### 12. Verify HTTPS and perform authenticated REST requests

First check the listener's TLS trust and hostname without sending a token:

<!-- example: manual; reason: checks HTTPS trust and an audited unauthenticated rejection on the installed node. -->
```sh
curl --silent --show-error --noproxy '*' \
  --resolve localhost:8443:127.0.0.1 \
  --cacert /etc/opendsc/tls/management.crt \
  --output /dev/null --write-out '%{http_code}\n' \
  https://localhost:8443/v1/health/live
```

Expect **401**, not a TLS error or 503. With mandatory authentication, 401
confirms the HTTPS request reached the authentication boundary; rejection
itself requires auditing. It is not a successful health response.

To keep the bearer out of shell arguments, create an exclusive protected curl
configuration **as opendsc**. This file is another copy of the secret: protect
it like the token, never print it, and replace it securely when rotating tokens.

<!-- example: manual; reason: prepares a private curl configuration without exposing the bearer in process arguments. -->
```sh
python3 - <<'PY'
import os
from pathlib import Path
import re

os.umask(0o077)
directory = Path("/var/lib/opendsc/credentials")
token = (directory / "admin.token").read_text(encoding="ascii")
if re.fullmatch(r"[A-Za-z0-9_-]{43}", token) is None:
    raise SystemExit("Invalid protected token-file format.")
with (directory / "admin.curl").open("x", encoding="ascii") as output:
    output.write('header = "Authorization: Bearer ' + token + '"\n')
    output.flush()
    os.fsync(output.fileno())
PY
```

Never use curl verbose/trace output with credentials or expand the token into
`-H "Authorization: Bearer ..."` on a command line. Create a private working
directory for the following response files; the bearer remains in `admin.curl`.

<!-- example: manual; reason: performs authenticated HTTPS reads with explicit CA trust. -->
```sh
umask 077
mkdir -m 0700 /var/lib/opendsc/credentials/rest-check
cd /var/lib/opendsc/credentials/rest-check
curl --silent --show-error --fail-with-body --noproxy '*' \
  --resolve localhost:8443:127.0.0.1 \
  --cacert /etc/opendsc/tls/management.crt \
  --config /var/lib/opendsc/credentials/admin.curl \
  https://localhost:8443/v1/health/live
curl --silent --show-error --fail-with-body --noproxy '*' \
  --resolve localhost:8443:127.0.0.1 \
  --cacert /etc/opendsc/tls/management.crt \
  --config /var/lib/opendsc/credentials/admin.curl \
  --dump-header configuration.headers --output configuration.json \
  https://localhost:8443/v1/configuration
```

Require HTTP 200. Inspect `/v1/health/ready` separately: require its readiness
field to be `ready`, not just HTTP 200. Configuration exports must not contain
`management_users` or token digests. Only after HTTPS verification and separate
validation of audit, user-manager and sampler startup ordering on this target
should the deployment administrator run `sudo systemctl enable opendsc.service`.
A disconnected remote peer alone does not make the local service unready.

#### Versioned configuration write

Every write needs an administrator token and the **current quoted ETag** in
`If-Match`. This minimal round-trip PUT reuses the complete configuration GET
body without introducing a peer or changing its settings. It is still an
audited mutation and publishes a configuration version.

<!-- example: manual; reason: tests a version-fenced audited configuration round-trip on the fresh node. -->
```sh
etag=$(awk 'tolower($1) == "etag:" {sub(/\r$/, "", $2); print $2}' configuration.headers)
test -n "$etag"
curl --silent --show-error --fail-with-body --noproxy '*' \
  --resolve localhost:8443:127.0.0.1 \
  --cacert /etc/opendsc/tls/management.crt \
  --config /var/lib/opendsc/credentials/admin.curl \
  --request PUT \
  --header 'Content-Type: application/json' \
  --header "If-Match: $etag" \
  --data-binary @configuration.json \
  https://localhost:8443/v1/configuration
```

Check the result's version, outcome and `persisted` field. Do not treat
`persisted: false` as restart durability. On a timeout or uncertain outcome,
inspect current configuration/version and correlated audit evidence before
retrying; never blindly replay a mutation.

#### Peer configuration and the HSS validation option

The initial seed has no peers. Add the reviewed HSS definition with
`POST /v1/peers`, using a newly fetched current ETag and an ID in the body.
Choose local addresses, ports and Diameter identities appropriate for the actual host.
An omitted outbound `local_port` defaults to 0 (ephemeral); the remote `port`
remains required. Inbound peers require a nonzero local port.
An omitted `administrative_state` defaults to `disabled`; explicitly enabled creation is rejected.

Once `hss` exists, use:

| Operation | Endpoint / body |
|---|---|
| Read configuration and its ETag | GET `/v1/peers/hss` |
| Read live status | GET `/v1/peers/hss/status` |
| Update only validation mode | PATCH `/v1/peers/hss` with `{"validation_mode":"non_strict"}` |
| Enable or disable the peer | PATCH `/v1/peers/hss/status` with `{"administrative_state":"enabled"}` or `{"administrative_state":"disabled"}` |

Send administrator authentication and `If-Match` for every mutation.
POST uses `Content-Type: application/json`; PATCH uses
`application/merge-patch+json`. The correct spelling is **`non_strict`**, not
`not_strict`. PATCH preserves unspecified fields and cannot change the ID or
administrative state.

Disable the peer before DELETE or a general PATCH, using a status PATCH body
containing only `{"administrative_state":"disabled"}`. Fetch the new ETag
before the next edit. Other edits of enabled peers return 409 without effects.
A disabled peer may be re-enabled through the status endpoint. Changing an existing
peer's local identity is cold and returns `restart_required`, even when the
peer is disabled. `non_strict` tolerates only safely decoded S6a/S6d
application-validator findings; it does not bypass decoding, screening,
routing or other protocol checks.

The HTTPS CLI uses the same REST boundary and safely reads the protected token:

<!-- example: manual; reason: verifies HTTPS access through the REST-backed CLI. -->
```sh
/opt/opendsc/current/bin/opendsc-management \
  --base-url https://localhost:8443 \
  --ca-cert /etc/opendsc/tls/management.crt \
  --token-file /var/lib/opendsc/credentials/admin.token \
  --format json peers configuration
```

#### Whole-configuration methods

`/v1/configuration` supports GET, PUT, POST and PATCH. GET returns the public
operational document, reusable for PUT/POST; bootstrap and credentials are
excluded. PUT replaces it; POST applies a complete document as a new version.
Both require `schema_version` and `peers`; omitted optional collections reset.
PATCH uses **`application/merge-patch+json`**, merges objects recursively,
replaces arrays and removes members on null. The complete result must validate.
All writes retain authorization, version fencing and synchronized auditing.

### 13. Troubleshooting

Use scoped diagnostics rather than following every service on the host:

<!-- example: manual; reason: inspects service failure and socket metadata without resetting state. -->
```sh
systemctl status opendsc.service --no-pager
journalctl -u opendsc.service -b -n 50 --no-pager
systemctl is-active \
  systemd-journald@opendsc-audit.service opendsc-audit-sync.socket
stat -c '%F %a %U:%G %n' \
  /run/opendsc-audit-sync.sock \
  /run/systemd/journal.opendsc-audit/socket \
  /var/lib/opendsc/config/audit-sequence.json
stat -c '%F %a %U:%G %n' / /var /var/log /var/log/journal
```

| Symptom | Check / safe action |
|---|---|
| `Unit opendsc.service does not exist` | Install the main unit as well as both broker units, then daemon-reload. |
| Executable not found | The shipped unit expects `/opt/opendsc/current/bin/opendsc`; install there or use the explicit development override. |
| Only Diameter ports are listening | Management may be disabled. Inspect the selected Erlang `sys.config`; environment overrides alone do not configure this Relx build. |
| `config.bootstrap_invalid`, `setting: global` | The selected seed/primary or fallback LKG lacks a valid required `global` object. Inspect the earlier journal error and `RELX_CONFIG_PATH`/`diameter_file`; renaming the file is insufficient. Preserve managed state and credentials; use reviewed migration/recovery rather than rerunning fresh provisioning. |
| A valid new seed still falls back to an invalid LKG | A seed without publication metadata is accepted only when no retained versions or LKG exist. Existing state makes startup refuse the seed and try recovery instead. Restore consistent verified managed state and use the reviewed globals migration where applicable; never invent publication metadata or delete history to force seed adoption. |
| `invalid_primary` and `invalid_last_known_good` | Stop a restart loop, check current release/config compatibility and integrity. Preserve all sources; do not recompute metadata to make validation pass. |
| TLS/hostname failure | Verify SAN, client CA trust, validity dates, key match, file type and permissions. Never fix it with `-k`. |
| `management_not_provisioned` / `provisioned => false` | The initial administrator seed was not loaded. This runbook cannot provision an existing managed node. Do not restart this fresh-install procedure over its state. |
| `management_audit_unavailable` during startup despite a healthy broker | Check protected journal ancestors, especially a group-writable `/var/log` (`0775`). If startup fails after reboot, inspect effective tmpfiles rules for rsyslog restoring 0775. Follow the administrator-reviewed persistent prerequisite in section 8; namespace verification alone is insufficient. Do not reset configuration or the audit counter. |
| `audit_unavailable` / 503 | Check authority, audit-owner startup, namespace, broker, journal permissions/integrity and the existing sequence. Audit failures can mask a denied unauthenticated PUT because the denial must also be audited. |
| Anonymous HTTP GET succeeds but PUT fails | HTTP anonymous viewing is not administrator access. Authenticated requests and writes require HTTPS and valid credentials. |
| Works with `iex -S mix` but not the service | Mix executes its runtime config; Relx requires the explicit external Erlang config. The audit handler also requires the trusted `opendsc.service` identity. |
| Missing audit counter | Fresh-only provisioning is not recovery. Do not recreate it on a previously used or uncertain installation. |
| 412 / 428 | Refresh the source ETag / supply the required `If-Match`. |
| 409 `restart_required` | The candidate is cold; it was not made active. Use the documented maintenance process. |
| F5 sampler startup failure | Check the independent per-history user service, user manager and configured absolute history path. |

Audit transport failure, token provisioning failure and TLS authorization are
separate prerequisites. Starting a journal socket alone neither provisions an
administrator nor grants permission to PUT.

Restarting `opendsc.service` interrupts Diameter peer connections. Do not
repeatedly restart, delete state, vacuum audit history, weaken permissions or
retry uncertain writes as a troubleshooting shortcut.

## Guarded first-installation script

`scripts/first_install.py` automates fresh installation from an **already built,
reviewed, self-contained release**. Run section 3's build commands first, but
not its manual copy/install commands. Use the script **instead of** the manual
provisioning in sections 4-12, not after them. Python 3.10 or newer is required.
It does not build the release, install packages, create OS accounts, configure
firewalls, migrate configuration or recover an existing administrator.

Run it in the existing **non-root `opendsc` login session**, with a working
systemd user manager. Only the apply phase invokes sudo for administrator
operations; do not launch the whole script through sudo.

This loopback-only example explicitly selects a 30-day **lab** self-signed
certificate. Replace the Diameter identities and management address with
reviewed values. Peer-local addresses and ports are configured when peers are
added; no Diameter listener is created by the empty seed. Dry-run is the default
and performs no installation writes or
privileged changes:

<!-- example: manual; reason: checks fresh-install prerequisites on the target host without installing or resetting state. -->
```sh
python3 scripts/first_install.py \
  --release /home/opendsc/workspace/OpenDSC/_build/default/rel/opendsc \
  --release-name 0.1.0-local \
  --origin-host dra01.example.net \
  --origin-realm example.net \
  --management-address 127.0.0.1 \
  --https-name localhost --https-port 8443 \
  --self-signed --enable-linger \
  --dry-run
```

After reviewing a successful plan, replace `--dry-run` with
`--apply --confirm-fresh`, keeping the other options unchanged. The attestation
does not bypass freshness checks. For CA-issued TLS instead, replace
`--self-signed` with `--tls-cert /absolute/server-chain.pem`,
`--tls-key /absolute/server.key` and `--ca-cert /absolute/client-ca.pem`.
The unencrypted private key must be mode 0600; all PEM inputs must be regular,
single-link, non-symlink files, at most 64 KiB, without group/other write bits.
Choose `--https-name` to match their SAN and the intended client hostname.

This convenience path assumes the existing `opendsc` account is also an
authorized deployment operator for the reviewed sudo operations. The script
never changes sudoers or group membership. Do not grant a service-only account
blanket sudo just to use it; use the manual administrator/service-account
split above instead.

The script refuses nonempty `/etc/opendsc` or `/var/lib/opendsc`, an existing
release destination/current symlink, conflicting unit files/overrides, active
application VMs, retained audit records and failed host/TLS/schema checks.
Compatible preinstalled audit units may be reused. It uses the bundled Erlang
validator and fresh audit-sequence provisioner, plus the existing independent
disk-sampler installer; it never implements a recovery bypass.

`--enable-linger` explicitly authorizes boot persistence for the service
account's user manager. If `/var/log` is mode `0775`, or its effective rsyslog
boot rule restores `0775`, the script refuses without `--fix-var-log-permissions`.
That option permits the host-wide `0775` to `0755` change and an exclusive
same-named local copy correcting only the reviewed vendor rule in section 8.
Other writable rules, ambiguous input and conflicting local policies are
refused; safe existing boot rules need no override. Dry run reports the change
without writes, even if current permissions are already 0755. Apply rechecks
the plan and publishes the root-owned override before installation proceeds.
Review rsyslog file creation/rotation first. The newly copied release has
group/other write and set-ID bits removed. No existing release, log or data
tree is recursively changed.

Apply creates the administrator token at
`/var/lib/opendsc/credentials/admin.token`, without printing it or passing it
through command arguments/environment. It checks TLS trust/SAN, audited
unauthenticated rejection, authenticated HTTPS and the actual `ready` field
before enabling the main service at boot. Verification failure stops that
installation's main service and preserves all artifacts for diagnosis.
An interrupted or failed installation is **not automatically resumable**:
preserve its credentials, keys, configuration and audit counter; investigate
instead of deleting them to rerun the installer.

Installer tests use isolated files and mocked privileged/systemd operations,
plus real Erlang schema/bootstrap and local TLS checks. Run them with
`rebar3 eunit --module=opendsc_first_install_tests`. These tests do not install
anything on the development host or replace deployed-system acceptance.

## Development and CLI

These are development and reference entry points, not another host-installation
procedure. Use loopback-only synthetic peers and read the complete configuration
reference before changing identities, addresses, timers or peer definitions.

### Management CLI

The F15 management CLI is a REST client for the enabled management listener
(the first-installation path uses HTTPS); privileged commands also need
provisioned credentials and the audit service available. Build it from the repository root with
`bash scripts/build_management.sh .`; the executable is
`_build/management/opendsc-management`. It does not call core APIs directly.

Use `--base-url https://HOST:PORT` for this installation. Token authentication and
privileged commands require one token source: `OPENDSC_TOKEN` or `--token-file PATH`.
Plain HTTP is loopback-only for anonymous reads. Token files must be owned by the invoking user
and mode `0600`; tokens are never accepted as command-line arguments or printed. With HTTPS, `--ca-cert PATH` adds a private CA while
system roots, certificate validation, and hostname verification remain
mandatory; `--ca-cert` with `http://`, redirects, and retries are rejected.
`--help` and parse errors list available options. Mutations use
`--expected-version VERSION`; inspect the API result and restart-required or
uncertain status rather than assuming a timeout canceled an operation.

Commands cover `health`, `peers`, `routes`, `screening`, `topology`, `backends`,
`config`, `alarms`, `backup`, `capture`, `users`, `tokens`, `keys`, and `audit`.
The exact REST method/path, required role, token/TLS rules, output semantics,
and exit status are listed in `specs/015-management-api-cli/contracts/cli.md`.
F14 key and F17 capture commands remain explicit unavailable operations until
their core providers exist; this is not successful provider acceptance.

### Build from source

From the repository root:

<!-- example: manual; reason: full compile, test, and release sequence is contributor-operated -->
```sh
rebar3 compile
rebar3 eunit
rebar3 ct
rebar3 release
```

The tests use loopback-only synthetic peers. They do not prove external
interoperability or hosted F2 acceptance. A local release is assembled under
`_build/default/rel/opendsc`; build Linux artifacts on Linux for the target
architecture.

Use the existing [testing workflow](development/testing.md) for the applicable
fast-tier validation; a successful command sequence is not release acceptance.

### Runtime configuration

The checkout includes [OS/bootstrap configuration](../releases/dra/sys.config)
and [Diameter globals, peers and routes](../releases/dra/diameter.json), read at
startup without file watching. Use the audited configuration API for runtime
changes; globals additionally require disabled, quiescent peers.

The JSON and Erlang-term examples in those files are **illustrative
configuration examples**. Read the complete [configuration reference](#configuration-reference)
before changing identity, address, timer, or peer values. For a first local
run, retain the loopback listener and do not add a remote peer.

Identity/source-address admission alone is not cryptographic authentication.
Do not expose a listener beyond a trusted network or add a peer without
reviewing the [threat model](security/threat-model.md).

### Running the local shell on Linux

The default `rebar3 shell` starts the core application, not the separately
built management application. Before starting it, configure the paths and
Diameter globals in `releases/dra/diameter.json` for the local host. Provision
the `alarm_history_path` parent directory for the OpenDSC user with mode
`0700`, and install the independently supervised disk sampler for that same
history path using the installer in a built Linux release. Run the installer
as the same OS user that will run the shell. A working systemd user manager
and bus are required; see [F5 deployment](#f5-alarm-management)
for the installation command and prerequisites.

`disk_supervision_unavailable` with `service_unavailable` means that the
sampler socket is missing or the service cannot be contacted. Check the
per-history systemd user unit and its journal before retrying. The shell
fails closed rather than running without disk supervision.

### Running and stopping

After building and reviewing the local configuration, the relx console starts
the packaged node:

<!-- example: manual; reason: starts an interactive node and is covered by the isolated lifecycle suite -->
```sh
_build/default/rel/opendsc/bin/opendsc console
```

Stop OpenDSC through its application API so peer shutdown is bounded and
observable. The F1 API is `opendsc:stop().`; stopping OpenDSC does not stop
shared OTP dependencies. Use the release's normal node shutdown procedure
after the application has stopped. Console use and the stop call are
interactive/manual; the Common Test lifecycle suite is the automated bounded
shutdown equivalent.

The delivered systemd integration and its readiness/shutdown boundaries are
described under [F11 systemd lifecycle](#f11-systemd-lifecycle).

## Configuration reference

**F10 is in progress and not deployable.** Startup now uses the strict
configuration manager, per-peer listener topology and protected durable store.
The core runtime API, rollback and persistence retry are implemented, with
focused regression evidence. The six-case SCTP gate passes; whole-feature
integration, interoperability and repository
acceptance remain open; see the
[validation checkpoint](https://github.com/bertuola/OpenDSC/blob/main/specs/010-runtime-configuration/quickstart.md#2026-11-11-sctp-and-persistence-regression-checkpoint).

OpenDSC selects a validated managed primary, external seed or
last-known-good document at application startup. It starts all configured
resources before committing the boot snapshot, then enables dispatch only after
the application controller confirms startup. Seed promotion and last-known-
good promotion happen only after that confirmation; fallback startup leaves the
primary untouched. The manager does not watch `diameter_file`: editing the seed
does not change running state or override an existing managed primary. Runtime
changes use the version-checked F10 authority; F15 exposes supported changes,
including peer updates, through its audited REST/CLI adapters to that authority.
F17 exposes peer metrics through its viewer-authenticated Prometheus endpoint on
the F15 management listener. F15 also exposes `GET /v1/peers/{peer_id}/status`. Peer
state is also available through structured JSON logs and the F5 in-node alarm
API. F3 adds realm routes; F6 extends them with typed AVP rules, peer pools and
per-route retry policies. F6 focused checks pass; full acceptance remains open.
F5 alarms run on
Linux only and require the persistent history and sampler-service setup below;
the legacy Windows compatibility path explicitly disables F5, but Windows is
not a supported application or deployment target.

### Bootstrap

Use application `opendsc` in the Erlang release configuration. See
[the example](../releases/dra/sys.config). `diameter_file` is a nonempty binary or
Unicode filename string. Diameter identity, listener and timer settings belong
in the JSON document's required `global` object, not the application environment.
NUL bytes and malformed Unicode filename lists fail bootstrap validation explicitly.
Relative paths are resolved from the process working directory, not the
configuration file. The shipped deployment template places the operator-owned
Diameter document at `/etc/opendsc/diameter.json` and managed configuration state at
`/var/lib/opendsc/config`, both outside the release tree.

Before startup, provision the operational Diameter document from
[`releases/dra/diameter.json`](../releases/dra/diameter.json) at the configured `diameter_file`
location. The OpenDSC effective user must own that file and the private
`config_state_dir`; use mode `0600` for the file and `0700` for the state
directory. OpenDSC creates its managed `versions` directory and recovery copy
inside the state directory. Do not copy release artifacts into the mutable
state directory or point either setting into the release tree.
The F15 management backup API additionally uses the server-owned
`backup_directory`, `backup_key_file` and `backup_bootstrap_file` settings.
Provision the backup directory with mode `0700` and a 32-byte key file with
mode `0600`, both owned by the OpenDSC service account and outside release and
repository roots. Management requests identify artifacts by generated backup
ID; they cannot select filesystem paths or key material. `backup_bootstrap_file`
must name the exact configuration file loaded by the service so the encrypted
F11 archive can restore the same bootstrap.

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
|---|---|---|---|---|---|---|
| global.origin_host | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | warm | document rejection |
| global.origin_realm | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | warm | document rejection |
| diameter_file | bootstrap | Nonempty filesystem path | required | Nonempty path without NUL; unreadable or invalid sources fail explicitly | cold | startup failure |
| config_state_dir | bootstrap | Absolute filesystem path | required | Private absolute directory outside release artifacts; no NUL | cold | startup failure |
| backup_directory | bootstrap | Absolute filesystem path | /var/lib/opendsc/backups | Service-account-owned directory with mode 0700, outside release and repository roots | cold | startup failure |
| backup_key_file | bootstrap | Absolute filesystem path | /var/lib/opendsc/backup.key | Service-account-owned regular file with mode 0600 containing exactly 32 bytes | cold | startup failure |
| backup_bootstrap_file | bootstrap | Absolute filesystem path | /etc/opendsc/sys.config | Existing regular bootstrap file readable by the service account; bounded to 1 MiB | cold | startup failure |
| capture_directory | bootstrap | Absolute filesystem path | required | Protected service-account-owned local directory; files mode 0600 and directory normalized to 0700 | cold | capture unavailable |
| capture_storage_quota_bytes | bootstrap | Positive integer (bytes) | required | Finite positive quota; no schema default | cold | capture unavailable |
| capture_retention_ms | bootstrap | Integer (ms) | 86400000 | 1 through 604800000, measured from capture completion | cold | startup failure |
| otlp_endpoint | bootstrap | HTTPS URI | optional | HTTPS collector endpoint without userinfo or fragment; requires a secret reference | cold | tracing export disabled |
| otlp_authorization_secret_ref | bootstrap | Environment-variable reference | optional | Uppercase environment-variable name required with `otlp_endpoint`; resolved value never enters snapshots or logs | cold | tracing export disabled |
| application_modules | bootstrap | Application-Id to OTP alias/dictionary map | S6a, S13, Sh, SLg, and SLh | Each entry has a unique atom alias and a loaded release dictionary module exporting `msg_header/1` and `msg_name/2`; every backend Application-Id must be mapped | cold | startup failure |
| config_history_limit | bootstrap | Positive integer | 10 | Greater than zero | cold | startup failure |
| config_persist_retry_ms | bootstrap | Integer (ms) | 5000 | 1 through 3600000 | cold | startup failure |
| legacy_inbound_listener_map | bootstrap | Peer-ID to endpoint-ID map | #{} | Nonempty binary keys/values with valid catalogue references; not used for peer-local endpoints | cold | startup failure |
| tcp_listeners | bootstrap | Array of listener maps | [] | Each map has addresses (one literal IP), port (default 3868) and optional device; extra TCP listeners | cold | startup failure |
| global.vendor_id | peer_file | Integer | required | 0 through 4294967295 | warm | document rejection |
| global.tc_ms | peer_file | Positive integer (ms) | required | Greater than zero | warm | document rejection |
| global.tw_ms | peer_file | Integer (ms) | required | 6000 or greater | warm | document rejection |
| global.capx_timeout_ms | peer_file | Positive integer (ms) | required | Greater than zero | warm | document rejection |
| global.dpa_timeout_ms | peer_file | Positive integer (ms) | required | Greater than zero | warm | document rejection |
| incoming_maxlen | bootstrap | Integer (bytes) | 4194304 | 20 through 16777215 | cold | startup failure |
| drain_timeout_ms | bootstrap | Integer (ms) | 30000 | 1000 through 300000 | cold | startup failure |
| alarm_startup_grace_ms | bootstrap | Integer (ms) | 60000 | 0 through 86400000 | cold | startup failure |
| alarm_raise_debounce_ms | bootstrap | Integer (ms) | 30000 | 0 through 86400000 | cold | startup failure |
| alarm_clear_debounce_ms | bootstrap | Integer (ms) | 30000 | 0 through 86400000 | cold | startup failure |
| alarm_duplicate_quiet_ms | bootstrap | Integer (ms) | 300000 | 1 through 86400000 | cold | startup failure |
| alarm_history_limit | bootstrap | Integer | 1000 | 1 through 100000 | cold | startup failure |
| alarm_history_disk_limit | bootstrap | Integer | 100000 | 1 through 1000000 and at least alarm_history_limit | cold | startup failure |
| alarm_history_path | bootstrap | Absolute filesystem path | required | Private Linux path outside the release | cold | startup failure |
| alarm_memory_clear_threshold | bootstrap | Number | 0.6 | 0 through 1 and less than the os_mon raise threshold | cold | startup failure |
| alarm_disk_clear_threshold | bootstrap | Number | 0.7 | 0 through 1 and less than the os_mon raise threshold | cold | startup failure |

F17 capture requires an existing absolute local `capture_directory` owned by
the service account. The provider enforces the finite quota and retention,
stops captures on expiry, and does not resume a capture after restart. A
missing/invalid quota leaves capture unavailable rather than selecting an
unbounded default. Only administrators can request bounded unmasked
subscriber-ID capture through F15, and audit admission precedes provider
start.

Tracing export is disabled unless both OTLP settings are present and valid.
`otlp_authorization_secret_ref` names an environment variable supplied by the
deployment; the resolved authorization value is passed directly to the
asynchronous OTLP/HTTP exporter and is not stored in configuration exports.
The exporter uses a bounded queue and HTTPS only. Missing credentials or
collector failures are diagnostic-only and cannot change Diameter outcomes.

#### Authoritative Diameter globals

The seven `global.*` rows above are required JSON members. JSON
identities and listener addresses are strings; timers and listener ports are integers. The
catalogue's `peer_file` source label means the operational `diameter_file`
document. A verified primary, seed or recovery document supplies both these
globals and its peers/routes together. Missing globals, `null`, unknown global
members and obsolete copies in `sys.config` fail startup; there is no fallback
to application-environment values.

Runtime configuration GET/export includes `global`. PUT/POST omission preserves
the current JSON globals; PATCH merges individual members. Explicitly clearing
the object or required members is rejected. Before changing any global, disable
every peer and wait for all transports, connections and admitted requests to
finish. Both current and resulting peers must be disabled. The audited manager
recreates the quiescent OTP Diameter services before publishing a version.
Failures restore the previous services/configuration; uncertain restoration
fails closed. Primary-bound peer identities follow a changed Origin-Host;
unrelated backend/hosted identity changes remain cold. Peer-local addresses and
ports are not silently rewritten. RFC 6733 section 5.3 capabilities are exchanged
again when peers are subsequently enabled.

The service owner and independent configuration enforcer use the effective
shutdown budget. Transitions use the larger old/candidate budget; completion,
compensation and rollback restore the applicable committed budget. Already
established deadlines never reset, including emergency enforcer replacement.
The service child uses `infinity` because its owner enforces bounded teardown.

Existing managed documents without globals need an explicit **offline**
migration under Constitution 8.0.0 VII and **rolling restart**, not checksum
editing or a hot upgrade. Stop the source node first; the command cannot detect
a source running in another VM. Supply a separate strict JSON object containing
just the seven globals (no outer `global` wrapper; duplicate members are rejected).
Use an existing administrator token in an owned mode-0600 single-link regular
file, containing its 43 URL-safe characters with at most one trailing LF.

Run the release's `opendsc-backup migrate-globals --token-file
/protected/admin.token --global-file /protected/globals.json --output
/protected/new-config` with explicit `--bootstrap-file`, `--diameter-file`,
`--config-state-dir` and `--release-root` source paths. Execute it as an explicit
maintenance invocation of the existing **`opendsc.service`**, with its effective
user and native audit journal available, not as the ordinary Diameter service.
A direct shell or differently named unit does not supply the trusted journal
identity. The command starts only the restrictive maintenance authority and
native audit owner; it starts no source Diameter service or request snapshot.

Existing credentials authenticate through the single native management command
path. Durable audit intent precedes output writes; terminal outcome and reserved
sequence continuity are attributable to that same operation. The original native
audit counter intentionally advances, including terminal reservation. Source
bootstrap, Diameter document, verified retained/orphan versions and LKG bytes
remain unchanged; the copied counter includes both audit reservations.
The new private tree contains `sys.config`, `diameter.json` and `state/`, with
only the new configuration version newly encoded. It is never activated.

Existing output directories are rejected. An `.incomplete` marker forbids
activation, but its absence is not proof of audit success: an uncertain outcome
can leave a populated tree. Reconcile native audit before activation or another
attempt; never automatically replay an uncertain operation. Review a confirmed
result before separately activating the new bootstrap. Original configuration
remains available for offline restoration. Older history/LKG without globals
cannot be live rollback/startup sources; successful new-tree startup establishes
its own LKG. Normal retention applies after activation. No administrators are
provisioned, no values are imported from `sys.config`, and no alternate audit
identity or sink is supported.

For a managed configuration containing obsolete global `listen_address` or
`listen_port`, use `opendsc-backup repair-listener-globals --token-file
/protected/admin.token --output /protected/new-config` with the same explicit
source paths and `opendsc.service` maintenance identity. The authenticated,
audited repair preserves all other values and the original history bytes, and
prepares a new version without activating it. Historical versions containing
those fields remain visible but cannot be used for live rollback; successful
startup promotes the repaired version to last-known-good. Follow the same
source-stop, audit reconciliation and separate activation procedure above.
This repair requires otherwise valid schema-1 documents; it does not migrate
peer definitions or assign peer-local endpoints. It does not repair documents
containing the obsolete `sctp_listeners` global.

To start over instead of retaining configuration history, use `opendsc-backup
fresh-reset --token-file /protected/admin.token --output /protected/new-config`
with the same explicit source paths and trusted maintenance identity. The
administrator-authenticated audit intent precedes all output writes. The
prepared tree retains the current seven Diameter identity and timer globals and
existing management users and credentials, but discards peers, routes and all
other operational configuration. It contains one new baseline version, no
earlier configuration history and no last-known-good until successful startup.
The source configuration is not changed; the audit journal and sequence
continue. Review the confirmed result and reconcile uncertainty as above before
separately activating it. This reset requires an intact, verified managed
source and an existing administrator credential; it is not a credential reset.
It is a rolling-restart change.

The Diameter timers above are global. Listener and outbound address families are independent.
Use literal addresses, not DNS names. DiameterIdentity comparisons are
case-insensitive; logs retain configured and received spelling separately.
`incoming_maxlen` limits complete incoming Diameter messages across transports;
oversized messages are discarded by OTP Diameter. Its 4 MiB default is an
operational choice, not a protocol maximum. The service keeps decoded string
AVPs as binaries to avoid excessive copying.
`drain_timeout_ms` controls only the bounded request drain during managed
shutdown. It is read from the release application environment, is not part of
the F10 operational JSON, and requires a restart to change. The online backup
persistence wait is a separate fixed 30-second ceiling and is not configurable.
On Linux, `alarm_history_path` is required by F5 startup. Configure an absolute
file path outside the release, and provision its parent directory for the
OpenDSC effective user with mode `0700` before starting the application. The
history file and its sampler lock are private files in that directory. The
path is validated against the OTP/release roots and Linux mount topology. For
development runs, the project root is also protected: it must contain a regular
`rebar.config` and an `apps/core` directory. Legacy development trees without
both markers are not recognised and alarm startup fails closed.
The independently supervised sampler user service must already be installed
and running with the settings described in [deployment](#deployment-reference);
startup fails closed if the history path or service is unavailable. F5 does
not fall back to volatile history. Existing Windows startup disables F5 with a
diagnostic; F10's required behavior when alarm support is unavailable remains
an open acceptance item.

`application_modules` is a cold bootstrap map from numeric Application-Id to
an OTP application alias and dictionary module. S6a, S13, Sh, SLg, and SLh are
supplied by default (Application-Ids 16777251, 16777252, 16777217, 16777255, and
16777255, respectively); the SLg binding uses the reviewed
`opendsc_slg_r19` dictionary. Any additional entry in `sys.config` must use a
distinct alias, for example
`{application_modules, #{424242 => #{alias => test_backend, dictionary => opendsc_backend_test}}}`.
The dictionary module must be available in the release and export
`msg_header/1` and `msg_name/2`; every backend binding must use a mapped
Application-Id and aliases must be unique. For equipment checks, use the
S13 dictionary and Application-Id together; do not map S13 to the S6a
dictionary. SLg uses the existing route and peer-authorization controls for
Application-Id 16777255 and its PLR/LRR command codes 8388620/8388621.
Named destinations must be directly eligible; SLg requests do not fall back
to another destination. Local GMLC/MME backends include 16777255 in their
existing `backends[].applications` binding. Route, authorization, role and
backend-binding policy use the existing peer-file configuration and F10
commit authority. Rejected candidate documents do not partially change the
active snapshot.

### Peer file

The root is a JSON object containing a required `peers` array.
`schema_version` 1 is the current fresh-install format and uses
`diameter_host` and `diameter_realm` for peer identities. Missing or
unsupported versions and obsolete peer fields are rejected, not imported.
The optional sibling `routes` array defaults to `[]`; `default_route` is optional.
Unknown fields, duplicate JSON keys, non-whitespace trailing data, invalid
entries and unresolved references reject the complete document. The optional
`partners`, `roles`, `backends` and `management_users` sections are validated;
TLS fields remain unsupported.
See [the peer example](../releases/dra/diameter.json).

Bootstrap settings are cold. Peer definitions and their local endpoints are
warm; routes and the default route are hot. Hosted identities and backend
bindings are cold. Runtime mutation uses the audited F10 command boundary;
direct peer-file edits do not hot-reload the running node. Invalid peer-file
fields reject the complete document.

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
|---|---|---|---|---|---|---|
| schema_version | peer_file | Integer | required | Only schema 1 is supported; unversioned documents are rejected | format metadata | document rejection |
| backends | peer_file | Array of backend bindings | [] | Each binding names one existing backend module, local identity, application IDs and bounded callback/duplicate policy | cold | document rejection |
| backends[].module | peer_file | Module name | required | Resolved only to an existing atom; module must implement `opendsc_backend` | cold | hosted service startup failure |
| backends[].local_identity | peer_file | Diameter identity | required | Must not conflict with a different identity's application ownership | cold | document rejection |
| backends[].applications | peer_file | Application-Id array | required | Nonempty, unique supported application IDs; conflicts reject the candidate | cold | document rejection |
| backends[].answer_timeout_ms | peer_file | Integer (ms) | 1000 | 100 through 5000 | hot | callback timeout |
| backends[].duplicate_handling | peer_file | Boolean | true | Whether middleware requests use the duplicate store | hot | duplicate policy |
| backends[].duplicate_window_ms | peer_file | Integer (ms) | 240000 | 1 through 240000 | hot | answer retention |
| backends[].application_duplicate_detection | peer_file | Boolean | false | Declares backend-level duplicate detection; does not change middleware handling | hot | documentation and policy |
| backends[].alarm_raise_count | peer_file | Positive integer | 5 | 1 through 100000; failure or timeout count that raises the alarm | hot | document rejection |
| backends[].alarm_clear_count | peer_file | Positive integer | 2 | 1 through 99999 and below alarm_raise_count; clear when recent count is lower | hot | document rejection |
| backends[].alarm_window_ms | peer_file | Integer (ms) | 60000 | 1 through 86400000; rolling window for both thresholds | hot | document rejection |
| peers[].id | peer_file | Nonempty UTF-8 string | required | At most 4096 bytes without NUL; unique within the file; duplicates and unknown fields reject the complete document | warm | document rejection |
| peers[].diameter_host | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot; duplicate hosts are case-insensitive | warm | document rejection |
| peers[].diameter_realm | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | warm | document rejection |
| peers[].direction | peer_file | Enum | required | inbound or outbound; unknown JSON fields reject the complete document | warm | document rejection |
| peers[].enabled | peer_file | Boolean | true | true enables the peer; false retires outbound attempts and inbound admission; OTP retires active transports | warm | document rejection |
| peers[].cx_transit | peer_file | Boolean | false | Designates a Cx intermediate; does not grant authorization | warm | document rejection |
| peers[].transit_agent | peer_file | Boolean | false | Designates an intermediate Diameter agent; does not grant authorization | warm | document rejection |
| peers[].advertised_applications | peer_file | Array of Application-Ids | optional | Nonempty, unique after normalization; accepts case-insensitive cx, sh, s6a/s6d, s13, decimal strings or numeric IDs for 16777216, 16777217, 16777251 or 16777252 with an application_modules binding; replaces Relay in this peer's CER/CEA | warm | document rejection |
| peers[].s6a_node_type | peer_file | Enum | optional | mme, sgsn, or combined for requests originated by this peer | warm | document rejection |
| peers[].validation_mode | peer_file | Enum | strict | `strict` or `non_strict`; omission defaults to strict; non-strict tolerates only safely decoded S6a/S6d application-validator findings from this peer and emits a payload-free warning | warm | validation disposition |
| peers[].address | peer_file | Literal IP address | required | IPv4 or IPv6 accepted by inet:parse_address/1; exactly one of address or addresses | warm | document rejection |
| peers[].port | peer_file | Integer | required | Outbound only, 1 through 65535; forbidden for inbound peers | warm | document rejection |
| peers[].local_address | peer_file | Literal IP address | required | Required for every peer, inbound or outbound; exactly one of local_address or local_addresses; family must match address | warm | document rejection |
| peers[].local_port | peer_file | Integer | inbound required, outbound 0 | Inbound 1 through 65535; outbound 0 through 65535 with 0 selecting an ephemeral port | warm | document rejection |
| peers[].addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with address; count must equal local_addresses | warm | document rejection |
| peers[].local_addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with local_address | warm | document rejection |
| peers[].transport | peer_file | Enum | tcp | tcp or sctp | warm | document rejection |
| peers[].bind_device | peer_file | Linux interface or VRF device name | optional | 1 to 15 bytes, no slash or whitespace; binds every socket of the peer to the device | warm | document rejection |
| peers[].sctp_parameters | peer_file | Nonempty string | optional | SCTP peers only; name of a sctp_parameter_sets entry or default; omitted selects the built-in default set | warm | document rejection |
| sctp_parameter_sets | peer_file | Object of named sets | #{} | Names other than default; keys heartbeat_ms 1-3600000, path_max_retrans 1-20, assoc_max_retrans 1-40, rto_initial_ms/rto_min_ms/rto_max_ms 1-3600000 with min <= initial <= max, sack_delay_ms 1-500; omitted keys take the default set | warm | document rejection |
| diameter_timer_sets | peer_file | Object of named timer profiles | optional | Names are bounded profile identifiers; fields are optional tc_ms, tw_ms, capx_timeout_ms and dpa_timeout_ms; unknown fields and invalid values reject the complete document | warm only when referenced by a peer; otherwise configuration-only | document rejection |
| peers[].diameter_timer_set | peer_file | Profile name | optional | Must resolve in diameter_timer_sets; omitted assignment uses all JSON global timer values; omitted profile fields inherit only their corresponding global value | warm | document rejection |

#### Peer defaults and local ports

The **Default** column specifies what happens when a field is omitted, not an
example value. `required` means there is no default; `optional` or `none`
means the field may remain absent, with the behavior described below.

- `transport` defaults to `"tcp"` for both inbound and outbound peers.
  SCTP requires an explicit `"transport": "sctp"`; it is not autodetected.
- `local_identity` defaults to the `global.origin_host` (the primary local
  Diameter identity).
- `s6a_node_type` has no default node-type declaration.
- `bind_device` has no default device binding.
- `sctp_parameters`, when omitted for an SCTP peer, selects the built-in
  `default` set. Its seven numeric defaults are listed in
  [SCTP options, defaults and migration](#sctp-options-defaults-and-migration).
  `sctp_parameter_sets` defaults to an empty object, without removing that
  built-in set. TCP peers must omit `sctp_parameters`.
- Remote and local addresses have no defaults: supply `address` and
  `local_address`, or the corresponding SCTP address arrays. Neither address
  form supplies a default for the other.
- A `diameter_timer_sets` profile supplies only the timer fields it declares.
  An omitted `peers[].diameter_timer_set` or omitted profile field inherits
  the corresponding JSON global timer. Unknown fields, invalid values,
  unresolved peer references and removal of a referenced profile reject the
  complete candidate; this profile mechanism adds no timer defaults or ranges.
- Timer-profile changes affecting peers are warm fan-out changes. Transport
  retirement uses old timer intent and replacements use candidate timer intent.
  Profile changes that no configured peer references require no transport
  replacement. Application request deadlines, incoming-DPR closure grace and
  SCTP heartbeat/RTO are separate from these profiles.
- **Inbound local port:** required `local_port` from 1 through 65535.
- **Outbound local/source port:** optional `local_port` from 0 through 65535, defaulting to 0;
  0 requests an OS-selected ephemeral port. Outbound `port` is the remote
  destination port, is required and has no default; inbound peers omit it.

`peers[].validation_mode` defaults to `strict`. In strict mode, S6a/S6d
application-validator findings retain the existing request rejection or
correlated-answer discard behavior. `non_strict` tolerates only safely decoded
application-validator findings with a bounded AVP identifier; it emits
`diameter.validation.tolerated` without AVP values or application payloads.
The mode belongs to the peer that sent the message, including the selected
outbound peer for a correlated answer. Decoder failures, non-application
protocol errors, uncorrelated answers, and admission, screening, routing and
loop-protection checks remain hard failures. A tolerated answer is forwarded
once and is not retried.

Changing the mode is a warm peer-revision change. Apply and rollback use the
existing atomic F10 configuration path, and requests already using a captured
generation retain its peer-mode decision. The persisted schema-1 document and
process state shape require no migration. Because older binaries reject this
field as unknown, upgrade all nodes before applying `non_strict`; upgrade
class: rolling restart.

For a running peer, editing `diameter_file` alone does not apply this setting.
Use the administrator `PATCH /v1/peers/{peer_id}` operation
with `{"validation_mode":"non_strict"}` after disabling the peer. See
[peer configuration and the HSS validation option](#peer-configuration-and-the-hss-validation-option)
for the complete replacement/patch rules and REST-backed CLI. REST changes
require the current strong `If-Match` version; the CLI uses
`--expected-version` and reads the JSON body from stdin. Confirm the peer's
effective configuration and that the applied version is persisted before
relying on it after a restart. In-flight requests retain the mode from their
captured configuration generation; new requests use the mode after the warm
update succeeds.

`peers[].enabled` is an optional per-peer administrative setting. Omitting it
preserves legacy behavior and normalizes to `true`; it is valid across supported
operational schema versions and does not require a schema-version bump. An
enabled peer follows its configured direction and existing reconnect/admission
policy. Disabling a peer is a warm F10 change: it retires the peer's active
OTP Diameter transport, prevents outbound reconnect attempts and removes that
peer's dedicated inbound transport so it cannot be newly admitted. OTP owns the
existing connection shutdown (including DPR/DPA where applicable); OpenDSC
does not implement a second peer state machine. Re-enabling recreates the
configured transport and resumes normal connection/admission behavior.

The public `opendsc:peers/0` view returns `administrative_state` (`enabled` or
`disabled`) separately from observed `state`. A disabled peer is reported as
disconnected, not as connected/connecting/closing. A connected peer also
reports `negotiated_applications` with the sorted `local` (advertised by
OpenDSC), `remote` (advertised by the peer) and `common` Application-Id lists
from its CER/CEA exchange (RFC 6733 section 5.3); Relay (4294967295) on one
side makes `common` equal to the other side's list. The same field appears in
REST `GET /v1/peers/{peer_id}/status` and CLI `peers status PEER_ID`. Peer configuration writes,
including this flag, require a current F10 version and administrator authority
through the management operation. No direct service or peer-FSM command is an
alternative configuration path.

`peers[].cx_transit` is an optional peer designation that defaults to `false`
in current and older documents. Setting it to `true` only permits the peer to
be considered as a Cx RTR/PPR intermediate when an onward route to the
unchanged Destination-Host exists. Current peer admission and partner
authorization are checked independently for every attempt. The designation is
a warm F10 change with a new peer revision; rollback publishes the prior
complete generation as a new version. Apply and rollback use the audited
management configuration path, not a direct peer/service command.

`peers[].transit_agent` is a generic intermediate-agent designation, defaulting
to `false`. For Sh PNR, an authorized designated peer may be selected only from
an applicable route; the original Destination-Host is preserved. The flag
does not grant admission or partner authorization and does not change the
Cx-only meaning of `cx_transit`. Changing it is a warm, revision-retiring F10
update. Upgrade class: rolling restart; remove the flag before downgrading to a
version that does not recognize it.

`peers[].advertised_applications` makes OpenDSC act as a proxy towards that
peer for the listed applications (RFC 6733 sections 2.4 and 5.3). Its CER/CEA
carry the listed Auth-Application-Ids instead of the Relay Application-Id 4294967295, so
the peer negotiates only those applications; OTP answers other applications
with 3007. Only Cx 16777216, Sh 16777217, S6a/S6d 16777251 and S13/S13'
16777252 are accepted, without duplicates, and each needs an
`application_modules` binding (Cx requires an explicit one). The list accepts
case-insensitive aliases (`cx`, `sh`, `s6a`/`s6d`, `s13`), decimal numeric
strings and legacy numeric IDs; aliases and numeric forms normalize to integer
IDs before duplicate checks. `relay`/`4294967295` is not valid inside this
application-specific list: Relay remains the separate default capability when
`advertised_applications` is absent. An unbound
Application-Id fails startup or the warm apply instead of being dropped.
Omitting the field keeps the Relay advertisement. Changing it is a warm F10
peer change that recreates the peer's transport; the new set applies at the
next capabilities exchange. Upgrade class: rolling restart; remove the field
before downgrading to a version that does not recognize it.

Peer IDs are exact and unique; Diameter host duplicates are case-insensitive.
Shared remote IP addresses are allowed, but inbound peers require exclusive
local endpoints. Overlapping inbound binds, including wildcard overlaps, reject
the candidate. Different transports may share a numeric port. There is no
listener assignment or legacy endpoint import.

The pure `opendsc_config` decode/read functions accept JSON and binary-key
objects through the same schema. Diagnostics carry bounded field/index/reason
codes, not paths, raw entries or values. Stored history and last-known-good
documents require valid version and digest metadata; fallback never rewrites
the damaged primary.

An invalid primary can fall back to a validated last-known-good copy; neither
usable source causes startup failure, not empty peers. Invalid bootstrap or occupied listeners also fail; asynchronous
transport registration alone is not listener readiness. A bind failure after
source selection does not yet retry last-known-good.

Source selection does not yet probe SCTP availability. If the primary needs
unavailable SCTP, service startup fails without trying a TCP-only last-known-
good copy. This recovery limitation remains open.

### Routing rules (F3 and F6)

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
|---|---|---|---|---|---|---|
| routes | peer_file | Array | [] | Optional array; non-array fails whole-file validation | hot | document rejection |
| routes[].realm | peer_file | Diameter identity | required | Case-insensitive realm key; same Application-Id may have distinct ordered match expressions | hot | document rejection |
| routes[].id | peer_file | Nonempty UTF-8 string | optional | Unique, at most 4096 bytes, without NUL; legacy routes may omit it | hot | document rejection |
| routes[].peer_id | peer_file | Nonempty string | optional | Legacy alternative to peers; exact id of a retained valid peer | hot | document rejection |
| routes[].application_id | peer_file | Unsigned integer or wildcard | any | Omitted means any; otherwise 0 through 4294967295 | hot | document rejection |
| routes[].action | peer_file | Enum | relay | Relay only | hot | document rejection |
| routes[].peers | peer_file | Array of candidates | required with peer id alternative | Nonempty; at most four named-route candidates; unique exact retained peer IDs | hot | document rejection |
| routes[].peers[].priority | peer_file | Integer | 1 | 0 through 65535; higher priority wins | hot | document rejection |
| routes[].peers[].weight | peer_file | Integer | 1 | 1 through 1000 | hot | document rejection |
| routes[].timeout_ms | peer_file | Integer (ms) | 1000 | 100 through 5000 per peer attempt | hot | document rejection |
| routes[].failover | peer_file | Object | #{on_timeout => false,result_codes => []} | Distinct base Result-Codes 3000 through 5999; connection failures always permit retry | hot | document rejection |
| routes[].match | peer_file | AVP expression | optional | Exact Application-Id required; 32 nodes, depth 8, path 8; dictionary resolution is deferred to routing | hot | document rejection |
| default_route | peer_file | Route object | optional | Same peer, timeout and failover rules; uncapped candidate count; AVP match forbidden | hot | document rejection |

Peers are validated before routes, regardless of textual key order. An invalid
route object, missing/unknown field, invalid realm/id, reference to an
absent peer, or duplicate expression for a canonical `{realm, application_id}`
key rejects the complete document. Realm matching is case-insensitive. An omitted `application_id`
matches any application; an explicit value is an unsigned 32-bit integer.
Distinct AVP expressions may share a key and are evaluated in file order.
The first matching rule wins; an unconditional catch-all for that key must
come last. An exact-key expression miss can proceed to wildcard/default
routes, but a matched route without an eligible peer returns 3002 rather than
trying a later rule or lower tier. Multiple realms may reference one retained
peer, inbound or outbound. No route is
inferred from a peer's realm. `routes` with any non-array value fails whole-file
validation, including through the compatibility peer-only decoder/reader.

F6 accepts only the `relay` action. A route may use the legacy `peer_id` field
or a nonempty `peers` array, but not both. A named route has at most four
distinct candidates. Each peer entry requires a retained
`peer_id`; `priority` defaults to 1 and is bounded to 0..65535, while `weight`
defaults to 1 and is bounded to 1..1000. Higher priority wins; equal-priority
peers share traffic in proportion to weight. The optional top-level
`default_route` uses the same action and peer-list syntax, without the
named-route candidate-count cap, and is used only when
no realm/Application-Id route matches. A malformed default route rejects the
complete document; numbered route diagnostics use one-based indexes.

`timeout_ms` is an integer per-peer-attempt timeout, default 1000 ms, range
100..5000 ms, for both legacy and pool routes. It replaces F3's 5000 ms default.
There is no total request deadline; total elapsed time can grow with the number
of attempts. A direct-host attempt uses the first matching realm route's
timeout, else the default route's timeout, else 1000 ms.

The optional `failover` object accepts only `on_timeout` (boolean, default
`false`) and `result_codes` (distinct exact integers in 3000..5999, default
`[]`, no new list-length cap). Connection failure always permits retry.
Timeout retries are opt-in. Result-Code retries require an error answer's
E bit and an exact listed base Result-Code, not Experimental-Result or a
vendor-specific lookalike. Each distinct peer is attempted at most once;
alternates set T. Retry selection rechecks eligibility, priority and weight
within the matched pool. Non-trigger answers stop retry unchanged; exhaustion
preserves the first triggering error answer for an initial Result-Code trigger,
otherwise returns 3002. Direct-host timeout/Result-Code retries are disabled;
a direct connection failure may enter a matching route/default pool, whose
policy then governs attempts.

#### AVP expressions

Only named routes with an explicit Application-Id may contain `match`.
The default route cannot contain `match`, realm or Application-Id selectors.
An expression is either a nonempty `all`/`any` array of expressions, or a
predicate with `path`, `operator`, an operator-specific `value`, and optional
boolean `ignore_case` (default `false`, textual/byte comparisons only).
There is no `not`. A tree has at most 32 nodes and depth 8; each path is a
nonempty array of at most eight dictionary names or numeric
`{"vendor_id": 0, "code": 1}` selectors, mixed as needed for grouped children.

Names resolve case-insensitively in the request application's dictionary.
Ambiguous names require numeric disambiguation. Values must match the decoded
dictionary type; enumerated literals accept numeric codes or case-insensitive
dictionary names. Repeated occurrences use any-occurrence semantics. Grouped
AVPs allow child traversal and `exists`/`absent`, not scalar comparison.
Missing or undecodable values do not match (except explicit `absent` for a
missing path); matching never rewrites packet AVPs.

| Operator | Value and behavior |
| --- | --- |
| `equals` | One type-compatible scalar |
| `in` | Nonempty list of type-compatible scalars |
| `range` | Inclusive numeric `{"min": 1, "max": 10}` bounds |
| `prefix`, `suffix` | Text/bytes; case-sensitive unless `ignore_case` is true |
| `regex` | Erlang `re` pattern, compiled at startup, at most 256 bytes |
| `exists`, `absent` | No `value`; test path presence/absence |

Regex evaluation bounds input to 4096 bytes, `match_limit` to 100000 and
`match_limit_recursion` to 1000 per predicate. Oversize values and runtime
match-limit results are non-matches with bounded diagnostics. No implicit
Unicode normalization is applied. Unsupported dictionaries/selectors/types
or invalid literals/regexes invalidate the complete candidate. F6 adds no production
3GPP dictionaries; tests inject a synthetic application dictionary. Deploy
AVP rules only for an Application-Id whose dictionary is supplied by the
service. Never place subscriber data in examples or log predicate literals.

#### Example

This is a peer/route fragment, not a complete fresh-installation document.
A startup document also requires the eight-member `global` object; provision
initial administrator authority separately as described in section 5 above.

<!-- example: illustrative; reason: synthetic startup route shape; does not replace the inbound-only shipped peer file -->
```json
{
  "schema_version": 1,
  "peers": [
    {"id": "test-hss", "diameter_host": "hss.example.net",
     "diameter_realm": "example.net", "direction": "outbound",
     "address": "127.0.0.1", "local_address": "127.0.0.1", "local_port": 0, "port": 13869},
    {"id": "test-hss-backup", "diameter_host": "hss-backup.example.net",
     "diameter_realm": "example.net", "direction": "outbound",
     "address": "127.0.0.1", "local_address": "127.0.0.1", "local_port": 0, "port": 13870}
  ],
  "roles": [],
  "partners": [],
  "backends": [],
  "routes": [{
    "realm": "home.example.net",
    "application_id": 16777251,
    "action": "relay",
    "timeout_ms": 1000,
    "failover": {"on_timeout": true, "result_codes": [3002]},
    "peers": [
      {"peer_id": "test-hss", "priority": 10, "weight": 3},
      {"peer_id": "test-hss-backup", "priority": 5, "weight": 1}
    ]
  }],
  "default_route": {
    "action": "relay",
    "timeout_ms": 1000,
    "failover": {"on_timeout": false, "result_codes": []},
    "peers": [{"peer_id": "test-hss", "priority": 1, "weight": 1}]
  }
}
```

Invalid routes reject the entire candidate with bounded field/index/reason
diagnostics; the strict manager does not retain a partially valid source.
Startup selects a coherent primary, seed or last-known-good document.
Editing the external seed does not change running service state or override
an existing managed primary. The shipped peer example has an empty
`management_users` array and therefore starts read-only; provision an
administrator before expecting runtime mutations. See the
[routing reference](operations/routing.md) for Destination-Host precedence,
eligibility, weighted selection and failover.

### Topology hiding (F14)

Topology hiding is selected per partner, S6a/S6d Application-Id, and
ingress/egress direction. Policy is published as part of a schema-5 F10
snapshot. An absent or disabled policy leaves the corresponding message
unchanged.

The old-key and mapping retention is finite and must be 1–3650 days and
strictly longer than each enabled partner's declared maximum host-name
retention. Pseudonym key files are bootstrap-referenced; each file contains
exactly 32 bytes, uses mode `0600`, and resides below a directory restricted
to mode `0700`. Set the bootstrap `pseudonym_active_key_id` to the DNS-safe
identifier for the active key; it is unset by default, and startup fails if
any topology-hiding direction is enabled without an available active key.
The optional `pseudonym_key_files` map binds retained IDs to protected paths,
must include the active ID, and is limited to 11 entries. The active entry
must match `pseudonym_key_file`; omitting the map preserves legacy single-key
configuration. Key bytes are never written to operational JSON or logs.

Rotation activates a new 32-byte key atomically. Existing mappings remain
stable and old keys remain retained while an unexpired mapping references
them. Backup and restore publish mapping records and referenced key files
together. If every key copy or mapping copy is unavailable, pseudonym
resolution fails visibly and no unverified destination is forwarded.

The resolution-failure alarm defaults to five failures in 60 seconds and
clears below two failures. Operators may configure finite positive thresholds
with `clear_count < raise_count`.

The policy is managed through F10 by the authenticated REST API
`GET/PUT /v1/policies/topology-hiding` and the HTTPS CLI commands
`topology show` and `topology replace`. Replacement accepts the complete
`topology_hiding` object as bounded JSON input, requires the current
configuration version, and is administrator-only and audited. Key-file paths
and key material remain bootstrap-managed and are not exposed by these
operational configuration endpoints.

### Core runtime configuration API

The local `opendsc_config` manager is the sole mutation authority. Its
authenticated, audited `command/2` path supports schema-1 apply, update and
rollback; actorless mutation calls and the legacy
`provision_administrator/2` entry point return `audit_unavailable`. Caller-
supplied actor maps are not authorization. F15 exposes selected versioned
mutations, including administrator peer updates, through its audited REST/CLI
boundary; these are adapters to the F10 authority, not alternate writers.
The local complete-document API takes a positive expected active version and
a JSON binary or equivalent binary-key JSON map; it is not a patch. REST/CLI
[whole-configuration methods](#whole-configuration-methods) accept only the
public operational envelope, excluding bootstrap and credentials; they are not
an arbitrary internal-document import.

Route changes are hot; peer-local endpoint changes are warm. Bootstrap changes
require restart. Requests pin one committed snapshot and peer-definition
revisions across retries; candidate resources cannot authorize application
traffic before commit. SCTP endpoints require a supported OTP build and Linux
kernel SCTP; bind actual configured local addresses and verify them at the
socket, not only in the accepted document.

A successful command returns a correlated result containing
`{ok, #{outcome => applied, version => V, persisted => Boolean}}`.
An applied-but-not-persisted result means running state changed: inspect
`status/0` rather than retrying blindly. The manager retries the latest pending
primary/history publication and keeps captured startup recovery promotion as
a separate obligation. Known compensated warm failure reports `rolled_back`;
uncertain effects or failed restoration fence traffic and stop the node. A
caller timeout does not cancel an executing change. Focused endpoint, rollback,
and stale-retry regressions pass; full F10 acceptance is still incomplete.

`snapshot/0` returns `{ok, Snapshot}` for the committed immutable snapshot.
`status/0` returns `{ok, Status}` with active and persisted versions, source,
phase/outcome and pending obligations. Its `pending` list distinguishes
`history`, `primary`, `cleanup` and `last_known_good`; `pending_reasons`
maps these to bounded codes, including `durability_unknown` when a rename or
cleanup cannot be confirmed durable. `blocked_by_history` means the primary
is waiting for required history; `storage_failed` reports another storage
failure. `reason_unavailable` can describe an obligation retained across an
upgrade from a manager without reason tracking. Cleanup includes failed
removal or directory sync of reserved temporary files, including files
rediscovered on restart; unexpected replacements are not deleted. It can
remain alongside a newer pending publication. No path or filesystem error
is included in these reasons.

`persisted_version` and `config.persisted` describe acknowledged primary,
history and retention publication; independent recovery or temporary cleanup
can still be pending. Startup syncs the protected directories before treating
loaded managed files as durable; unconfirmed syncs remain pending. A valid
primary also resumes cleanup of obsolete older history files. Fallback cleanup
does not rewrite the primary or prune its history.

Snapshot and status return `not_ready` before boot commit; history, export and
mutations return `not_ready` until startup confirmation. `history/0` returns
`{ok, History}` containing the newest N applied version summaries and
independent last-known-good availability; N defaults to 10. `export(Version)`
returns `{ok, JsonBinary}` for available canonical configuration contents,
without live state.

`rollback(ExpectedVersion, TargetVersion)` verifies available retained or
last-known-good contents and runs ordinary validation, warm actions and
persistence as a new version. Success includes `rollback_source`; it does not
revive old sockets or in-flight work. Pending retained contents are available
while the manager owns them, but unpersisted state is not guaranteed after
restart. Missing or invalid targets reject without changing active state.
Fallback startup leaves primary bytes untouched; only an explicit persisted
apply/rollback or later valid-primary startup clears the recovery condition.

See the [normative API contract](https://github.com/bertuola/OpenDSC/blob/main/specs/010-runtime-configuration/contracts/configuration-api.md)
for required acceptance assertions and result/privacy rules. Implementation
evidence is not a full F10 deployment claim.

### Admission and capabilities

Inbound CER Origin-Host, Origin-Realm and **actual TCP source IP** must jointly
match one inbound entry. CER Host-IP-Address does not authorize a connection.
After checking complete inbound matches, rejection precedence is:

1. Complete outbound match: `wrong_direction`.
2. Any configured actual source address: `identity_mismatch`.
3. Otherwise: `unknown_address`.

These failures receive CEA 3010 and closure. A duplicate live inbound connection
closes without CEA and leaves the original usable. Outbound CEA identities must
match the configured peer. The F1 base callbacks still reject application
requests; the F3 relay path forwards proxyable requests through an exact realm
route only when the target is admitted, watchdog-usable, application-eligible,
and neither ingress nor visited.
P-cleared requests receive 3002. Mandatory protocol validation errors retain
their RFC result (for example invalid R+E flags: 3008; unsupported version: 5011),
as explicitly confirmed during T057 implementation. These emit `diameter.request.invalid`
with header/context, actual result and `protocol_validation_failed`; ordinary 3002
base-path rejections emit `diameter.request.rejected`.

The minimum relay envelope requires Origin-Host, Origin-Realm and
Destination-Realm; missing mandatory identities give 5005, duplicate singleton
routing AVPs 5009 and invalid identities 5004. An own Route-Record loop gives
3005 before unknown realm lookup (3003). Local Destination-Host, unusable/
ineligible/source/visited target and initial connection/timeout exhaustion
give 3002. F6's per-attempt timeout defaults to 1000 ms, including legacy
routes. Alternates follow the matched pool's connection/opt-in timeout/error
policy described above. Non-trigger target answers remain unchanged; initial
Result-Code exhaustion preserves its first triggering error answer.
Generated errors preserve Session-Id, ordered Proxy-Info and required
Failed-AVP, with the original incoming identifiers.

By default CER/CEA advertise only Relay Auth-Application-Id 4294967295
(RFC 6733 section 2.4). A peer with `advertised_applications` instead
advertises exactly that proxy list, plus applications of backends hosted on its
local identity; backend identities advertise their bound applications. All
CER/CEA carry the configured local identity/Vendor-Id, Supported-Vendor-Id 10415, Product-Name OpenDSC and the
connection's actual local IP. Firmware-Revision and Origin-State-Id are absent.

### Timers and stop

The capabilities deadline runs from inbound connection notification or outbound
CER transmission. OTP owns protocol timers and watchdog recovery counters.
`diameter.peer.capx_timeout` includes `direction` (`inbound` for CER wait,
`outbound` for CEA wait), `deadline_ms` and full known endpoint/context fields.
Tw is independently jittered by +/-2000ms at each rearm. Tc governs initial
failures and watchdog termination, including received DPR with causes 0/1/2;
an established outbound connection recovering inside a surviving watchdog uses Tw.
OTP may apply a 1000ms rapid-restart guard to subsecond Tc.

Retry events identify `tc`/`tw`, exact/bounded timing and lower/upper delay bounds.
They do not claim to observe OTP's selected jitter or timer-rearm timestamp:
`scheduling_anchor` is null and `observed_at_ms` is the registry's monotonic
observation time. Delay bounds describe the OTP timer duration, not a countdown
from log publication. Wire tests measure from physical closure independently;
delaying registry observation must not relabel the publication time as a timer anchor.

Incoming DPR is answered with DPA. OTP's separate default 5000ms incoming-DPR
closure grace is not the configured outgoing DPA deadline.
Outgoing timeout classification waits for both owner and TCP-process termination,
joining the TCP process's prior synchronous observations. A late matching DPA cannot
be misreported as timeout; a DPA with nonmatching identifiers does not complete it.

`opendsc:stop().` gates new admissions/attempts and signals all Open peers with DPR
cause 2 concurrently. Non-Open connections close without a fabricated DPR event.
Each outgoing DPA timer is independent. The shared inner monotonic stop budget is
`1000ms signaling + dpa_timeout_ms + 1000ms terminal-event join`; call and child
budgets add 1000ms outer teardown allowance. Repeated stop does not renew the
deadline. Physical monitors and the subscribed service-stop boundary are joined;
direct/failure worker waits continue processing subscription events. Terminal
observations are submitted to the logger before successful
teardown; logger output-device flushing is not a durability guarantee.
Budget/worker/join failures are explicit errors, not graceful-stop success. Failure
cleanup closes owned sockets and peer FSMs, removes Diameter's retained transport
configuration, and joins terminal observations within the remaining outer allowance;
cleanup timeout/failure has its own explicit integration event. Reserve 100ms of the
outer allowance for replying to callers. A repeated failed stop returns the failure,
not a fabricated successful graceful stop.
Since bounded cleanup can expire or the service process can crash, startup stops the
old owned Diameter service and removes retained transport configuration before creating
the new service. The completed public stop is its old-service terminal fence. Errors
fail startup explicitly, and restart does not revive stale additional listeners.
Diameter also uses its documented monitor option for the owning OpenDSC service process.
Shared OTP dependencies are not stopped by OpenDSC.
Accepted/recovering attempts retain sanitized endpoint context until required terminal
subscription observations join, then evict on a 1000ms cycle. Physical-first event
arrival cannot fabricate an initial-Tc retry for established recovery; final down/retry
publication and repeated up/watchdog observations are deduplicated per connection.
Logical peer-down at suspect is not a terminal fence; final owner-keyed watchdog-down
is. Initial failed exchanges use closed events for matching dead, non-admitted owners.
Delayed terminal context, failed-exchange cleanup and fresh reaccept are tested without
replacing live/new ownership or retaining raw packets.

### Logging and runtime compatibility

See the [event catalogue](operations/log-events.md) for the nested JSON schema,
field paths, sensitivity classes, triggers and levels. Events include known
configured/claimed identities, provenance, observed endpoints and explicit nulls
for unavailable context. `ts` is UTC RFC 3339 with six fractional digits.
Arbitrary application AVPs, raw runtime reports, packet bytes and socket handles
are not serialized.
Once a socket is acquired, its actual local/remote addresses and ports override
configured defaults and wildcard binds in log context, regardless of registration
order. Configured and exchanged identities retain their separate provenance.

F3 routing context adds the configured target id, incoming hop/End-to-End ids,
numeric command/application, validated message Origin-Host/Destination-Realm
and lowercase SHA-256 Session-Id hash. Missing/malformed identities are null.
`diameter.routing.forwarded` is debug send intent (filtered by default info
logging); it may precede a late warning rejection and never guarantees delivery.
Telemetry 1.4.2 exposes only count, configured peer id and bounded
`s6a|other` / `ulr|air|other` categories. No exporter, raw Session-Id, packet
or application payload is emitted; see [monitoring](operations/monitoring.md).

IMSI, MSISDN, IPv4 and IPv6 values are partially masked; missing or invalid
private prefix metadata omits the value. Authentication and subscriber-profile
data are never logged. F3 Session-Id correlation remains SHA-256 only; raw
Session-Id and application payloads are never emitted. There is no unmasked
logging mode. OpenDSC sends one JSON object per line to stdout for host journald
collection. Retention is controlled by the host's journald policy; the
application adds no rotating-file handler, archive, deletion timer, or
retention-duration setting. OTP runtime report content is classified safely,
not dumped verbatim. The application installs and restores its logger formatter
and safety filter during its lifecycle callbacks.

**Exact OTP 29.1.2 is required**, including Diameter 2.7.2. The adapter relies on
the source-visible, non-public FIRST `{module, opendsc_socket}` diameter_tcp option.
All socket operations delegate to gen_tcp/inet with original ownership and framing.
Do not upgrade the OTP patch without rerunning compatibility and acceptance tests.
The remaining release gates and measured evidence are in
[the validation guide](https://github.com/bertuola/OpenDSC/blob/main/specs/001-peer-connectivity/quickstart.md).

### SCTP options, defaults and migration

SCTP uses OTP `diameter_sctp` for the association, framing, capabilities,
watchdog and transaction timers (RFC 6733 section 2.1). OpenDSC explicitly sets
the following per-peer values; omitted named-set keys inherit `default`.

| JSON parameter | Default | Tested `tuned` example | Allowed values | OTP option field |
|---|---|---|---|---|
| heartbeat_ms | 30000 | 1000 | 1-3600000 ms | sctp_peer_addr_params.hbinterval |
| path_max_retrans | 5 | 3 | 1-20 | sctp_peer_addr_params.pathmaxrxt |
| assoc_max_retrans | 5 | 3 | 1-40 | sctp_associnfo.asocmaxrxt |
| rto_initial_ms | 3000 | 500 | 1-3600000 ms | sctp_rtoinfo.initial |
| rto_min_ms | 1000 | 100 | 1-3600000 ms | sctp_rtoinfo.min |
| rto_max_ms | 60000 | 1000 | 1-3600000 ms | sctp_rtoinfo.max |
| sack_delay_ms | 200 | 100 | 1-500 ms | sctp_peer_addr_params.sackdelay |

RTO values must satisfy min <= initial <= max. The defaults follow the
RFC 9260 recommended profile (section 16) except association retransmissions: the project
uses 5 rather than 10 so the built-in set remains consistent for a single
path as well as two paths. If association retransmissions exceed path
retransmissions times the configured path count, startup continues with a
warning event and `sctp_parameters_inconsistent` processing-error alarm.
Changing the set or path count reevaluates that condition.

SCTP sockets explicitly enable `hb_enable` and `sackdelay_enable`, applying
path parameters through the wildcard address `{{0,0,0,0},0}` before connect
or listen. Accepted associations inherit their listener's peer-selected
values. `parameter_values_readback` in `opendsc_sctp_SUITE` verifies all seven
kernel values and event metadata for both directions with the default and
the `tuned` example above. Kernels can clamp options; validation bounds alone
are not evidence of applied values.

| Other explicit transport option | Fixed behavior |
|---|---|
| unordered | true; packet loss does not impose ordered-stream delivery on later messages |
| sender / packet | false / raw; retain the received association ID and restore Diameter stream metadata before delegating to OTP |
| ip / inet or inet6 | Every configured local address and its common address family |
| raddr / rport | Every configured remote address and the outbound peer port |
| port | Configured inbound listener port; outbound source port remains ephemeral |
| bind_to_device | Peer/listener device, when configured; no device option when absent |

Stream counts and stream selection are not configurable in OpenDSC.
Negotiation uses the pinned OTP/kernel defaults; OpenDSC does not force a
fixed negotiated count or replace OTP's stream handling. SACK frequency is
not exposed because OTP provides no per-association option for it.

Path observation polls association-specific kernel state every second.
Flaps shorter than the interval can be missed. The two-second event/alarm
bound starts when the kernel reports inactive/active, not at the physical
fault or repair; heartbeat, RTO and retransmission limits govern the separate
physical-to-kernel delay. The default 30-second heartbeat does not promise
two-second physical outage detection. Path alarms bypass startup grace and
debounce, are reasserted after alarm-store restart, and clear on path recovery
or association closure. See [ADR-0009](adr/0009-f8-sctp-transport.md).

Device binding is Linux-only; unsupported platforms reject bound peer and
listener settings explicitly, while unbound TCP remains supported. Linux
before 5.7 requires `CAP_NET_RAW` for `SO_BINDTODEVICE`; later kernels and
host policy can still impose restrictions. Network-namespace/VRF setup
requires root or the appropriate administrative capabilities. Do not make
BEAM setuid or weaken system-wide permissions to run the tests.

The security minimum within the OTP 29 line is 29.0.2 for the SCTP
ERROR/ABORT parsing fix (CVE-2026-49759); this project still requires **exact
OTP 29.1.2**, rebar3 3.28.0, an SCTP-enabled build and Linux SCTP support.
The minimum is not permission to relax the exact toolchain pin.

F10 requires an explicit local address and port for every peer. TCP uses
scalar addresses; SCTP may use either scalars or equal-length one/two-address
arrays, never both forms for one side. Invalid entries reject the entire
document; the old skip-invalid-entry policy is not a migration fallback.

### Policy foundation (F12, incomplete)

The optional `roles` and `partners` arrays default to empty in the current
schema. Obsolete development formats are not migrated.
Bootstrap settings, including `incoming_maxlen`, remain separate from this
operational JSON.

A role entry has `realm`, `application_id`, and `role`
(`relay` or `proxy`). Realm/application keys are unique after case-insensitive
Diameter identity normalization. Proxy is currently accepted only for S6a/S6d
Application-Id 16777251; an absent mapping defaults to relay.

A partner entry has a unique `id`, `peer_ids`, separate
`inbound_origin_realms` and `outbound_destination_realms`, `applications`,
`commands`, `on_reject`, and `remove_avps`. A configured peer may belong to
only one partner. Realm matching is exact and case-insensitive; application
identities are unsigned 32-bit and command codes are unsigned 24-bit. Empty
realm scopes always grant no permission. The optional `screening_mode` is
`enforce` or `allow_all`. Explicit `enforce` checks all four lists, including
when realm scopes are symmetric. `allow_all` requires both realm scopes to
be nonempty and bypasses only application and command lists. If the mode is
omitted, equal nonempty realm sets infer allow-all; otherwise all four lists
are enforced. Unknown modes or an empty explicit allow-all realm scope reject
the entire candidate. `on_reject` is `{"action":"discard"}` or
`{"action":"answer","result_code":N}`; the decoder currently bounds N to
3xxx or 5xxx, but that syntactic check does not resolve standards-valid answer
semantics. The only currently supported removal is the root-level DRMP AVP
(vendor ID 0, code 301) for an allowlisted S6a/S6d request command. Its
command grammar marks it optional; nested paths and other AVPs are rejected.
Removing DRMP deliberately removes explicit message-priority signaling.

With empty `partners`, the configured topology supplies a default only when
the origin realms of enabled inbound peers equal the explicit-route realms
having an enabled configured target, and both sets are nonempty. Route targets
can use either connection direction: inbound/outbound identifies who initiates
the connection, not request flow. Matching is exact and case-insensitive.
Any `default_route` disables this inference. Disabled/missing targets cannot
establish destination scope. Nonempty partners disable the global default and
unassociated peers deny. The default does not bypass admission, capabilities,
message validation, route selection, loop prevention or retry reauthorization.

Application IDs and command codes accept numbers, decimal strings and
case-insensitive registered names, bounded to 1024 bytes. `ULR` and `ulr`
both resolve to 316. Application fields in routes, roles, peer advertisements,
partners, backends and removal rules accept names. Peer advertisement lists
also retain their legacy standard application aliases. A named command in
`commands` must resolve uniquely among the partner's applications and remains
application-scoped. Explicit scope objects, such as
`{"application_id":"s6a","command_code":"ULR"}`, disambiguate names.
Unknown names, ambiguous scopes and duplicate resolved permissions reject.
Native exports and CLI/REST reads present registered aliases and canonical
request names in scoped objects. Internal snapshots, history and backups use
numeric identities. Unknown numeric IDs and legacy unscoped numeric command
permissions stay numeric on round-trip, preserving their original scope.
An ID whose registered aliases collide case-insensitively is also presented
numerically; ambiguous name input is rejected.

**Upgrade class: rolling restart.** The durable schema remains 1; omitted
`validation_mode` compiles to `strict` and is explicit in canonical exports.
Complete core deployment before publishing new `screening_mode`,
`validation_mode` fields or scoped command objects, which older cores reject.
No gen_server/ETS state shape is changed, and no live conversion of in-flight
compiled policies is promised. Restrictive symmetric deployments must stage
explicit `enforce` with the new core's startup configuration; do not apply
that field to a still-running older core.

The request path consumes the captured policy generation for ingress and
egress screening, selects relay or proxy behavior independently of routing,
and applies only the proven DRMP removal profile in proxy mode. The optional
per-peer `validation_mode` is implemented: omitted or `strict` rejects
S6a/S6d application-validator failures; `non_strict` logs and permits safely
decoded validator findings from that peer to continue. It never bypasses
decoding, answer correlation, admission, partner screening, route eligibility
or loop protection. This is an interoperability exception, not a conformance
claim. The F12 feature remains incomplete: conditional AVP semantics, full
enum domains, broader removal proofs and full local acceptance are still open
gates. Independent stack interoperability is optional.

An optional peer `s6a_node_type` may be `mme`, `sgsn`, or `combined`.
Only set it for the configured peer itself: OpenDSC uses it when the admitted
peer's Origin-Host matches the request's Origin-Host, and does not apply it to
requests relayed from another origin. Each partner can instead supply an
`origin_node_types` array of objects with `origin_host` and `node_type`
(`mme`, `sgsn`, or `combined`). Hosts are matched exactly, case-insensitively,
within the admitted peer's partner policy; duplicates and conflicts with a
direct peer's configured node type are rejected. This mapping does not
authenticate the Origin-Host or grant authorization. Unmapped origins do not
receive node-type dependent AIR, ULR or PUR validation. Immediate-use
conditions remain unvalidated because sender intent cannot be inferred.

### Management credential authority (F15, incomplete)

F10 owns management identities, authorization roles and token digests.
This foundation does not enable a management listener: TLS, HTTP authorization
and synchronized audit remain separate required startup gates.

| Parameter | Source | Type/default | Validation | Change class |
|---|---|---|---|---|
| management_users | Operational schema 1 | Optional array; default empty | Unique user IDs; nonempty authority retains an enabled administrator with an active token | hot |
| user_id | Each user | UTF-8 string | 1-128 bytes, no ASCII control characters | hot |
| role | Each user | Required enum | viewer, operator, administrator; unrelated to Diameter relay/proxy roles | hot |
| enabled | Each user | Required boolean | Disabled users cannot authenticate or authorize cached identities | hot |
| tokens | Each user | Required array | Globally unique token IDs and digests; each token has exactly one owner | hot |
| token_id | Each token | UTF-8 string | 1-128 bytes, no ASCII control characters; generated IDs are random | hot |
| token_digest | Each token | Required string | Lowercase, 64-character SHA-256 digest; no raw credential is persisted | hot |
| created_at, revoked_at | Each token | Unix seconds; revocation optional | Nonnegative integers; revocation cannot predate creation; a revoked token cannot authenticate | hot |

The current fresh-install format is schema 1. Unsupported or obsolete
development formats are rejected, not migrated. A nonempty credential authority
must retain an enabled administrator with an unrevoked token; an empty
authority is valid but read-only.

Provision the first administrator in the protected initial seed before
starting the node. Generate 32 cryptographically random bytes offline, encode
them as unpadded URL-safe base64, and store the encoded token in a newly
created, service-account-owned mode-0600 file. Compute lowercase SHA-256 over
the encoded token bytes and put only that digest in the seed's `token_digest`.
The seed's `management_users` entry requires `user_id`, `role`
(`administrator`), `enabled` (`true`) and `tokens`; each token requires a
unique `token_id`, `token_digest` and Unix-second `created_at`. Protect the
seed as described above. Use an offline program that writes the token directly
to its protected file; do not print it or put it in command arguments, shell
history, logs or source control. No default credential exists.

This procedure is for initial installation, not an upgrade or credential
reset. Existing managed primary/history/LKG state is never silently replaced
from the seed; unsupported earlier development formats are rejected rather
than migrated. Back up the credential file separately from configuration
artifacts and restrict it to the service account.

The native audited command path is required for subsequent apply, update and
rollback. Use the installed management operation matrix in the
[canonical OpenAPI](../apps/nf/opendsc_management/openapi.json) for credential changes;
a direct manager call is not a substitute. `opendsc_config:provision_administrator/2` and actorless
manager calls remain blocked with `audit_unavailable`; an actor map or direct
manager call is not authorization. The management listener is a separate TLS
deployment setting and is not enabled by the Erlang core.

`authenticate/1` returns the authenticated user ID, token ID and role, never
the digest. `management_users/0` returns versioned user identities, roles and
enabled states without token records. Exports and public snapshots are
redacted views, not complete replacement candidates.

Encrypted F11 backups preserve private authority, including digests, roles and
revocations, but not raw tokens. Store token files separately and protect
backup keys. An offline restore can revive revoked credentials and roles;
review and rotate affected credentials once audited mutations are available.
Do not use a backup with empty authority as an online way to clear users.

#### F15 cold management listener bootstrap

The separately built `opendsc_management` application defaults to `enabled:
false`. Its `Bootstrap` validator accepts only the settings below; unknown
or duplicate keys, invalid types/ranges and inconsistent page sizes fail
explicitly. Settings are cold and require management restart. Operational
documents and credential changes still go only through F10.

| Management release setting | Default | Constraint / optional environment override |
|---|---|---|
| `enabled` | `false` | Boolean; `OPENDSC_MANAGEMENT_ENABLED` accepts only `true` or `false` |
| `scheme` | `"http"` | `"http"` or `"https"`; HTTP is loopback-only and rejects Authorization headers; `OPENDSC_MANAGEMENT_SCHEME` |
| `auth` | `"none"` | `"none"` (tokenless requests act as an anonymous viewer) or `"token"` (HTTPS and bearer token required); `OPENDSC_MANAGEMENT_AUTH` |
| `bind_address`, `port` | `127.0.0.1`, `8443` | Literal IPv4/IPv6; HTTP permits IPv4 loopback (127/8) or IPv6 `::1` only; HTTPS may bind any valid literal; port 1-65535; `OPENDSC_MANAGEMENT_BIND_ADDRESS`, `OPENDSC_MANAGEMENT_PORT` |
| `certfile`, `keyfile` | required when enabled with `https`; rejected with `http` | `OPENDSC_MANAGEMENT_CERTFILE`, `OPENDSC_MANAGEMENT_KEYFILE` |
| `request_max_bytes`, `response_max_bytes` | 1048576 | 1-1048576; `OPENDSC_MANAGEMENT_REQUEST_MAX_BYTES`, `OPENDSC_MANAGEMENT_RESPONSE_MAX_BYTES` |
| `json_max_depth`, `identifier_max_bytes` | 32, 128 | 1-32 and 1-128; `OPENDSC_MANAGEMENT_JSON_MAX_DEPTH`, `OPENDSC_MANAGEMENT_IDENTIFIER_MAX_BYTES` |
| `page_size`, `page_max_size` | 50, 100 | 1 <= size <= maximum <= 100; `OPENDSC_MANAGEMENT_PAGE_SIZE`, `OPENDSC_MANAGEMENT_PAGE_MAX_SIZE` |
| `core_timeout_ms` | 5000 | 100-300000; `OPENDSC_MANAGEMENT_CORE_TIMEOUT_MS` |

`apps/nf/opendsc_management/config/runtime.exs` parses only supplied environment overrides,
leaving absent values to release configuration and the documented defaults.
Invalid numeric/boolean syntax fails without reflecting the supplied value.
The release must include that runtime configuration provider before these
overrides can be used; staging it remains part of F15 release integration.
Do not pass bearer tokens through these settings.

With `auth` `"none"` (the default) a request without an `Authorization` header
runs viewer operations (health, peers, routes, policies, versions, alarms,
backups list, metrics) as the fixed `anonymous` viewer, without audit, and
startup does not require provisioned users or the audit journal. Plain HTTP
is loopback-only and rejects every `Authorization` header; non-loopback binds
require HTTPS. Use HTTPS for any authenticated request.
Privileged operations still need a valid token and the audit journal; a
presented token is always verified. Set `auth` to `"token"` to require HTTPS
and a token for every request and restore the provisioning/audit startup gate.

Certificate/key paths must be nonempty UTF-8 of at most 4096 bytes without NUL.
Install material in protected operator-owned directories. PEM files must be
regular, single-link, non-symlink files no larger than 65536 bytes; the private
key must have no group/other permissions. The leaf must be currently valid
and match the unencrypted key. The HTTPS listener serves only TLS 1.3, never a
plaintext port. Clients must verify their CA trust and the server hostname.

With mandatory tokens, startup checks F10's credential-free `management_status/0`
(current version and provisioned state), activates only the fixed native
audit service, and verifies a synchronized readable journal. Missing authority,
unprovisioned access, audit failure, timeout, invalid TLS and bind failure
prevent listener startup. The [canonical OpenAPI](../apps/nf/opendsc_management/openapi.json)
defines public routes and method envelopes. A declared route does not establish
provider readiness or whole-feature acceptance; unavailable capabilities must
remain explicit failures.

The Erlang core owns release setting `audit_timeout_ms` (default 5000,
integer 100-300000); it is not an `opendsc_management` setting or environment
override. Invalid values prevent core startup and native audit activation/admission. Startup
recovery uses this budget, and it caps caller-requested transaction/history
deadlines, including queue time, without restarting an in-progress deadline.
Production audit startup reads it from F10's validated runtime bootstrap once.
Only a recovered owner's PID-bound immutable budget is published; stale or
recovering owners cannot expose a usable value. Change it through core release
configuration and restart the core.

Management's in-process `OpenDSC.Management.Application.readiness/0` reports
management availability and rechecks current credential/audit prerequisites
under its cold core-call deadline. It does not change `opendsc:status/0`,
F11/systemd readiness, or require any remote peer to be connected. Common HTTP
body/output/core-call helpers inherit endpoint limits; controllers may tighten
but cannot raise them. Resource-specific identifier/page checks must use the
installed cold settings when their handlers are implemented.

#### F15 trusted peer observations

The public Erlang `opendsc:peers/0` returns
`{ok, #{version => Version, items => Views}}`. Each view contains only
allowlisted normalized peer configuration under `configured` and an observed
`state`. It includes configured peers without connections; it does not expose
owner PIDs, sockets, raw capabilities, credentials or protocol payloads.

`connected` requires a living current-revision owner, registry admission and an
up observation, plus an okay watchdog observed through OTP Diameter's public
service API. A retiring current-revision connection is `closing`; other tracked
current-revision connections, including watchdog recovery, are `connecting`.
Absent, terminal or dead owners are `disconnected`. An inbound listener's idle
acceptor is not a connection. OTP Diameter still owns all protocol decisions.

The registry serializes the join through `opendsc_registry:peer_snapshot/3`;
`opendsc_service:peer_connections/0` supplies the public live-owner observation
without calling the registry. Collection verifies configuration version and
configuration/registry/service owner identities before returning. A changed
version or owner yields `{error, configuration_changed}`; absent authority is
`not_started`, stopping registry state is `not_ready`, and missing services,
missing registry or failed owner calls are `unavailable`. These failures are
never replaced by an apparently disconnected peer list.

This is a version-bound observation, not an atomic network-state snapshot or
connection reservation. Each public owner call has its normal bounded timeout;
adapters must also bound the complete collection. This trusted local API does
not authenticate callers. The HTTPS peer route adds authentication, canonical
JSON address projection and bounded version-bound pagination. The REST-backed CLI follows that same boundary;
deployed-release and whole-feature acceptance remain separate.

#### F15 configuration REST operations

The separately enabled TLS management listener implements peer list/add/remove
and administrative enable/disable, routing-table read/replace, screening
partners/application-role read/replace, and backend-binding read/replace.
Viewers, operators and administrators can read these resources; only
administrators can change them. All changes require a strong quoted `If-Match`
version and synchronized audit admission and outcome.

Routing, screening and binding GETs return their canonical resource fields and
a strong `ETag` containing the exact exported F10 version. Send that validator
unchanged as `If-Match`. Peer pages instead include the source `version` and a
bounded continuation; a continuation cannot cross versions. Live observations
can change within one version and are not connection reservations. Concurrent
configuration changes produce explicit conflicts, not merged or retried writes.

Routing replacement requires `routes`; screening requires `partners` and
`roles`; bindings require `backends`. Unknown envelope fields are rejected.
Optional omitted fields remain unchanged under F10's field-replacement
primitive. Credentials and unrelated configuration are never reconstructed
from a redacted export or overwritten by these adapters. The core alone
validates provider-owned definitions, plans changes, compensates failed warm
actions, publishes a version and reports whether persistence completed.

Rejected definitions remain 422 problems, stale versions are 412, compensated
failures report no applied change, and uncertain restoration is not success.
Cold backend/hosted-identity changes remain 409 `restart_required` rejections;
the adapter does not pretend they became active or restart the node.
Topology hiding has separate [F14 policy and key prerequisites](#topology-hiding-f14).
Unavailable providers return explicit capability failures; an API declaration
is not evidence that a provider or release has passed acceptance. The CLI uses
the same REST contract; deployed-release parity and complete F15 acceptance
remain separate gates.

### Audit sequence state

Native audit admission requires a protected
`audit-sequence.json` in `config_state_dir`. For a **verified fresh
installation only**, with all OpenDSC instances and audit owners stopped,
the deployment operator can call
`opendsc_config_store:provision_audit_sequence(StateDir, ReleaseRoot)` in a
trusted Erlang environment as the service account. Both arguments are
absolute paths; `ReleaseRoot` is the OpenDSC application directory returned
by `code:lib_dir(opendsc)`. Check for `ok`; an error is not successful
provisioning. The operator must independently verify that no prior audit
sequence exists: an empty journal or missing file is not proof of freshness.

Preserve the counter across restarts. F11's configuration inventory does not
include it; do not add it as an external backup file or restore an older
counter. If the file is missing, corrupt, uncertain or older than retained
audit history, audit admission fails closed; do not reinitialize it as a repair.
Recovery from lost or rolled-back sequence state remains unresolved.
Fresh provisioning does not establish full deployment acceptance.

An in-flight sequence operation may outlive the audit owner or application
stop. While it remains blocked, audit recovery and fresh provisioning fail
closed. Do not terminate its guard or reset the counter to restore availability;
investigate the underlying storage failure.

## Deployment reference

These lifecycle and feature boundaries complement the single first-installation
procedure above. Preserve the stated limits of historical local evidence.

### Foreground execution and bounded shutdown

Build a release on Linux for the target architecture. Start the generated
release in the foreground with its `bin/opendsc foreground` command. The F1
application stops its peer activity within a bounded shutdown path and sends
the configured stop disconnect cause to connected peers.

The foreground command remains useful for development. The project is a
learning project and is not intended for production networks. Use the
[configuration reference](#configuration-reference) for startup settings.

### F5 alarm management

The application supervisor now includes the F5 alarm supervisor on Linux.
Before any F5 child starts, it validates the required absolute alarm-history
path against the release roots and Linux mount topology, prepares the stable
sampler lock, and probes the independently supervised sampler service. Startup
fails closed if these checks fail; there is no volatile-history or
unsupervised-sampler fallback. The sample `releases/dra/sys.config` path is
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
service using [section 9](#9-prepare-the-separate-f5-disk-sampler).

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
a user manager/session is not established by that run. It predates the F11
application service integration described below.

The sampler uses `/bin/df`, `/bin/sh`, GNU coreutils `timeout` and `head`,
util-linux `flock`, and a working systemd user manager and user bus for the
OpenDSC identity. Its managed service owns its subprocesses in a cgroup. The
runtime does not claim bounded termination during an uninterruptible kernel
wait. Earlier development validation used a transient unit; the later T025
evidence above used a separately installed persistent per-history unit.

### F11 systemd lifecycle

The release profile includes `releases/dra/systemd/opendsc.service`, configured
for `Type=notify`, `NotifyAccess=main`, and watchdog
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

Backups exclude live transactions and peer state. Protect the backup key
separately and test recovery on a disposable host; retain the previous immutable
release and a verified backup before attempting a change.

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

### F15 management service

The separately built management application is disabled by default. This
guide's installation path explicitly selects HTTPS, mandatory tokens and port
8443 in the selected external Erlang bootstrap. For other modes and defaults,
see [cold management listener bootstrap](#f15-cold-management-listener-bootstrap).
Mix environment overrides work only when their runtime provider is loaded;
they do not configure the currently staged Relx release. Listener/adapter
settings are cold and require management restart.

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

## General logs and the F15 audit journal

General events keep the existing default journald destination and shared
`opendsc_json_formatter`. Do not set `LogNamespace` on `opendsc.service`:
that would move general events into the separately retained audit stream.
The [event catalogue](operations/log-events.md) defines permitted fields and categories.
No application-managed log file or Elixir Logger backend is used.

### Linux installation

The verified baseline is systemd 255. Install the root-owned deployment files
from `releases/dra/systemd` before enabling the updated `opendsc.service`:

- `opendsc.service`, `opendsc-audit-sync.socket` and
  `opendsc-audit-sync@.service` belong in `/etc/systemd/system`.
- `journald@opendsc-audit.conf` belongs in `/etc/systemd`.
- `systemd-journald@opendsc-audit.service.d/10-opendsc.conf` belongs in
  `/etc/systemd/system/systemd-journald@opendsc-audit.service.d`.

The `opendsc` system user/group must already exist. Root performs installation,
`systemctl daemon-reload` and service enablement; the Erlang service never
installs units or changes host permissions. The main unit requires the audit
namespace daemon and socket broker but does not run OpenDSC as root.
The instance-specific journald drop-in sets group `opendsc`, directory mode
2750 and umask 0027, preserving service read access after journal rotation
without granting access to the default journal or its control endpoint.
Host journal administrators remain trusted OS administrators; REST roles do
not replace operating-system access controls.

### Independent retention

| Setting | Shipped namespace policy | Effect |
| --- | --- | --- |
| `Storage` | `persistent` | Query only `/var/log/journal/<machine-id>.opendsc-audit`. |
| `MaxRetentionSec` | `30day` | Maximum retained age, not a minimum retention guarantee. |
| `SystemMaxUse` | `512M` | Namespace disk-use ceiling; space pressure can shorten history. |
| `SystemKeepFree` | `1G` | Preserve free space on the containing filesystem. |
| `RateLimitIntervalSec` | `0` | Disable journal rate limiting for the dedicated audit stream. |
| `SyncIntervalSec` | `5min` | Automatic maintenance does not replace per-operation synchronization. |

Operators must review all three age/space limits against the actual disk and
audit volume. Journald owns rotation and expiry. The isolated fixture verifies
production permissions across rotation and actual independent age/space expiry
using smaller explicit test-only retention overrides. It checks native expired
cursor rejection and empty history while a default-journal sentinel survives.
It uses automatic journald expiry, not manual vacuum or host clock changes.
Full deployed-release/REST/CLI acceptance remains pending.
Do not silently vacuum history to work around an audit failure.
A missing/vacuumed continuation cursor is an explicit invalid query, never
successful nearest-position pagination.

### Admission, synchronization and recovery

The core starts a dormant `opendsc_audit_sup` as its last Linux child. It opens
no journal endpoint during ordinary disabled-management startup. Trusted
management startup must explicitly activate the fixed native owner after
validating the remaining prerequisites. Activation recovers retained records
before enabling admission and installs the native OTP logger handler without
replacing a conflicting handler. Application shutdown removes only a newly
installed handler and preserves unchanged preexisting logger configuration.
Audit-owner restart does not restart Diameter or configuration authority.
If the audit supervisor exhausts its restart intensity, its replacement is
dormant: trusted startup/reactivation is required; privileged dispatch must
remain unavailable meanwhile.

The owner serializes synchronized intent, effect and synchronized outcome.
Only a definite synchronized outcome permits returning the original provider
result. An error-valued provider result remains an error. Timeout or failure
after admission is uncertain, not cancellation, and effects are never
automatically replayed. Recovery correlates operation IDs and immutable actor
metadata, records newly unresolved intents as uncertain, and does not infer
completion from configuration versions alone. No durable F10 operation-ID
linkage currently exists to prove an otherwise unrecorded completion.

Before publishing a subsequent valid intent, admission also reconciles pending
outcomes whose synchronization was not confirmed. Reconciliation and the new
operation share the original deadline. Failure prevents the new intent and
effect; already synchronized uncertain outcomes are not rewritten. Partial
reconciliation progress is retained. An administrator history read admitted
through this boundary therefore observes prior reconciliation without replaying
the earlier action. A direct trusted local history query is read-only and does
not itself initiate reconciliation.

The broker is root-owned, accepts no client commands and can synchronize only
`opendsc-audit`. Its mode-0660 socket permits the service group, with at most
eight concurrent connections. Each broker has a five-second runtime and
one-second termination bound. The native client validates root peer
credentials and the exact acknowledgement under the original operation
deadline. A successful `logger:log` call is not a durability receipt.

History uses `opendsc:audit_history/1`, with `limit` 1-100 (default 50),
optional opaque `cursor`, and `timeout` 100-300000 ms (default 5000).
The trusted local Erlang API does not authenticate tokens. REST/CLI integration
must enforce administrator-only access and synchronize auditing of that
privileged read before exposing it. History may be read inside an admitted
audit effect without recursively calling the serialized owner.

### Explicit failures and bounds

The query runner allows only fixed read-only journalctl options and the
persistent namespace directory. It checks root-owned protected directories,
readable regular single-link journals and restricted permissions, then runs
bounded integrity verification. On systemd 255, verification can exit zero
while ignoring a corrupt file; any verification diagnostic is therefore also
a failure. Malformed/untrusted rows, incomplete JSON lines, excess output and
repeated cursors are not dropped or converted to empty history.

Queries return at most 101 rows including lookahead and 1 MiB command output.
The store admits at most 128 journal files; startup recovery accepts at most
10000 retained records, and pending operations are bounded to 10000.
Excess is an explicit availability failure, not truncation. Integrity checking
shares the caller's deadline and can make large histories unavailable.
These fail-closed bounds need operational sizing; they are not a throughput
or high-volume acceptance claim.

Run `bash scripts/check_audit_namespace.sh` for the isolated rootless Podman
proof. It uses production units and components and changes no host journal
settings. See [ADR-0016](adr/0016-f15-management.md) and
[F15 status](increments/F15.md) for verified evidence and remaining gates.

## Related references

- [Application lifecycle, backup and offline recovery](operations/lifecycle.md)
- [Troubleshooting](operations/troubleshooting.md), [monitoring](operations/monitoring.md),
  [log events](operations/log-events.md) and [alarm catalogue](operations/alarms.md)
- [Architecture](architecture.md), [backends](backends.md) and [threat model](security/threat-model.md)
- [Canonical OpenAPI](../apps/nf/opendsc_management/openapi.json) and
  [published API copy](api/management.openapi.json)
