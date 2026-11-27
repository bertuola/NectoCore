"""Hermetic installer checks; root/systemd/network effects are never performed."""

import argparse
import contextlib
import hashlib
import http.server
import importlib.util
import io
import json
import os
from pathlib import Path
import shutil
import stat
import ssl
import sys
import tempfile
import threading
import types
import unittest
from unittest import mock


ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("first_install", ROOT / "scripts/first_install.py")
installer = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = installer
SPEC.loader.exec_module(installer)
EBIN = None


def options(*extra):
    return installer.arguments([
        "--release", "/reviewed/release", "--origin-host", "dra.example.net",
        "--origin-realm", "example.net", "--self-signed", *extra,
    ])


class Fixture(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.paths = installer.Paths(self.root)

    def directory(self, path):
        path.mkdir(mode=0o700, parents=True, exist_ok=True)
        return path


class Guards(Fixture):
    def test_existing_authority_credentials_history_and_counter_are_preserved(self):
        for name in ("config/last-known-good.json", "config/audit-sequence.json",
                     "credentials/admin.token", "backup.key", "alarm-history.bin"):
            with self.subTest(name=name):
                path = self.paths.data / name
                self.directory(path.parent)
                path.write_bytes(b"existing authority -- preserve")
                with self.assertRaises(installer.InstallError):
                    installer.fresh_directories(self.paths)
                self.assertEqual(path.read_bytes(), b"existing authority -- preserve")
                path.unlink()
                for directory in sorted(self.paths.data.rglob("*"), reverse=True):
                    if directory.is_dir():
                        directory.rmdir()

    def test_symlink_installation_directory_is_not_followed(self):
        self.directory(self.paths.config.parent)
        other = self.directory(self.root / "other")
        self.paths.config.symlink_to(other, target_is_directory=True)
        with self.assertRaises(installer.InstallError):
            installer.fresh_directories(self.paths)
        self.assertEqual(list(other.iterdir()), [])

    def test_apply_requires_fresh_attestation_and_rejects_unsafe_inputs(self):
        for args in (["--apply"], ["--release-name", "../existing"],
                     ["--management-address", "0.0.0.0"],
                     ["--https-port", "443"], ["--https-name", "localhost\nx"],
                     ["--tls-key", "/secret/key"]):
            with self.subTest(args=args), contextlib.redirect_stderr(io.StringIO()):
                with self.assertRaises(SystemExit):
                    options(*args)

    def test_only_exact_log_directory_fix_is_allowed_with_consent(self):
        paths = mock.Mock()
        nodes = {}
        for name in ("/", "/var", "/var/log", "/var/log/journal"):
            node = mock.Mock()
            node.lstat.return_value = types.SimpleNamespace(
                st_mode=stat.S_IFDIR | (0o775 if name == "/var/log" else 0o755),
                st_uid=0,
            )
            nodes[name] = node
        paths.at.side_effect = nodes.__getitem__
        with self.assertRaises(installer.InstallError):
            installer.log_permissions(paths, False)
        self.assertTrue(installer.log_permissions(paths, True))
        nodes["/var/log"].lstat.return_value.st_mode = stat.S_IFDIR | 0o777
        with self.assertRaises(installer.InstallError):
            installer.log_permissions(paths, True)

    def test_retained_audit_history_refuses_installation(self):
        self.directory(self.paths.at("/etc"))
        self.paths.at("/etc/machine-id").write_text("a" * 32 + "\n")
        directory = self.directory(
            self.paths.at("/var/log/journal/" + "a" * 32 + ".opendsc-audit"))
        (directory / "system.journal").write_bytes(b"preserve")
        host = mock.Mock()
        host.run.side_effect = [b"", b'{"__CURSOR":"retained"}\n']
        with mock.patch.object(installer, "protected_directory"):
            with self.assertRaisesRegex(installer.InstallError, "retained"):
                installer.no_audit_history(host, self.paths)
        host.root.assert_not_called()
        self.assertEqual((directory / "system.journal").read_bytes(), b"preserve")

    def test_boot_log_permission_fix_requires_consent_even_when_current_mode_is_safe(self):
        vendor = self.paths.at("/usr/lib/tmpfiles.d/00rsyslog.conf")
        self.directory(vendor.parent)
        contents = b"# vendor rules\nz /var/log 0775 root syslog -\nz /var/log/syslog 0640 syslog adm -\n"
        vendor.write_bytes(contents)
        host = mock.Mock()
        host.run.return_value = b"# /usr/lib/tmpfiles.d/00rsyslog.conf\n" + contents
        with mock.patch.object(installer, "tool", return_value="/usr/bin/systemd-tmpfiles"), \
                mock.patch.object(installer, "protected_directory"), \
                mock.patch.object(installer, "tmpfiles_contents", return_value=contents):
            with self.assertRaisesRegex(installer.InstallError, "fix-var-log-permissions"):
                installer.log_tmpfiles(host, self.paths, False)
            overrides = installer.log_tmpfiles(host, self.paths, True)
        self.assertEqual(overrides, {
            "/etc/tmpfiles.d/00rsyslog.conf": contents.replace(b"0775", b"0755")
        })
        self.assertEqual(vendor.read_bytes(), contents)
        self.assertFalse(self.paths.at("/etc/tmpfiles.d/00rsyslog.conf").exists())
        host.root.assert_not_called()

    def test_boot_log_permission_fix_refuses_unreviewed_rules_and_local_conflicts(self):
        host = mock.Mock()
        for rule in (b"z /var/log 0777 root syslog -", b"d /var/log 0775 root syslog -"):
            host.run.return_value = b"# /usr/lib/tmpfiles.d/00rsyslog.conf\n" + rule
            with mock.patch.object(installer, "tool", return_value="/usr/bin/systemd-tmpfiles"):
                with self.assertRaises(installer.InstallError):
                    installer.log_tmpfiles(host, self.paths, True)
        local = self.paths.at("/etc/tmpfiles.d/00rsyslog.conf")
        self.directory(local.parent)
        local.write_bytes(b"preserve local policy")
        host.run.return_value = b"# /etc/tmpfiles.d/00rsyslog.conf\nz /var/log 0775 root syslog -\n"
        with mock.patch.object(installer, "tool", return_value="/usr/bin/systemd-tmpfiles"):
            with self.assertRaises(installer.InstallError):
                installer.log_tmpfiles(host, self.paths, True)
        self.assertEqual(local.read_bytes(), b"preserve local policy")

    def test_safe_local_boot_rule_needs_no_override_or_consent(self):
        host = mock.Mock()
        host.run.return_value = b"# /etc/tmpfiles.d/00rsyslog.conf\nz /var/log 0755 root syslog -\n"
        with mock.patch.object(installer, "tool", return_value="/usr/bin/systemd-tmpfiles"):
            self.assertEqual(installer.log_tmpfiles(host, self.paths, False), {})
        host.root.assert_not_called()

    def test_dry_run_never_takes_lock_installs_or_invokes_sudo(self):
        plan = (Path("/source"), Path("/destination"), False, {}, b"bootstrap")
        with mock.patch.object(installer, "preflight", return_value=plan), \
                mock.patch.object(installer, "Host") as host, \
                mock.patch.object(installer, "install") as install, \
                mock.patch.object(installer, "install_lock") as lock, \
                contextlib.redirect_stdout(io.StringIO()):
            result = installer.main([
                "--release", "/release", "--origin-host", "dra.example.net",
                "--origin-realm", "example.net", "--self-signed",
            ])
        self.assertEqual(result, 0)
        install.assert_not_called()
        lock.assert_not_called()
        host.return_value.root.assert_not_called()

    def test_root_publication_refuses_existing_file_without_truncating_it(self):
        path = self.root / "unit.conf"
        host = installer.Host()
        args = [sys.executable, "-I", "-c", installer.PUBLISH, path]
        host.run(args, data=b"first publication")
        with self.assertRaises(installer.InstallError):
            host.run(args, data=b"replacement")
        self.assertEqual(path.read_bytes(), b"first publication")

    def test_release_absolute_and_escaping_symlinks_are_refused(self):
        release = self.directory(self.root / "release")
        for name in ("releases/start_erl.data", "releases/1/start_clean.boot", "erts-1/bin/erl",
                     "releases/1/sys.config", "lib/opendsc-1/ebin/opendsc.app",
                     "bin/opendsc", "bin/install-opendsc-disk-sampler",
                     "bin/opendsc-management", "bin/opendsc-backup"):
            path = release / name
            self.directory(path.parent)
            path.write_text("1 1" if name.endswith("start_erl.data") else "")
        link = release / "mutable-link"
        for target in (str(release / "bin/opendsc"), "../outside"):
            with self.subTest(target=target):
                link.symlink_to(target)
                with self.assertRaises((installer.InstallError, FileNotFoundError)):
                    installer.release_layout(release)
                link.unlink()

    def test_failed_child_output_never_exposes_secrets(self):
        response = types.SimpleNamespace(returncode=1, stdout=b"secret", stderr=b"secret")
        with mock.patch.object(installer.subprocess, "run", return_value=response):
            with self.assertRaises(installer.InstallError) as raised:
                installer.Host().run(["failed-tool"])
        self.assertNotIn("secret", str(raised.exception))


class Bootstrap(Fixture):
    def render(self, document):
        template = self.root / "template.config"
        template.write_text(
            '[{kernel,[{logger_level,info}]},'
            '{systemd,[{auto_formatter,false}]},'
            '{opendsc,[{capture_storage_quota_bytes,1073741824}]},'
            '{opendsc_management,[{enabled,true},{scheme,<<"http">>},'
            '{auth,<<"none">>},{port,8000}]}].\n'
        )
        return installer.erlang(
            installer.Host(), shutil.which("erl"), EBIN, installer.BOOTSTRAP,
            (json.dumps({
                "template": str(template), "management_address": "127.0.0.1",
                "https_port": 8443, "seed": document,
            }) + "\n").encode(),
        )

    def test_real_schema_and_erlang_bootstrap_replace_anonymous_http(self):
        document = installer.seed_document(options())
        self.assertNotIn("listen_address", document["global"])
        self.assertNotIn("listen_port", document["global"])
        self.assertNotIn("sctp_listeners", document["global"])
        result = self.render(document)
        path = self.root / "sys.config"
        path.write_bytes(result)
        query = '''
        {ok,[Apps]}=file:consult(hd(init:get_plain_arguments())),
        M=maps:from_list(proplists:get_value(opendsc_management,Apps)),
        C=maps:from_list(proplists:get_value(opendsc,Apps)),
        io:put_chars(json:encode(#{
            management=>M, core=>C, systemd=>maps:from_list(proplists:get_value(systemd,Apps))
        })),halt().
        '''
        output = installer.Host().run([
            shutil.which("erl"), "+S", "2:2", "-noshell", "-eval", query, "-extra", path,
        ])
        actual = json.loads(output)
        self.assertEqual(actual["management"]["scheme"], "https")
        self.assertEqual(actual["management"]["auth"], "token")
        self.assertEqual(actual["management"]["port"], 8443)
        self.assertTrue(actual["management"]["enabled"])
        self.assertEqual(actual["core"]["capture_storage_quota_bytes"], 1073741824)
        # Erlang character lists retain their required type, unlike management binaries.
        self.assertEqual(actual["core"]["diameter_file"],
                         list(b"/etc/opendsc/diameter.json"))
        self.assertEqual(actual["systemd"], {"auto_formatter": False})

    def test_real_schema_refuses_missing_global_members_before_provisioning(self):
        document = installer.seed_document(options())
        del document["global"]["tc_ms"]
        with self.assertRaises(installer.InstallError):
            self.render(document)


class Preflight(Fixture):
    def test_complete_plan_is_read_only_and_requires_no_administrator_commands(self):
        opts = options()
        source = self.directory(self.root / "source")
        template = source / "sys.config"
        template.write_bytes(b"reviewed template")
        self.directory(self.paths.at("/etc"))
        self.paths.at("/etc/machine-id").write_text("a" * 32 + "\n")
        self.directory(self.paths.at("/var/log/journal"))
        host = mock.Mock()

        def run(args, **_kwargs):
            if "address" in args:
                return b'[{"addr_info":[{"local":"127.0.0.1"}]}]'
            if "show" in args:
                return b"ActiveState=inactive\nSubState=dead\n"
            if "show-user" in args:
                return b"yes\n"
            return b""

        host.run.side_effect = run
        before = {p: p.read_bytes() for p in self.root.rglob("*") if p.is_file()}
        with mock.patch.object(installer.pwd, "getpwnam",
                               return_value=types.SimpleNamespace(pw_uid=1234, pw_gid=1234)), \
                mock.patch.object(installer.os, "getuid", return_value=1234), \
                mock.patch.object(installer.os, "getgid", return_value=1234), \
                mock.patch.object(installer, "tool", side_effect=lambda n: "/usr/bin/" + n), \
                mock.patch.object(installer, "protected_directory"), \
                mock.patch.object(installer, "no_application_vm"), \
                mock.patch.object(installer.socket, "socket") as socket_factory, \
                mock.patch.object(installer, "release_layout",
                                  return_value=(source, Path("/erl"), EBIN, template)) as layout, \
                mock.patch.object(installer, "erlang",
                                  return_value=b"validated bootstrap") as render:
            plan = installer.preflight(opts, host, self.paths)
            layout.return_value = (self.paths.at("/opt/opendsc"), Path("/erl"), EBIN, template)
            with self.assertRaisesRegex(installer.InstallError, "overlap"):
                installer.preflight(opts, host, self.paths)
        self.assertEqual(plan[4], b"validated bootstrap")
        self.assertEqual(plan[1], self.paths.at("/opt/opendsc/releases/0.1.0-local"))
        self.assertEqual({p: p.read_bytes() for p in self.root.rglob("*") if p.is_file()},
                         before)
        self.assertFalse(self.paths.config.exists())
        self.assertFalse(self.paths.data.exists())
        host.root.assert_not_called()
        self.assertEqual(render.call_args.kwargs["boot"], template.with_name("start_clean"))
        socket_factory.return_value.__enter__.return_value.bind.assert_called_once_with(
            ("127.0.0.1", 8443))


class FakeHost:
    def __init__(self):
        self.commands = []
        self.real = installer.Host()
        self.tmpfiles = b""

    def run(self, args, **kwargs):
        self.commands.append([str(a) for a in args])
        if Path(args[0]).name == "openssl":
            return self.real.run(args, **kwargs)
        if Path(args[0]).name == "systemd-tmpfiles":
            return self.tmpfiles
        return b""

    def root(self, args, **kwargs):
        self.commands.append([str(a) for a in args])
        name = Path(args[0]).name
        if name == "install":
            for path in args[args.index("0700") + 1:] if "0700" in args else [args[-1]]:
                Path(path).mkdir(parents=True, exist_ok=True)
                Path(path).chmod(0o700 if "0700" in args else 0o755)
        elif name == "mkdir":
            Path(args[-1]).mkdir(mode=0o755)
        elif name == "cp":
            shutil.copytree(args[-2], args[-1], dirs_exist_ok=True)
        elif name == "ln":
            Path(args[-1]).symlink_to(args[-2])
        elif name.startswith("python3"):
            return self.real.run([sys.executable, *args[1:]], **kwargs)
        return b""


class Installation(Fixture):
    def test_changed_boot_rule_stops_apply_before_any_privileged_write(self):
        host = mock.Mock()
        plan = (self.root / "source", self.root / "destination", False, {}, b"bootstrap")
        with mock.patch.object(installer, "tool", side_effect=lambda n: "/usr/bin/" + n), \
                mock.patch.object(installer, "no_application_vm"), \
                mock.patch.object(installer, "system_state",
                                  return_value={"ActiveState": "inactive"}), \
                mock.patch.object(installer, "log_tmpfiles",
                                  return_value={"/etc/tmpfiles.d/00rsyslog.conf": b"changed"}):
            with self.assertRaisesRegex(installer.InstallError, "changed during preflight"):
                installer.install(options("--apply", "--confirm-fresh"),
                                  host, self.paths, plan)
        host.root.assert_not_called()
        self.assertFalse(self.paths.config.exists())
        self.assertFalse(self.paths.data.exists())

    def perform(self, *, failure=False, boot_rule=False):
        opts = options("--apply", "--confirm-fresh",
                       *(["--fix-var-log-permissions"] if boot_rule else []))
        source = self.directory(self.root / "source")
        (source / "reviewed-file").write_bytes(b"release")
        destination = self.paths.at("/opt/opendsc/releases") / opts.release_name
        units = {"/etc/systemd/system/opendsc.service": b"[Service]\nUser=opendsc\n"}
        plan = (source, destination, False, units, b"reviewed bootstrap")
        host = FakeHost()
        vendor = b"# vendor rules\nz /var/log 0775 root syslog -\nz /var/log/syslog 0640 syslog adm -\n"
        if boot_rule:
            host.tmpfiles = b"# /usr/lib/tmpfiles.d/00rsyslog.conf\n" + vendor
            units["/etc/tmpfiles.d/00rsyslog.conf"] = vendor.replace(b"0775", b"0755")
        verifier = mock.Mock(side_effect=installer.InstallError("not ready") if failure else None)

        def provision(*_args, **_kwargs):
            installer.write_private(
                self.paths.data / "config/audit-sequence.json", b"preserved counter")

        with mock.patch.object(installer, "log_permissions"), \
                mock.patch.object(installer, "tmpfiles_contents", return_value=vendor), \
                mock.patch.object(installer, "protected_directory"), \
                mock.patch.object(installer, "no_audit_history"), \
                mock.patch.object(installer, "no_application_vm"), \
                mock.patch.object(installer, "system_state",
                                  return_value={"ActiveState": "inactive"}), \
                mock.patch.object(installer, "release_layout",
                                  return_value=(destination, Path("/erl"), Path("/ebin"),
                                                destination / "releases/1/sys.config")), \
                mock.patch.object(installer, "erlang", side_effect=provision), \
                mock.patch.object(installer, "verify_https", verifier), \
                contextlib.redirect_stdout(io.StringIO()) as stdout, \
                contextlib.redirect_stderr(io.StringIO()):
            if failure:
                with self.assertRaisesRegex(installer.InstallError, "not ready"):
                    installer.install(opts, host, self.paths, plan)
            else:
                installer.install(opts, host, self.paths, plan)
        return host, stdout.getvalue()

    def test_install_protects_secrets_and_authenticates_the_seed_with_same_token(self):
        host, output = self.perform()
        token = (self.paths.data / "credentials/admin.token").read_bytes()
        seed = json.loads((self.paths.config / "diameter.json").read_bytes())
        digest = seed["management_users"][0]["tokens"][0]["token_digest"]
        self.assertEqual(digest, hashlib.sha256(token).hexdigest())
        for path in (self.paths.data / "credentials/admin.token",
                     self.paths.data / "backup.key", self.paths.config / "diameter.json",
                     self.paths.config / "sys.config", self.paths.config / "tls/management.key"):
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
        self.assertNotIn(token.decode(), output)
        self.assertNotIn(token.decode(), str(host.commands))
        self.assertTrue(any(c[-2:] == ["enable", "opendsc.service"] for c in host.commands))
        self.assertFalse(any(c[-2:] == ["stop", "opendsc.service"] for c in host.commands))

    def test_readiness_failure_stops_only_this_main_service_and_preserves_state(self):
        host, _ = self.perform(failure=True)
        self.assertTrue(any(c[-2:] == ["stop", "opendsc.service"] for c in host.commands))
        self.assertFalse(any(c[-2:] == ["enable", "opendsc.service"] for c in host.commands))
        self.assertEqual((self.paths.data / "config/audit-sequence.json").read_bytes(),
                         b"preserved counter")
        self.assertTrue((self.paths.data / "credentials/admin.token").is_file())
        with self.assertRaises(installer.InstallError):
            installer.fresh_directories(self.paths)

    def test_install_publishes_boot_override_before_start_and_preserves_other_rules(self):
        host, _ = self.perform(boot_rule=True)
        override = self.paths.at("/etc/tmpfiles.d/00rsyslog.conf")
        self.assertEqual(override.read_bytes(),
                         b"# vendor rules\nz /var/log 0755 root syslog -\n"
                         b"z /var/log/syslog 0640 syslog adm -\n")
        self.assertEqual(stat.S_IMODE(override.stat().st_mode), 0o644)
        publication = next(i for i, c in enumerate(host.commands)
                           if c[-1] == str(override) and "-c" in c)
        start = next(i for i, c in enumerate(host.commands)
                     if c[-2:] == ["start", "opendsc.service"])
        self.assertLess(publication, start)


class HTTPS(Fixture):
    def setUp(self):
        super().setUp()
        self.tls = self.directory(self.paths.config / "tls")
        self.directory(self.paths.data / "credentials")
        (self.paths.data / "credentials/admin.token").write_text("protected-test-token")
        installer.Host().run([
            installer.tool("openssl"), "req", "-x509", "-newkey", "rsa:2048",
            "-sha256", "-nodes", "-days", "1",
            "-keyout", self.tls / "management.key", "-out", self.tls / "management.crt",
            "-subj", "/CN=localhost", "-addext", "subjectAltName=DNS:localhost",
        ])
        (self.tls / "management.key").chmod(0o600)

    @contextlib.contextmanager
    def endpoint(self, readiness):
        requests = []

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(handler):
                authorized = handler.headers.get("Authorization") == "Bearer protected-test-token"
                requests.append((handler.path, authorized))
                handler.send_response(200 if authorized else 401)
                handler.end_headers()
                handler.wfile.write(json.dumps({"readiness": readiness}).encode())

            def log_message(handler, *_args):
                pass

        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.minimum_version = ssl.TLSVersion.TLSv1_3
        context.load_cert_chain(self.tls / "management.crt", self.tls / "management.key")
        server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
        server.socket = context.wrap_socket(server.socket, server_side=True)
        thread = threading.Thread(target=server.serve_forever)
        thread.start()
        try:
            yield server.server_port, requests
        finally:
            server.shutdown()
            server.server_close()
            thread.join(timeout=5)

    def test_verification_checks_unauthenticated_denial_and_actual_readiness(self):
        for readiness in ("ready", "not_ready"):
            with self.subTest(readiness=readiness), self.endpoint(readiness) as (port, requests):
                opts = options("--https-port", str(port))
                with mock.patch.object(installer, "system_state",
                                       return_value={"ActiveState": "active", "SubState": "running"}):
                    if readiness == "ready":
                        installer.verify_https(opts, mock.Mock(), self.paths)
                    else:
                        with self.assertRaisesRegex(installer.InstallError, "readiness"):
                            installer.verify_https(opts, mock.Mock(), self.paths)
                self.assertEqual(requests, [("/v1/health/live", False),
                                            ("/v1/health/ready", True)])

    def test_supplied_tls_validation_refuses_wrong_hostname_and_unprotected_key(self):
        opts = options()
        opts.self_signed = False
        opts.tls_cert = self.tls / "management.crt"
        opts.tls_key = self.tls / "management.key"
        opts.ca_cert = opts.tls_cert
        installer.validate_tls(installer.Host(), opts)
        opts.https_name = "wrong.example.net"
        with self.assertRaises(installer.InstallError):
            installer.validate_tls(installer.Host(), opts)
        opts.tls_key.chmod(0o644)
        with self.assertRaisesRegex(installer.InstallError, "0600"):
            installer.validate_tls(installer.Host(), opts)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--ebin", type=Path, required=True)
    parsed, rest = parser.parse_known_args()
    EBIN = parsed.ebin.resolve(strict=True)
    unittest.main(argv=[sys.argv[0], *rest])
