# First installation: OpenDSC with the HTTPS management API

This runbook consolidates the first-installation, systemd, audit and HTTPS
procedures, including corrections discovered while setting up the lab.
OpenDSC is a learning project; this is not a production-readiness claim.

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

## 1. Prerequisites and example paths

Use the exact toolchain in `.tool-versions`: OTP **29.1.2**, rebar3 **3.28.0**
and Elixir/Mix **1.20.5**. Build on Linux for the target architecture. Review
the native-library/platform requirements in [Deployment](deployment.md);
the current native release requires glibc 2.43 or newer. The verified audit
baseline is systemd 255.

Install the required host tools: OpenSSL, Python 3, curl, iproute2 (`ss`),
util-linux (`flock`), GNU coreutils, and the dependencies described in
[Installation](installation.md). SCTP additionally needs an SCTP-capable OTP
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
| Management URL | `https://localhost:8000` |

Use a different, new release directory for a different build. The examples
bind HTTPS to IPv4 loopback; clients below use `--resolve` to select that
address while validating the certificate's `localhost` name.

## 2. Establish that this is a fresh installation

Before provisioning anything:

1. Verify independently that this installation has no prior configuration,
   credential authority, audit counter or audit history to preserve.
2. Stop any existing `opendsc.service`, and gracefully stop any foreground
   OpenDSC/IEx instance. Installing systemd does not stop a foreground node.
3. If primary/history/last-known-good or audit state already exists, stop this
   runbook. Do not remove those files or initialize over them.

A missing file or empty journal is **not proof** of a fresh installation.
Initializing the audit sequence is not a recovery procedure.

## 3. Build and install the current release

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

## 4. Prepare protected directories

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

## 5. Provision the first administrator in the initial seed

Do this **before the first OpenDSC start**. There is no default administrator.
An empty credential authority is valid for read-only access but cannot
bootstrap itself through authenticated REST operations.

The following offline Python example, **run as opendsc**, creates:

- A new random administrator token in an exclusive mode-0600 file.
- A schema-1 seed containing only its SHA-256 digest.
- A separate, exclusive 32-byte F11 backup key.

It intentionally starts with no peers. Add reviewed peer definitions through
the API after management is working. It refuses existing target files and a
nonempty configuration-state directory; those checks supplement, but do not
replace, the independent freshness assessment.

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

## 6. Install HTTPS material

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

## 7. Configure the external Erlang bootstrap file

Copy the reviewed source configuration as a starting point, without overwriting
an existing installation's file:

<!-- example: manual; reason: installs the fresh external bootstrap configuration. -->
```sh
(
set -eu
sudo test ! -e /etc/opendsc/sys.config
sudo test ! -L /etc/opendsc/sys.config
sudo install -o opendsc -g opendsc -m 0600 \
  config/sys.config /etc/opendsc/sys.config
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
    {port, 8000},
    {certfile, <<"/etc/opendsc/tls/management.crt">>},
    {keyfile, <<"/etc/opendsc/tls/management.key">>}
]}
```

The binaries (`<<"...">>`) matter: Elixir string settings are not Erlang
character lists. Use a valid external bind IP and corresponding certificate
SAN if remote HTTPS access is required; also review the firewall and exposure.
There is no second plaintext listener on port 8000 after selecting HTTPS.

**Relx versus Mix:** `management/config/runtime.exs` parses
`OPENDSC_MANAGEMENT_*` variables during Mix startup. The currently staged Relx
release does not run that provider. Setting those variables in a systemd unit
alone does **not** enable or configure this release. Use the explicit
`opendsc_management` entry and `RELX_CONFIG_PATH` below.

## 8. Install audit and application systemd units

As the deployment administrator, from the source checkout:

<!-- example: manual; reason: installs reviewed systemd units and starts audit infrastructure. -->
```sh
sudo install -o root -g root -m 0644 \
  config/systemd/opendsc.service \
  config/systemd/opendsc-audit-sync.socket \
  config/systemd/opendsc-audit-sync@.service \
  /etc/systemd/system/
sudo install -o root -g root -m 0644 \
  config/systemd/journald@opendsc-audit.conf \
  /etc/systemd/journald@opendsc-audit.conf
sudo install -D -o root -g root -m 0644 \
  config/systemd/systemd-journald@opendsc-audit.service.d/10-opendsc.conf \
  /etc/systemd/system/systemd-journald@opendsc-audit.service.d/10-opendsc.conf
sudo systemctl daemon-reload
sudo systemctl start systemd-journald@opendsc-audit.service
sudo systemctl enable --now opendsc-audit-sync.socket
```

The namespace drop-in preserves restricted group readability across journal
rotation. The broker grants only fixed-namespace synchronization through a
root-owned mode-0660 socket. Review the independent retention/space limits in
[Logging and audit operations](operations/logging.md).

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

## 9. Prepare the separate F5 disk sampler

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
described above. See [Deployment](deployment.md#f5-alarm-management).
Do not replace an already active sampler or its permanent lock inode.

## 10. Provision the audit sequence once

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

## 11. Start and verify the HTTPS service

Only after all previous sections succeeded:

<!-- example: manual; reason: starts the configured application and checks host listeners. -->
```sh
sudo systemctl daemon-reload
sudo systemctl enable --now opendsc.service
systemctl status opendsc.service --no-pager
ss -ltn 'sport = :8000'
```

Expect a listener on `127.0.0.1:8000`. Diameter listeners on 3868/3869 alone do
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

## 12. Verify HTTPS and perform authenticated REST requests

First check the listener's TLS trust and hostname without sending a token:

<!-- example: manual; reason: checks HTTPS trust and an audited unauthenticated rejection on the installed node. -->
```sh
curl --silent --show-error --noproxy '*' \
  --resolve localhost:8000:127.0.0.1 \
  --cacert /etc/opendsc/tls/management.crt \
  --output /dev/null --write-out '%{http_code}\n' \
  https://localhost:8000/v1/health/live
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
  --resolve localhost:8000:127.0.0.1 \
  --cacert /etc/opendsc/tls/management.crt \
  --config /var/lib/opendsc/credentials/admin.curl \
  https://localhost:8000/v1/health/live
curl --silent --show-error --fail-with-body --noproxy '*' \
  --resolve localhost:8000:127.0.0.1 \
  --cacert /etc/opendsc/tls/management.crt \
  --config /var/lib/opendsc/credentials/admin.curl \
  --dump-header configuration.headers --output configuration.json \
  https://localhost:8000/v1/configuration
```

Require HTTP 200. Inspect `/v1/health/ready` separately: inspect its readiness
field, not just HTTP status. Configuration exports must not contain
`management_users` or token digests.

### Versioned configuration write

Every write needs an administrator token and the **current quoted ETag** in
`If-Match`. This minimal round-trip PUT reuses the complete configuration GET
body without introducing a peer or changing its settings. It is still an
audited mutation and publishes a configuration version.

<!-- example: manual; reason: tests a version-fenced audited configuration round-trip on the fresh node. -->
```sh
etag=$(awk 'tolower($1) == "etag:" {sub(/\r$/, "", $2); print $2}' configuration.headers)
test -n "$etag"
curl --silent --show-error --fail-with-body --noproxy '*' \
  --resolve localhost:8000:127.0.0.1 \
  --cacert /etc/opendsc/tls/management.crt \
  --config /var/lib/opendsc/credentials/admin.curl \
  --request PUT \
  --header 'Content-Type: application/json' \
  --header "If-Match: $etag" \
  --data-binary @configuration.json \
  https://localhost:8000/v1/configuration
```

Check the result's version, outcome and `persisted` field. Do not treat
`persisted: false` as restart durability. On a timeout or uncertain outcome,
inspect current configuration/version and correlated audit evidence before
retrying; never blindly replay a mutation.

### Peer configuration and the HSS validation option

The initial seed has no peers. Add the reviewed HSS definition with
`POST /v1/peers/configuration/hss`, using a newly fetched current ETag and matching body ID. Choose local addresses,
ports and Diameter identities appropriate for the actual host.
The complete creation body must include `"administrative_state":"disabled"`.

Once `hss` exists, use:

| Operation | Endpoint / body |
|---|---|
| Read configuration and its ETag | GET `/v1/peers/configuration/hss` |
| Read configuration plus live status | GET `/v1/peers/status/hss` |
| Update only validation mode | PATCH `/v1/peers/configuration/hss` with `{"validation_mode":"non_strict"}` |
| Replace the complete peer | PUT `/v1/peers/configuration/hss` with its complete definition |
| Enable or disable the peer | PATCH `/v1/peers/configuration/hss` with `{"administrative_state":"enabled"}` or `{"administrative_state":"disabled"}`; public peer configuration no longer accepts `enabled` |

Send administrator authentication and `If-Match` for every mutation.
POST/PUT use `Content-Type: application/json`; PATCH uses
`application/merge-patch+json`. The correct spelling is **`non_strict`**, not
`not_strict`. PATCH preserves unspecified fields. Complete replacement retains
the same ID and resets omitted optional fields to defaults, including
`local_identity` falling back to the primary identity.

Disable the peer before PUT, DELETE or a general PATCH, using a PATCH body
containing only `{"administrative_state":"disabled"}`. Fetch the new ETag
before the next edit. Other edits of enabled peers return 409 without effects.
A disabled peer may be re-enabled by PUT/PATCH; further edits require disabling
it again. Changing an existing
peer's local identity is cold and returns `restart_required`, even when the
peer is disabled. `non_strict` tolerates only safely decoded S6a/S6d
application-validator findings; it does not bypass decoding, screening,
routing or other protocol checks.

The HTTPS CLI uses the same REST boundary and safely reads the protected token:

<!-- example: manual; reason: verifies HTTPS access through the REST-backed CLI. -->
```sh
/opt/opendsc/current/bin/opendsc-management \
  --base-url https://localhost:8000 \
  --ca-cert /etc/opendsc/tls/management.crt \
  --token-file /var/lib/opendsc/credentials/admin.token \
  --format json peers configuration
```

### Whole-configuration methods

`/v1/configuration` supports GET, PUT, POST and PATCH. GET returns the public
operational document, reusable for PUT/POST; bootstrap and credentials are
excluded. PUT replaces it; POST applies a complete document as a new version.
Both require `schema_version` and `peers`; omitted optional collections reset.
PATCH uses **`application/merge-patch+json`**, merges objects recursively,
replaces arrays and removes members on null. The complete result must validate.
All writes retain authorization, version fencing and synchronized auditing.

## 13. Troubleshooting

Use scoped diagnostics rather than following every service on the host:

<!-- example: manual; reason: inspects service failure and socket metadata without resetting state. -->
```sh
systemctl status opendsc.service --no-pager
journalctl -u opendsc.service -n 50 --no-pager
systemctl is-active \
  systemd-journald@opendsc-audit.service opendsc-audit-sync.socket
stat -c '%F %a %U:%G %n' \
  /run/opendsc-audit-sync.sock \
  /run/systemd/journal.opendsc-audit/socket \
  /var/lib/opendsc/config/audit-sequence.json
```

| Symptom | Check / safe action |
|---|---|
| `Unit opendsc.service does not exist` | Install the main unit as well as both broker units, then daemon-reload. |
| Executable not found | The shipped unit expects `/opt/opendsc/current/bin/opendsc`; install there or use the explicit development override. |
| Only Diameter ports are listening | Management may be disabled. Inspect the selected Erlang `sys.config`; environment overrides alone do not configure this Relx build. |
| `invalid_primary` and `invalid_last_known_good` | Stop a restart loop, check current release/config compatibility and integrity. Preserve all sources; do not recompute metadata to make validation pass. |
| TLS/hostname failure | Verify SAN, client CA trust, validity dates, key match, file type and permissions. Never fix it with `-k`. |
| `management_not_provisioned` / `provisioned => false` | The initial administrator seed was not loaded. This runbook cannot provision an existing managed node. Do not restart this fresh-install procedure over its state. |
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

## Related references

- [Configuration and credential bootstrap](configuration.md)
- [Logging and audit installation](operations/logging.md)
- [Lifecycle, backup and recovery](operations/lifecycle.md)
- [Deployment prerequisites](deployment.md)
- [Canonical OpenAPI](../management/openapi.json) and
  [published API copy](api/management.openapi.json)
