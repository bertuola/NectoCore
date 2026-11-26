#!/usr/bin/env python3
"""Evidence tests for optional independent SCTP path failover."""

import copy
import importlib.util
import hashlib
import io
import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts/interop"))
spec = importlib.util.spec_from_file_location(
    "multihoming", ROOT / "scripts/interop/multihoming.py",
)
mh = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mh)


class PathEvidenceTests(unittest.TestCase):
    def fixture(self):
        local = [b"\xc0\x00\x02\x0a", b"\xc6\x33\x64\x0a"]
        remote = [b"\xc0\x00\x02\x1e", b"\xc6\x33\x64\x1e"]
        headers, exchanges = [], []
        for index, phase in enumerate(("primary", "secondary", "recovered")):
            path = 1 if phase == "secondary" else 0
            for command in (316, 318):
                end = index * 1000 + command
                exchanges.append({"phase": phase, "command_code": command,
                                  "end_to_end_id": end, "result_code": 2001})
                for flags, src, dst, ports, tag in (
                    (0xC0, local[path], remote[path], (3869, 3902), 23),
                    (0x40, remote[path], local[path], (3902, 3869), 42),
                ):
                    header = (b"\x01\x00\x00\x14" + bytes([flags]) +
                              command.to_bytes(3, "big") +
                              struct.pack("!III", 16777251, end + 1, end))
                    headers.append({"src": src, "dst": dst, "src_port": ports[0],
                                    "dst_port": ports[1], "header": header,
                                    "sctp_verification_tag": tag,
                                    "timestamp_us": (10 + index * 10) * 1000000 +
                                    (1 if flags == 0x40 else 0)})
        events = [
            {"ts": "1970-01-01T00:00:05.000000Z", "event": "diameter.peer.up",
             "peer": {"id": "external-hss"}, "transport": {
                 "protocol": "sctp", "local_port": 3869, "remote_port": 3902,
                 "sctp_local_addresses": ["192.0.2.10", "198.51.100.10"],
                 "sctp_remote_addresses": ["192.0.2.30", "198.51.100.30"]}},
            {"ts": "1970-01-01T00:00:15.000000Z", "event": "diameter.sctp.path_down",
             "peer": {"id": "external-hss"}, "transport": {"remote_address": "192.0.2.30"}},
            {"ts": "1970-01-01T00:00:25.000000Z", "event": "diameter.sctp.path_up",
             "peer": {"id": "external-hss"}, "transport": {"remote_address": "192.0.2.30"}},
        ]
        return headers, events, exchanges, local, remote

    def test_same_association_survives_path_failure_and_recovery(self):
        self.assertTrue(mh.path_failover(*self.fixture(), "HSS"))

    def test_reconnection_is_not_path_failover(self):
        data = list(self.fixture())
        data[0][4]["sctp_verification_tag"] += 1
        self.assertFalse(mh.path_failover(*data, "HSS"))
        data = list(self.fixture())
        data[1].append({"ts": "1970-01-01T00:00:17.000000Z",
                        "event": "diameter.peer.down", "peer": {"id": "external-hss"}})
        self.assertFalse(mh.path_failover(*data, "HSS"))

    def test_secondary_path_and_real_recovery_are_required(self):
        for change in ("address", "recovery", "result", "duplicates"):
            data = list(self.fixture())
            if change == "address":
                data[0][4]["src"] = data[3][0]
            elif change == "recovery":
                data[1].pop()
            elif change == "result":
                data[2][2]["result_code"] = 3002
            else:
                data[0].append(copy.deepcopy(data[0][0]))
            with self.subTest(change=change):
                self.assertFalse(mh.path_failover(*data, "HSS"))

    def test_association_address_lists_are_observed_not_inferred(self):
        data = list(self.fixture())
        data[1][0]["transport"]["sctp_remote_addresses"].pop()
        self.assertFalse(mh.path_failover(*data, "HSS"))

    def test_log_port_and_wire_association_must_match(self):
        data = list(self.fixture())
        data[1][0]["transport"]["local_port"] += 1
        self.assertFalse(mh.path_failover(*data, "HSS"))


class SupplementaryEvidenceTests(unittest.TestCase):
    def fixture(self, run):
        for name in ("diameter.json", "sys.config"):
            (run / name).write_bytes(b"fixture configuration")
            (run / name).chmod(0o600)
        configured, cases, raw_events, packets = {}, [], [], [[], []]
        configured["DSC"] = PathEvidenceTests().fixture()[3]
        for role, last, port in (("MME", 20, 3868), ("HSS", 30, 3869), ("HSS_ALT", 31, 3870)):
            headers, events, exchanges, local, remote = PathEvidenceTests().fixture()
            configured[role] = [address[:3] + bytes([last]) for address in remote]
            for header in headers:
                path = 1 if header["src"][:1] == b"\xc6" else 0
                request = header["header"][4] == 0xC0
                source_local = request != (role == "MME")
                header["src"] = (local if source_local else configured[role])[path]
                header["dst"] = (configured[role] if source_local else local)[path]
                header["src_port"], header["dst_port"] = (
                    (port, port + 33) if source_local else (port + 33, port))
                chunk = b"\x00\x03\x00\x24" + struct.pack("!IHHI", 1, 0, 0, 46) + header["header"]
                sctp = struct.pack("!HHII", header["src_port"], header["dst_port"],
                                   header["sctp_verification_tag"], 0) + chunk
                ip = (b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(sctp), 1, 0, 64, 132, 0)
                      + header["src"] + header["dst"])
                frame = b"\x00" * 12 + b"\x08\x00" + ip + sctp
                second, microsecond = divmod(header["timestamp_us"], 1000000)
                packets[path].append(struct.pack("<IIII", second, microsecond, len(frame), len(frame))
                                     + frame)
            for event in events:
                event["peer"]["id"] = mh.ROLES[role]
                if event["event"] == "diameter.peer.up":
                    event["transport"]["remote_port"] = port + 33
                    event["transport"]["local_port"] = port
                    event["transport"]["sctp_remote_addresses"] = [
                        str(mh.ipaddress.IPv4Address(address)) for address in configured[role]]
                else:
                    event["transport"]["remote_address"] = f"192.0.2.{last}"
                full = {section: dict.fromkeys(keys) for section, keys in mh.results.LOG_SCHEMA.SECTIONS.items()}
                full.update(ts=event["ts"], level="warning" if event["event"].endswith("down") else "info",
                            event=event["event"], node="fixture", service="opendsc", details={})
                full["peer"].update(event["peer"])
                full["transport"].update(event["transport"])
                raw_events.append(full)
            cases.append({"role": role, "exchanges": exchanges})
        for index, content in enumerate(packets):
            content.sort(key=lambda packet: struct.unpack_from("<II", packet))
            pcap = struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1) + b"".join(content)
            # Use the production privacy filter and independent verifier, not constructed pcapng.
            process = subprocess.run(
                [sys.executable, "-B", str(ROOT / "scripts/interop/filter-pcapng.py")],
                input=pcap, capture_output=True)
            self.assertEqual(process.returncode, 0, process.stderr)
            artifact = f"capture-{90 + index}"
            path = run / f"{artifact}.pcapng"
            path.write_bytes(process.stdout)
            path.chmod(0o600)
            mh.write_private(run, f".{artifact}.meta.json", {
                "path": path.name, "sha256": hashlib.sha256(process.stdout).hexdigest(),
                "transport": "sctp", "start_utc": "1970-01-01T00:00:03Z",
                "end_utc": "1970-01-01T00:00:37Z", "kernel_drops": 0})
        raw = b"".join(json.dumps(event).encode() + b"\n" for event in raw_events)
        (run / "opendsc.raw.jsonl").write_bytes(raw)
        (run / "opendsc.raw.jsonl").chmod(0o600)
        (run / "opendsc.events.jsonl").write_bytes(b"")
        (run / "opendsc.events.jsonl").chmod(0o600)
        mh.write_private(run, "opendsc.raw.meta.json", {
            "start_utc": "1970-01-01T00:00:03Z", "end_utc": "1970-01-01T00:00:37Z",
            "raw_sha256": hashlib.sha256(raw).hexdigest(), "events_sha256": hashlib.sha256(b"").hexdigest()})
        mh.write_private(run, ".multihoming-observation.json", {
            "source": "independent-mme-hss", "started_at_utc": "1970-01-01T00:00:04Z",
            "completed_at_utc": "1970-01-01T00:00:35Z", "cases": cases})
        return configured

    def test_verified_wire_and_seals_produce_only_a_supplementary_result(self):
        with tempfile.TemporaryDirectory(dir=ROOT / "interop-evidence", prefix="mh-test-") as directory:
            run = Path(directory)
            configured = self.fixture(run)
            report = mh.validate(run, configured, "1970-01-01T00:00:01Z")
            self.assertEqual(report["status"], "passed")
            self.assertFalse(report["f7_acceptance"])

    def test_unsealed_or_tampered_capture_cannot_pass(self):
        for change in ("missing", "drops", "hash"):
            with self.subTest(change=change), tempfile.TemporaryDirectory(
                    dir=ROOT / "interop-evidence", prefix="mh-test-") as directory:
                run = Path(directory)
                configured = self.fixture(run)
                marker = run / ".capture-91.meta.json"
                if change == "missing":
                    marker.unlink()
                else:
                    data = json.loads(marker.read_bytes())
                    data["kernel_drops" if change == "drops" else "sha256"] = (
                        1 if change == "drops" else "0" * 64)
                    marker.write_text(json.dumps(data))
                with self.assertRaises((ValueError, OSError)):
                    mh.validate(run, configured, "1970-01-01T00:00:01Z")

    def test_tampered_log_or_stale_observation_cannot_pass(self):
        for change in ("log", "stale"):
            with self.subTest(change=change), tempfile.TemporaryDirectory(
                    dir=ROOT / "interop-evidence", prefix="mh-test-") as directory:
                run = Path(directory)
                configured = self.fixture(run)
                created = "1970-01-01T00:00:01Z"
                if change == "log":
                    with (run / "opendsc.raw.jsonl").open("ab") as stream:
                        stream.write(b"\n")
                else:
                    created = "1970-01-01T00:00:06Z"
                with self.assertRaises(ValueError):
                    mh.validate(run, configured, created)

    def test_unknown_hook_fields_are_rejected_before_persistence(self):
        with tempfile.TemporaryDirectory(dir=ROOT / "interop-evidence", prefix="mh-test-") as directory:
            class Input:
                buffer = io.BytesIO(b'{"payload":"DO-NOT-PERSIST"}')
            from unittest.mock import patch
            with patch.object(sys, "stdin", Input()):
                self.assertEqual(mh.main(["record", directory]), 1)
            self.assertFalse((Path(directory) / ".multihoming-observation.json").exists())

if __name__ == "__main__":
    unittest.main()
