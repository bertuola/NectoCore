#!/usr/bin/env python3
"""Synthetic lifecycle tests; no real packets or vendor peers are used."""

import json
import os
import pathlib
import signal
import subprocess
import sys
import tempfile
import time
import unittest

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

    def run_session(self, drops, received=2, extra_env=None, stop_signal=signal.SIGINT,
                    extra_ports=()):
        env = dict(os.environ, PATH=str(self.bin) + os.pathsep + os.environ["PATH"],
                   MOCK_DROPS=str(drops), MOCK_RECEIVED=str(received),
                   MOCK_FILTER_PATH=str(self.base / "filter-expression"))
        env.update(extra_env or {})
        process = subprocess.Popen(
            [sys.executable, "-B", str(SESSION), str(self.run), "capture-01",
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
        _, code = self.run_session(1)
        self.assertNotEqual(code, 0)
        self.assertFalse((self.run / ".capture-01.meta.json").exists())

    def test_unprocessed_packets_prevent_completion_marker(self):
        _, code = self.run_session(0, received=3)
        self.assertNotEqual(code, 0)
        self.assertFalse((self.run / ".capture-01.meta.json").exists())

    def test_missing_statistics_and_interruption_fail_closed(self):
        _, code = self.run_session(0, extra_env={"MOCK_NO_STATS": "1"})
        self.assertNotEqual(code, 0)
        self.assertFalse((self.run / ".capture-01.meta.json").exists())

    def test_sigterm_never_seals_capture(self):
        _, code = self.run_session(0, stop_signal=signal.SIGTERM)
        self.assertNotEqual(code, 0)
        self.assertFalse((self.run / ".capture-01.meta.json").exists())

    def test_expired_session_fails_closed(self):
        env = dict(os.environ, PATH=str(self.bin) + os.pathsep + os.environ["PATH"])
        result = subprocess.run(
            [sys.executable, "-B", str(SESSION), str(self.run), "capture-01",
             "fixture", "192.0.2.10", "tcp", "3868", "3869", "3870", "1"],
            cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=15,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((self.run / ".capture-01.meta.json").exists())


if __name__ == "__main__":
    unittest.main()
