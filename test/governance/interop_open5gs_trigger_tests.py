#!/usr/bin/env python3
"""Tests for the evaluation-only Open5GS S6a fixture build recipe."""

import importlib.util
import ctypes
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location(
    "build_s6a_trigger", ROOT / "scripts/interop/open5gs/build-s6a-trigger.py",
)
builder = importlib.util.module_from_spec(spec)
spec.loader.exec_module(builder)
sys.path.insert(0, str(ROOT / "scripts/interop"))
import endpoint_observation
sys.path.insert(0, str(ROOT / "scripts/interop/open5gs"))
import peer_certificates


class BuildTests(unittest.TestCase):
    def test_optional_ulr_gate_leaves_the_baseline_fixture_unchanged(self):
        original = (
            b'#include "test-common.h"\n\n'
            b"static void test1_func(abts_case *tc, void *data)\n{\n"
            b"    ABTS_PTR_NOTNULL(tc, recvbuf);\n"
            b"    tests1ap_recv(test_ue, recvbuf);\n\n"
            b"    /* Send Security mode complete */\n"
            b"    test_ue->mobile_identity_imeisv_presence = true;\n"
            b"    emmbuf = testemm_build_security_mode_complete(test_ue);\n\n"
            b"    ABTS_PTR_NOTNULL(tc, recvbuf);\n"
            b"    tests1ap_recv(test_ue, recvbuf);\n\n"
            b"    /* Send ESM Information Response */\n"
            b"    sess->esm_information_param.epco = 1;\n"
            b"    esmbuf = testesm_build_esm_information_response(sess);\n}\n"
        )
        with tempfile.TemporaryDirectory() as directory:
            baseline = builder.prepare_fixture(Path(directory) / "baseline", original)
            before = baseline.read_bytes()
            gated = builder.prepare_fixture(Path(directory) / "gated", original, ulr_gate=True)
            self.assertEqual(baseline.read_bytes(), before)
            self.assertNotEqual(gated.read_bytes(), before)
            self.assertTrue(gated.with_name("ulr-gate.h").is_file())
            self.assertFalse(baseline.with_name("ulr-gate.h").exists())

    def test_patch_applies_inside_an_existing_checkout(self):
        original = (
            b"    ABTS_PTR_NOTNULL(tc, recvbuf);\n"
            b"    tests1ap_recv(test_ue, recvbuf);\n\n"
            b"    /* Send ESM Information Response */\n"
            b"    sess->esm_information_param.epco = 1;\n"
            b"    esmbuf = testesm_build_esm_information_response(sess);\n"
        )
        with tempfile.TemporaryDirectory(prefix=".f7-trigger-test-", dir=ROOT) as directory:
            source = Path(directory) / "original.c"
            source.write_bytes(original)
            fixture = builder.prepare_fixture(Path(directory), original)
            self.assertNotEqual(fixture.read_bytes(), original)
            self.assertEqual(source.read_bytes(), original)

    def test_unreviewed_source_is_rejected_before_compilation(self):
        with tempfile.TemporaryDirectory() as directory:
            with mock.patch.object(builder, "checked", return_value="unreviewed") as run:
                with self.assertRaisesRegex(ValueError, "source revision"):
                    builder.build(Path(directory), None)
                self.assertEqual(run.call_count, 1)

    def test_scoped_commands_leave_original_fixture_outputs_untouched(self):
        row = {
            "file": "../tests/attach/simple-test.c",
            "command": (
                "cc -I../tests/common -Wall -Werror -MD "
                "-MQ tests/attach/attach.p/simple-test.c.o "
                "-MF tests/attach/attach.p/simple-test.c.o.d "
                "-o tests/attach/attach.p/simple-test.c.o "
                "-c ../tests/attach/simple-test.c"
            ),
        }
        ninja = (
            "build tests/attach/attach: c_LINKER "
            "tests/attach/attach.p/abts-main.c.o "
            "tests/attach/attach.p/simple-test.c.o | lib/core/libogscore.so\n"
            " LINK_ARGS = -Wl,--no-undefined '-Wl,-rpath,$$ORIGIN/../../lib/core'\n"
        )
        compile_args, link_args = builder.commands(
            [row], ninja, "fixture/simple-test.c", "fixture/trigger.o",
            "tests/attach/attach-s6a.tmp",
        )
        self.assertIn("-Werror", compile_args)
        self.assertNotIn("../tests/attach/simple-test.c", compile_args)
        self.assertNotIn("tests/attach/attach.p/simple-test.c.o", compile_args)
        self.assertEqual(compile_args[compile_args.index("-c") + 1], "fixture/simple-test.c")
        self.assertEqual(compile_args[compile_args.index("-o") + 1], "fixture/trigger.o")
        self.assertIn("fixture/trigger.o", link_args)
        self.assertIn("-Wl,-rpath,$ORIGIN/../../lib/core", link_args)
        self.assertEqual(link_args[link_args.index("-o") + 1], "tests/attach/attach-s6a.tmp")

    def test_ambiguous_compile_recipe_fails_closed(self):
        with self.assertRaisesRegex(ValueError, "compile recipe"):
            builder.commands([], "", "fixture.c", "fixture.o", "binary")

    def test_compiler_failure_is_not_reported_as_success(self):
        with mock.patch.object(
            builder.subprocess, "run",
            side_effect=subprocess.CalledProcessError(2, ["cc"]),
        ):
            with self.assertRaises(subprocess.CalledProcessError):
                builder.checked(["cc"], Path("."))

    def test_observer_compiler_failure_preserves_existing_binary(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory)
            target = source / "build/tests/attach/f7-observer.fdx"
            target.parent.mkdir(parents=True)
            target.write_bytes(b"previous-observer")
            with mock.patch.object(builder, "checked", side_effect=[
                builder.SOURCE_COMMIT, builder.FD_COMMIT,
                subprocess.CalledProcessError(2, ["cc"]),
            ]):
                with self.assertRaises(subprocess.CalledProcessError):
                    builder.build_observer(source)
            self.assertEqual(target.read_bytes(), b"previous-observer")
            self.assertEqual(list(target.parent.glob("*.tmp-*")), [])


class UlrGateTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.directory = tempfile.TemporaryDirectory(prefix="f7-ulr-gate-test-")
        cls.addClassCleanup(cls.directory.cleanup)
        source = Path(cls.directory.name) / "gate.c"
        source.write_text(
            '#include <stdlib.h>\n#include "ulr-gate.h"\n'
            "int main(int argc, char **argv) {\n"
            "    return f7_wait_ulr_gate(argc > 1 ? atoi(argv[1]) : 5000) == 0 ? 0 : 1;\n"
            "}\n"
        )
        cls.binary = source.with_suffix("")
        subprocess.run(
            ["cc", "-Wall", "-Wextra", "-Werror",
             "-I" + str(ROOT / "scripts/interop/open5gs"),
             str(source), "-o", str(cls.binary)], check=True,
        )

    def test_waits_for_explicit_release_without_other_output(self):
        with subprocess.Popen(
            [str(self.binary)], stdin=subprocess.PIPE,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        ) as process:
            self.assertEqual(process.stdout.readline(), b"\n")
            self.assertEqual(process.stdout.readline(), b"F7_TRIGGER_ULR_READY\n")
            self.assertIsNone(process.poll())
            output, error = process.communicate(b"C", timeout=2)
            self.assertEqual((process.returncode, output, error), (0, b"", b""))

    def test_timeout_does_not_release_the_driver(self):
        with subprocess.Popen(
            [str(self.binary), "50"], stdin=subprocess.PIPE,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        ) as process:
            self.assertEqual(process.wait(timeout=2), 1)
            output, error = process.communicate(timeout=2)
            self.assertEqual((output, error), (b"\nF7_TRIGGER_ULR_READY\n", b""))

    def test_invalid_release_or_closed_controller_fails(self):
        for release in (b"X", b""):
            result = subprocess.run(
                [str(self.binary)], input=release, capture_output=True, timeout=2,
            )
            self.assertEqual(result.returncode, 1)
            self.assertEqual(result.stdout, b"\nF7_TRIGGER_ULR_READY\n")
            self.assertEqual(result.stderr, b"")


class ObservationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.directory = tempfile.TemporaryDirectory(prefix="f7-observer-test-")
        cls.addClassCleanup(cls.directory.cleanup)
        library = Path(cls.directory.name) / "observer.so"
        subprocess.run(
            ["cc", "-shared", "-fPIC", "-Wall", "-Wextra", "-Werror",
             str(ROOT / "scripts/interop/open5gs/observe-answer.c"), "-o", str(library)],
            check=True,
        )
        cls.observe = ctypes.CDLL(str(library)).f7_observe_answer
        cls.observe.argtypes = [ctypes.c_void_p, ctypes.c_size_t,
                               ctypes.c_void_p, ctypes.c_size_t]
        cls.observe.restype = ctypes.c_int

    def message(self, command=318, flags=0x40, application=16777251, avps=None):
        if avps is None:
            avps = self.avp(268, (2001).to_bytes(4, "big"))
        length = 20 + len(avps)
        return (b"\x01" + length.to_bytes(3, "big") + bytes([flags]) +
                command.to_bytes(3, "big") + application.to_bytes(4, "big") +
                (123).to_bytes(4, "big") + (456).to_bytes(4, "big") + avps)

    def avp(self, code, payload, flags=0x40):
        length = 8 + len(payload)
        return (code.to_bytes(4, "big") + bytes([flags]) + length.to_bytes(3, "big") +
                payload + b"\0" * ((-length) % 4))

    def call(self, message, size=256):
        output = ctypes.create_string_buffer(size)
        result = self.observe(message, len(message), output, len(output))
        return result, output.value

    def test_observes_success_and_error_answers_without_private_avps(self):
        sentinel = b"subscriber-and-authentication-sentinel"
        for command, code in ((316, 2001), (318, 3002)):
            message = self.message(
                command=command,
                avps=self.avp(1, sentinel) + self.avp(268, code.to_bytes(4, "big")),
            )
            result, output = self.call(message)
            self.assertEqual(result, 1)
            self.assertEqual(json.loads(output), {
                "event": "f7.endpoint.answer_received", "command_code": command,
                "application_id": 16777251, "hop_by_hop_id": 123,
                "end_to_end_id": 456, "result_code": code,
            })
            self.assertNotIn(sentinel, output)

    def test_ignores_requests_and_other_applications(self):
        for message in (self.message(flags=0xc0), self.message(command=257),
                        self.message(application=0)):
            self.assertEqual(self.call(message), (0, b""))

    def test_observes_base_answers_without_identity_or_control_values(self):
        sentinel = b"PRIVATE-IDENTITY-AND-CONTROL-SENTINEL"
        for command, code in ((257, 2001), (257, 3010), (280, 2001), (282, 2001)):
            with self.subTest(command=command, code=code):
                message = self.message(
                    command=command, application=0, flags=0,
                    avps=self.avp(264, sentinel) + self.avp(268, code.to_bytes(4, "big")),
                )
                result, output = self.call(message)
                self.assertEqual(result, 1)
                self.assertEqual(json.loads(output), {
                    "event": "f7.endpoint.answer_received", "command_code": command,
                    "application_id": 0, "hop_by_hop_id": 123,
                    "end_to_end_id": 456, "result_code": code,
                })
                self.assertNotIn(sentinel, output)
                self.assertEqual(self.call(message[:-1]), (-1, b""))
                self.assertEqual(self.call(self.message(
                    command=command, application=0, flags=0x80,
                )), (0, b""))

    def test_rejects_missing_duplicate_vendor_or_malformed_result(self):
        result = self.avp(268, (2001).to_bytes(4, "big"))
        invalid = (
            self.avp(1, b"private"), result + result,
            self.avp(268, b"\0\0\0\0" + (2001).to_bytes(4, "big"), flags=0xc0),
            self.avp(268, b"\0"),
            result[:-1],
            result + b"\0",
        )
        for avps in invalid:
            with self.subTest(avps=avps):
                self.assertEqual(self.call(self.message(avps=avps)), (-1, b""))
        self.assertEqual(self.call(self.message()[:-1]), (-1, b""))
        self.assertEqual(self.call(self.message(), size=8), (-1, b""))

    def test_rejects_invalid_headers_and_every_partial_result_answer(self):
        message = self.message()
        for offset in range(len(message)):
            self.assertEqual(self.call(message[:offset]), (-1, b""))
        for offset, value in ((0, 2), (4, 0x41), (26, 1), (27, 0)):
            changed = bytearray(message)
            changed[offset] = value
            self.assertEqual(self.call(bytes(changed)), (-1, b""))


class OutputTests(unittest.TestCase):
    def test_base_answer_schema_requires_the_matching_application(self):
        for command in (257, 280, 282):
            value = {
                "event": "f7.endpoint.answer_received", "command_code": command,
                "application_id": 0, "hop_by_hop_id": 1, "end_to_end_id": 2,
                "result_code": 2001,
            }
            raw = endpoint_observation.PREFIX + json.dumps(value).encode() + b"\n"
            self.assertEqual(endpoint_observation.parse(raw), value)
            for invalid in (dict(value, application_id=16777251),
                            dict(value, private="PRIVATE-SENTINEL")):
                with self.assertRaises(ValueError):
                    endpoint_observation.parse(
                        endpoint_observation.PREFIX + json.dumps(invalid).encode() + b"\n")

    def test_schema_is_checked_before_accepting_output(self):
        value = {
            "event": "f7.endpoint.answer_received", "command_code": 318,
            "application_id": 16777251, "hop_by_hop_id": 1, "end_to_end_id": 2,
            "result_code": 2001,
        }
        raw = endpoint_observation.PREFIX + json.dumps(value).encode() + b"\n"
        self.assertEqual(endpoint_observation.parse(raw), value)
        for field, changed in (("private", "sentinel"), ("result_code", True),
                               ("event", "private"), ("command_code", 257)):
            invalid = dict(value, **{field: changed})
            with self.assertRaises(ValueError):
                endpoint_observation.parse(
                    endpoint_observation.PREFIX + json.dumps(invalid).encode() + b"\n")
        with self.assertRaises(ValueError):
            endpoint_observation.parse(raw[:-1])
        with self.assertRaises(ValueError):
            endpoint_observation.parse(raw.replace(b'"result_code": 2001',
                                                  b'"result_code": 2001, "result_code": 2001'))

    def test_diagnostics_are_not_observations_and_failures_are_visible(self):
        self.assertIsNone(endpoint_observation.parse(b"upstream-private-diagnostic\n"))
        with self.assertRaises(ValueError):
            endpoint_observation.parse(b"F7_ENDPOINT_ERROR=invalid_answer\n")


class CertificateTests(unittest.TestCase):
    def test_generated_leaf_is_private_and_hostname_verified(self):
        with tempfile.TemporaryDirectory() as directory:
            ca, certificate, key = peer_certificates.create(directory, "hss-alt.example.net")
            for path in Path(directory).iterdir():
                self.assertEqual(path.stat().st_mode & 0o777, 0o600)
            result = subprocess.run(
                ["openssl", "verify", "-CAfile", ca, "-verify_hostname",
                 "other.example.net", certificate],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertTrue(Path(key).is_file())
            with self.assertRaises(ValueError):
                peer_certificates.create(directory, "hss-alt.example.net")

    def test_invalid_identity_is_rejected_before_writing(self):
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaises(ValueError):
                peer_certificates.create(directory, "host.example.net/CN=other")
            self.assertEqual(list(Path(directory).iterdir()), [])


if __name__ == "__main__":
    unittest.main()
