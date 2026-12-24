#!/usr/bin/env python3
"""Fresh-only Linux HTTPS installation; never an upgrade or recovery command."""

import argparse
import base64
import contextlib
from dataclasses import dataclass
import fcntl
import hashlib
import http.client
import ipaddress
import json
import os
from pathlib import Path
import pwd
import re
import secrets
import shutil
import socket
import ssl
import stat
import subprocess
import sys
import time


REPOSITORY = Path(__file__).resolve().parents[1]
BOOTSTRAP = r'''
try
    P = json:decode(list_to_binary(io:get_line(""))),
    Text = fun(K) -> binary_to_list(maps:get(K, P)) end,
    {ok, [Apps]} = file:consult(Text(<<"template">>)),
    true = length(Apps) =:= map_size(maps:from_list(Apps)),
    Core0 = proplists:get_value(opendsc, Apps),
    Core = lists:foldl(fun({K, V}, Acc) -> lists:keystore(K, 1, Acc, {K, V}) end,
        Core0, [
            {diameter_file, "/etc/opendsc/diameter.json"},
            {config_state_dir, "/var/lib/opendsc/config"},
            {alarm_history_path, "/var/lib/opendsc/alarm-history.bin"},
            {backup_directory, "/var/lib/opendsc/backups"},
            {backup_key_file, "/var/lib/opendsc/backup.key"},
            {backup_bootstrap_file, "/etc/opendsc/sys.config"},
            {capture_directory, "/var/lib/opendsc/captures"}
        ]),
    Management = [
        {enabled, true}, {scheme, <<"https">>}, {auth, <<"token">>},
        {bind_address, maps:get(<<"management_address">>, P)},
        {port, maps:get(<<"https_port">>, P)},
        {certfile, <<"/etc/opendsc/tls/management.crt">>},
        {keyfile, <<"/etc/opendsc/tls/management.key">>}
    ],
    {ok, _, _} = opendsc_config_schema:decode(
        json:encode(maps:get(<<"seed">>, P)), #{source => seed, require_global => true}),
    Updated = lists:keystore(opendsc_management, 1,
        lists:keystore(opendsc, 1, Apps, {opendsc, Core}),
        {opendsc_management, Management}),
    io:put_chars(io_lib:format("~tp.~n", [Updated])),
    halt(0)
catch _:_ ->
    io:put_chars(standard_error, "Bootstrap or seed validation failed.\n"), halt(1)
end.
'''
PREPARE = r'''
try
    {ok, _} = application:ensure_all_started(crypto),
    {ok, [Apps]} = file:consult("/etc/opendsc/sys.config"),
    {ok, Files} = opendsc_config_schema:bootstrap_files(
        maps:from_list(proplists:get_value(opendsc, Apps))),
    {ok, Store} = opendsc_config_store:prepare_read_only(
        Files#{release_root => code:lib_dir(opendsc), bootstrap_environment => Files}),
    {ok, _} = opendsc_config:prepare_bootstrap(Files, Store),
    {ok, []} = necto_audit_handler:recover(erlang:monotonic_time(millisecond) + 5000),
    ok = opendsc_config_store:provision_audit_sequence(
        "/var/lib/opendsc/config", code:lib_dir(opendsc)),
    halt(0)
catch _:_ ->
    io:put_chars(standard_error, "Fresh startup or audit provisioning failed.\n"), halt(1)
end.
'''
PUBLISH = r'''
import os, sys
data = sys.stdin.buffer.read(65537)
if len(data) > 65536:
    raise SystemExit("Installation input exceeds 64 KiB")
fd = os.open(sys.argv[1], os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o644)
with os.fdopen(fd, "wb") as out:
    os.fchmod(out.fileno(), 0o644)
    out.write(data)
    out.flush()
    os.fsync(out.fileno())
fd = os.open(os.path.dirname(sys.argv[1]), os.O_RDONLY | os.O_DIRECTORY)
try:
    os.fsync(fd)
finally:
    os.close(fd)
'''


class InstallError(Exception):
    """A visible refusal or failed installation prerequisite."""


@dataclass(frozen=True)
class Paths:
    root: Path = Path("/")

    def at(self, path):
        return self.root / path.lstrip("/")

    @property
    def config(self):
        return self.at("/etc/opendsc")

    @property
    def data(self):
        return self.at("/var/lib/opendsc")


class Host:
    def run(self, args, *, data=None, allowed=(0,), timeout=30):
        environment = {
            k: v for k, v in os.environ.items()
            if not k.startswith(("ERL_", "RELX_", "OPENDSC_"))
        }
        environment["LC_ALL"] = "C"
        environment["ERL_CRASH_DUMP"] = "/dev/null"
        result = subprocess.run(
            [str(a) for a in args], input=data, capture_output=True,
            timeout=timeout, env=environment, check=False,
        )
        if result.returncode not in allowed:
            # Child output can contain credentials or Erlang crash reports.
            raise InstallError(
                f"{Path(args[0]).name} failed (exit {result.returncode}); "
                "installation stopped; inspect its configuration/service journal"
            )
        return result.stdout

    def root(self, args, **kwargs):
        return self.run([tool("sudo"), "--", *args], **kwargs)


def tool(name):
    found = shutil.which(name, path="/usr/sbin:/usr/bin:/sbin:/bin")
    if found is None:
        raise InstallError(f"Required host tool is missing: {name}")
    path = Path(found).resolve(strict=True)
    for item in (path, *path.parents):
        info = item.lstat()
        if info.st_uid != 0 or info.st_mode & 0o022:
            raise InstallError(f"Host tool or ancestor is not protected: {item}")
    return str(path)


def absent(path):
    if os.path.lexists(path):
        raise InstallError(f"Refusing existing installation artifact: {path}")


def protected_directory(path, uid=0):
    info = path.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != uid or info.st_mode & 0o022:
        raise InstallError(f"Directory is not protected: {path}")


def private_input(path, *, key=False):
    info = path.lstat()
    if (not stat.S_ISREG(info.st_mode) or info.st_nlink != 1
            or info.st_uid not in (0, os.getuid()) or info.st_mode & 0o022
            or not 0 < info.st_size <= 65536):
        raise InstallError(f"Unsafe or oversized TLS input: {path}")
    if key and stat.S_IMODE(info.st_mode) != 0o600:
        raise InstallError(f"TLS private key must be mode 0600: {path}")
    return path.read_bytes()


def fresh_directories(paths):
    for directory in (paths.config, paths.data):
        if os.path.lexists(directory):
            protected_directory(directory, os.getuid())
            if any(directory.iterdir()):
                raise InstallError(
                    f"Refusing nonempty installation directory: {directory}; "
                    "preserve existing credentials, configuration and audit state"
                )


def log_permissions(paths, consent):
    change = False
    for name in ("/", "/var", "/var/log", "/var/log/journal"):
        path = paths.at(name)
        info = path.lstat()
        if (name == "/var/log" and stat.S_ISDIR(info.st_mode)
                and info.st_uid == 0 and stat.S_IMODE(info.st_mode) == 0o775
                and consent):
            change = True
        else:
            protected_directory(path)
    return change


def tmpfiles_contents(path):
    protected_directory(path.parent)
    info = path.lstat()
    if (not stat.S_ISREG(info.st_mode) or info.st_uid != 0
            or info.st_nlink != 1 or info.st_mode & 0o022
            or not 0 < info.st_size <= 65536):
        raise InstallError(f"Unsafe tmpfiles configuration: {path}")
    return path.read_bytes()


def log_tmpfiles(host, paths, consent):
    output = host.run([tool("systemd-tmpfiles"), "--cat-config"]).decode("utf-8")
    source = None
    overrides = {}
    for line in output.splitlines():
        if re.fullmatch(r"# /[^ \n]+\.conf", line):
            source = line[2:]
        fields = line.split()
        if not fields or fields[0].startswith("#") or len(fields) < 3:
            continue
        if fields[1] != "/var/log" or fields[2] == "-":
            continue
        if not re.fullmatch(r"[0-7]{3,4}", fields[2]):
            raise InstallError("Review unsupported /var/log tmpfiles mode before installation")
        if not int(fields[2], 8) & 0o022:
            continue
        if (source not in ("/usr/lib/tmpfiles.d/00rsyslog.conf",
                           "/lib/tmpfiles.d/00rsyslog.conf")
                or fields != ["z", "/var/log", "0775", "root", "syslog", "-"]):
            raise InstallError(f"Review writable /var/log tmpfiles rule in {source}")
        if not consent:
            raise InstallError(
                "Boot-time /var/log mode 0775 requires --fix-var-log-permissions; "
                "review rsyslog compatibility first")
        target = "/etc/tmpfiles.d/00rsyslog.conf"
        absent(paths.at(target))
        if os.path.lexists(paths.at(target).parent):
            protected_directory(paths.at(target).parent)
        contents = tmpfiles_contents(paths.at(source))
        corrected, count = re.subn(
            rb"(?m)^([ \t]*z[ \t]+/var/log[ \t]+)0775([ \t]+root[ \t]+syslog[ \t]+-[ \t]*)$",
            rb"\g<1>0755\2", contents)
        if count != 1:
            raise InstallError("Rsyslog tmpfiles input changed or contains ambiguous rules")
        overrides[target] = corrected
    return overrides


def release_layout(path):
    path = path.resolve(strict=True)
    metadata = (path / "releases/start_erl.data").read_text().split()
    if len(metadata) != 2 or not all(re.fullmatch(r"[0-9][0-9A-Za-z.+_-]*", x)
                                     for x in metadata):
        raise InstallError("Invalid release start_erl.data")
    erts, version = metadata
    erl = path / f"erts-{erts}/bin/erl"
    ebin = path / f"lib/opendsc-{version}/ebin"
    template = path / f"releases/{version}/sys.config"
    required = (erl, template, template.with_name("start_clean.boot"), ebin / "opendsc.app",
                path / "bin/opendsc", path / "bin/install-opendsc-disk-sampler",
                path / "bin/opendsc-management", path / "bin/opendsc-backup")
    for item in required:
        if not item.is_file():
            raise InstallError(f"Incomplete release: {item}")
    for item in path.rglob("*"):
        info = item.lstat()
        if stat.S_ISLNK(info.st_mode):
            if item.readlink().is_absolute() or not item.resolve(strict=True).is_relative_to(path):
                raise InstallError(f"Release symlink escapes the bundle: {item}")
        elif not (stat.S_ISDIR(info.st_mode) or stat.S_ISREG(info.st_mode)):
            raise InstallError(f"Unsupported release file type: {item}")
        elif info.st_mode & 0o002:
            raise InstallError(f"Release is world writable: {item}")
    pins = dict(line.split() for line in
                (REPOSITORY / ".tool-versions").read_text().splitlines() if line.strip())
    if (path / "config/otp-version").read_text().strip() != pins["erlang"]:
        raise InstallError("Release OTP provenance differs from the exact project pin")
    return path, erl, ebin, template


def erlang(host, erl, ebin, expression, data=None, boot="start_clean"):
    lib_dir = Path(ebin).resolve(strict=True).parent.parent
    core_ebins = sorted(lib_dir.glob("necto_core*/ebin"))
    if len(core_ebins) != 1 or not core_ebins[0].is_dir():
        raise InstallError("Incomplete release: expected exactly one necto_core ebin")
    diameter_ebins = sorted(lib_dir.glob("necto_diameter*/ebin"))
    if len(diameter_ebins) != 1 or not diameter_ebins[0].is_dir():
        raise InstallError("Incomplete release: expected exactly one necto_diameter ebin")
    return host.run(
        [erl, "+S", "2:2", "+A", "1", "-noshell", "-boot", boot,
         "-pa", ebin, core_ebins[0], diameter_ebins[0], "-eval", expression], data=data,
    )


def seed_document(options, token=None):
    document = {
        "schema_version": 1,
        "global": {
            "origin_host": options.origin_host, "origin_realm": options.origin_realm,
            "vendor_id": 10415, "tc_ms": 30000, "tw_ms": 30000,
            "capx_timeout_ms": 5000, "dpa_timeout_ms": 2000,
        },
        "peers": [], "management_users": [],
    }
    if token is not None:
        document["management_users"] = [{
            "user_id": "admin", "role": "administrator", "enabled": True,
            "tokens": [{"token_id": "initial-admin",
                        "token_digest": hashlib.sha256(token).hexdigest(),
                        "created_at": int(time.time())}],
        }]
    return document


def validate_tls(host, options):
    if options.self_signed:
        return
    cert = private_input(options.tls_cert)
    if not 1 <= cert.count(b"-----BEGIN CERTIFICATE-----") <= 16:
        raise InstallError("TLS server chain must contain 1..16 certificates")
    private_input(options.tls_key, key=True)
    private_input(options.ca_cert)
    openssl = tool("openssl")
    public_cert = host.run(
        [openssl, "x509", "-in", options.tls_cert, "-pubkey", "-noout"])
    public_key = host.run([openssl, "pkey", "-in", options.tls_key,
                           "-passin", "pass:", "-pubout"])
    if public_cert != public_key:
        raise InstallError("TLS certificate and private key do not match")
    ip_name = re.fullmatch(r"[0-9.]+", options.https_name) is not None
    extension = host.run(
        [openssl, "x509", "-in", options.tls_cert, "-noout", "-ext", "subjectAltName"])
    if (b"IP Address:" if ip_name else b"DNS:") not in extension:
        raise InstallError("TLS certificate needs a matching subjectAltName")
    host.run([openssl, "verify", "-CAfile", options.ca_cert,
              "-untrusted", options.tls_cert, "-purpose", "sslserver",
              "-verify_ip" if ip_name else "-verify_hostname", options.https_name,
              options.tls_cert])


def system_state(host):
    output = host.run(
        [tool("systemctl"), "show", "opendsc.service",
         "--property=ActiveState,SubState"])
    return dict(line.split("=", 1) for line in output.decode().splitlines())


def no_application_vm(host):
    for proc in Path("/proc").iterdir():
        if not proc.name.isdigit():
            continue
        try:
            if proc.stat().st_uid != os.getuid():
                continue
            args = (proc / "cmdline").read_bytes().split(b"\0")
        except (FileNotFoundError, ProcessLookupError):
            continue
        if args and Path(os.fsdecode(args[0])).name == "beam.smp":
            unit = host.run([tool("systemctl"), "--user", "whoami", proc.name]).strip()
            if (unit.startswith(b"opendsc-disk-") and unit.endswith(b".service")
                    and any(b"necto_alarm_disk_service:start" in a for a in args)):
                continue
            raise InstallError(f"Stop the existing Erlang VM before installation (PID {proc.name})")


def no_audit_history(host, paths):
    machine = paths.at("/etc/machine-id").read_text().strip()
    if re.fullmatch(r"[0-9a-f]{32}", machine) is None:
        raise InstallError("Invalid host machine-id")
    directory = paths.at(f"/var/log/journal/{machine}.opendsc-audit")
    if os.path.lexists(directory):
        protected_directory(directory)
        if list(directory.iterdir()):
            host.run([tool("journalctl"), "--quiet", "--no-pager", "--verify",
                      f"--directory={directory}"])
            rows = host.run(
                [tool("journalctl"), "--quiet", "--no-pager", "--output=json",
                 "--output-fields=__CURSOR", "--lines=1", f"--directory={directory}",
                 "SYSLOG_IDENTIFIER=opendsc-audit"])
            if rows.strip():
                raise InstallError("Refusing retained OpenDSC audit history; not a fresh installation")


def preflight(options, host, paths):
    fresh_directories(paths)
    account = pwd.getpwnam("opendsc")
    if os.getuid() == 0 or os.getuid() != account.pw_uid or os.getgid() != account.pw_gid:
        raise InstallError("Run as the existing non-root opendsc account, not through sudo")
    source, erl, ebin, template = release_layout(options.release)
    destination = paths.at("/opt/opendsc/releases") / options.release_name
    if source.is_relative_to(destination) or destination.is_relative_to(source):
        raise InstallError("Release source and installation destination must not overlap")
    for path in (destination, paths.at("/opt/opendsc/current"),
                 paths.at("/etc/systemd/system/opendsc.service.d")):
        absent(path)
    for name in ("sudo", "python3", "openssl", "systemctl", "journalctl",
                 "loginctl", "install", "mkdir", "cp", "ln", "chmod", "ip"):
        tool(name)
    for name in ("/etc", "/var/lib", "/opt", "/etc/systemd", "/etc/systemd/system"):
        protected_directory(paths.at(name))
    for name in ("/opt/opendsc", "/opt/opendsc/releases"):
        if os.path.lexists(paths.at(name)):
            protected_directory(paths.at(name))
    state = system_state(host)
    if state.get("ActiveState") not in ("inactive", "failed"):
        raise InstallError("The main OpenDSC service must be stopped before installation")
    no_application_vm(host)
    host.run([tool("systemctl"), "--user", "is-active", "--quiet", "default.target"])
    linger = host.run(
        [tool("loginctl"), "show-user", "opendsc", "--property=Linger", "--value"]).strip()
    if linger != b"yes" and not options.enable_linger:
        raise InstallError("User-manager boot persistence requires explicit --enable-linger")
    change_log = log_permissions(paths, options.fix_var_log_permissions)
    tmpfiles = log_tmpfiles(host, paths, options.fix_var_log_permissions)
    no_audit_history(host, paths)
    addresses = json.loads(host.run([tool("ip"), "-j", "address", "show"]))
    assigned = {a["local"] for interface in addresses for a in interface.get("addr_info", [])}
    address, port = options.management_address, options.https_port
    if address not in assigned:
        raise InstallError(f"Bind address is not assigned to this host: {address}")
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as probe:
        try:
            probe.bind((address, port))
        except OSError as error:
            raise InstallError(f"Bind unavailable: {address}:{port}: {error.strerror}") from error
    validate_tls(host, options)
    units = {
        "/etc/systemd/system/opendsc.service":
            (REPOSITORY / "releases/dra/systemd/opendsc.service").read_bytes(),
        "/etc/systemd/system/opendsc-audit-sync.socket":
            (REPOSITORY / "releases/dra/systemd/opendsc-audit-sync.socket").read_bytes(),
        "/etc/systemd/system/opendsc-audit-sync@.service":
            (REPOSITORY / "releases/dra/systemd/opendsc-audit-sync@.service").read_bytes(),
        "/etc/systemd/journald@opendsc-audit.conf":
            (REPOSITORY / "releases/dra/systemd/journald@opendsc-audit.conf").read_bytes(),
        "/etc/systemd/system/systemd-journald@opendsc-audit.service.d/10-opendsc.conf":
            (REPOSITORY / "releases/dra/systemd/systemd-journald@opendsc-audit.service.d/10-opendsc.conf").read_bytes(),
        "/etc/systemd/system/opendsc.service.d/first-install.conf":
            b"[Service]\nEnvironment=RELX_CONFIG_PATH=/etc/opendsc/sys.config\n",
    }
    units.update(tmpfiles)
    for name, contents in units.items():
        path = paths.at(name)
        if os.path.lexists(path):
            info = path.lstat()
            if (not stat.S_ISREG(info.st_mode) or info.st_uid != 0
                    or info.st_mode & 0o022 or path.read_bytes() != contents):
                raise InstallError(f"Conflicting or unsafe existing unit/configuration: {path}")
    namespace_overrides = paths.at(
        "/etc/systemd/system/systemd-journald@opendsc-audit.service.d")
    if os.path.lexists(namespace_overrides):
        protected_directory(namespace_overrides)
        if any(p.name != "10-opendsc.conf" for p in namespace_overrides.iterdir()):
            raise InstallError(f"Review existing namespace overrides: {namespace_overrides}")
    for unit in ("opendsc.service", "opendsc-audit-sync.socket",
                 "opendsc-audit-sync@.service", "systemd-journald@opendsc-audit.service"):
        if unit in ("opendsc-audit-sync.socket", "opendsc-audit-sync@.service"):
            directory = paths.at(f"/etc/systemd/system/{unit}.d")
            absent(directory)
        directory = paths.at(f"/run/systemd/system/{unit}.d")
        if os.path.lexists(directory):
            raise InstallError(f"Review existing runtime overrides: {directory}")
    params = {
        "template": str(template), "management_address": options.management_address,
        "https_port": options.https_port, "seed": seed_document(options),
    }
    bootstrap = erlang(host, erl, ebin, BOOTSTRAP,
                       (json.dumps(params) + "\n").encode(),
                       boot=template.with_name("start_clean"))
    return source, destination, change_log, units, bootstrap


def write_private(path, contents, mode=0o600):
    fd = os.open(path, os.O_CREAT | os.O_EXCL | os.O_WRONLY | os.O_NOFOLLOW, mode)
    with os.fdopen(fd, "wb") as output:
        os.fchmod(output.fileno(), mode)
        output.write(contents)
        output.flush()
        os.fsync(output.fileno())
    fd = os.open(path.parent, os.O_RDONLY | os.O_DIRECTORY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


@contextlib.contextmanager
def install_lock():
    directory = Path(f"/run/user/{os.getuid()}")
    protected_directory(directory, os.getuid())
    fd = os.open(directory / "opendsc-first-install.lock",
                 os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600)
    try:
        info = os.fstat(fd)
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid()
                or info.st_nlink != 1 or stat.S_IMODE(info.st_mode) != 0o600):
            raise InstallError("Unsafe first-install lock")
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as error:
            raise InstallError("Another first installer is running") from error
        yield
    finally:
        os.close(fd)


class BoundHTTPS(http.client.HTTPSConnection):
    def __init__(self, options, context):
        super().__init__(options.https_name, options.https_port, timeout=5, context=context)
        self.bind_address = options.management_address

    def connect(self):
        raw = socket.create_connection((self.bind_address, self.port), self.timeout)
        try:
            self.sock = self._context.wrap_socket(raw, server_hostname=self.host)
        except (OSError, ssl.SSLError):
            raw.close()
            raise


def verify_https(options, host, paths, wait=30):
    ca = paths.config / ("tls/management.crt" if options.self_signed else "tls/client-ca.crt")
    context = ssl.create_default_context(cafile=str(ca))
    context.minimum_version = ssl.TLSVersion.TLSv1_3
    context.hostname_checks_common_name = False

    def request(path, headers, expected):
        try:
            with contextlib.closing(BoundHTTPS(options, context)) as connection:
                connection.request("GET", path, headers=headers)
                response = connection.getresponse()
                body = response.read(65537)
                if response.status != expected or len(body) > 65536:
                    raise InstallError(f"HTTPS {path} failed (HTTP {response.status})")
                return body
        except http.client.HTTPException as error:
            raise InstallError(f"Malformed HTTPS response from {path}") from error

    deadline = time.monotonic() + wait
    while True:
        state = system_state(host)
        if (state.get("ActiveState") not in ("activating", "active")
                or state.get("SubState") == "auto-restart"):
            raise InstallError("OpenDSC failed startup; inspect journalctl -u opendsc.service")
        try:
            request("/v1/health/live", {}, 401)
            break
        except (ConnectionRefusedError, TimeoutError):
            if time.monotonic() >= deadline:
                raise InstallError("HTTPS listener did not become available before the deadline")
            time.sleep(0.25)
    token = (paths.data / "credentials/admin.token").read_text(encoding="ascii")
    readiness = json.loads(request(
        "/v1/health/ready", {"Authorization": "Bearer " + token}, 200))
    if not isinstance(readiness, dict) or readiness.get("readiness") != "ready":
        raise InstallError("HTTPS responds, but core readiness is not ready")


def install(options, host, paths, plan):
    source, destination, change_log, units, bootstrap = plan
    host.run([tool("sudo"), "-v"])
    fresh_directories(paths)
    no_application_vm(host)
    if system_state(host).get("ActiveState") not in ("inactive", "failed"):
        raise InstallError("OpenDSC started during preflight; refusing installation")
    expected_tmpfiles = {name: data for name, data in units.items()
                        if name.startswith("/etc/tmpfiles.d/")}
    if log_tmpfiles(host, paths, options.fix_var_log_permissions) != expected_tmpfiles:
        raise InstallError("Boot-time log permissions changed during preflight")
    for name, contents in expected_tmpfiles.items():
        path = paths.at(name)
        host.root([tool("install"), "-d", "-o", "root", "-g", "root", "-m", "0755",
                   path.parent])
        protected_directory(path.parent)
        host.root([tool("python3"), "-I", "-c", PUBLISH, path], data=contents)
    if change_log:
        if not log_permissions(paths, True):
            raise InstallError("Log-directory permissions changed during preflight")
        host.root([tool("chmod"), "g-w", paths.at("/var/log")])
    log_permissions(paths, False)
    no_audit_history(host, paths)
    host.root([tool("install"), "-d", "-o", "root", "-g", "root", "-m", "0755",
               destination.parent])
    host.root([tool("mkdir"), "-m", "0755", "--", destination])
    host.root([tool("cp"), "-a", "--no-preserve=ownership", "--", str(source) + "/.",
               destination], timeout=120)
    host.root([tool("chmod"), "-R", "go-w,u-s,g-s", "--", destination], timeout=120)
    host.root([tool("ln"), "-s", "--", destination, paths.at("/opt/opendsc/current")])
    host.root([tool("install"), "-d", "-o", "opendsc", "-g", "opendsc", "-m", "0700",
               paths.config, paths.data])
    for directory in ("tls",):
        (paths.config / directory).mkdir(mode=0o700)
    for directory in ("config", "config/versions", "credentials", "backups", "captures"):
        (paths.data / directory).mkdir(mode=0o700)
    token = base64.urlsafe_b64encode(secrets.token_bytes(32)).rstrip(b"=")
    write_private(paths.data / "credentials/admin.token", token)
    write_private(paths.data / "backup.key", secrets.token_bytes(32))
    write_private(paths.config / "diameter.json",
                  (json.dumps(seed_document(options, token), indent=2) + "\n").encode())
    write_private(paths.config / "sys.config", bootstrap)
    if options.self_signed:
        ip_name = re.fullmatch(r"[0-9.]+", options.https_name) is not None
        san = ("IP:" if ip_name else "DNS:") + options.https_name
        host.run([tool("openssl"), "req", "-x509", "-newkey", "rsa:3072", "-sha256",
                  "-nodes", "-days", "30", "-keyout", paths.config / "tls/management.key",
                  "-out", paths.config / "tls/management.crt", "-subj",
                  "/CN=" + options.https_name, "-addext", "subjectAltName=" + san,
                  "-addext", "basicConstraints=critical,CA:FALSE", "-addext",
                  "keyUsage=critical,digitalSignature,keyEncipherment", "-addext",
                  "extendedKeyUsage=serverAuth"])
        (paths.config / "tls/management.key").chmod(0o600)
        (paths.config / "tls/management.crt").chmod(0o644)
    else:
        for src, name, mode in (
            (options.tls_cert, "management.crt", 0o644),
            (options.tls_key, "management.key", 0o600),
            (options.ca_cert, "client-ca.crt", 0o644),
        ):
            write_private(paths.config / "tls" / name, private_input(src, key=mode == 0o600), mode)
    for name, contents in units.items():
        path = paths.at(name)
        if os.path.lexists(path):
            if path.read_bytes() != contents:
                raise InstallError(f"Systemd input changed during preflight: {path}")
            continue
        host.root([tool("install"), "-d", "-o", "root", "-g", "root", "-m", "0755",
                   path.parent])
        host.root([tool("python3"), "-I", "-c", PUBLISH, path], data=contents)
    if options.enable_linger:
        host.root([tool("loginctl"), "enable-linger", "opendsc"])
    host.root([tool("systemctl"), "daemon-reload"])
    host.root([tool("systemctl"), "restart", "systemd-journald@opendsc-audit.service"])
    host.root([tool("systemctl"), "enable", "--now", "opendsc-audit-sync.socket"])
    host.run([paths.at("/opt/opendsc/current/bin/install-opendsc-disk-sampler"),
              paths.data / "alarm-history.bin"])
    no_audit_history(host, paths)
    _, erl, ebin, template = release_layout(destination)
    erlang(host, erl, ebin, PREPARE, boot=template.with_name("start_clean"))
    try:
        host.root([tool("systemctl"), "start", "opendsc.service"], timeout=130)
        verify_https(options, host, paths)
        host.root([tool("systemctl"), "enable", "opendsc.service"])
    except (InstallError, OSError, ValueError, subprocess.TimeoutExpired) as error:
        print("Startup verification failed; stopping this installation's main service.",
              file=sys.stderr)
        try:
            host.root([tool("systemctl"), "stop", "opendsc.service"], timeout=370)
        except (InstallError, OSError, subprocess.TimeoutExpired) as stop_error:
            raise InstallError(
                f"{error}; stopping the service also failed: {stop_error}; stop it manually"
            ) from error
        raise
    print("Installed: HTTPS trust, audited authentication and core readiness verified.")
    print(f"Administrator token file: {paths.data / 'credentials/admin.token'}")
    print("Back up the token and backup key separately. No secrets were printed.")


def arguments(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--dry-run", action="store_true", help="preflight only (the default)")
    mode.add_argument("--apply", action="store_true", help="install after successful preflight")
    parser.add_argument("--confirm-fresh", action="store_true",
                        help="attest that no prior authority or audit state exists")
    parser.add_argument("--release", type=Path, required=True,
                        help="absolute path to an already built self-contained release")
    parser.add_argument("--release-name", default="0.1.0-local")
    parser.add_argument("--origin-host", required=True)
    parser.add_argument("--origin-realm", required=True)
    parser.add_argument("--management-address", default="127.0.0.1")
    parser.add_argument("--https-port", type=int, default=8443)
    parser.add_argument("--https-name", default="localhost")
    tls = parser.add_mutually_exclusive_group(required=True)
    tls.add_argument("--self-signed", action="store_true", help="explicit local-lab certificate")
    tls.add_argument("--tls-cert", type=Path)
    parser.add_argument("--tls-key", type=Path)
    parser.add_argument("--ca-cert", type=Path)
    parser.add_argument("--enable-linger", action="store_true",
                        help="authorize service-user manager boot persistence")
    parser.add_argument("--fix-var-log-permissions", action="store_true",
                        help="authorize /var/log 0775 -> 0755 and the matching rsyslog "
                             "tmpfiles override (host-wide change; review rsyslog first)")
    options = parser.parse_args(argv)
    if options.apply and not options.confirm_fresh:
        parser.error("--apply requires explicit --confirm-fresh; this is not recovery")
    if not options.release.is_absolute():
        parser.error("--release must be absolute")
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,79}", options.release_name):
        parser.error("invalid --release-name")
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.-]{0,252}", options.https_name):
        parser.error("--https-name must be a DNS name or IPv4 address")
    if re.fullmatch(r"[0-9.]+", options.https_name):
        try:
            ipaddress.IPv4Address(options.https_name)
        except ipaddress.AddressValueError:
            parser.error("--https-name contains an invalid IPv4 address")
    elif not all(re.fullmatch(r"[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?", label)
                 for label in options.https_name.split(".")):
        parser.error("--https-name contains an invalid DNS label")
    for address in (options.management_address,):
        try:
            ip = ipaddress.IPv4Address(address)
        except ipaddress.AddressValueError:
            parser.error("bind addresses must be explicit IPv4 addresses")
        if ip.is_unspecified or ip.is_multicast:
            parser.error("bind addresses must not be wildcard or multicast addresses")
    if not 1024 <= options.https_port <= 65535:
        parser.error("HTTPS port must be in 1024..65535 for the unprivileged service")
    if options.self_signed and (options.tls_key or options.ca_cert):
        parser.error("--self-signed cannot be combined with supplied TLS files")
    if not options.self_signed and not (options.tls_key and options.ca_cert):
        parser.error("--tls-cert also requires --tls-key and --ca-cert")
    return options


def main(argv=None):
    options = arguments(argv)
    host, paths = Host(), Paths()
    os.umask(0o077)
    try:
        with install_lock() if options.apply else contextlib.nullcontext():
            plan = preflight(options, host, paths)
            print(f"Fresh installation target: {plan[1]}")
            print(f"HTTPS: https://{options.https_name}:{options.https_port} "
                  f"(bind {options.management_address})")
            if plan[2] or any(name.startswith("/etc/tmpfiles.d/") for name in plan[3]):
                print("AUTHORIZED HOST CHANGE: protect /var/log (0775 -> 0755), "
                      "including the rsyslog boot rule when present; "
                      "review rsyslog log-file creation/rotation.")
            if not options.apply:
                print("Dry run passed. No installation writes or privileged changes made.")
                print("Apply the same options with --apply --confirm-fresh after review.")
            else:
                install(options, host, paths, plan)
        return 0
    except (InstallError, OSError, ValueError, KeyError, subprocess.TimeoutExpired) as error:
        print(f"First installation failed: {error}", file=sys.stderr)
        print("Preserve any created artifacts; do not delete/reset state or blindly rerun.",
              file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
