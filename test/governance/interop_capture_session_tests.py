#!/usr/bin/env python3
"""Synthetic lifecycle tests; no real packets or vendor peers are used."""

import importlib.util
import io
import json
import os
import pathlib
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

ROOT = pathlib.Path(__file__).resolve().parents[2]
SESSION = ROOT / "scripts/interop/capture-session.py"

FAKE_TCPDUMP = r"""#!/usr/bin/env python3
import os
import signal
import struct
import sys
import time
with open(os.environ["MOCK_FILTER_PATH"], "w", encoding="utf-8") as stream:
    stream.write(sys.argv[-1])
stopped = False
def stop(*_):
    global stopped
    stopped = True
signal.signal(signal.SIGINT, stop)
print("tcpdump: listening on fixture, link-type EN10MB", file=sys.stderr, flush=True)
sentinel = b"PRIVATE-AVP-SENTINEL"
sentinel += bytes(-len(sentinel) % 4)
dia = b"\x01" + (20 + len(sentinel)).to_bytes(3, "big") + b"\x80\x00\x01\x3c"
dia += struct.pack("!III", 16777251, 10, 20) + sentinel
if os.environ.get("MOCK_INVALID_DIAMETER") == "1":
    dia = b"\0" + dia[1:]
def frame(payload, seq, flags):
    tcp = struct.pack("!HHII", 2001, 3868, seq, 0) + b"\x50" + bytes([flags])
    tcp += struct.pack("!HHH", 4096, 0, 0) + payload
    ip = b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(tcp), 1, 0, 64, 6, 0)
    return b"\0" * 12 + b"\x08\x00" + ip + b"\xc0\x00\x02\x01\xc0\x00\x02\x02" + tcp
packets = (frame(b"", 100, 2), frame(dia, 101, 0x18))
out = sys.stdout.buffer
out.write(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
for packet in packets:
    out.write(struct.pack("<IIII", int(time.time()), 0, len(packet), len(packet)) + packet)
out.flush()
while not stopped:
    time.sleep(.02)
if os.environ.get("MOCK_NO_STATS") != "1":
    print("2 packets captured\n" + os.environ.get("MOCK_RECEIVED", "2") + " packets received by filter\n" +
          os.environ.get("MOCK_DROPS", "0") + " packets dropped by kernel", file=sys.stderr, flush=True)
"""

FAKE_PODMAN = r"""#!/usr/bin/env python3
import os
import sys
if sys.argv[1:3] == ["info", "--format"]:
    print(os.environ.get("MOCK_PODMAN_ROOTLESS", "true"))
    sys.exit(0)
if sys.argv[1:3] != ["unshare", "--rootless-netns"]:
    sys.exit(1)
if os.environ.get("MOCK_UNOWNED_PID") == "1":
    print("F7_CAPTURE_PID=" + str(os.getppid()), file=sys.stderr, flush=True)
    sys.stdin.readline()
    sys.exit(1)
os.execvp(sys.argv[3], sys.argv[3:])
"""


class CaptureSessionTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(dir=ROOT / "interop-evidence", prefix="capture-session-test-")
        self.addCleanup(self.tmp.cleanup)
        self.base = pathlib.Path(self.tmp.name)
        self.run = self.base / "F7-20261114T000000Z-12345678"
        self.run.mkdir(mode=0o700)
        self.bin = self.base / "bin"
        self.bin.mkdir(mode=0o700)
        binary = self.bin / "tcpdump"
        binary.write_text(FAKE_TCPDUMP)
        binary.chmod(0o700)
        podman = self.bin / "podman"
        podman.write_text(FAKE_PODMAN)
        podman.chmod(0o700)

    def run_session(self, drops, received=2, extra_env=None, stop_signal=signal.SIGINT,
                    extra_ports=(), rootless=False):
        env = dict(os.environ, PATH=str(self.bin) + os.pathsep + os.environ["PATH"],
                   MOCK_DROPS=str(drops), MOCK_RECEIVED=str(received),
                   MOCK_FILTER_PATH=str(self.base / "filter-expression"))
        env.update(extra_env or {})
        process = subprocess.Popen(
            [sys.executable, "-B", str(SESSION), *(["--podman-rootless"] if rootless else []),
             str(self.run), "capture-01",
             "fixture", "192.0.2.10", "tcp", "3868", "3869", "3870",
             *extra_ports, "30"],
            cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        )
        try:
            deadline = time.monotonic() + 10
            ready = self.run / ".capture-01.ready"
            while not ready.exists() and process.poll() is None and time.monotonic() < deadline:
                time.sleep(.02)
            self.assertTrue(ready.exists(), process.communicate(timeout=1) if process.poll() is not None
                            else "capture readiness timed out")
            time.sleep(2.1)
            process.send_signal(stop_signal)
            return process.communicate(timeout=15), process.returncode
        finally:
            if process.poll() is None:
                process.kill()
                process.communicate()

    def test_complete_zero_drop_capture_is_verified_before_sealing(self):
        _, code = self.run_session(0)
        self.assertEqual(code, 0)
        capture = self.run / "capture-01.pcapng"
        marker = self.run / ".capture-01.meta.json"
        self.assertNotIn(b"PRIVATE-AVP-SENTINEL", capture.read_bytes())
        self.assertEqual(marker.stat().st_mode & 0o777, 0o600)
        data = json.loads(marker.read_text())
        self.assertEqual(data["kernel_drops"], 0)
        self.assertLess(data["start_utc"], data["end_utc"])

    def test_outbound_peer_ports_are_included_in_capture_filter(self):
        _, code = self.run_session(0, extra_ports=("3901", "3902", "3903"))
        self.assertEqual(code, 0)
        expression = (self.base / "filter-expression").read_text()
        self.assertIn("port 3868", expression)
        for port in ("3869", "3870", "3901", "3902", "3903"):
            self.assertIn("port " + port, expression)

    def test_duplicate_ports_are_removed_from_capture_filter(self):
        _, code = self.run_session(0, extra_ports=("3868",))
        self.assertEqual(code, 0)
        expression = (self.base / "filter-expression").read_text()
        self.assertEqual(expression.count("port 3868"), 1)

    def test_kernel_drops_prevent_completion_marker(self):
        (_, error), code = self.run_session(1)
        self.assertNotEqual(code, 0)
        self.assertIn(b"capture completeness could not be established: kernel packet drops", error)
        self.assertFalse((self.run / ".capture-01.meta.json").exists())

    def test_unprocessed_packets_prevent_completion_marker(self):
        (_, error), code = self.run_session(0, received=3)
        self.assertNotEqual(code, 0)
        self.assertIn(b"capture completeness could not be established: unprocessed packets", error)
        self.assertNotIn(b"PRIVATE-AVP-SENTINEL", error)
        self.assertFalse((self.run / ".capture-01.meta.json").exists())

    def test_missing_statistics_and_interruption_fail_closed(self):
        (_, error), code = self.run_session(0, extra_env={"MOCK_NO_STATS": "1"})
        self.assertNotEqual(code, 0)
        self.assertIn(b"capture completeness could not be established: missing kernel statistics", error)
        self.assertFalse((self.run / ".capture-01.meta.json").exists())

    def test_sigterm_never_seals_capture(self):
        _, code = self.run_session(0, stop_signal=signal.SIGTERM)
        self.assertNotEqual(code, 0)
        self.assertFalse((self.run / ".capture-01.meta.json").exists())

    @unittest.skipIf(os.getuid() == 0, "rootless capture requires a non-root controller")
    def test_rootless_capture_uses_the_same_privacy_and_seal_checks(self):
        (_, error), code = self.run_session(0, rootless=True)
        self.assertEqual(code, 0, error)
        self.assertTrue((self.run / ".capture-01.meta.json").exists())
        self.assertNotIn(b"PRIVATE-AVP-SENTINEL", (self.run / "capture-01.pcapng").read_bytes())

    @unittest.skipIf(os.getuid() == 0, "rootless capture requires a non-root controller")
    def test_rootless_dropped_packets_still_prevent_sealing(self):
        _, code = self.run_session(1, rootless=True)
        self.assertNotEqual(code, 0)
        self.assertFalse((self.run / ".capture-01.meta.json").exists())

    def test_rootless_runtime_and_unowned_pid_are_rejected_before_traffic(self):
        for values in ({"MOCK_PODMAN_ROOTLESS": "false"}, {"MOCK_UNOWNED_PID": "1"}):
            with self.subTest(values=values):
                run = self.base / ("refused-" + next(iter(values)).lower())
                run.mkdir(mode=0o700)
                env = dict(os.environ, PATH=str(self.bin) + os.pathsep + os.environ["PATH"],
                           MOCK_FILTER_PATH=str(self.base / "unexpected-traffic"), **values)
                process = subprocess.run(
                    [sys.executable, "-B", str(SESSION), "--podman-rootless", str(run),
                     "capture-01", "fixture", "192.0.2.10", "tcp", "3868", "3869", "3870", "30"],
                    cwd=ROOT, env=env, capture_output=True, timeout=20,
                )
                self.assertNotEqual(process.returncode, 0)
                self.assertFalse((run / ".capture-01.ready").exists())
                self.assertFalse((run / ".capture-01.meta.json").exists())
                self.assertFalse((self.base / "unexpected-traffic").exists())

    def test_expired_session_fails_closed(self):
        env = dict(os.environ, PATH=str(self.bin) + os.pathsep + os.environ["PATH"])
        result = subprocess.run(
            [sys.executable, "-B", str(SESSION), str(self.run), "capture-01",
             "fixture", "192.0.2.10", "tcp", "3868", "3869", "3870", "1"],
            cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=15,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((self.run / ".capture-01.meta.json").exists())

    def test_cleanup_continues_after_capture_process_cannot_be_signalled(self):
        session = self.load_session()
        tcpdump = mock.Mock(pid=123, spec=["pid", "poll", "kill", "wait"])
        filtering = mock.Mock(pid=456, spec=["pid", "poll", "kill", "wait"])
        tcpdump.poll.return_value = None
        tcpdump.kill.side_effect = PermissionError("signal denied")
        filtering.poll.return_value = None
        ready = self.run / ".capture-01.ready"
        ready.touch()
        with self.assertRaisesRegex(ValueError, "tcpdump.*123"):
            session.cleanup_processes(tcpdump, filtering, str(ready))
        filtering.kill.assert_called_once()
        filtering.wait.assert_called_once_with(timeout=session.STOP_TIMEOUT)
        self.assertFalse(ready.exists())

    def test_privacy_filter_failure_exposes_safe_reason_without_sealing(self):
        env = dict(os.environ, PATH=str(self.bin) + os.pathsep + os.environ["PATH"],
                   MOCK_INVALID_DIAMETER="1", MOCK_FILTER_PATH=str(self.base / "filter-expression"))
        result = subprocess.run(
            [sys.executable, "-B", str(SESSION), str(self.run), "capture-01",
             "fixture", "192.0.2.10", "tcp", "3868", "3869", "3870", "30"],
            cwd=ROOT, env=env, capture_output=True, timeout=20,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(b"capture privacy filter failed: invalid Diameter common header", result.stderr)
        self.assertNotIn(b"PRIVATE-AVP-SENTINEL", result.stderr)
        self.assertNotIn(b"PRIVATE-AVP-SENTINEL", (self.run / "capture-01.pcapng").read_bytes())
        self.assertFalse((self.run / ".capture-01.meta.json").exists())

    def test_filter_diagnostics_reject_unrecognized_and_oversized_output(self):
        session = self.load_session()
        for data in (
            b"Capture filter refused input: PRIVATE AVP SENTINEL\n",
            b"Capture filter refused input: " + b"PRIVATE" * 100 + b"\n",
        ):
            with self.subTest(data=data):
                process = mock.Mock(stderr=io.BytesIO(data))
                self.assertEqual(str(session.filter_error(process)), "capture privacy filter failed")
        process = mock.Mock(stderr=io.BytesIO(
            b"Capture filter refused input: multiple SCTP DATA chunks\n"))
        self.assertEqual(str(session.filter_error(process)),
                         "capture privacy filter failed: multiple SCTP DATA chunks")

    def load_session(self):
        sys.path.insert(0, str(ROOT / "scripts/interop"))
        self.addCleanup(sys.path.remove, str(ROOT / "scripts/interop"))
        spec = importlib.util.spec_from_file_location("capture_session", SESSION)
        session = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(session)
        return session


if __name__ == "__main__":
    unittest.main()
