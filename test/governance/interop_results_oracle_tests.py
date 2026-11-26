#!/usr/bin/env python3
"""Exercise F3 pass records using synthetic, privacy-filtered evidence."""

import hashlib
import concurrent.futures
import datetime
import io
import json
import os
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts" / "interop"))
import results
import stage_artifacts
import interop_oracle_tests
import interop_log_schema_tests


def peer_metadata(role, listener_port, remote_port):
    applications = {
        "vendor_ids": [10415],
        "auth_application_ids": [16777251],
        "accounting_application_ids": [],
        "vendor_specific_application_ids": [],
    }
    return {
        "role": role,
        "vendor": "example",
        "product": "epc",
        "product_build": "1.0",
        "diameter_stack_version": "2.0",
        "identity_observed": True,
        "origin_host": f"<{role}-Origin-Host>",
        "origin_realm": f"<{role}-Origin-Realm>",
        "address_plan": {
            "opendsc_address": "<OpenDSC-IP>",
            "opendsc_port": listener_port,
            "peer_address": f"<{role}-IP>",
            "peer_port": remote_port,
        },
        "capabilities": {"cer": applications, "cea": applications},
    }


def peer_metadata_set():
    return [
        peer_metadata("MME", 3868, 3901),
        peer_metadata("HSS", 3869, 3902),
        peer_metadata("HSS_ALT", 3870, 3903),
    ]


def peer_observations_set():
    return {"peers": [
        {"role": "MME", "observed_origin_host": "mme.example.test",
         "observed_origin_realm": "example.test",
         "address_plan": {"opendsc_address": "192.0.2.10", "opendsc_port": 3868,
                          "peer_address": "192.0.2.20", "peer_port": 3901}},
        {"role": "HSS", "observed_origin_host": "hss.example.test",
         "observed_origin_realm": "example.test",
         "address_plan": {"opendsc_address": "192.0.2.10", "opendsc_port": 3869,
                          "peer_address": "192.0.2.30", "peer_port": 3902}},
        {"role": "HSS_ALT", "observed_origin_host": "hss-alt.example.test",
         "observed_origin_realm": "example.test",
         "address_plan": {"opendsc_address": "192.0.2.10", "opendsc_port": 3870,
                          "peer_address": "192.0.2.31", "peer_port": 3903}},
    ]}


def initialization_metadata(state):
    metadata = {key: state[key] for key in results.REQUIRED}
    metadata["private_peer_observations"] = peer_observations_set()
    return metadata


class RequiredCoverageTests(unittest.TestCase):
    def cases(self, identifiers):
        return [{"case_id": identifier, "status": "passed"} for identifier in identifiers]

    def local_ids(self):
        return ([f"I-F1-{index:02d}" for index in range(1, 23)] +
                ["I-F3-01", "I-F3-02", "I-F4-01", "I-F5-01"] +
                [f"I-F6-{index:02d}" for index in range(1, 7)] + ["I-E2E-01"])

    def test_local_requires_every_mapped_case_and_no_failed_extra(self):
        cases = self.cases(self.local_ids())
        results.validate_required_coverage("F7", "local", cases)
        for missing in ("I-F1-05", "I-F3-02", "I-F4-01", "I-F6-03", "I-E2E-01"):
            with self.subTest(missing=missing), self.assertRaises(ValueError):
                results.validate_required_coverage("F7", "local",
                                                   [item for item in cases if item["case_id"] != missing])
        with self.assertRaises(ValueError):
            results.validate_required_coverage("F7", "local",
                                               cases + [{"case_id": "I-F1-99", "status": "failed"}])

    def test_ci_requires_rootless_subset_and_no_blocked_case(self):
        ids = ["I-F1-01", "I-F1-05", "I-F3-01", "I-F3-02", "I-F6-01", "I-F6-03"]
        cases = self.cases(ids)
        results.validate_required_coverage("F7", "ci", cases)
        for missing in ids:
            with self.subTest(missing=missing), self.assertRaises(ValueError):
                results.validate_required_coverage("F7", "ci",
                                                   [item for item in cases if item["case_id"] != missing])
        cases[0]["status"] = "blocked"
        with self.assertRaises(ValueError):
            results.validate_required_coverage("F7", "ci", cases)

    def test_other_features_and_duplicate_records_cannot_pass_as_f7(self):
        cases = self.cases(self.local_ids())
        with self.assertRaises(ValueError):
            results.validate_required_coverage("F8", "local", cases)
        with self.assertRaises(ValueError):
            results.validate_required_coverage("F7", "local", cases + [cases[0]])


class PeerMetadataTests(unittest.TestCase):
    def test_requires_observed_mme_and_both_hss_implementations(self):
        peers = peer_metadata_set()
        results.validate_peer_metadata(peers)
        for invalid in (
                peers[:2],
                peers + [peer_metadata("HSS", 3871, 3904)],
                [{**peer, "identity_observed": False} if peer["role"] == "MME" else peer
                 for peer in peers],
                [{**peer, "origin_host": "mme.example.net"} if peer["role"] == "MME" else peer
                 for peer in peers],
                [{**peer, "address_plan": {**peer["address_plan"], "peer_address": "192.0.2.20"}}
                 if peer["role"] == "MME" else peer for peer in peers],
                [{**peer, "capabilities": {"cer": peer["capabilities"]["cer"]}}
                 if peer["role"] == "HSS_ALT" else peer for peer in peers],
                [{**peer, "capabilities": {"cer": {
                    **peer["capabilities"]["cer"], "auth_application_ids": ["16777251"]},
                    "cea": peer["capabilities"]["cea"]}}
                 if peer["role"] == "MME" else peer for peer in peers],
        ):
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                results.validate_peer_metadata(invalid)

    def test_requires_explicit_positive_tc_and_tw_values(self):
        for timers in (
                {"tc_ms": 10000},
                {"tc_ms": 0, "tw_ms": 30000},
                {"tc_ms": 10000, "tw_ms": "30000"},
        ):
            with self.subTest(timers=timers), self.assertRaises(ValueError):
                results.validate_timers(timers)
        results.validate_timers({"tc_ms": 10000, "tw_ms": 30000})

    def test_private_observations_must_match_public_peer_ports(self):
        observations = peer_observations_set()
        results.validate_peer_observations(observations, peer_metadata_set())
        observations["peers"][0]["address_plan"]["peer_port"] = 3904
        with self.assertRaises(ValueError):
            results.validate_peer_observations(observations, peer_metadata_set())
        observations = peer_observations_set()
        observations["peers"][0]["observed_origin_host"] = "REPLACE_WITH_OBSERVED_VALUE"
        with self.assertRaises(ValueError):
            results.validate_peer_observations(observations, peer_metadata_set())


class PublishedReportTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(dir=ROOT / "interop-evidence", prefix="f7-report-test-")
        self.addCleanup(self.tmp.cleanup)
        self.report = pathlib.Path(self.tmp.name) / "F7.md"
        patcher = mock.patch.object(results, "REPORT_PATH", str(self.report), create=True)
        patcher.start()
        self.addCleanup(patcher.stop)
        self.metadata = {
            "run_id": "F7-20260101T000000Z-12345678", "feature": "F7",
            "started_at_utc": "2026-01-01T00:00:00Z", "tier": "local", "transport": "tcp",
            "opendsc_version": "0.1.0", "commit": "0123456789abcdef0123456789abcdef01234567",
            "worktree_state": "clean", "otp_version": "29.1.2", "rebar3_version": "3.28.0",
            "tools": {"tcpdump": "4.99.5", "python3": "3.12.0"},
            "timers": {"tc_ms": 10000, "tw_ms": 30000},
            "peers": peer_metadata_set(),
        }
        self.case = {
            "case_id": "I-F3-01", "status": "passed", "started_at_utc": "2026-01-01T00:00:31Z",
            "completed_at_utc": "2026-01-01T00:00:32Z", "expected": "s6a-relay",
            "observed": {"result_code": 2001}, "log_event_refs": [
                {"path": "opendsc.events.jsonl", "sha256": "a" * 64, "line": 1}],
            "capture_refs": [{"artifact_id": "capture-01", "path": "capture-01.pcapng",
                              "sha256": "b" * 64, "transport": "tcp",
                              "captured_at_utc": "2026-01-01T00:00:30Z"}],
            "block_reason": None,
        }
        self.result = dict(self.metadata, scenarios=[dict(self.case, configuration_ref={
            "path": ".peers-I-F3-01.json", "sha256": "c" * 64})])
        self.record = {"run": self.metadata, "scenarios": [self.case]}

    def write_record(self, record, suffix=""):
        self.report.write_text("# F7 report\n\n<!-- opendsc-interop-record-v1 -->\n"
                               "<!-- example: illustrative; reason: sanitized run record -->\n"
                               "```json\n" + json.dumps(record) +
                               "\n```\n<!-- /opendsc-interop-record-v1 -->\n" + suffix)

    def test_exact_run_metadata_and_case_evidence_are_recorded(self):
        self.write_record(self.record)
        results.validate_published_report(self.result)

    def test_unavailable_versions_or_missing_capture_cannot_validate(self):
        record = json.loads(json.dumps(self.record))
        record["run"]["peers"][1]["diameter_stack_version"] = "unknown"
        self.write_record(record)
        with self.assertRaises(ValueError):
            results.validate_published_report(self.result)
        record = json.loads(json.dumps(self.record))
        record["scenarios"][0]["capture_refs"] = []
        self.write_record(record)
        with self.assertRaises(ValueError):
            results.validate_published_report(self.result)

    def test_duplicate_run_records_and_missing_report_fail(self):
        with self.assertRaises((ValueError, OSError)):
            results.validate_published_report(self.result)
        block = ("<!-- opendsc-interop-record-v1 -->\n"
                 "<!-- example: illustrative; reason: sanitized run record -->\n"
                 "```json\n" + json.dumps(self.record) +
                 "\n```\n<!-- /opendsc-interop-record-v1 -->\n")
        self.write_record(self.record, suffix=block)
        with self.assertRaises(ValueError):
            results.validate_published_report(self.result)

    def test_report_rejects_private_config_and_duplicate_json_fields(self):
        record = json.loads(json.dumps(self.record))
        record["scenarios"][0]["configuration_ref"] = self.result["scenarios"][0]["configuration_ref"]
        self.write_record(record)
        with self.assertRaises(ValueError):
            results.validate_published_report(self.result)
        self.write_record(self.record)
        data = self.report.read_text().replace('"run": {', '"run": {}, "run": {', 1)
        self.report.write_text(data)
        with self.assertRaises(ValueError):
            results.validate_published_report(self.result)

    def test_report_symlink_cannot_supply_evidence(self):
        self.write_record(self.record)
        target = self.report.with_name("target.md")
        self.report.rename(target)
        self.report.symlink_to(target)
        with self.assertRaises(OSError):
            results.validate_published_report(self.result)


class RegistryRecoveryTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(dir=ROOT / "interop-evidence", prefix="f7-recovery-test-")
        self.addCleanup(self.tmp.cleanup)
        self.root = pathlib.Path(self.tmp.name)
        self.backup = self.root / "backup"
        self.backup.mkdir(mode=0o700)
        self.run_id = "F7-20260101T000000Z-12345678"
        self.deleted_id = "F7-20260101T000001Z-87654321"
        for name in (self.run_id, self.deleted_id):
            marker = self.backup / name
            marker.touch(mode=0o600)
        run = self.root / self.run_id
        run.mkdir(mode=0o700)
        (run / "result.json").write_text("{}")
        patcher = mock.patch.object(results, "EVIDENCE_ROOT", str(self.root))
        patcher.start()
        self.addCleanup(patcher.stop)

    def restore(self):
        results.restore_run_id_registry(str(self.root), {
            "backup_directory": str(self.backup), "confirmed_trustworthy": True,
        })

    def test_restores_deleted_run_reservations_and_refuses_overwrite(self):
        self.restore()
        results.verify_run_id_reservation(str(self.root / self.run_id), self.run_id)
        with self.assertRaises(FileExistsError):
            results.reserve_run_id(self.deleted_id)
        with self.assertRaises(ValueError):
            self.restore()

    def test_missing_legacy_reservation_or_untrusted_backup_is_rejected(self):
        (self.backup / self.run_id).unlink()
        with self.assertRaises(ValueError):
            self.restore()
        self.assertFalse((self.root / ".used-run-ids").exists())
        (self.backup / self.run_id).touch(mode=0o600)
        with self.assertRaises(ValueError):
            results.restore_run_id_registry(str(self.root), {
                "backup_directory": str(self.backup), "confirmed_trustworthy": False,
            })
        self.backup.chmod(0o755)
        with self.assertRaises(ValueError):
            self.restore()

    def test_symlink_or_tampered_backup_marker_is_rejected(self):
        marker = self.backup / self.run_id
        marker.unlink()
        marker.symlink_to(self.backup / self.deleted_id)
        with self.assertRaises(OSError):
            self.restore()
        marker.unlink()
        marker.write_text("invalid")
        marker.chmod(0o600)
        with self.assertRaises(ValueError):
            self.restore()

    def test_interrupted_recovery_blocks_use_and_can_resume_same_backup(self):
        original_mkdir = results.os.mkdir

        def fail_registry(name, *args, **kwargs):
            if name == ".used-run-ids":
                raise OSError("simulated failure")
            return original_mkdir(name, *args, **kwargs)

        with mock.patch.object(results.os, "mkdir", side_effect=fail_registry):
            with self.assertRaises(OSError):
                self.restore()
        with self.assertRaises(ValueError):
            results.reserve_run_id("F7-20260101T000002Z-11223344")
        with self.assertRaises(ValueError):
            results.verify_run_id_reservation(str(self.root / self.run_id), self.run_id)
        (self.backup / self.deleted_id).unlink()
        with self.assertRaises(ValueError):
            self.restore()
        (self.backup / self.deleted_id).touch(mode=0o600)
        self.restore()
        results.verify_run_id_reservation(str(self.root / self.run_id), self.run_id)

    def test_partial_registry_recovery_resumes_without_losing_reservations(self):
        original_open = results.os.open

        def fail_second(name, flags, *args, **kwargs):
            if name == self.deleted_id and flags & os.O_CREAT:
                raise OSError("simulated failure")
            return original_open(name, flags, *args, **kwargs)

        with mock.patch.object(results.os, "open", side_effect=fail_second):
            with self.assertRaises(OSError):
                self.restore()
        self.assertTrue((self.root / ".used-run-ids" / self.run_id).exists())
        with self.assertRaises(ValueError):
            results.verify_run_id_reservation(str(self.root / self.run_id), self.run_id)
        self.restore()
        with self.assertRaises(FileExistsError):
            results.reserve_run_id(self.deleted_id)

    def test_existing_legacy_registry_requires_confirmed_backup(self):
        shutil.copytree(self.backup, self.root / ".used-run-ids")
        self.restore()
        results.verify_run_id_reservation(str(self.root / self.run_id), self.run_id)


class CheckoutMetadataTests(unittest.TestCase):
    def setUp(self):
        self.metadata = {"commit": "a" * 40, "worktree_state": "clean"}

    def test_requires_matching_commit_and_worktree(self):
        identity = mock.Mock(returncode=0, stdout=("a" * 40 + "\n").encode())
        clean = mock.Mock(returncode=0, stdout=b"")
        with mock.patch.object(results.subprocess, "run", side_effect=[identity, clean]):
            results.validate_checkout_metadata(self.metadata)
        with mock.patch.object(results.subprocess, "run",
                               side_effect=[identity, mock.Mock(returncode=0, stdout=b"?? file\0")]):
            with self.assertRaises(ValueError):
                results.validate_checkout_metadata(self.metadata)
        with mock.patch.object(results.subprocess, "run",
                               side_effect=[mock.Mock(returncode=0, stdout=("b" * 40).encode()), clean]):
            with self.assertRaises(ValueError):
                results.validate_checkout_metadata(self.metadata)
        self.metadata["worktree_state"] = "dirty"
        with mock.patch.object(results.subprocess, "run",
                               side_effect=[identity, mock.Mock(returncode=0, stdout=b"?? file\0")]):
            results.validate_checkout_metadata(self.metadata)

    def test_unavailable_git_or_failed_inspection_cannot_pass(self):
        with mock.patch.object(results.subprocess, "run", side_effect=OSError("unavailable")):
            with self.assertRaises(OSError):
                results.validate_checkout_metadata(self.metadata)
        with mock.patch.object(results.subprocess, "run",
                               return_value=mock.Mock(returncode=1, stdout=b"")):
            with self.assertRaises(ValueError):
                results.validate_checkout_metadata(self.metadata)


class ToolMetadataTests(unittest.TestCase):
    def setUp(self):
        self.metadata = {
            "otp_version": "29.1.2", "rebar3_version": "3.28.0",
            "tools": {"tcpdump": "4.99.5",
                      "python3": ".".join(str(item) for item in sys.version_info[:3])},
        }
        self.commands = [
            mock.Mock(returncode=0, stdout=b"OpenDSC OTP 29.1.2 (strict; pin 29.1.2)\n"),
            mock.Mock(returncode=0, stdout=b"rebar 3.28.0 on Erlang/OTP 29\n"),
            mock.Mock(returncode=0, stdout=b"tcpdump version 4.99.5\nlibpcap version 1.0\n"),
        ]

    def test_requires_matching_actual_tools_and_strict_otp(self):
        with mock.patch.object(results.subprocess, "run", side_effect=self.commands):
            results.validate_tool_metadata(self.metadata)
        for key in ("otp_version", "rebar3_version"):
            altered = dict(self.metadata, **{key: "1.0.0"})
            with self.subTest(key=key), mock.patch.object(results.subprocess, "run", side_effect=self.commands):
                with self.assertRaises(ValueError):
                    results.validate_tool_metadata(altered)
        altered = dict(self.metadata, tools=dict(self.metadata["tools"], tcpdump="1.0.0"))
        with mock.patch.object(results.subprocess, "run", side_effect=self.commands):
            with self.assertRaises(ValueError):
                results.validate_tool_metadata(altered)
        altered["tools"]["python3"] = "1.0.0"
        with mock.patch.object(results.subprocess, "run", side_effect=self.commands):
            with self.assertRaises(ValueError):
                results.validate_tool_metadata(altered)

    def test_tool_failure_and_compatibility_output_are_rejected(self):
        self.commands[0].stdout = b"OpenDSC OTP 29.1.2 (compatibility; pin 29.1.2)\n"
        with mock.patch.object(results.subprocess, "run", side_effect=self.commands):
            with self.assertRaises(ValueError):
                results.validate_tool_metadata(self.metadata)
        self.commands[0].stdout = b"OpenDSC OTP 29.1.2 (strict; pin 29.2.0)\n"
        with mock.patch.object(results.subprocess, "run", side_effect=self.commands):
            with self.assertRaises(ValueError):
                results.validate_tool_metadata(self.metadata)
        self.commands[0].returncode = 1
        with mock.patch.object(results.subprocess, "run", side_effect=self.commands):
            with self.assertRaises(ValueError):
                results.validate_tool_metadata(self.metadata)


class F3ResultTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(dir=ROOT / "interop-evidence", prefix="f3-oracle-test-")
        self.addCleanup(self.tmp.cleanup)
        patcher = mock.patch.object(results, "EVIDENCE_ROOT", self.tmp.name, create=True)
        patcher.start()
        self.addCleanup(patcher.stop)
        checkout = mock.patch.object(results, "validate_checkout_metadata")
        checkout.start()
        self.addCleanup(checkout.stop)
        tools = mock.patch.object(results, "validate_tool_metadata")
        tools.start()
        self.addCleanup(tools.stop)
        self.run = pathlib.Path(self.tmp.name) / "F7-20260101T000000Z-12345678"
        self.run.mkdir(mode=0o700)
        metadata = {
            "run_id": self.run.name, "feature": "F7", "started_at_utc": "2026-01-01T00:00:00Z",
            "tier": "local", "transport": "tcp", "opendsc_version": "0.1.0",
            "commit": "0123456789abcdef0123456789abcdef01234567", "worktree_state": "dirty",
            "otp_version": "29.1.2", "rebar3_version": "3.28.0",
            "tools": {"tcpdump": "4.99.5", "python3": "3.12.0"},
            "timers": {"tc_ms": 10000, "tw_ms": 30000},
            "peers": peer_metadata_set(),
            "private_peer_observations": peer_observations_set(),
        }
        results.initialize(str(self.run), metadata)
        results.record(str(self.run), {
            "case_id": "I-F3-01", "status": "blocked", "reason": "scenario_blocked",
        })
        addresses = {"external-mme": "192.0.2.20", "external-hss": "192.0.2.30",
                     "external-hss-alt": "192.0.2.31"}
        self.write_json("diameter.json", {"peers": [
            {"id": key, "address": value, "local_address": "192.0.2.10",
             "origin_host": key + ".example.test", "origin_realm": "example.test"}
            for key, value in addresses.items()
        ]})
        endpoints = {key: bytes(map(int, value.split("."))) for key, value in addresses.items()}
        dsc, mme, hss = b"\xc0\x00\x02\x0a", endpoints["external-mme"], endpoints["external-hss"]
        flows = [(mme, dsc, 2001, 3868), (dsc, hss, 3869, 2001),
                 (hss, dsc, 2001, 3869), (dsc, mme, 3868, 2001)]

        def packet(flow, payload, sequence, flags):
            source, target, sport, dport = flow
            tcp = struct.pack("!HHII", sport, dport, sequence, 0)
            tcp += bytes([0x50, flags]) + struct.pack("!HHH", 4096, 0, 0) + payload
            ip = b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(tcp), 1, 0, 64, 6, 0)
            return b"\0" * 12 + b"\x08\x00" + ip + source + target + tcp

        packets = [packet(flow, b"", 100, 2) for flow in flows]
        for flow, flags, hop in zip(flows, (0xC0, 0xC0, 0x40, 0x40), (101, 201, 201, 101)):
            header = b"\x01\x00\x00\x14" + bytes([flags]) + (316).to_bytes(3, "big")
            packets.append(packet(flow, header + struct.pack("!III", 16777251, hop, 0x1234), 101, 0x18))
        raw = bytearray(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
        for index, packet_data in enumerate(packets):
            raw.extend(struct.pack("<IIII", 1767225630 if index < 4 else 1767225631,
                                   0, len(packet_data), len(packet_data)) + packet_data)
        capture = subprocess.run(["bash", "scripts/interop/capture.sh", "filter-ng"], cwd=ROOT,
                                 input=bytes(raw), stdout=subprocess.PIPE, check=True).stdout
        self.write("capture-01.pcapng", capture)
        self.capture_ref = {
            "case_id": "I-F3-01", "artifact_id": "capture-01", "path": "capture-01.pcapng",
            "sha256": hashlib.sha256(capture).hexdigest(), "transport": "tcp",
            "captured_at_utc": "2026-01-01T00:00:30Z",
        }
        results.capture(str(self.run), self.capture_ref)
        events = []
        for event in ("diameter.routing.selected", "diameter.routing.forwarded"):
            events.append({"ts": "2026-01-01T00:00:31Z", "level": "debug", "event": event,
                           "msg": {"command_code": 316, "application_id": 16777251,
                                   "end_to_end_id": 0x1234, "hop_by_hop_id": 101,
                                   "route_peer_id": "external-hss"}})
        events.append({"ts": "2026-01-01T00:00:31Z", "level": "warning",
                       "event": "diameter.peer.admission_rejected",
                       "reason": {"category": "unknown_address"}})
        data = "".join(json.dumps(event) + "\n" for event in events).encode()
        self.write("opendsc.events.jsonl", data)
        for line in (1, 2):
            results.event(str(self.run), {
                "case_id": "I-F3-01", "path": "opendsc.events.jsonl",
                "sha256": hashlib.sha256(data).hexdigest(), "line": line,
            })
        self.evaluation = {
            "case_id": "I-F3-01", "started_at_utc": "2026-01-01T00:00:31Z",
            "completed_at_utc": "2026-01-01T00:00:32Z",
            "observation": {"source": "independent-mme-hss", "result_code": 2001,
                            "request_avps_preserved": True, "answer_avps_preserved": True,
                            "end_to_end_id": 0x1234},
        }

    def write(self, name, data):
        path = self.run / name
        path.write_bytes(data)
        os.chmod(path, 0o600)
        if name == "opendsc.events.jsonl":
            self.write_json("opendsc.events.meta.json", {
                "start_utc": "2026-01-01T00:00:00Z", "end_utc": "2026-01-01T00:01:00Z",
                "sha256": hashlib.sha256(data).hexdigest(),
            })

    def write_json(self, name, data):
        self.write(name, json.dumps(data).encode())

    def evaluate(self, data):
        state = json.loads((self.run / "result.json").read_text())
        case = next(case for case in state["scenarios"] if case["case_id"] == data["case_id"])
        if case["configuration_ref"] is None:
            results.snapshot(str(self.run), {"case_id": data["case_id"]})
        results.evaluate(str(self.run), data)

    def test_initialization_does_not_publish_an_unsynced_result(self):
        state = json.loads((self.run / "result.json").read_text())
        metadata = initialization_metadata(state)
        metadata["run_id"] = "F7-20260101T000001Z-87654321"
        metadata["started_at_utc"] = "2026-01-01T00:00:01Z"
        run = self.run.parent / metadata["run_id"]
        run.mkdir(mode=0o700)
        with mock.patch.object(results.os, "fsync", side_effect=[None, None, None, OSError("sync failed")]):
            with self.assertRaises(OSError):
                results.initialize(str(run), metadata)
        self.assertFalse((run / "result.json").exists())
        self.assertTrue((run / results.PEER_OBSERVATIONS_PATH).is_file())
        with self.assertRaises(FileExistsError):
            results.initialize(str(run), metadata)

    def test_private_peer_observations_are_run_bound_and_not_in_the_manifest(self):
        result = json.loads((self.run / "result.json").read_text())
        reference = result["peer_observations_ref"]
        private_path = self.run / reference["path"]
        self.assertEqual(reference["path"], results.PEER_OBSERVATIONS_PATH)
        self.assertEqual(private_path.stat().st_mode & 0o777, 0o600)
        self.assertEqual(hashlib.sha256(private_path.read_bytes()).hexdigest(),
                         reference["sha256"])
        self.assertIn("mme.example.test", private_path.read_text())
        self.assertNotIn("mme.example.test", json.dumps(result))
        with self.assertRaises(FileNotFoundError):
            private_path.unlink()
            results.validate_private_peer_observations(
                str(self.run), reference, result["peers"]
            )

    def test_tampered_private_observations_prevent_a_pass(self):
        state = json.loads((self.run / "result.json").read_text())
        state["scenarios"] = self.passing_scenarios()
        self.write_json("result.json", state)
        private_path = self.run / state["peer_observations_ref"]["path"]
        private_path.write_text(json.dumps(peer_observations_set()) + "\n")
        os.chmod(private_path, 0o600)
        with mock.patch.object(results, "validate_scenarios"), \
                mock.patch.object(results, "validate_published_report") as report, \
                mock.patch.object(results.OBSERVATION, "validate",
                                  side_effect=lambda _case_id, observation: observation):
            with self.assertRaisesRegex(ValueError, "hash does not match"):
                results.finish(str(self.run), {"status": "passed",
                               "completed_at_utc": "2026-01-01T00:01:00Z", "reason": None})
        report.assert_not_called()
        self.assertEqual(json.loads((self.run / "result.json").read_text())["overall_status"],
                         "running")

    def test_blocked_scenario_can_be_failed_without_dropping_evidence(self):
        results.snapshot(str(self.run), {"case_id": "I-F3-01"})
        state = json.loads((self.run / "result.json").read_text())
        case = state["scenarios"][0]
        self.assertTrue(case["capture_refs"])
        self.assertTrue(case["log_event_refs"])
        self.assertIsNotNone(case["configuration_ref"])
        results.record(str(self.run), {
            "case_id": "I-F3-01", "status": "failed", "reason": "evidence_invalid",
        })
        updated = json.loads((self.run / "result.json").read_text())["scenarios"][0]
        self.assertEqual(updated["status"], "failed")
        self.assertEqual(updated["block_reason"], "evidence_invalid")
        self.assertEqual(updated["capture_refs"], case["capture_refs"])
        self.assertEqual(updated["log_event_refs"], case["log_event_refs"])
        self.assertEqual(updated["configuration_ref"], case["configuration_ref"])

    def test_event_reference_batch_is_atomic_and_rejects_duplicates(self):
        digest = hashlib.sha256((self.run / "opendsc.events.jsonl").read_bytes()).hexdigest()
        reference = {"path": "opendsc.events.jsonl", "sha256": digest, "line": 3}
        results.append_events(str(self.run), "I-F3-01", [reference])
        before = json.loads((self.run / "result.json").read_text())["scenarios"][0]["log_event_refs"]
        self.assertEqual(len(before), 3)
        with self.assertRaises(ValueError):
            results.append_events(str(self.run), "I-F3-01", [reference])
        after = json.loads((self.run / "result.json").read_text())["scenarios"][0]["log_event_refs"]
        self.assertEqual(after, before)

    def test_artifact_staging_is_current_run_allowlisted_and_hash_bound(self):
        results.finish(str(self.run), {
            "status": "blocked", "completed_at_utc": "2026-01-01T00:01:00Z",
            "reason": "scenario_blocked",
        })
        output = pathlib.Path(stage_artifacts.stage(str(self.run)))
        self.assertEqual(
            {path.name for path in output.iterdir()},
            {"result.json", "capture-01.pcapng", "opendsc.events.jsonl",
             "opendsc.events.meta.json", "staging-manifest.json"},
        )
        self.assertFalse((output / "diameter.json").exists())
        self.assertFalse((output / results.PEER_OBSERVATIONS_PATH).exists())
        manifest = json.loads((output / "staging-manifest.json").read_text())
        self.assertEqual(manifest["run_id"], self.run.name)
        self.assertEqual(manifest["status"], "blocked")
        self.assertEqual(manifest["validation"], "valid")
        for item in manifest["files"]:
            self.assertEqual(
                item["sha256"],
                hashlib.sha256((output / item["path"]).read_bytes()).hexdigest(),
            )

    def test_artifact_staging_rejects_unknown_private_result_fields(self):
        results.finish(str(self.run), {
            "status": "blocked", "completed_at_utc": "2026-01-01T00:01:00Z",
            "reason": "scenario_blocked",
        })
        result = json.loads((self.run / "result.json").read_text())
        result["observed_origin_host"] = "mme.example.test"
        self.write_json("result.json", result)

        with self.assertRaisesRegex(ValueError, "staging completed with excluded or invalid evidence"):
            stage_artifacts.stage(str(self.run))

        output = self.run / "staged-artifacts"
        self.assertFalse((output / "result.json").exists())
        self.assertEqual(
            json.loads((output / "staging-manifest.json").read_text())["validation"],
            "run_evidence_invalid",
        )
        self.assertNotIn(
            b"mme.example.test",
            b"".join(path.read_bytes() for path in output.iterdir()),
        )

    def test_invalid_capture_is_never_staged_with_safe_failure_logs(self):
        results.finish(str(self.run), {
            "status": "blocked", "completed_at_utc": "2026-01-01T00:01:00Z",
            "reason": "scenario_blocked",
        })
        with open(self.run / "capture-01.pcapng", "ab") as capture:
            capture.write(b"tampered")
        with self.assertRaises(ValueError):
            stage_artifacts.stage(str(self.run))
        output = self.run / "staged-artifacts"
        self.assertEqual(
            {path.name for path in output.iterdir()},
            {"opendsc.events.jsonl", "opendsc.events.meta.json", "staging-manifest.json"},
        )
        manifest = json.loads((output / "staging-manifest.json").read_text())
        self.assertEqual(manifest["validation"], "run_evidence_invalid")

    def test_incomplete_event_artifacts_are_not_staged(self):
        results.finish(str(self.run), {
            "status": "blocked", "completed_at_utc": "2026-01-01T00:01:00Z",
            "reason": "scenario_blocked",
        })
        (self.run / "opendsc.events.meta.json").unlink()
        with self.assertRaises(ValueError):
            stage_artifacts.stage(str(self.run))
        output = self.run / "staged-artifacts"
        self.assertEqual({path.name for path in output.iterdir()}, {"staging-manifest.json"})
        manifest = json.loads((output / "staging-manifest.json").read_text())
        self.assertEqual(manifest["validation"], "sanitized_logs_invalid")

    def test_run_id_cannot_be_reused_in_another_directory(self):
        state = json.loads((self.run / "result.json").read_text())
        metadata = initialization_metadata(state)
        other = self.run.parent / "other"
        other.mkdir(mode=0o700)
        duplicate = other / self.run.name
        duplicate.mkdir(mode=0o700)
        with self.assertRaises((ValueError, FileExistsError)):
            results.initialize(str(duplicate), metadata)
        self.assertFalse((duplicate / "result.json").exists())

    def test_run_id_cannot_be_reused_after_run_directory_is_removed(self):
        state = json.loads((self.run / "result.json").read_text())
        metadata = initialization_metadata(state)
        metadata["run_id"] = "F7-20260101T000001Z-87654321"
        metadata["started_at_utc"] = "2026-01-01T00:00:01Z"
        run = self.run.parent / metadata["run_id"]
        run.mkdir(mode=0o700)
        results.initialize(str(run), metadata)
        (run / "result.json").unlink()
        (run / results.PEER_OBSERVATIONS_PATH).unlink()
        run.rmdir()
        run.mkdir(mode=0o700)
        with self.assertRaises((ValueError, FileExistsError)):
            results.initialize(str(run), metadata)
        self.assertFalse((run / "result.json").exists())

    def test_concurrent_initialization_reserves_one_id(self):
        state = json.loads((self.run / "result.json").read_text())
        metadata = initialization_metadata(state)
        metadata["run_id"] = "F7-20260101T000001Z-87654321"
        metadata["started_at_utc"] = "2026-01-01T00:00:01Z"
        run = self.run.parent / metadata["run_id"]
        run.mkdir(mode=0o700)

        def initialize():
            try:
                results.initialize(str(run), metadata)
                return True
            except (FileExistsError, BlockingIOError):
                return False

        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            outcomes = list(pool.map(lambda _: initialize(), range(2)))
        self.assertEqual(sorted(outcomes), [False, True])
        self.assertEqual(json.loads((run / "result.json").read_text())["overall_status"], "running")

    def test_missing_registry_does_not_ignore_existing_run_history(self):
        state = json.loads((self.run / "result.json").read_text())
        metadata = initialization_metadata(state)
        evidence = self.run.parent / "legacy"
        evidence.mkdir(mode=0o700)
        legacy = evidence / self.run.name
        legacy.mkdir(mode=0o700)
        (legacy / "result.json").write_text("{}")
        metadata["run_id"] = "F7-20260101T000001Z-87654321"
        metadata["started_at_utc"] = "2026-01-01T00:00:01Z"
        run = evidence / metadata["run_id"]
        run.mkdir(mode=0o700)
        with mock.patch.object(results, "EVIDENCE_ROOT", str(evidence)):
            with self.assertRaises((ValueError, OSError)):
                results.initialize(str(run), metadata)
        self.assertFalse((run / "result.json").exists())

    def test_registry_symlink_is_rejected(self):
        state = json.loads((self.run / "result.json").read_text())
        metadata = initialization_metadata(state)
        evidence = self.run.parent / "symlink-test"
        evidence.mkdir(mode=0o700)
        (evidence / ".used-run-ids").symlink_to(self.run.parent / ".used-run-ids")
        metadata["run_id"] = "F7-20260101T000001Z-87654321"
        metadata["started_at_utc"] = "2026-01-01T00:00:01Z"
        run = evidence / metadata["run_id"]
        run.mkdir(mode=0o700)
        with mock.patch.object(results, "EVIDENCE_ROOT", str(evidence)):
            with self.assertRaises((ValueError, OSError)):
                results.initialize(str(run), metadata)
        self.assertFalse((run / "result.json").exists())

    def test_insecure_registry_is_rejected(self):
        state = json.loads((self.run / "result.json").read_text())
        metadata = initialization_metadata(state)
        metadata["run_id"] = "F7-20260101T000001Z-87654321"
        metadata["started_at_utc"] = "2026-01-01T00:00:01Z"
        run = self.run.parent / metadata["run_id"]
        run.mkdir(mode=0o700)
        registry = self.run.parent / ".used-run-ids"
        registry.chmod(0o755)
        try:
            with self.assertRaises(ValueError):
                results.initialize(str(run), metadata)
        finally:
            registry.chmod(0o700)
        self.assertFalse((run / "result.json").exists())

    def test_existing_run_cannot_update_after_reservation_is_lost(self):
        marker = self.run.parent / ".used-run-ids" / self.run.name
        marker.unlink()
        with self.assertRaises((ValueError, OSError)):
            results.record(str(self.run), {"case_id": "I-F3-02", "status": "blocked",
                                          "reason": "scenario_blocked"})
        state = json.loads((self.run / "result.json").read_text())
        self.assertEqual(len(state["scenarios"]), 1)

    def test_existing_run_rejects_tampered_reservation(self):
        marker = self.run.parent / ".used-run-ids" / self.run.name
        marker.write_text("changed")
        with self.assertRaises(ValueError):
            results.record(str(self.run), {"case_id": "I-F3-02", "status": "blocked",
                                          "reason": "scenario_blocked"})
        marker.unlink()
        marker.symlink_to(self.run / "result.json")
        with self.assertRaises(OSError):
            results.record(str(self.run), {"case_id": "I-F3-02", "status": "blocked",
                                          "reason": "scenario_blocked"})

    def test_lost_registry_is_not_recreated_even_after_history_is_removed(self):
        authority = self.run.parent / "empty-authority"
        authority.mkdir(mode=0o700)
        with mock.patch.object(results, "EVIDENCE_ROOT", str(authority)):
            results.reserve_run_id(self.run.name)
            (authority / ".used-run-ids" / self.run.name).unlink()
            (authority / ".used-run-ids").rmdir()
            with self.assertRaises(ValueError):
                results.reserve_run_id(self.run.name)
        self.assertFalse((authority / ".used-run-ids").exists())

    def test_lost_authority_sentinel_blocks_updates(self):
        (self.run.parent / ".registry-established").unlink()
        with self.assertRaises((ValueError, OSError)):
            results.record(str(self.run), {"case_id": "I-F3-02", "status": "blocked",
                                          "reason": "scenario_blocked"})

    def passing_scenarios(self):
        return [
            {"case_id": identifier, "status": "passed", "capture_refs": [],
             "log_event_refs": [],
             "observed": {"source": "independent-mme-hss"}}
            for identifier in RequiredCoverageTests().local_ids()
        ]

    def test_complete_run_passes_only_after_provenance_and_report_validation(self):
        state = json.loads((self.run / "result.json").read_text())
        state["scenarios"] = self.passing_scenarios()
        self.write_json("result.json", state)
        with mock.patch.object(results, "validate_scenarios"), \
                mock.patch.object(results, "validate_published_report") as report, \
                mock.patch.object(results.OBSERVATION, "validate",
                                  side_effect=lambda _case_id, observation: observation) as observation:
            results.finish(str(self.run), {"status": "passed",
                           "completed_at_utc": "2026-01-01T00:01:00Z", "reason": None})
        report.assert_called_once()
        self.assertEqual(observation.call_count, len(state["scenarios"]))
        state = json.loads((self.run / "result.json").read_text())
        self.assertEqual(state["overall_status"], "passed")

    def test_missing_independent_peer_source_cannot_pass(self):
        state = json.loads((self.run / "result.json").read_text())
        state["scenarios"] = self.passing_scenarios()
        state["scenarios"][0]["observed"]["source"] = "manual"
        self.write_json("result.json", state)
        with mock.patch.object(results, "validate_scenarios"), \
                mock.patch.object(results, "validate_published_report") as report:
            with self.assertRaises(ValueError):
                results.finish(str(self.run), {"status": "passed",
                               "completed_at_utc": "2026-01-01T00:01:00Z", "reason": None})
        report.assert_not_called()
        state = json.loads((self.run / "result.json").read_text())
        self.assertEqual(state["overall_status"], "running")

    def test_mismatched_evidence_or_report_keeps_run_unpassed(self):
        state = json.loads((self.run / "result.json").read_text())
        state["scenarios"] = self.passing_scenarios()
        self.write_json("result.json", state)
        with mock.patch.object(results, "validate_scenarios",
                               side_effect=ValueError("capture hash mismatch")), \
                mock.patch.object(results, "validate_published_report"):
            with self.assertRaisesRegex(ValueError, "capture hash mismatch"):
                results.finish(str(self.run), {"status": "passed",
                               "completed_at_utc": "2026-01-01T00:01:00Z", "reason": None})
        state = json.loads((self.run / "result.json").read_text())
        self.assertEqual(state["overall_status"], "running")

        with mock.patch.object(results, "validate_scenarios"), \
                mock.patch.object(results, "validate_published_report",
                                  side_effect=ValueError("canonical report mismatch")), \
                mock.patch.object(results.OBSERVATION, "validate",
                                  side_effect=lambda _case_id, observation: observation):
            with self.assertRaisesRegex(ValueError, "canonical report mismatch"):
                results.finish(str(self.run), {"status": "passed",
                               "completed_at_utc": "2026-01-01T00:01:00Z", "reason": None})
        state = json.loads((self.run / "result.json").read_text())
        self.assertEqual(state["overall_status"], "running")

    def test_id_reservation_survives_initialization_failure(self):
        state = json.loads((self.run / "result.json").read_text())
        metadata = initialization_metadata(state)
        metadata["run_id"] = "F7-20260101T000001Z-87654321"
        metadata["started_at_utc"] = "2026-01-01T00:00:01Z"
        run = self.run.parent / metadata["run_id"]
        run.mkdir(mode=0o700)
        with mock.patch.object(results.os, "fsync",
                               side_effect=[None, None, None, OSError("sync failed")]):
            with self.assertRaises(OSError):
                results.initialize(str(run), metadata)
        self.assertFalse((run / "result.json").exists())
        with self.assertRaises(FileExistsError):
            results.initialize(str(run), metadata)

    def test_scenario_snapshot_is_stable_and_private(self):
        results.snapshot(str(self.run), {"case_id": "I-F3-01"})
        result = json.loads((self.run / "result.json").read_text())
        reference = result["scenarios"][0]["configuration_ref"]
        self.assertEqual(reference["path"], ".peers-I-F3-01.json")
        self.assertNotIn("192.0.2.20", json.dumps(result))
        with self.assertRaises(ValueError):
            results.snapshot(str(self.run), {"case_id": "I-F3-01"})
        peers = json.loads((self.run / "diameter.json").read_text())
        peers["peers"][1]["address"] = "192.0.2.40"
        self.write_json("diameter.json", peers)
        self.evaluate(self.evaluation)
        path = self.run / reference["path"]
        self.write(reference["path"], path.read_bytes() + b" ")
        with self.assertRaises(ValueError):
            results.finish(str(self.run), {"status": "blocked",
                           "completed_at_utc": "2026-01-01T00:01:00Z", "reason": "scenario_blocked"})

    def test_snapshot_rejects_symlink_and_refuses_overwrite(self):
        (self.run / ".peers-I-F3-01.json").symlink_to("diameter.json")
        with self.assertRaises((ValueError, OSError)):
            results.snapshot(str(self.run), {"case_id": "I-F3-01"})
        self.assertTrue((self.run / ".peers-I-F3-01.json").is_symlink())

    def test_snapshot_binds_selected_outbound_profile(self):
        outbound = json.loads((self.run / "diameter.json").read_text())
        mme = outbound["peers"][0]
        mme["direction"] = "outbound"
        mme["port"] = 3901
        self.write_json("peers-mme-outbound.json", outbound)
        results.snapshot(str(self.run), {
            "case_id": "I-F3-01", "profile": "mme-outbound",
        })
        reference = json.loads((self.run / "result.json").read_text())[
            "scenarios"
        ][0]["configuration_ref"]
        self.assertEqual(reference["path"], ".peers-I-F3-01.json")
        self.assertEqual(
            (self.run / reference["path"]).read_bytes(),
            (self.run / "peers-mme-outbound.json").read_bytes(),
        )
        with self.assertRaises(ValueError):
            results.snapshot(str(self.run), {
                "case_id": "I-F3-01", "profile": "../diameter.json",
            })

    def test_snapshot_command_is_available(self):
        fixture = self.run.parent / "cli-fixture"
        script_dir = fixture / "scripts" / "interop"
        script_dir.mkdir(mode=0o700, parents=True)
        for name in ("results.sh", "results.py", "oracles.py", "verify_capture_ng.py",
                     "verify-capture.py", "sanitize-logs.py", "log-schema.py",
                     "sanitize-observation.py"):
            shutil.copyfile(ROOT / "scripts" / "interop" / name, script_dir / name)
        subprocess.run(["git", "init", "-q", str(fixture)], check=True)
        (fixture / ".gitignore").write_text("interop-evidence/\n")
        evidence = fixture / "interop-evidence"
        evidence.mkdir(mode=0o700)
        shutil.copytree(self.run.parent / ".used-run-ids", evidence / ".used-run-ids")
        shutil.copyfile(self.run.parent / ".registry-established", evidence / ".registry-established")
        (evidence / ".registry-established").chmod(0o600)
        run = evidence / self.run.name
        shutil.copytree(self.run, run)
        backup = fixture / "backup"
        shutil.copytree(evidence / ".used-run-ids", backup)
        (evidence / ".used-run-ids" / self.run.name).unlink()
        (evidence / ".used-run-ids").rmdir()
        recovery = json.dumps({"backup_directory": str(backup), "confirmed_trustworthy": True}).encode()
        subprocess.run(["bash", str(script_dir / "results.sh"), "restore-registry", str(evidence)],
                       cwd=ROOT, input=recovery, stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=True)
        subprocess.run(["bash", str(script_dir / "results.sh"), "snapshot", str(run)], cwd=ROOT,
                       input=b'{"case_id":"I-F3-01"}', stdout=subprocess.PIPE,
                       stderr=subprocess.PIPE, check=True)
        self.assertTrue((run / ".peers-I-F3-01.json").is_file())

    def test_selected_raw_schema_is_bound_to_sanitized_log_window(self):
        raw_events = [
            interop_log_schema_tests.event("diameter.peer.up", "info"),
            interop_log_schema_tests.event("diameter.routing.selected", "debug"),
        ]
        raw_events[0]["ts"] = "2026-01-01T00:00:31.100000Z"
        raw_events[1]["ts"] = "2026-01-01T00:00:31.200000Z"
        start = datetime.datetime(2026, 1, 1, tzinfo=datetime.timezone.utc)
        end = start + datetime.timedelta(minutes=1)
        safe_events = [results.SANITIZER.sanitize_event(event, start, end) for event in raw_events]
        raw = "".join(json.dumps(event) + "\n" for event in raw_events).encode()
        safe = "".join(json.dumps(event) + "\n" for event in safe_events).encode()
        self.write("opendsc.raw.jsonl", raw)
        self.write("opendsc.events.jsonl", safe)
        refs = [{"path": "opendsc.events.jsonl", "sha256": hashlib.sha256(safe).hexdigest(),
                 "line": line} for line in (1, 2)]
        marker = {"start_utc": "2026-01-01T00:00:00Z", "end_utc": "2026-01-01T00:01:00Z",
                  "raw_sha256": hashlib.sha256(raw).hexdigest(),
                  "events_sha256": hashlib.sha256(safe).hexdigest()}
        self.write_json("opendsc.raw.meta.json", marker)
        case_start = datetime.datetime(2026, 1, 1, 0, 0, 31)
        case_end = datetime.datetime(2026, 1, 1, 0, 0, 32)
        self.assertEqual(
            len(results.validate_log_schema_window(
                str(self.run), refs, case_start, case_end, require_complete=True
            )), 2
        )
        extra_event = interop_log_schema_tests.event("diameter.peer.up", "info")
        extra_event["ts"] = "2026-01-01T00:00:31.300000Z"
        with_extra_raw = raw + (json.dumps(extra_event) + "\n").encode()
        with_extra_safe = safe + (json.dumps(results.SANITIZER.sanitize_event(extra_event, start, end)) + "\n").encode()
        self.write("opendsc.raw.jsonl", with_extra_raw)
        self.write("opendsc.events.jsonl", with_extra_safe)
        extra_marker = dict(marker, raw_sha256=hashlib.sha256(with_extra_raw).hexdigest(),
                            events_sha256=hashlib.sha256(with_extra_safe).hexdigest())
        self.write_json("opendsc.raw.meta.json", extra_marker)
        extra_refs = [dict(reference, sha256=extra_marker["events_sha256"]) for reference in refs]
        with self.assertRaisesRegex(ValueError, "unreferenced F4 event"):
            results.validate_log_schema_window(
                str(self.run), extra_refs, case_start, case_end, require_complete=True
            )
        hidden = {"ts": "2026-01-01T00:00:31.400000Z", "level": "warning",
                  "event": "diameter.peer.down",
                  "details": {"subscriber_profile": "PRIVATE-AVP-SENTINEL"}}
        hidden_raw = raw + (json.dumps(hidden) + "\n").encode()
        hidden_safe = safe + (json.dumps(results.SANITIZER.sanitize_event(hidden, start, end)) + "\n").encode()
        self.write("opendsc.raw.jsonl", hidden_raw)
        self.write("opendsc.events.jsonl", hidden_safe)
        hidden_marker = dict(marker, raw_sha256=hashlib.sha256(hidden_raw).hexdigest(),
                             events_sha256=hashlib.sha256(hidden_safe).hexdigest())
        self.write_json("opendsc.raw.meta.json", hidden_marker)
        hidden_refs = [dict(reference, sha256=hidden_marker["events_sha256"]) for reference in refs]
        with self.assertRaisesRegex(ValueError, "never-log field"):
            results.validate_log_schema_window(
                str(self.run), hidden_refs, case_start, case_end, require_complete=True
            )
        self.write("opendsc.raw.jsonl", raw)
        self.write("opendsc.events.jsonl", safe)
        self.write_json("opendsc.raw.meta.json", marker)
        with self.assertRaises(ValueError):
            results.validate_log_schema_window(str(self.run), refs, case_end, case_end)
        with self.assertRaises(ValueError):
            results.validate_log_schema_window(str(self.run), refs, case_end, case_start)
        with self.assertRaises(ValueError):
            results.validate_log_schema_window(str(self.run), [refs[0], refs[0]], case_start, case_end)
        for invalid in (
                dict(refs[0], path="other.jsonl"), dict(refs[0], line=True),
                dict(refs[0], line=0), dict(refs[0], line=3),
                dict(refs[0], sha256="0" * 64)):
            with self.subTest(reference=invalid), self.assertRaises(ValueError):
                results.validate_log_schema_window(str(self.run), [invalid], case_start, case_end)
        with self.assertRaises(ValueError):
            results.validate_log_schema_window(str(self.run), refs, case_start, end.replace(tzinfo=None))
        marker_path = self.run / "opendsc.raw.meta.json"
        marker_path.unlink()
        with self.assertRaises(OSError):
            results.validate_log_schema_window(str(self.run), refs, case_start, case_end)
        marker_path.symlink_to("opendsc.events.meta.json")
        with self.assertRaises(OSError):
            results.validate_log_schema_window(str(self.run), refs, case_start, case_end)
        marker_path.unlink()
        self.write_json("opendsc.raw.meta.json", marker)
        bad_marker = dict(marker, raw_sha256="0" * 64)
        self.write_json("opendsc.raw.meta.json", bad_marker)
        with self.assertRaises(ValueError):
            results.validate_log_schema_window(str(self.run), refs, case_start, case_end)
        self.write_json("opendsc.raw.meta.json", marker)
        for name in ("opendsc.raw.jsonl", "opendsc.events.jsonl"):
            path = self.run / name
            contents = path.read_bytes()
            path.unlink()
            path.symlink_to("opendsc.events.meta.json")
            with self.subTest(symlink=name), self.assertRaises(OSError):
                results.validate_log_schema_window(str(self.run), refs, case_start, case_end)
            path.unlink()
            self.write(name, contents)
        self.write("opendsc.raw.jsonl", raw + b" ")
        with self.assertRaises(ValueError):
            results.validate_log_schema_window(str(self.run), refs, case_start, case_end)
        altered_events = json.loads(json.dumps(raw_events))
        altered_events[0]["ts"] = "2026-01-01T00:00:31.300000Z"
        altered = "".join(json.dumps(item) + "\n" for item in altered_events).encode()
        self.write("opendsc.raw.jsonl", altered)
        self.write_json("opendsc.raw.meta.json", dict(marker, raw_sha256=hashlib.sha256(altered).hexdigest()))
        with self.assertRaises(ValueError):
            results.validate_log_schema_window(str(self.run), refs, case_start, case_end)
        raw_events[1]["msg"]["payload"] = "PRIVATE-AVP-SENTINEL"
        altered = "".join(json.dumps(item) + "\n" for item in raw_events).encode()
        self.write("opendsc.raw.jsonl", altered)
        marker["raw_sha256"] = hashlib.sha256(altered).hexdigest()
        self.write_json("opendsc.raw.meta.json", marker)
        with self.assertRaises(ValueError):
            results.validate_log_schema_window(str(self.run), refs, case_start, case_end)

    def test_snapshot_rejects_invalid_peers_and_rolls_back_failed_commit(self):
        config = json.loads((self.run / "diameter.json").read_text())
        config["peers"].pop()
        self.write_json("diameter.json", config)
        with self.assertRaises(ValueError):
            results.snapshot(str(self.run), {"case_id": "I-F3-01"})
        self.assertFalse((self.run / ".peers-I-F3-01.json").exists())
        config["peers"].append({"id": "external-hss-alt", "address": "192.0.2.31",
                                "local_address": "192.0.2.10"})
        self.write_json("diameter.json", config)
        with mock.patch.object(results.os, "replace", side_effect=OSError("test failure")):
            with self.assertRaises(OSError):
                results.snapshot(str(self.run), {"case_id": "I-F3-01"})
        self.assertFalse((self.run / ".peers-I-F3-01.json").exists())
        self.assertIsNone(json.loads((self.run / "result.json").read_text())
                          ["scenarios"][0]["configuration_ref"])

    def test_passes_with_different_private_configs_share_a_run(self):
        self.evaluate(self.evaluation)
        config = json.loads((self.run / "diameter.json").read_text())
        config["peers"][1]["address"] = "192.0.2.40"
        self.write_json("diameter.json", config)
        self.evaluate(self.unknown_evaluation())
        result = json.loads((self.run / "result.json").read_text())
        self.assertEqual([case["status"] for case in result["scenarios"]], ["passed", "passed"])
        refs = [case["configuration_ref"] for case in result["scenarios"]]
        self.assertNotEqual(refs[0]["sha256"], refs[1]["sha256"])
        first = json.loads((self.run / refs[0]["path"]).read_text())
        second = json.loads((self.run / refs[1]["path"]).read_text())
        self.assertEqual(first["peers"][1]["address"], "192.0.2.30")
        self.assertEqual(second["peers"][1]["address"], "192.0.2.40")

    def test_direct_host_policy_requires_applicable_opt_in_route_and_alternate(self):
        config = json.loads((self.run / "diameter.json").read_text())
        config["routes"] = [{"realm": "example.test", "application_id": 16777251, "action": "relay",
                             "failover": {"on_timeout": True, "result_codes": [3002]},
                             "peers": [{"peer_id": "external-hss"}, {"peer_id": "external-hss-alt"}]}]
        self.assertTrue(results.direct_host_retry_policy(config, "timeout", 3002))
        self.assertTrue(results.direct_host_retry_policy(config, "result_code", 3002))
        self.assertTrue(results.direct_host_retry_policy(config, "connection_failure", None))
        self.assertFalse(results.direct_host_retry_policy(config, "result_code", 3004))
        config["routes"][0]["failover"]["on_timeout"] = False
        self.assertFalse(results.direct_host_retry_policy(config, "timeout", 3002))
        self.assertTrue(results.direct_host_retry_policy(config, "connection_failure", None))
        config["routes"][0]["failover"]["on_timeout"] = True
        config["routes"][0]["peers"].pop()
        self.assertFalse(results.direct_host_retry_policy(config, "timeout", 3002))
        self.assertFalse(results.direct_host_retry_policy(config, "connection_failure", None))
        config["routes"][0]["realm"] = "elsewhere.example.test"
        self.assertFalse(results.direct_host_retry_policy(config, "timeout", 3002))

    def direct_host_no_retry_evidence(self, trigger):
        timeout = trigger == "timeout"
        case_id = "I-F6-04" if timeout else "I-F6-05"
        dsc, mme, hss = b"\xc0\x00\x02\x0a", b"\xc0\x00\x02\x14", b"\xc0\x00\x02\x1e"
        flows = [(mme, dsc, 2001, 3868), (dsc, hss, 3869, 2001),
                 (hss, dsc, 2001, 3869), (dsc, mme, 3868, 2001)]
        if timeout:
            flows.pop(2)

        def packet(flow, payload, sequence, flags):
            source, target, sport, dport = flow
            tcp = struct.pack("!HHII", sport, dport, sequence, 0)
            tcp += bytes([0x50, flags]) + struct.pack("!HHH", 4096, 0, 0) + payload
            ip = b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(tcp), 1, 0, 64, 6, 0)
            return b"\0" * 12 + b"\x08\x00" + ip + source + target + tcp

        packets = [packet(flow, b"", 100, 2) for flow in flows]
        flags = (0xC0, 0xC0, 0x60) if timeout else (0xC0, 0xC0, 0x60, 0x60)
        hops = (101, 201, 101) if timeout else (101, 201, 201, 101)
        for flow, flag, hop in zip(flows, flags, hops):
            header = b"\x01\x00\x00\x14" + bytes([flag]) + (316).to_bytes(3, "big")
            packets.append(packet(flow, header + struct.pack("!III", 16777251, hop, 0x1234), 101, 0x18))
        raw = bytearray(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
        for data in packets:
            raw.extend(struct.pack("<IIII", 1767225631, 0, len(data), len(data)) + data)
        capture = subprocess.run(["bash", "scripts/interop/capture.sh", "filter-ng"], cwd=ROOT,
                                 input=bytes(raw), stdout=subprocess.PIPE, check=True).stdout
        self.write("capture-02.pcapng", capture)
        results.record(str(self.run), {"case_id": case_id, "status": "blocked", "reason": "scenario_blocked"})
        ref = {"case_id": case_id, "artifact_id": "capture-02", "path": "capture-02.pcapng",
               "sha256": hashlib.sha256(capture).hexdigest(), "transport": "tcp",
               "captured_at_utc": "2026-01-01T00:00:31Z"}
        results.capture(str(self.run), ref)
        base = {"command_code": 316, "application_id": 16777251, "end_to_end_id": 0x1234,
                "hop_by_hop_id": 101}
        events = [
            {"ts": "2026-01-01T00:00:31Z", "level": "debug", "event": "diameter.routing.selected",
             "msg": dict(base, route_peer_id="external-hss"), "details": {"route_tier": "direct"}},
            {"ts": "2026-01-01T00:00:31Z", "level": "info", "event": "diameter.routing.forwarded",
             "msg": dict(base, route_peer_id="external-hss")},
        ]
        if timeout:
            events.append({"ts": "2026-01-01T00:00:31Z", "level": "warning",
                           "event": "diameter.routing.rejected", "msg": dict(base, result_code=3002)})
        existing = [json.loads(line) for line in (self.run / "opendsc.events.jsonl").read_text().splitlines()]
        for item in existing[:2]:
            item["msg"]["end_to_end_id"] = 0x5678
        log_data = "".join(json.dumps(item) + "\n" for item in existing + events).encode()
        self.write("opendsc.events.jsonl", log_data)
        state = json.loads((self.run / "result.json").read_text())
        digest = hashlib.sha256(log_data).hexdigest()
        for reference in state["scenarios"][0]["log_event_refs"]:
            reference["sha256"] = digest
        self.write_json("result.json", state)
        for line in range(4, 4 + len(events)):
            results.event(str(self.run), {"case_id": case_id, "path": "opendsc.events.jsonl",
                                          "sha256": digest, "line": line})
        config = json.loads((self.run / "diameter.json").read_text())
        config["routes"] = [{"realm": "example.test", "application_id": 16777251, "action": "relay",
                             "failover": {"on_timeout": True, "result_codes": [3002]},
                             "peers": [{"peer_id": "external-hss"}, {"peer_id": "external-hss-alt"}]}]
        self.write_json("diameter.json", config)
        self.write_json(".capture-02.meta.json", {
            "path": ref["path"], "sha256": ref["sha256"], "transport": "tcp",
            "start_utc": "2026-01-01T00:00:30Z", "end_utc": "2026-01-01T00:00:33Z", "kernel_drops": 0,
        })
        observation = {"source": "independent-mme-hss", "trigger": trigger, "result_code": 3002,
                       "target_result_code": None if timeout else 3002,
                       "answer_avps_preserved": None if timeout else True,
                       "alternate_not_delivered": True, "destination_realm_matches": True,
                       "alternate_available": True, "end_to_end_id": 0x1234}
        evaluation = {"case_id": case_id, "started_at_utc": "2026-01-01T00:00:31Z",
                      "completed_at_utc": "2026-01-01T00:00:32Z", "observation": observation}
        self.evaluate(evaluation)
        self.assertEqual(json.loads((self.run / "result.json").read_text())["scenarios"][1]["status"], "passed")
        (self.run / ".capture-02.meta.json").unlink()
        with self.assertRaises((ValueError, OSError)):
            results.finish(str(self.run), {"status": "blocked",
                           "completed_at_utc": "2026-01-01T00:01:00Z", "reason": "scenario_blocked"})

    def test_direct_host_timeout_does_not_retry(self):
        self.direct_host_no_retry_evidence("timeout")

    def test_direct_host_error_answer_does_not_retry(self):
        self.direct_host_no_retry_evidence("result_code")

    def test_duplicate_rejection_requires_sealed_capture_and_original_watchdog(self):
        dsc, mme = b"\xc0\x00\x02\x0a", b"\xc0\x00\x02\x14"
        flows = [(mme, dsc, 2002, 3868), (mme, dsc, 2001, 3868), (dsc, mme, 3868, 2001)]

        def packet(flow, payload, sequence, flags):
            source, target, sport, dport = flow
            tcp = struct.pack("!HHII", sport, dport, sequence, 0)
            tcp += bytes([0x50, flags]) + struct.pack("!HHH", 4096, 0, 0) + payload
            ip = b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(tcp), 1, 0, 64, 6, 0)
            return b"\0" * 12 + b"\x08\x00" + ip + source + target + tcp

        packets = [packet(flow, b"", 100, 2) for flow in flows]
        for flow, command, flag, hop, end in zip(flows, (257, 280, 280), (0x80, 0x80, 0),
                                                 (201, 301, 301), (202, 302, 302)):
            header = b"\x01\x00\x00\x14" + bytes([flag]) + command.to_bytes(3, "big")
            packets.append(packet(flow, header + struct.pack("!III", 0, hop, end), 101, 0x18))
        raw = bytearray(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
        for data in packets:
            raw.extend(struct.pack("<IIII", 1767225631, 0, len(data), len(data)) + data)
        capture = subprocess.run(["bash", "scripts/interop/capture.sh", "filter-ng"], cwd=ROOT,
                                 input=bytes(raw), stdout=subprocess.PIPE, check=True).stdout
        self.write("capture-02.pcapng", capture)
        results.record(str(self.run), {"case_id": "I-F1-09", "status": "blocked",
                                       "reason": "scenario_blocked"})
        ref = {"case_id": "I-F1-09", "artifact_id": "capture-02", "path": "capture-02.pcapng",
               "sha256": hashlib.sha256(capture).hexdigest(), "transport": "tcp",
               "captured_at_utc": "2026-01-01T00:00:31Z"}
        results.capture(str(self.run), ref)
        events = [
            {"ts": "2026-01-01T00:00:31Z", "level": "warning",
             "event": "diameter.peer.admission_rejected", "reason": {"category": "duplicate_connection"}},
        ]
        log_data = (self.run / "opendsc.events.jsonl").read_bytes()
        log_data += "".join(json.dumps(item) + "\n" for item in events).encode()
        self.write("opendsc.events.jsonl", log_data)
        state = json.loads((self.run / "result.json").read_text())
        digest = hashlib.sha256(log_data).hexdigest()
        for reference in state["scenarios"][0]["log_event_refs"]:
            reference["sha256"] = digest
        self.write_json("result.json", state)
        for line in (4,):
            results.event(str(self.run), {"case_id": "I-F1-09", "path": "opendsc.events.jsonl",
                                          "sha256": digest, "line": line})
        config = json.loads((self.run / "diameter.json").read_text())
        config["peers"][0]["direction"] = "inbound"
        self.write_json("diameter.json", config)
        evaluation = {"case_id": "I-F1-09", "started_at_utc": "2026-01-01T00:00:31Z",
                      "completed_at_utc": "2026-01-01T00:00:32Z",
                      "observation": {"source": "independent-mme", "original_connected_before": True,
                                      "duplicate_closed": True,
                                      "no_cea": True, "original_healthy": True,
                                      "duplicate_end_to_end_id": 202, "watchdog_end_to_end_id": 302}}
        with self.assertRaises((ValueError, OSError)):
            self.evaluate(evaluation)
        self.write_json(".capture-02.meta.json", {
            "path": ref["path"], "sha256": ref["sha256"], "transport": "tcp",
            "start_utc": "2026-01-01T00:00:30Z", "end_utc": "2026-01-01T00:00:33Z", "kernel_drops": 0,
        })
        self.evaluate(evaluation)
        self.assertEqual(json.loads((self.run / "result.json").read_text())["scenarios"][1]["status"], "passed")
        (self.run / ".capture-02.meta.json").unlink()
        with self.assertRaises((ValueError, OSError)):
            results.finish(str(self.run), {"status": "blocked",
                           "completed_at_utc": "2026-01-01T00:01:00Z", "reason": "scenario_blocked"})

    def test_inbound_capabilities_timeout_uses_verified_tcp_handshake_and_deadline(self):
        dsc, mme, hss = b"\xc0\x00\x02\x0a", b"\xc0\x00\x02\x14", b"\xc0\x00\x02\x1e"

        def packet(source, target, sport, dport, seq, flags, payload=b""):
            tcp = struct.pack("!HHII", sport, dport, seq, 0)
            tcp += bytes([0x50, flags]) + struct.pack("!HHH", 4096, 0, 0) + payload
            ip = b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(tcp), 1, 0, 64, 6, 0)
            return b"\0" * 12 + b"\x08\x00" + ip + source + target + tcp

        header = b"\x01\x00\x00\x14\x80\x00\x01\x18" + struct.pack("!III", 0, 101, 102)
        packets = [
            (31, 0, packet(mme, dsc, 2001, 3868, 100, 2)),
            (31, 1000, packet(dsc, mme, 3868, 2001, 200, 0x12)),
            (31, 2000, packet(mme, dsc, 2001, 3868, 101, 0x10)),
            (32, 0, packet(hss, dsc, 2001, 3869, 300, 2)),
            (32, 1000, packet(hss, dsc, 2001, 3869, 301, 0x18, header)),
            (36, 2000, packet(dsc, mme, 3868, 2001, 201, 0x11)),
        ]
        raw = bytearray(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
        for seconds, fraction, data in packets:
            raw.extend(struct.pack("<IIII", 1767225600 + seconds, fraction, len(data), len(data)) + data)
        capture = subprocess.run(["bash", "scripts/interop/capture.sh", "filter-ng"], cwd=ROOT,
                                 input=bytes(raw), stdout=subprocess.PIPE, check=True).stdout
        self.write("capture-02.pcapng", capture)
        results.record(str(self.run), {"case_id": "I-F1-10", "status": "blocked", "reason": "scenario_blocked"})
        ref = {"case_id": "I-F1-10", "artifact_id": "capture-02", "path": "capture-02.pcapng",
               "sha256": hashlib.sha256(capture).hexdigest(), "transport": "tcp",
               "captured_at_utc": "2026-01-01T00:00:31Z"}
        results.capture(str(self.run), ref)
        event = {"ts": "2026-01-01T00:00:36Z", "level": "warning",
                 "event": "diameter.peer.capx_timeout", "peer": {"direction": "inbound"},
                 "reason": {"deadline_ms": 5000}}
        data = (self.run / "opendsc.events.jsonl").read_bytes() + (json.dumps(event) + "\n").encode()
        self.write("opendsc.events.jsonl", data)
        result = json.loads((self.run / "result.json").read_text())
        digest = hashlib.sha256(data).hexdigest()
        for reference in result["scenarios"][0]["log_event_refs"]:
            reference["sha256"] = digest
        self.write_json("result.json", result)
        results.event(str(self.run), {"case_id": "I-F1-10", "path": "opendsc.events.jsonl",
                                      "sha256": digest, "line": 4})
        config = json.loads((self.run / "diameter.json").read_text())
        config["peers"][0]["direction"] = "inbound"
        self.write_json("diameter.json", config)
        evaluation = {"case_id": "I-F1-10", "started_at_utc": "2026-01-01T00:00:31Z",
                      "completed_at_utc": "2026-01-01T00:00:36Z",
                      "observation": {"source": "independent-mme", "transport_closed": True,
                                      "no_cer_sent": True, "peer_admitted": False,
                                      "deadline_met": True, "deadline_ms": 5000}}
        with self.assertRaises((ValueError, OSError)):
            self.evaluate(evaluation)
        self.write_json(".capture-02.meta.json", {
            "path": ref["path"], "sha256": ref["sha256"], "transport": "tcp",
            "start_utc": "2026-01-01T00:00:30Z", "end_utc": "2026-01-01T00:00:37Z", "kernel_drops": 0,
        })
        self.evaluate(evaluation)
        self.assertEqual(json.loads((self.run / "result.json").read_text())["scenarios"][1]["status"], "passed")
        (self.run / ".capture-02.meta.json").unlink()
        with self.assertRaises((ValueError, OSError)):
            results.finish(str(self.run), {"status": "blocked",
                           "completed_at_utc": "2026-01-01T00:01:00Z", "reason": "scenario_blocked"})

    def test_sctp_timeout_dispatch_uses_filtered_association_evidence(self):
        state = json.loads((self.run / "result.json").read_text())
        metadata = initialization_metadata(state)
        config = json.loads((self.run / "diameter.json").read_text())
        for inbound in (True, False):
            with self.subTest(inbound=inbound):
                suffix = "11111111" if inbound else "22222222"
                self.run = pathlib.Path(self.tmp.name) / ("F7-20260101T000000Z-" + suffix)
                self.run.mkdir(mode=0o700)
                metadata.update(run_id=self.run.name, transport="sctp")
                results.initialize(str(self.run), metadata)
                config["peers"][0]["direction"] = "inbound"
                config["peers"][1]["direction"] = "outbound"
                self.write_json("diameter.json", config)
                dsc, mme, hss = b"\xc0\x00\x02\x0a", b"\xc0\x00\x02\x14", b"\xc0\x00\x02\x1e"
                client, server = (mme, dsc) if inbound else (dsc, hss)
                client_port, server_port = (2001, 3868) if inbound else (3869, 2001)

                def packet(source, target, sport, dport, chunk):
                    sctp = struct.pack("!HHII", sport, dport, 0, 0) + chunk
                    ip = b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(sctp), 1, 0, 64, 132, 0)
                    return b"\0" * 12 + b"\x08\x00" + ip + source + target + sctp

                def control(kind):
                    return bytes([kind, 0, 0, 4])

                header = b"\x01\x00\x00\x14\x80\x00\x01\x01" + struct.pack("!III", 0, 101, 102)
                data = b"\x00\x03\x00\x24" + struct.pack("!IHHI", 1, 0, 0, 46) + header
                frames = [
                    (31, 0, packet(client, server, client_port, server_port, control(1))),
                    (31, 1000, packet(server, client, server_port, client_port, control(2))),
                    (31, 2000, packet(client, server, client_port, server_port, control(10))),
                    (31, 3000, packet(server, client, server_port, client_port, control(11))),
                    (31, 100000, packet(hss if inbound else client, dsc if inbound else server,
                                        2002 if inbound else client_port,
                                        3869 if inbound else server_port, data)),
                    (36, 100000 if not inbound else 3000,
                     packet(server if inbound else client, client if inbound else server,
                            server_port if inbound else client_port,
                            client_port if inbound else server_port, control(6))),
                ]
                raw = bytearray(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
                for seconds, fraction, frame in frames:
                    raw.extend(struct.pack("<IIII", 1767225600 + seconds, fraction, len(frame), len(frame)) + frame)
                capture = subprocess.run(["bash", "scripts/interop/capture.sh", "filter-ng"], cwd=ROOT,
                                         input=bytes(raw), stdout=subprocess.PIPE, check=True).stdout
                self.write("capture-02.pcapng", capture)
                case_id = "I-F1-10" if inbound else "I-F1-11"
                results.record(str(self.run), {"case_id": case_id, "status": "blocked",
                                               "reason": "scenario_blocked"})
                ref = {"case_id": case_id, "artifact_id": "capture-02", "path": "capture-02.pcapng",
                       "sha256": hashlib.sha256(capture).hexdigest(), "transport": "sctp",
                       "captured_at_utc": "2026-01-01T00:00:31Z"}
                results.capture(str(self.run), ref)
                events = [{"ts": "2026-01-01T00:00:36Z", "level": "warning",
                           "event": "diameter.peer.capx_timeout",
                           "peer": {"direction": "inbound" if inbound else "outbound"},
                           "reason": {"deadline_ms": 5000}}]
                if not inbound:
                    events.append({"ts": "2026-01-01T00:00:36Z", "level": "info",
                                   "event": "diameter.peer.reconnect_scheduled",
                                   "peer": {"id": "external-hss"},
                                   "connection": {"timer_kind": "tc", "timing_kind": "exact",
                                                  "delay_min_ms": 30000, "delay_max_ms": 30000}})
                log = "".join(json.dumps(item) + "\n" for item in events).encode()
                self.write("opendsc.events.jsonl", log)
                for line in range(1, len(events) + 1):
                    results.event(str(self.run), {"case_id": case_id, "path": "opendsc.events.jsonl",
                                                  "sha256": hashlib.sha256(log).hexdigest(), "line": line})
                self.write_json(".capture-02.meta.json", {
                    "path": ref["path"], "sha256": ref["sha256"], "transport": "sctp",
                    "start_utc": "2026-01-01T00:00:30Z", "end_utc": "2026-01-01T00:00:37Z",
                    "kernel_drops": 0,
                })
                observation = {"source": "independent-mme" if inbound else "independent-hss",
                               "transport_closed": True, "peer_admitted": False,
                               "deadline_met": True, "deadline_ms": 5000}
                if inbound:
                    observation["no_cer_sent"] = True
                else:
                    observation.update(no_cea_sent=True, tc_ms=30000)
                self.evaluate({"case_id": case_id, "started_at_utc": "2026-01-01T00:00:31Z",
                               "completed_at_utc": "2026-01-01T00:00:36Z", "observation": observation})
                self.assertEqual(json.loads((self.run / "result.json").read_text())
                                 ["scenarios"][0]["status"], "passed")

    def test_outbound_capabilities_timeout_checks_cer_and_retry(self):
        dsc, hss = b"\xc0\x00\x02\x0a", b"\xc0\x00\x02\x1e"

        def packet(source, target, sport, dport, seq, flags, payload=b""):
            tcp = struct.pack("!HHII", sport, dport, seq, 0)
            tcp += bytes([0x50, flags]) + struct.pack("!HHH", 4096, 0, 0) + payload
            ip = b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(tcp), 1, 0, 64, 6, 0)
            return b"\0" * 12 + b"\x08\x00" + ip + source + target + tcp

        header = b"\x01\x00\x00\x14\x80\x00\x01\x01" + struct.pack("!III", 0, 101, 102)
        packets = [
            (31, 0, packet(dsc, hss, 3869, 2001, 100, 2)),
            (31, 1000, packet(hss, dsc, 2001, 3869, 200, 0x12)),
            (31, 2000, packet(dsc, hss, 3869, 2001, 101, 0x10)),
            (31, 100000, packet(dsc, hss, 3869, 2001, 101, 0x18, header)),
            (36, 100000, packet(dsc, hss, 3869, 2001, 121, 0x11)),
        ]
        raw = bytearray(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
        for seconds, fraction, data in packets:
            raw.extend(struct.pack("<IIII", 1767225600 + seconds, fraction, len(data), len(data)) + data)
        capture = subprocess.run(["bash", "scripts/interop/capture.sh", "filter-ng"], cwd=ROOT,
                                 input=bytes(raw), stdout=subprocess.PIPE, check=True).stdout
        self.write("capture-02.pcapng", capture)
        results.record(str(self.run), {"case_id": "I-F1-11", "status": "blocked", "reason": "scenario_blocked"})
        ref = {"case_id": "I-F1-11", "artifact_id": "capture-02", "path": "capture-02.pcapng",
               "sha256": hashlib.sha256(capture).hexdigest(), "transport": "tcp",
               "captured_at_utc": "2026-01-01T00:00:31Z"}
        results.capture(str(self.run), ref)
        events = [
            {"ts": "2026-01-01T00:00:36Z", "level": "warning",
             "event": "diameter.peer.capx_timeout", "peer": {"direction": "outbound"},
             "reason": {"deadline_ms": 5000}},
            {"ts": "2026-01-01T00:00:36Z", "level": "info",
             "event": "diameter.peer.reconnect_scheduled", "peer": {"id": "external-hss"},
             "connection": {"timer_kind": "tc", "timing_kind": "exact",
                            "delay_min_ms": 30000, "delay_max_ms": 30000}},
        ]
        data = (self.run / "opendsc.events.jsonl").read_bytes()
        data += "".join(json.dumps(item) + "\n" for item in events).encode()
        self.write("opendsc.events.jsonl", data)
        result = json.loads((self.run / "result.json").read_text())
        digest = hashlib.sha256(data).hexdigest()
        for reference in result["scenarios"][0]["log_event_refs"]:
            reference["sha256"] = digest
        self.write_json("result.json", result)
        for line in (4, 5):
            results.event(str(self.run), {"case_id": "I-F1-11", "path": "opendsc.events.jsonl",
                                          "sha256": digest, "line": line})
        config = json.loads((self.run / "diameter.json").read_text())
        config["peers"][1]["direction"] = "outbound"
        self.write_json("diameter.json", config)
        evaluation = {"case_id": "I-F1-11", "started_at_utc": "2026-01-01T00:00:31Z",
                      "completed_at_utc": "2026-01-01T00:00:36Z",
                      "observation": {"source": "independent-hss", "transport_closed": True,
                                      "no_cea_sent": True, "peer_admitted": False, "deadline_met": True,
                                      "deadline_ms": 5000, "tc_ms": 30000}}
        with self.assertRaises((ValueError, OSError)):
            self.evaluate(evaluation)
        self.write_json(".capture-02.meta.json", {
            "path": ref["path"], "sha256": ref["sha256"], "transport": "tcp",
            "start_utc": "2026-01-01T00:00:30Z", "end_utc": "2026-01-01T00:00:37Z", "kernel_drops": 0,
        })
        self.evaluate(evaluation)
        self.assertEqual(json.loads((self.run / "result.json").read_text())["scenarios"][1]["status"], "passed")
        (self.run / ".capture-02.meta.json").unlink()
        with self.assertRaises((ValueError, OSError)):
            results.finish(str(self.run), {"status": "blocked",
                           "completed_at_utc": "2026-01-01T00:01:00Z", "reason": "scenario_blocked"})

    def test_watchdog_failure_requires_sealed_capture_and_state_evidence(self):
        dsc, hss = b"\xc0\x00\x02\x0a", b"\xc0\x00\x02\x1e"

        def packet(sequence, flags, payload=b"", source_port=3869):
            tcp = struct.pack("!HHII", source_port, 2001, sequence, 0)
            tcp += bytes([0x50, flags]) + struct.pack("!HHH", 4096, 0, 0) + payload
            ip = b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(tcp), 1, 0, 64, 6, 0)
            return b"\0" * 12 + b"\x08\x00" + ip + dsc + hss + tcp

        header = b"\x01\x00\x00\x14\x80\x00\x01\x18" + struct.pack("!III", 0, 101, 102)
        frames = [(30, packet(100, 2)), (31, packet(101, 0x18, header)), (43, packet(121, 0x11)),
                  (49, packet(200, 2, source_port=3870))]
        raw = bytearray(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
        for seconds, frame in frames:
            raw.extend(struct.pack("<IIII", 1767225600 + seconds, 0, len(frame), len(frame)) + frame)
        capture = subprocess.run(["bash", "scripts/interop/capture.sh", "filter-ng"], cwd=ROOT,
                                 input=bytes(raw), stdout=subprocess.PIPE, check=True).stdout
        self.write("capture-02.pcapng", capture)
        case_id = "I-F1-12"
        results.record(str(self.run), {"case_id": case_id, "status": "blocked", "reason": "scenario_blocked"})
        ref = {"case_id": case_id, "artifact_id": "capture-02", "path": "capture-02.pcapng",
               "sha256": hashlib.sha256(capture).hexdigest(), "transport": "tcp",
               "captured_at_utc": "2026-01-01T00:00:30Z"}
        results.capture(str(self.run), ref)
        events = [
            {"ts": "2026-01-01T00:00:37Z", "level": "warning",
             "event": "diameter.peer.watchdog", "peer": {"id": "external-hss"},
             "state": {"from": "okay", "to": "suspect"}},
            {"ts": "2026-01-01T00:00:43Z", "level": "warning",
             "event": "diameter.peer.watchdog", "peer": {"id": "external-hss"},
             "state": {"from": "suspect", "to": "down"}},
            {"ts": "2026-01-01T00:00:43Z", "level": "info",
             "event": "diameter.peer.reconnect_scheduled", "peer": {"id": "external-hss"},
             "connection": {"timer_kind": "tw", "timing_kind": "bounded",
                            "delay_min_ms": 4000, "delay_max_ms": 8000}},
            {"ts": "2026-01-01T00:00:43Z", "level": "warning",
             "event": "diameter.peer.down", "peer": {"id": "external-hss"}},
        ]
        data = (self.run / "opendsc.events.jsonl").read_bytes()
        data += "".join(json.dumps(item) + "\n" for item in events).encode()
        self.write("opendsc.events.jsonl", data)
        result = json.loads((self.run / "result.json").read_text())
        digest = hashlib.sha256(data).hexdigest()
        for reference in result["scenarios"][0]["log_event_refs"]:
            reference["sha256"] = digest
        self.write_json("result.json", result)
        for line in range(4, 8):
            results.event(str(self.run), {"case_id": case_id, "path": "opendsc.events.jsonl",
                                          "sha256": digest, "line": line})
        config = json.loads((self.run / "diameter.json").read_text())
        config["peers"][1]["direction"] = "outbound"
        self.write_json("diameter.json", config)
        evaluation = {"case_id": case_id, "started_at_utc": "2026-01-01T00:00:25Z",
                      "completed_at_utc": "2026-01-01T00:00:49Z",
                      "observation": {"source": "independent-mme-hss", "no_dwa_sent": True,
                                      "transport_closed": True, "mme_healthy": True,
                                      "idle_before_dwr": True, "idle_since_us": 1767225625000000,
                                      "tw_ms": 6000}}
        with self.assertRaises((ValueError, OSError)):
            self.evaluate(evaluation)
        self.write_json(".capture-02.meta.json", {
            "path": ref["path"], "sha256": ref["sha256"], "transport": "tcp",
            "start_utc": "2026-01-01T00:00:24Z", "end_utc": "2026-01-01T00:00:50Z", "kernel_drops": 0,
        })
        self.evaluate(evaluation)
        self.assertEqual(json.loads((self.run / "result.json").read_text())["scenarios"][1]["status"], "passed")
        (self.run / ".capture-02.meta.json").unlink()
        with self.assertRaises((ValueError, OSError)):
            results.finish(str(self.run), {"status": "blocked",
                           "completed_at_utc": "2026-01-01T00:01:00Z", "reason": "scenario_blocked"})

    def outbound_rejection_or_disconnect(self, mismatch):
        dsc, hss = b"\xc0\x00\x02\x0a", b"\xc0\x00\x02\x1e"

        def packet(source, target, sport, dport, sequence, flags, payload=b""):
            tcp = struct.pack("!HHII", sport, dport, sequence, 0)
            tcp += bytes([0x50, flags]) + struct.pack("!HHH", 4096, 0, 0) + payload
            ip = b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(tcp), 1, 0, 64, 6, 0)
            return b"\0" * 12 + b"\x08\x00" + ip + source + target + tcp

        command = b"\x00\x01\x01" if mismatch else b"\x00\x01\x1a"
        header = b"\x01\x00\x00\x14\x80" + command + struct.pack("!III", 0, 101, 102)
        answer = header[:4] + b"\x00" + header[5:]
        frames = [
            (30, 0, packet(dsc, hss, 3869, 2001, 100, 2)),
            (30, 1000, packet(hss, dsc, 2001, 3869, 200, 0x12)),
        ]
        if mismatch:
            frames.extend([(31, 0, packet(dsc, hss, 3869, 2001, 101, 0x18, header)),
                           (31, 100000, packet(hss, dsc, 2001, 3869, 201, 0x18, answer))])
        else:
            frames.extend([(31, 0, packet(hss, dsc, 2001, 3869, 201, 0x18, header)),
                           (31, 100000, packet(dsc, hss, 3869, 2001, 101, 0x18, answer))])
        frames.extend([(31, 200000, packet(dsc, hss, 3869, 2001, 121, 0x11)),
                       (61, 200000, packet(dsc, hss, 3870, 2001, 300, 2))])
        raw = bytearray(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
        for seconds, fraction, frame in frames:
            raw.extend(struct.pack("<IIII", 1767225600 + seconds, fraction, len(frame), len(frame)) + frame)
        capture = subprocess.run(["bash", "scripts/interop/capture.sh", "filter-ng"], cwd=ROOT,
                                 input=bytes(raw), stdout=subprocess.PIPE, check=True).stdout
        self.write("capture-02.pcapng", capture)
        case_id = "I-F1-04" if mismatch else "I-F1-16"
        results.record(str(self.run), {"case_id": case_id, "status": "blocked", "reason": "scenario_blocked"})
        ref = {"case_id": case_id, "artifact_id": "capture-02", "path": "capture-02.pcapng",
               "sha256": hashlib.sha256(capture).hexdigest(), "transport": "tcp",
               "captured_at_utc": "2026-01-01T00:00:30Z"}
        results.capture(str(self.run), ref)
        events = [
            {"ts": "2026-01-01T00:00:31Z", "level": "info",
             "event": "diameter.peer.admission_rejected" if mismatch else "diameter.peer.dpr_received",
             "peer": {"id": "external-hss"},
             "reason": {"category": "identity_mismatch"} if mismatch else {"disconnect_cause": 0}},
            {"ts": "2026-01-01T00:00:31Z", "level": "info",
             "event": "diameter.peer.reconnect_scheduled", "peer": {"id": "external-hss"},
             "connection": {"timer_kind": "tc", "timing_kind": "exact",
                            "delay_min_ms": 30000, "delay_max_ms": 30000}},
        ]
        if not mismatch:
            events.append({"ts": "2026-01-01T00:00:31Z", "level": "warning",
                           "event": "diameter.peer.down", "peer": {"id": "external-hss"}})
        data = (self.run / "opendsc.events.jsonl").read_bytes()
        data += "".join(json.dumps(item) + "\n" for item in events).encode()
        self.write("opendsc.events.jsonl", data)
        self.write_json("opendsc.events.meta.json", {
            "start_utc": "2026-01-01T00:00:00Z", "end_utc": "2026-01-01T00:02:00Z",
            "sha256": hashlib.sha256(data).hexdigest(),
        })
        result = json.loads((self.run / "result.json").read_text())
        digest = hashlib.sha256(data).hexdigest()
        for reference in result["scenarios"][0]["log_event_refs"]:
            reference["sha256"] = digest
        self.write_json("result.json", result)
        for line in range(4, 4 + len(events)):
            results.event(str(self.run), {"case_id": case_id, "path": "opendsc.events.jsonl",
                                          "sha256": digest, "line": line})
        config = json.loads((self.run / "diameter.json").read_text())
        config["peers"][1]["direction"] = "outbound"
        self.write_json("diameter.json", config)
        observation = ({"source": "independent-hss", "result_code": 2001, "peer_admitted": False,
                        "transport_closed": True, "host_matches": False, "realm_matches": True, "tc_ms": 30000}
                       if mismatch else
                       {"source": "independent-mme-hss", "disconnect_cause": 0, "result_code": 2001,
                        "transport_closed": True, "other_peer_healthy": True, "tc_ms": 30000})
        evaluation = {"case_id": case_id, "started_at_utc": "2026-01-01T00:00:31Z",
                      "completed_at_utc": "2026-01-01T00:01:01Z", "observation": observation}
        self.write_json(".capture-02.meta.json", {
            "path": ref["path"], "sha256": ref["sha256"], "transport": "tcp",
            "start_utc": "2026-01-01T00:00:30Z", "end_utc": "2026-01-01T00:01:02Z", "kernel_drops": 0,
        })
        self.evaluate(evaluation)
        self.assertEqual(json.loads((self.run / "result.json").read_text())["scenarios"][1]["status"], "passed")
        (self.run / ".capture-02.meta.json").unlink()
        with self.assertRaises((ValueError, OSError)):
            results.finish(str(self.run), {"status": "blocked",
                           "completed_at_utc": "2026-01-01T00:01:10Z", "reason": "scenario_blocked"})

    def test_disconnect_cause_outbound_requires_retry_and_matched_cause(self):
        self.outbound_rejection_or_disconnect(False)

    def test_outbound_identity_mismatch_requires_retry_and_rejection(self):
        self.outbound_rejection_or_disconnect(True)

    def outbound_connection_refusal_evidence(self, with_reverse_syn=True, rst_payload=b""):
        dsc, mme, hss = b"\xc0\x00\x02\x0a", b"\xc0\x00\x02\x14", b"\xc0\x00\x02\x1e"

        def packet(source, target, sport, dport, seq, flags, payload=b""):
            tcp = struct.pack("!HHII", sport, dport, seq, 0)
            tcp += bytes([0x50, flags]) + struct.pack("!HHH", 4096, 0, 0) + payload
            ip = b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(tcp), 1, 0, 64, 6, 0)
            return b"\0" * 12 + b"\x08\x00" + ip + source + target + tcp

        header = b"\x01\x00\x00\x14\x80\x00\x01\x18" + struct.pack("!III", 0, 101, 102)
        frames = [
            (30, 0, packet(mme, dsc, 2001, 3868, 100, 2)),
            (31, 0, packet(dsc, hss, 3869, 2001, 200, 2)),
            (31, 100000, packet(hss, dsc, 2001, 3869, 300, 0x14, rst_payload)),
            (32, 0, packet(mme, dsc, 2001, 3868, 101, 0x18, header)),
            (61, 100000, packet(dsc, hss, 3870, 2001, 400, 2)),
        ]
        raw = bytearray(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
        if not with_reverse_syn:
            frames.pop(1)
        for seconds, fraction, frame in frames:
            raw.extend(struct.pack("<IIII", 1767225600 + seconds, fraction, len(frame), len(frame)) + frame)
        filtered = subprocess.run(["bash", "scripts/interop/capture.sh", "filter-ng"], cwd=ROOT,
                                  input=bytes(raw), stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if not with_reverse_syn or rst_payload:
            self.assertNotEqual(filtered.returncode, 0)
            if rst_payload:
                self.assertNotIn(rst_payload, filtered.stdout)
            return
        self.assertEqual(filtered.returncode, 0, filtered.stderr.decode())
        capture = filtered.stdout
        tampered = bytearray(capture)
        position = capture.index(hss + dsc)
        tampered[position + 3] ^= 1
        with self.assertRaises(results.verify_capture_ng.VerificationError):
            results.verify_capture_ng.extract_transport(io.BytesIO(tampered), "tcp")
        self.write("capture-02.pcapng", capture)
        case_id = "I-F1-21"
        results.record(str(self.run), {"case_id": case_id, "status": "blocked", "reason": "scenario_blocked"})
        ref = {"case_id": case_id, "artifact_id": "capture-02", "path": "capture-02.pcapng",
               "sha256": hashlib.sha256(capture).hexdigest(), "transport": "tcp",
               "captured_at_utc": "2026-01-01T00:00:30Z"}
        results.capture(str(self.run), ref)
        events = [
            {"ts": "2026-01-01T00:00:31Z", "level": "warning",
             "event": "diameter.peer.connect_failed", "peer": {"id": "external-hss"}},
            {"ts": "2026-01-01T00:00:31Z", "level": "info",
             "event": "diameter.peer.reconnect_scheduled", "peer": {"id": "external-hss"},
             "connection": {"timer_kind": "tc", "timing_kind": "exact",
                            "delay_min_ms": 30000, "delay_max_ms": 30000}},
        ]
        data = (self.run / "opendsc.events.jsonl").read_bytes()
        data += "".join(json.dumps(item) + "\n" for item in events).encode()
        self.write("opendsc.events.jsonl", data)
        self.write_json("opendsc.events.meta.json", {
            "start_utc": "2026-01-01T00:00:00Z", "end_utc": "2026-01-01T00:02:00Z",
            "sha256": hashlib.sha256(data).hexdigest(),
        })
        result = json.loads((self.run / "result.json").read_text())
        digest = hashlib.sha256(data).hexdigest()
        for reference in result["scenarios"][0]["log_event_refs"]:
            reference["sha256"] = digest
        self.write_json("result.json", result)
        for line in (4, 5):
            results.event(str(self.run), {"case_id": case_id, "path": "opendsc.events.jsonl",
                                          "sha256": digest, "line": line})
        config = json.loads((self.run / "diameter.json").read_text())
        config["peers"][1]["direction"] = "outbound"
        self.write_json("diameter.json", config)
        evaluation = {"case_id": case_id, "started_at_utc": "2026-01-01T00:00:31Z",
                      "completed_at_utc": "2026-01-01T00:01:01Z",
                      "observation": {"source": "independent-hss", "transport_refused": True,
                                      "peer_admitted": False, "tc_ms": 30000}}
        self.write_json(".capture-02.meta.json", {
            "path": ref["path"], "sha256": ref["sha256"], "transport": "tcp",
            "start_utc": "2026-01-01T00:00:30Z", "end_utc": "2026-01-01T00:01:02Z", "kernel_drops": 0,
        })
        self.evaluate(evaluation)
        self.assertEqual(json.loads((self.run / "result.json").read_text())["scenarios"][1]["status"], "passed")

    def test_outbound_connection_refusal_requires_retry_and_complete_evidence(self):
        self.outbound_connection_refusal_evidence()

    def test_unanchored_or_payload_bearing_refusal_fails_privacy_filter(self):
        self.outbound_connection_refusal_evidence(with_reverse_syn=False)
        self.outbound_connection_refusal_evidence(rst_payload=b"PRIVATE-RST-PAYLOAD")

    def test_shutdown_manifest_requires_both_dprs_and_unanswered_peer_deadline(self):
        dsc, mme, hss = b"\xc0\x00\x02\x0a", b"\xc0\x00\x02\x14", b"\xc0\x00\x02\x1e"

        def packet(source, target, sport, dport, sequence, flags, payload=b""):
            tcp = struct.pack("!HHII", sport, dport, sequence, 0)
            tcp += bytes([0x50, flags]) + struct.pack("!HHH", 4096, 0, 0) + payload
            ip = b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(tcp), 1, 0, 64, 6, 0)
            return b"\0" * 12 + b"\x08\x00" + ip + source + target + tcp

        def header(hop, end, flags=0x80):
            return (b"\x01\x00\x00\x14" + bytes([flags]) + b"\x00\x01\x1a" +
                    struct.pack("!III", 0, hop, end))

        frames = [
            (29, 0, packet(mme, dsc, 2001, 3868, 100, 2)),
            (29, 1000, packet(dsc, mme, 3868, 2001, 200, 0x12)),
            (29, 2000, packet(dsc, hss, 3869, 2001, 300, 2)),
            (29, 3000, packet(hss, dsc, 2001, 3869, 400, 0x12)),
            (31, 0, packet(dsc, mme, 3868, 2001, 201, 0x18, header(101, 1))),
            (31, 100000, packet(dsc, hss, 3869, 2001, 301, 0x18, header(102, 2))),
            (31, 200000, packet(hss, dsc, 2001, 3869, 401, 0x18, header(102, 2, 0))),
            (31, 300000, packet(dsc, hss, 3869, 2001, 321, 0x11)),
            (33, 0, packet(dsc, mme, 3868, 2001, 221, 0x11)),
        ]
        raw = bytearray(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
        for seconds, fraction, frame in frames:
            raw.extend(struct.pack("<IIII", 1767225600 + seconds, fraction, len(frame), len(frame)) + frame)
        capture = subprocess.run(["bash", "scripts/interop/capture.sh", "filter-ng"], cwd=ROOT,
                                 input=bytes(raw), stdout=subprocess.PIPE, check=True).stdout
        self.write("capture-02.pcapng", capture)
        case_id = "I-F1-19"
        results.record(str(self.run), {"case_id": case_id, "status": "blocked", "reason": "scenario_blocked"})
        ref = {"case_id": case_id, "artifact_id": "capture-02", "path": "capture-02.pcapng",
               "sha256": hashlib.sha256(capture).hexdigest(), "transport": "tcp",
               "captured_at_utc": "2026-01-01T00:00:29Z"}
        results.capture(str(self.run), ref)
        events = [
            {"ts": "2026-01-01T00:00:30.900000Z", "level": "info", "event": "node.shutdown_started"},
            {"ts": "2026-01-01T00:00:31Z", "level": "info", "event": "diameter.peer.dpr_sent",
             "peer": {"id": "external-mme"}, "reason": {"disconnect_cause": 2}},
            {"ts": "2026-01-01T00:00:31.100000Z", "level": "info", "event": "diameter.peer.dpr_sent",
             "peer": {"id": "external-hss"}, "reason": {"disconnect_cause": 2}},
            {"ts": "2026-01-01T00:00:31.300000Z", "level": "warning",
             "event": "diameter.peer.down", "peer": {"id": "external-hss"}},
            {"ts": "2026-01-01T00:00:33Z", "level": "warning", "event": "diameter.peer.dpa_timeout",
             "peer": {"id": "external-mme"}, "reason": {"deadline_ms": 2000}},
            {"ts": "2026-01-01T00:00:33Z", "level": "warning",
             "event": "diameter.peer.down", "peer": {"id": "external-mme"}},
        ]
        data = (self.run / "opendsc.events.jsonl").read_bytes()
        data += "".join(json.dumps(item) + "\n" for item in events).encode()
        self.write("opendsc.events.jsonl", data)
        result = json.loads((self.run / "result.json").read_text())
        digest = hashlib.sha256(data).hexdigest()
        for reference in result["scenarios"][0]["log_event_refs"]:
            reference["sha256"] = digest
        self.write_json("result.json", result)
        for line in range(4, 10):
            results.event(str(self.run), {"case_id": case_id, "path": "opendsc.events.jsonl",
                                          "sha256": digest, "line": line})
        config = json.loads((self.run / "diameter.json").read_text())
        config["peers"][0]["direction"] = "inbound"
        config["peers"][1]["direction"] = "outbound"
        self.write_json("diameter.json", config)
        evaluation = {"case_id": case_id, "started_at_utc": "2026-01-01T00:00:30Z",
                      "completed_at_utc": "2026-01-01T00:00:33Z",
                      "observation": {"source": "independent-mme-hss", "mme_disconnect_cause": 2,
                                      "hss_disconnect_cause": 2, "hss_result_code": 2001,
                                      "mme_no_dpa": True, "mme_closed": True, "hss_closed": True,
                                      "shutdown_completed": True, "only_two_connected": True,
                                      "dpa_timeout_ms": 2000}}
        self.write_json(".capture-02.meta.json", {
            "path": ref["path"], "sha256": ref["sha256"], "transport": "tcp",
            "start_utc": "2026-01-01T00:00:29Z", "end_utc": "2026-01-01T00:00:34Z", "kernel_drops": 0,
        })
        self.evaluate(evaluation)
        self.assertEqual(json.loads((self.run / "result.json").read_text())["scenarios"][1]["status"], "passed")
        (self.run / ".capture-02.meta.json").unlink()
        with self.assertRaises((ValueError, OSError)):
            results.finish(str(self.run), {"status": "blocked",
                           "completed_at_utc": "2026-01-01T00:01:00Z", "reason": "scenario_blocked"})

    def test_valid_f3_record_passes_but_run_acceptance_remains_gated(self):
        self.evaluate(self.evaluation)
        data = json.loads((self.run / "result.json").read_text())
        self.assertEqual(data["scenarios"][0]["status"], "passed")
        with self.assertRaises(ValueError):
            results.finish(str(self.run), {"status": "passed",
                           "completed_at_utc": "2026-01-01T00:01:00Z", "reason": None})

    def test_missing_avp_observation_never_passes(self):
        self.evaluation["observation"]["request_avps_preserved"] = False
        with self.assertRaises(ValueError):
            self.evaluate(self.evaluation)
        data = json.loads((self.run / "result.json").read_text())
        self.assertEqual(data["scenarios"][0]["status"], "blocked")

    def test_partial_log_cannot_prove_relay_success(self):
        (self.run / "opendsc.events.meta.json").unlink()
        with self.assertRaises((ValueError, OSError)):
            self.evaluate(self.evaluation)

    def test_log_window_must_cover_the_whole_last_second(self):
        events = (self.run / "opendsc.events.jsonl").read_bytes()
        self.write_json("opendsc.events.meta.json", {
            "start_utc": "2026-01-01T00:00:00Z", "end_utc": "2026-01-01T00:00:32Z",
            "sha256": hashlib.sha256(events).hexdigest(),
        })
        with self.assertRaises(ValueError):
            self.evaluate(self.evaluation)

    def test_f4_case_binds_complete_capture_to_all_schemas_and_sanitized_events(self):
        fixture = interop_oracle_tests.StructuredLoggingOracleTests()
        fixture.setUp()
        config = json.loads((self.run / "diameter.json").read_text())
        for peer in config["peers"]:
            peer["direction"] = "inbound" if peer["id"] == "external-mme" else "outbound"
        self.write_json("diameter.json", config)
        case_id = "I-F4-01"
        results.record(str(self.run), {"case_id": case_id, "status": "blocked",
                                      "reason": "scenario_blocked"})
        results.snapshot(str(self.run), {"case_id": case_id})

        def packet(source, target, sport, dport, sequence, flags, payload=b""):
            tcp = struct.pack("!HHII", sport, dport, sequence, 0)
            tcp += bytes([0x50, flags]) + struct.pack("!HHH", 4096, 0, 0) + payload
            ip = b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(tcp), 1, 0, 64, 6, 0)
            return b"\0" * 12 + b"\x08\x00" + ip + source + target + tcp

        streams = {}
        frames = []
        for item in fixture.headers:
            key = (item["src"], item["dst"], item["src_port"], item["dst_port"])
            if key not in streams:
                streams[key] = 100
                frames.append((item["timestamp"], packet(*key, 100, 2)))
                streams[key] = 101
            sequence = streams[key]
            frames.append((item["timestamp"], packet(*key, sequence, 0x18, item["header"])))
            streams[key] = sequence + len(item["header"])
        pcap = bytearray(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
        for timestamp, frame in frames:
            pcap.extend(struct.pack("<IIII", timestamp, 0, len(frame), len(frame)))
            pcap.extend(frame)
        filtered = subprocess.run(["bash", "scripts/interop/capture.sh", "filter-ng"], cwd=ROOT,
                                  input=bytes(pcap), stdout=subprocess.PIPE, check=True).stdout
        self.write("capture-03.pcapng", filtered)
        capture = {
            "case_id": case_id, "artifact_id": "capture-03", "path": "capture-03.pcapng",
            "sha256": hashlib.sha256(filtered).hexdigest(), "transport": "tcp",
            "captured_at_utc": "2026-01-01T00:00:31Z",
        }
        results.capture(str(self.run), capture)
        self.write_json(".capture-03.meta.json", {
            "path": capture["path"], "sha256": capture["sha256"], "transport": "tcp",
            "start_utc": "2026-01-01T00:00:30Z", "end_utc": "2026-01-01T00:00:34Z",
            "kernel_drops": 0,
        })
        start = datetime.datetime(2026, 1, 1, tzinfo=datetime.timezone.utc)
        end = start + datetime.timedelta(minutes=1)
        raw = "".join(json.dumps(item, sort_keys=True, separators=(",", ":")) + "\n"
                      for item in fixture.raw_events).encode()
        safe = "".join(json.dumps(results.SANITIZER.sanitize_event(item, start, end),
                                  sort_keys=True, separators=(",", ":")) + "\n"
                       for item in fixture.raw_events).encode()
        self.write("opendsc.raw.jsonl", raw)
        self.write("opendsc.events.jsonl", safe)
        state = json.loads((self.run / "result.json").read_text())
        for case in state["scenarios"]:
            for reference in case["log_event_refs"]:
                reference["sha256"] = hashlib.sha256(safe).hexdigest()
        self.write_json("result.json", state)
        self.write_json("opendsc.raw.meta.json", {
            "start_utc": "2026-01-01T00:00:00Z", "end_utc": "2026-01-01T00:01:00Z",
            "raw_sha256": hashlib.sha256(raw).hexdigest(),
            "events_sha256": hashlib.sha256(safe).hexdigest(),
        })
        for line in range(1, 8):
            results.event(str(self.run), {
                "case_id": case_id, "path": "opendsc.events.jsonl",
                "sha256": hashlib.sha256(safe).hexdigest(), "line": line,
            })
        _, _, extracted_headers, _ = results.validate_capture(
            str(self.run), case_id, {key: value for key, value in capture.items() if key != "case_id"},
            datetime.datetime(2026, 1, 1), "tcp", None, True, True
        )
        self.assertTrue(results.oracles.base_exchange(
            extracted_headers, fixture.endpoints, "mme", 257, "mme"), repr(fixture.events))
        self.assertTrue(results.oracles.base_exchange(
            extracted_headers, fixture.endpoints, "hss", 257, "dsc"), repr(fixture.events))
        self.assertEqual(results.oracles.capabilities(
            extracted_headers, fixture.events, fixture.observation["capabilities"], fixture.endpoints,
            {"mme": "mme", "hss": "dsc"}), "passed", repr(extracted_headers))
        self.assertEqual(results.oracles.s6a_relay(
            extracted_headers, fixture.events, fixture.observation["ulr"], fixture.endpoints,
            "hss", 316), "passed")
        self.assertEqual(results.oracles.s6a_relay(
            extracted_headers, fixture.events, fixture.observation["air"], fixture.endpoints,
            "hss", 318), "passed")
        self.assertEqual(results.oracles.unknown_peer(
            extracted_headers, [fixture.events[-1]], fixture.observation["unknown_peer"],
            fixture.endpoints), "passed")
        self.assertEqual(
            results.oracles.structured_logging(
                extracted_headers, fixture.events, fixture.raw_events, fixture.observation,
                fixture.endpoints, {"mme": "mme", "hss": "dsc"},
            ), "passed"
        )
        results.evaluate(str(self.run), {
            "case_id": case_id, "started_at_utc": "2026-01-01T00:00:31Z",
            "completed_at_utc": "2026-01-01T00:00:32Z",
            "observation": fixture.observation,
        })
        state = json.loads((self.run / "result.json").read_text())
        f4 = next(item for item in state["scenarios"] if item["case_id"] == case_id)
        self.assertEqual(f4["status"], "passed")

    def test_capture_window_requires_sealed_complete_matching_interval(self):
        capture = {key: value for key, value in self.capture_ref.items() if key != "case_id"}
        start = datetime.datetime(2026, 1, 1, 0, 0, 31)
        end = datetime.datetime(2026, 1, 1, 0, 0, 32)
        marker = {"path": capture["path"], "sha256": capture["sha256"], "transport": "tcp",
                  "start_utc": "2026-01-01T00:00:30Z", "end_utc": "2026-01-01T00:00:33Z",
                  "kernel_drops": 0}
        with self.assertRaises((ValueError, OSError)):
            results.validate_capture_window(str(self.run), capture, start, end)
        self.write_json(".capture-01.meta.json", marker)
        results.validate_capture_window(str(self.run), capture, start, end)
        for key, value in (("end_utc", "2026-01-01T00:00:32Z"), ("sha256", "0" * 64),
                           ("kernel_drops", 1)):
            altered = dict(marker, **{key: value})
            self.write_json(".capture-01.meta.json", altered)
            with self.assertRaises(ValueError):
                results.validate_capture_window(str(self.run), capture, start, end)
        path = self.run / ".capture-01.meta.json"
        path.unlink()
        self.write_json(".other-meta.json", marker)
        path.symlink_to(".other-meta.json")
        with self.assertRaises((ValueError, OSError)):
            results.validate_capture_window(str(self.run), capture, start, end)

    def test_unavailable_pool_requires_capture_window_before_pass(self):
        dsc, mme = b"\xc0\x00\x02\x0a", b"\xc0\x00\x02\x14"
        flows = [(mme, dsc, 2001, 3868), (dsc, mme, 3868, 2001)]

        def packet(flow, payload, sequence, flags):
            source, target, sport, dport = flow
            tcp = struct.pack("!HHII", sport, dport, sequence, 0)
            tcp += bytes([0x50, flags]) + struct.pack("!HHH", 4096, 0, 0) + payload
            ip = b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(tcp), 1, 0, 64, 6, 0)
            return b"\0" * 12 + b"\x08\x00" + ip + source + target + tcp

        packets = [packet(flow, b"", 100, 2) for flow in flows]
        for flow, flags in zip(flows, (0xC0, 0x60)):
            header = b"\x01\x00\x00\x14" + bytes([flags]) + (316).to_bytes(3, "big")
            packets.append(packet(flow, header + struct.pack("!III", 16777251, 101, 0x1234), 101, 0x18))
        raw = bytearray(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
        for index, data in enumerate(packets):
            raw.extend(struct.pack("<IIII", 1767225632 if index == 3 else 1767225631,
                                   500000 if index == 3 else 0,
                                   len(data), len(data)) + data)
        capture = subprocess.run(["bash", "scripts/interop/capture.sh", "filter-ng"], cwd=ROOT,
                                 input=bytes(raw), stdout=subprocess.PIPE, check=True).stdout
        self.write("capture-02.pcapng", capture)
        results.record(str(self.run), {"case_id": "I-F6-02", "status": "blocked",
                                       "reason": "scenario_blocked"})
        ref = {"case_id": "I-F6-02", "artifact_id": "capture-02", "path": "capture-02.pcapng",
               "sha256": hashlib.sha256(capture).hexdigest(), "transport": "tcp",
               "captured_at_utc": "2026-01-01T00:00:31Z"}
        results.capture(str(self.run), ref)
        events = (self.run / "opendsc.events.jsonl").read_bytes()
        rejection = {"ts": "2026-01-01T00:00:31Z", "level": "warning",
                     "event": "diameter.routing.rejected", "msg": {
                         "command_code": 316, "application_id": 16777251, "end_to_end_id": 0x1234,
                         "hop_by_hop_id": 101, "result_code": 3002}}
        events += (json.dumps(rejection) + "\n").encode()
        self.write("opendsc.events.jsonl", events)
        result = json.loads((self.run / "result.json").read_text())
        digest = hashlib.sha256(events).hexdigest()
        for reference in result["scenarios"][0]["log_event_refs"]:
            reference["sha256"] = digest
        self.write_json("result.json", result)
        results.event(str(self.run), {"case_id": "I-F6-02", "path": "opendsc.events.jsonl",
                                      "sha256": digest, "line": 4})
        evaluation = {"case_id": "I-F6-02", "started_at_utc": "2026-01-01T00:00:31Z",
                      "completed_at_utc": "2026-01-01T00:00:32Z",
                      "observation": {"source": "independent-mme-hss", "result_code": 3002,
                                      "targets_not_delivered": True, "end_to_end_id": 0x1234}}
        with self.assertRaises((ValueError, OSError)):
            self.evaluate(evaluation)
        self.write_json(".capture-02.meta.json", {
            "path": ref["path"], "sha256": ref["sha256"], "transport": "tcp",
            "start_utc": "2026-01-01T00:00:30Z", "end_utc": "2026-01-01T00:00:33Z",
            "kernel_drops": 0,
        })
        self.evaluate(evaluation)
        self.assertEqual(json.loads((self.run / "result.json").read_text())["scenarios"][1]["status"], "passed")
        (self.run / ".capture-02.meta.json").unlink()
        with self.assertRaises((ValueError, OSError)):
            results.finish(str(self.run), {"status": "blocked",
                           "completed_at_utc": "2026-01-01T00:01:00Z", "reason": "scenario_blocked"})

    def test_outside_scenario_window_never_passes(self):
        self.evaluation["started_at_utc"] = "2026-01-01T00:00:32Z"
        with self.assertRaises(ValueError):
            self.evaluate(self.evaluation)

    def test_pass_is_revalidated_before_terminal_transition(self):
        self.evaluate(self.evaluation)
        snapshot = self.run / ".peers-I-F3-01.json"
        self.write(snapshot.name, snapshot.read_bytes() + b" ")
        with self.assertRaises(ValueError):
            results.finish(str(self.run), {"status": "blocked",
                           "completed_at_utc": "2026-01-01T00:01:00Z",
                           "reason": "scenario_blocked"})

    def test_one_run_capture_can_support_multiple_cases(self):
        results.record(str(self.run), {"case_id": "I-F3-02", "status": "blocked",
                                       "reason": "scenario_blocked"})
        reference = dict(self.capture_ref, case_id="I-F3-02")
        results.capture(str(self.run), reference)

    def unknown_evaluation(self):
        unknown, dsc = b"\xc0\x00\x02\x63", b"\xc0\x00\x02\x0a"
        request = b"\x01\x00\x00\x14\x80\x00\x01\x01" + struct.pack("!III", 0, 123, 456)
        answer = b"\x01\x00\x00\x14\x20\x00\x01\x01" + struct.pack("!III", 0, 123, 456)

        def packet(source, target, sport, dport, payload, sequence, flags):
            tcp = struct.pack("!HHII", sport, dport, sequence, 0)
            tcp += bytes([0x50, flags]) + struct.pack("!HHH", 4096, 0, 0) + payload
            ip = b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(tcp), 1, 0, 64, 6, 0)
            return b"\0" * 12 + b"\x08\x00" + ip + source + target + tcp

        packets = [
            packet(unknown, dsc, 2001, 3868, b"", 100, 2),
            packet(dsc, unknown, 3868, 2001, b"", 200, 2),
            packet(unknown, dsc, 2001, 3868, request, 101, 0x18),
            packet(dsc, unknown, 3868, 2001, answer, 201, 0x18),
        ]
        raw = bytearray(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
        for data in packets:
            raw.extend(struct.pack("<IIII", 1767225631, 0, len(data), len(data)) + data)
        capture = subprocess.run(["bash", "scripts/interop/capture.sh", "filter-ng"], cwd=ROOT,
                                 input=bytes(raw), stdout=subprocess.PIPE, check=True).stdout
        self.write("capture-02.pcapng", capture)
        results.record(str(self.run), {"case_id": "I-F1-05", "status": "blocked",
                                       "reason": "scenario_blocked"})
        results.capture(str(self.run), {
            "case_id": "I-F1-05", "artifact_id": "capture-02", "path": "capture-02.pcapng",
            "sha256": hashlib.sha256(capture).hexdigest(), "transport": "tcp",
            "captured_at_utc": "2026-01-01T00:00:31Z",
        })
        data = (self.run / "opendsc.events.jsonl").read_bytes()
        results.event(str(self.run), {
            "case_id": "I-F1-05", "path": "opendsc.events.jsonl",
            "sha256": hashlib.sha256(data).hexdigest(), "line": 3,
        })
        return {
            "case_id": "I-F1-05", "started_at_utc": "2026-01-01T00:00:31Z",
            "completed_at_utc": "2026-01-01T00:00:32Z",
            "observation": {"source": "independent-unknown", "result_code": 3010,
                            "transport_closed": True, "peer_admitted": False, "end_to_end_id": 456},
        }

    def test_unknown_peer_requires_wire_and_complete_event_window(self):
        self.evaluate(self.unknown_evaluation())
        data = json.loads((self.run / "result.json").read_text())
        self.assertEqual(data["scenarios"][1]["status"], "passed")

    def test_unreferenced_peer_up_in_window_prevents_unknown_peer_pass(self):
        path = self.run / "opendsc.events.jsonl"
        data = path.read_bytes() + (json.dumps({
            "ts": "2026-01-01T00:00:31Z", "level": "info", "event": "diameter.peer.up"
        }) + "\n").encode()
        self.write("opendsc.events.jsonl", data)
        result = json.loads((self.run / "result.json").read_text())
        for reference in result["scenarios"][0]["log_event_refs"]:
            reference["sha256"] = hashlib.sha256(data).hexdigest()
        self.write_json("result.json", result)
        with self.assertRaises(ValueError):
            self.evaluate(self.unknown_evaluation())

    def test_partial_log_cannot_prove_no_peer_admission(self):
        evaluation = self.unknown_evaluation()
        (self.run / "opendsc.events.meta.json").unlink()
        with self.assertRaises((ValueError, OSError)):
            self.evaluate(evaluation)

    def admission_rejection_evidence(self, case_id, reason, direction, host_matches, realm_matches):
        mme, dsc = b"\xc0\x00\x02\x14", b"\xc0\x00\x02\x0a"
        request = b"\x01\x00\x00\x14\x80\x00\x01\x01" + struct.pack("!III", 0, 123, 456)
        answer = b"\x01\x00\x00\x14\x20\x00\x01\x01" + struct.pack("!III", 0, 123, 456)

        def packet(source, target, sport, dport, payload, sequence, flags):
            tcp = struct.pack("!HHII", sport, dport, sequence, 0)
            tcp += bytes([0x50, flags]) + struct.pack("!HHH", 4096, 0, 0) + payload
            ip = b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(tcp), 1, 0, 64, 6, 0)
            return b"\0" * 12 + b"\x08\x00" + ip + source + target + tcp

        packets = [
            packet(mme, dsc, 2001, 3868, b"", 100, 2),
            packet(dsc, mme, 3868, 2001, b"", 200, 2),
            packet(mme, dsc, 2001, 3868, request, 101, 0x18),
            packet(dsc, mme, 3868, 2001, answer, 201, 0x18),
        ]
        raw = bytearray(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
        for data in packets:
            raw.extend(struct.pack("<IIII", 1767225631, 0, len(data), len(data)) + data)
        capture = subprocess.run(["bash", "scripts/interop/capture.sh", "filter-ng"], cwd=ROOT,
                                 input=bytes(raw), stdout=subprocess.PIPE, check=True).stdout
        self.write("capture-02.pcapng", capture)
        results.record(str(self.run), {"case_id": case_id, "status": "blocked",
                                       "reason": "scenario_blocked"})
        results.capture(str(self.run), {
            "case_id": case_id, "artifact_id": "capture-02", "path": "capture-02.pcapng",
            "sha256": hashlib.sha256(capture).hexdigest(), "transport": "tcp",
            "captured_at_utc": "2026-01-01T00:00:31Z",
        })
        event = {"ts": "2026-01-01T00:00:31Z", "level": "warning",
                 "event": "diameter.peer.admission_rejected", "reason": {"category": reason}}
        data = (self.run / "opendsc.events.jsonl").read_bytes() + (json.dumps(event) + "\n").encode()
        self.write("opendsc.events.jsonl", data)
        result = json.loads((self.run / "result.json").read_text())
        digest = hashlib.sha256(data).hexdigest()
        for reference in result["scenarios"][0]["log_event_refs"]:
            reference["sha256"] = digest
        self.write_json("result.json", result)
        results.event(str(self.run), {"case_id": case_id, "path": "opendsc.events.jsonl",
                                      "sha256": digest, "line": 4})
        evaluation = {"case_id": case_id, "started_at_utc": "2026-01-01T00:00:31Z",
                      "completed_at_utc": "2026-01-01T00:00:32Z",
                      "observation": {"source": "independent-mme", "result_code": 3010,
                                      "transport_closed": True, "peer_admitted": False,
                                      "end_to_end_id": 456, "host_matches": host_matches,
                                      "realm_matches": realm_matches, "configured_direction": direction}}
        with self.assertRaises(ValueError):
            results.evaluate(str(self.run), evaluation)
        peers = json.loads((self.run / "diameter.json").read_text())
        peers["peers"][0]["direction"] = direction
        self.write_json("diameter.json", peers)
        self.evaluate(evaluation)
        self.assertEqual(json.loads((self.run / "result.json").read_text())["scenarios"][1]["status"], "passed")
        peers["peers"][0]["direction"] = "outbound" if direction == "inbound" else "inbound"
        self.write_json("diameter.json", peers)
        results.record(str(self.run), {"case_id": "I-F1-09", "status": "blocked",
                                       "reason": "scenario_blocked"})
        snapshot = self.run / (".peers-" + case_id + ".json")
        self.write(snapshot.name, snapshot.read_bytes() + b" ")
        with self.assertRaises(ValueError):
            results.finish(str(self.run), {"status": "blocked",
                           "completed_at_utc": "2026-01-01T00:01:00Z", "reason": "scenario_blocked"})

    def test_identity_host_mismatch_requires_rejection(self):
        self.admission_rejection_evidence("I-F1-06", "identity_mismatch", "inbound", False, True)

    def test_identity_realm_mismatch_requires_rejection(self):
        self.admission_rejection_evidence("I-F1-07", "identity_mismatch", "inbound", True, False)

    def test_wrong_direction_requires_rejection(self):
        self.admission_rejection_evidence("I-F1-08", "wrong_direction", "outbound", True, True)

    def connection_failover_evidence(self, direct):
        dsc, mme = b"\xc0\x00\x02\x0a", b"\xc0\x00\x02\x14"
        hss, alternate = b"\xc0\x00\x02\x1e", b"\xc0\x00\x02\x1f"
        flows = [(mme, dsc, 2001, 3868), (dsc, hss, 3869, 2001),
                 (dsc, alternate, 3870, 2001), (alternate, dsc, 2001, 3870),
                 (dsc, mme, 3868, 2001)]

        def packet(flow, payload, sequence, flags):
            source, target, sport, dport = flow
            tcp = struct.pack("!HHII", sport, dport, sequence, 0)
            tcp += bytes([0x50, flags]) + struct.pack("!HHH", 4096, 0, 0) + payload
            ip = b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(tcp), 1, 0, 64, 6, 0)
            return b"\0" * 12 + b"\x08\x00" + ip + source + target + tcp

        packets = [packet(flow, b"", 100, 2) for flow in flows]
        for flow, flags, hop in zip(flows, (0xC0, 0xC0, 0xD0, 0x40, 0x40),
                                    (101, 201, 202, 202, 101)):
            header = b"\x01\x00\x00\x14" + bytes([flags]) + (316).to_bytes(3, "big")
            packets.append(packet(flow, header + struct.pack("!III", 16777251, hop, 0x1234), 101, 0x18))
        raw = bytearray(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
        for data in packets:
            raw.extend(struct.pack("<IIII", 1767225631, 0, len(data), len(data)) + data)
        capture = subprocess.run(["bash", "scripts/interop/capture.sh", "filter-ng"], cwd=ROOT,
                                 input=bytes(raw), stdout=subprocess.PIPE, check=True).stdout
        self.write("capture-02.pcapng", capture)
        case_id = "I-F6-06" if direct else "I-F6-03"
        results.record(str(self.run), {"case_id": case_id, "status": "blocked",
                                       "reason": "scenario_blocked"})
        results.capture(str(self.run), {
            "case_id": case_id, "artifact_id": "capture-02", "path": "capture-02.pcapng",
            "sha256": hashlib.sha256(capture).hexdigest(), "transport": "tcp",
            "captured_at_utc": "2026-01-01T00:00:31Z",
        })
        path = self.run / "opendsc.events.jsonl"
        events = []
        for name, peer in (
                ("selected", "external-hss"), ("forwarded", "external-hss"),
                ("selected", "external-hss-alt"), ("failover", "external-hss-alt"),
                ("forwarded", "external-hss-alt")):
            event = {"ts": "2026-01-01T00:00:31Z", "level": "debug",
                     "event": "diameter.routing." + name,
                     "msg": {"command_code": 316, "application_id": 16777251, "end_to_end_id": 0x1234,
                             "hop_by_hop_id": 101, "route_peer_id": peer}}
            if name == "failover":
                event["reason"] = {"category": "connection_failure"}
            if direct and not events:
                event["details"] = {"route_tier": "direct"}
            events.append(event)
        data = path.read_bytes() + "".join(json.dumps(item) + "\n" for item in events).encode()
        self.write("opendsc.events.jsonl", data)
        result = json.loads((self.run / "result.json").read_text())
        digest = hashlib.sha256(data).hexdigest()
        for reference in result["scenarios"][0]["log_event_refs"]:
            reference["sha256"] = digest
        self.write_json("result.json", result)
        for line in range(4, 9):
            results.event(str(self.run), {
                "case_id": case_id, "path": "opendsc.events.jsonl", "sha256": digest, "line": line,
            })
        evaluation = dict(self.evaluation, case_id=case_id)
        if direct:
            config = json.loads((self.run / "diameter.json").read_text())
            config["routes"] = [{"realm": "example.test", "application_id": 16777251, "action": "relay",
                                 "failover": {"on_timeout": False, "result_codes": []},
                                 "peers": [{"peer_id": "external-hss"}, {"peer_id": "external-hss-alt"}]}]
            self.write_json("diameter.json", config)
            evaluation["observation"] = {"relay": self.evaluation["observation"],
                                         "destination_host_is_primary": True,
                                         "destination_realm_matches": True}
        self.evaluate(evaluation)
        data = json.loads((self.run / "result.json").read_text())
        self.assertEqual(data["scenarios"][1]["status"], "passed")

    def test_connection_failover_requires_retry_wire_and_trigger(self):
        self.connection_failover_evidence(False)

    def test_direct_host_connection_failure_uses_matching_route_pool(self):
        self.connection_failover_evidence(True)

    def lifecycle_evaluation(self, case_id, command, events, observation):
        dsc, mme, hss = b"\xc0\x00\x02\x0a", b"\xc0\x00\x02\x14", b"\xc0\x00\x02\x1e"
        flows = [(mme, dsc, 2001, 3868), (dsc, mme, 3868, 2001),
                 (hss, dsc, 2001, 3869), (dsc, hss, 3869, 2001)]
        if command == 282:
            flows = flows[:2]
        if case_id == "I-F5-01":
            flows = flows[2:]
        if case_id == "I-F1-22":
            flows = [flows[3], flows[2]]

        def packet(flow, payload, sequence, flags):
            source, target, sport, dport = flow
            tcp = struct.pack("!HHII", sport, dport, sequence, 0)
            tcp += bytes([0x50, flags]) + struct.pack("!HHH", 4096, 0, 0) + payload
            ip = b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(tcp), 1, 0, 64, 6, 0)
            return b"\0" * 12 + b"\x08\x00" + ip + source + target + tcp

        packets = [packet(flow, b"", 100, 2) for flow in flows]
        for flow, flags, hop in zip(flows, (0x80, 0, 0x80, 0), (101, 101, 102, 102)):
            header = b"\x01\x00\x00\x14" + bytes([flags]) + command.to_bytes(3, "big")
            packets.append(packet(flow, header + struct.pack("!III", 0, hop, hop + 100), 101, 0x18))
        raw = bytearray(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
        for data in packets:
            raw.extend(struct.pack("<IIII", 1767225631, 0, len(data), len(data)) + data)
        capture = subprocess.run(["bash", "scripts/interop/capture.sh", "filter-ng"], cwd=ROOT,
                                 input=bytes(raw), stdout=subprocess.PIPE, check=True).stdout
        self.write("capture-02.pcapng", capture)
        results.record(str(self.run), {"case_id": case_id, "status": "blocked",
                                       "reason": "scenario_blocked"})
        results.capture(str(self.run), {
            "case_id": case_id, "artifact_id": "capture-02", "path": "capture-02.pcapng",
            "sha256": hashlib.sha256(capture).hexdigest(), "transport": "tcp",
            "captured_at_utc": "2026-01-01T00:00:31Z",
        })
        path = self.run / "opendsc.events.jsonl"
        data = path.read_bytes() + "".join(json.dumps(item) + "\n" for item in events).encode()
        self.write("opendsc.events.jsonl", data)
        digest = hashlib.sha256(data).hexdigest()
        result = json.loads((self.run / "result.json").read_text())
        for reference in result["scenarios"][0]["log_event_refs"]:
            reference["sha256"] = digest
        self.write_json("result.json", result)
        for line in range(4, 4 + len(events)):
            results.event(str(self.run), {
                "case_id": case_id, "path": "opendsc.events.jsonl", "sha256": digest, "line": line,
            })
        if case_id == "I-F1-02":
            self.write_json(".capture-02.meta.json", {
                "path": "capture-02.pcapng", "sha256": hashlib.sha256(capture).hexdigest(),
                "transport": "tcp", "start_utc": "2026-01-01T00:00:30Z",
                "end_utc": "2026-01-01T00:00:33Z", "kernel_drops": 0,
            })
        return {"case_id": case_id, "started_at_utc": "2026-01-01T00:00:31Z",
                "completed_at_utc": "2026-01-01T00:00:32Z", "observation": observation}

    def test_capabilities_require_both_configured_peers(self):
        events = [{"ts": "2026-01-01T00:00:31Z", "level": "info", "event": "diameter.peer.up",
                   "peer": {"id": peer}} for peer in ("external-mme", "external-hss")]
        observation = {"source": "independent-mme-hss", "mme_result_code": 2001,
                       "hss_result_code": 2001, "identities_match": True,
                       "mme_s6a_advertised": True, "hss_s6a_advertised": True,
                       "dsc_relay_advertised": True}
        self.evaluate(self.lifecycle_evaluation("I-F1-01", 257, events, observation))
        result = json.loads((self.run / "result.json").read_text())
        self.assertEqual(result["scenarios"][1]["status"], "passed")

    def test_outbound_capabilities_bind_and_peer_up(self):
        events = [{"ts": "2026-01-01T00:00:31Z", "level": "info",
                   "event": event, "peer": {"id": "external-hss"}}
                  for event in ("diameter.peer.connecting", "diameter.peer.up")]
        observation = {"source": "independent-hss", "result_code": 2001,
                       "identities_match": True, "capabilities_match": True,
                       "host_ip_matches_local_bind": True}
        evaluation = self.lifecycle_evaluation("I-F1-22", 257, events, observation)
        config = json.loads((self.run / "diameter.json").read_text())
        config["peers"][1]["direction"] = "outbound"
        config["peers"][1]["port"] = 2001
        self.write_json("diameter.json", config)
        self.evaluate(evaluation)
        result = json.loads((self.run / "result.json").read_text())
        self.assertEqual(result["scenarios"][1]["status"], "passed")

    def test_watchdog_result(self):
        events = [{"ts": "2026-01-01T00:00:31Z", "level": "info",
                   "event": "diameter.peer.up", "peer": {"id": peer}}
                  for peer in ("external-mme", "external-hss")]
        observation = {"source": "independent-mme-hss", "mme_result_code": 2001,
                       "hss_result_code": 2001, "peers_healthy": True}
        self.evaluate(self.lifecycle_evaluation("I-F1-02", 280, events, observation))
        result = json.loads((self.run / "result.json").read_text())
        self.assertEqual(result["scenarios"][1]["status"], "passed")

    def test_disconnect_result(self):
        events = [{"ts": "2026-01-01T00:00:31Z", "level": "info",
                   "event": event, "peer": {"id": "external-mme"}}
                  for event in ("diameter.peer.dpr_received", "diameter.peer.down")]
        observation = {"source": "independent-mme-hss", "mme_result_code": 2001,
                       "mme_closed": True, "hss_healthy": True}
        self.evaluate(self.lifecycle_evaluation("I-F1-03", 282, events, observation))
        result = json.loads((self.run / "result.json").read_text())
        self.assertEqual(result["scenarios"][1]["status"], "passed")

    def test_alarm_result(self):
        alarm = {"alarm_type": "peer_down", "alarm_object_kind": "peer",
                 "alarm_object_id": "external-hss", "alarm_replayed": False}
        events = [
            {"event": "diameter.peer.down", "peer": {"id": "external-hss"}},
            {"event": "alarm.raised", "details": alarm},
            {"event": "diameter.peer.up", "peer": {"id": "external-hss"}},
            {"event": "alarm.cleared", "details": alarm},
        ]
        for event in events:
            event.update(ts="2026-01-01T00:00:31Z", level="info")
        observation = {"source": "independent-mme-hss", "hss_offline": True,
                       "hss_recovered": True, "mme_healthy": True, "hss_result_code": 2001}
        self.evaluate(self.lifecycle_evaluation("I-F5-01", 257, events, observation))
        result = json.loads((self.run / "result.json").read_text())
        self.assertEqual(result["scenarios"][1]["status"], "passed")

    def test_end_to_end_requires_a_sealed_ordered_evidence_window(self):
        fixture = interop_oracle_tests.EndToEndOracleTests()
        fixture.setUp()

        def packet(item, payload, sequence, flags):
            tcp = struct.pack("!HHII", item["src_port"], item["dst_port"], sequence, 0)
            tcp += bytes([0x50, flags]) + struct.pack("!HHH", 4096, 0, 0) + payload
            ip = b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(tcp), 1, 0, 64, 6, 0)
            return b"\0" * 12 + b"\x08\x00" + ip + item["src"] + item["dst"] + tcp

        flows = {}
        for item in fixture.headers:
            flow = (item["src"], item["dst"], item["src_port"], item["dst_port"])
            flows.setdefault(flow, item)
        raw = bytearray(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
        for item in flows.values():
            data = packet(item, b"", 100, 2)
            raw.extend(struct.pack("<IIII", 1767225629, 0, len(data), len(data)) + data)
        sequence = {flow: 101 for flow in flows}
        for item in fixture.headers:
            flow = (item["src"], item["dst"], item["src_port"], item["dst_port"])
            data = packet(item, item["header"], sequence[flow], 0x18)
            sequence[flow] += len(item["header"])
            seconds, micros = divmod(item["timestamp_us"], 1000000)
            raw.extend(struct.pack("<IIII", seconds, micros, len(data), len(data)) + data)
        capture = subprocess.run(["bash", "scripts/interop/capture.sh", "filter-ng"], cwd=ROOT,
                                 input=bytes(raw), stdout=subprocess.PIPE, check=True).stdout
        self.write("capture-02.pcapng", capture)
        results.record(str(self.run), {"case_id": "I-E2E-01", "status": "blocked",
                                       "reason": "scenario_blocked"})
        ref = {"case_id": "I-E2E-01", "artifact_id": "capture-02", "path": "capture-02.pcapng",
               "sha256": hashlib.sha256(capture).hexdigest(), "transport": "tcp",
               "captured_at_utc": "2026-01-01T00:00:29Z"}
        results.capture(str(self.run), ref)
        existing = [json.loads(line) for line in (self.run / "opendsc.events.jsonl").read_text().splitlines()]
        for event in existing:
            event["ts"] = "2026-01-01T00:00:29Z"
        events = existing + [dict(event, level="info") for event in fixture.events]
        data = "".join(json.dumps(event) + "\n" for event in events).encode()
        self.write("opendsc.events.jsonl", data)
        digest = hashlib.sha256(data).hexdigest()
        state = json.loads((self.run / "result.json").read_text())
        for reference in state["scenarios"][0]["log_event_refs"]:
            reference["sha256"] = digest
        self.write_json("result.json", state)
        for line in range(len(existing) + 1, len(events) + 1):
            results.event(str(self.run), {"case_id": "I-E2E-01", "path": "opendsc.events.jsonl",
                                          "sha256": digest, "line": line})
        evaluation = {"case_id": "I-E2E-01", "started_at_utc": "2026-01-01T00:00:30Z",
                      "completed_at_utc": "2026-01-01T00:00:39Z",
                      "observation": fixture.observation}
        config = json.loads((self.run / "diameter.json").read_text())
        for peer in config["peers"]:
            peer["direction"] = "inbound"
        self.write_json("diameter.json", config)
        with self.assertRaises((ValueError, OSError)):
            self.evaluate(evaluation)
        self.write_json(".capture-02.meta.json", {
            "path": ref["path"], "sha256": ref["sha256"], "transport": "tcp",
            "start_utc": "2026-01-01T00:00:29Z", "end_utc": "2026-01-01T00:00:40Z",
            "kernel_drops": 0,
        })
        self.evaluate(evaluation)
        state = json.loads((self.run / "result.json").read_text())
        self.assertEqual(state["scenarios"][1]["status"], "passed")
        hidden = {"ts": "2026-01-01T00:00:35Z", "level": "info",
                  "event": "diameter.peer.down", "peer": {"id": "external-mme"}}
        insertion = next(index for index, event in enumerate(events) if event["ts"] > hidden["ts"])
        altered_events = events[:insertion] + [hidden] + events[insertion:]
        altered = "".join(json.dumps(event) + "\n" for event in altered_events).encode()
        self.write("opendsc.events.jsonl", altered)
        altered_hash = hashlib.sha256(altered).hexdigest()
        for case in state["scenarios"]:
            for reference in case["log_event_refs"]:
                reference["sha256"] = altered_hash
                if reference["line"] > insertion:
                    reference["line"] += 1
        self.write_json("result.json", state)
        with self.assertRaises(ValueError):
            results.finish(str(self.run), {"status": "blocked",
                           "completed_at_utc": "2026-01-01T00:01:00Z", "reason": "scenario_blocked"})
        self.write("opendsc.events.jsonl", data)
        for case in state["scenarios"]:
            for reference in case["log_event_refs"]:
                reference["sha256"] = digest
                if reference["line"] > insertion + 1:
                    reference["line"] -= 1
        self.write_json("result.json", state)
        (self.run / ".capture-02.meta.json").unlink()
        with self.assertRaises((ValueError, OSError)):
            results.finish(str(self.run), {"status": "blocked",
                           "completed_at_utc": "2026-01-01T00:01:00Z", "reason": "scenario_blocked"})

    def test_route_precedence_result(self):
        dsc, mme, hss = b"\xc0\x00\x02\x0a", b"\xc0\x00\x02\x14", b"\xc0\x00\x02\x1e"
        flows = [(mme, dsc, 2001, 3868), (dsc, hss, 3869, 2001),
                 (hss, dsc, 2001, 3869), (dsc, mme, 3868, 2001)]

        def packet(flow, payload, sequence, flags):
            source, target, sport, dport = flow
            tcp = struct.pack("!HHII", sport, dport, sequence, 0)
            tcp += bytes([0x50, flags]) + struct.pack("!HHH", 4096, 0, 0) + payload
            ip = b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(tcp), 1, 0, 64, 6, 0)
            return b"\0" * 12 + b"\x08\x00" + ip + source + target + tcp

        packets = [packet(flow, b"", 100, 2) for flow in flows]
        for offset, end in enumerate((0x1234, 0x1235)):
            for flow, flags, hop in zip(flows, (0xC0, 0xC0, 0x40, 0x40), (101, 201, 201, 101)):
                header = b"\x01\x00\x00\x14" + bytes([flags]) + (316).to_bytes(3, "big")
                packets.append(packet(flow, header + struct.pack("!III", 16777251, hop, end),
                                      101 + 20 * offset, 0x18))
        raw = bytearray(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
        for data in packets:
            raw.extend(struct.pack("<IIII", 1767225631, 0, len(data), len(data)) + data)
        capture = subprocess.run(["bash", "scripts/interop/capture.sh", "filter-ng"], cwd=ROOT,
                                 input=bytes(raw), stdout=subprocess.PIPE, check=True).stdout
        self.write("capture-02.pcapng", capture)
        results.record(str(self.run), {"case_id": "I-F6-01", "status": "blocked",
                                       "reason": "scenario_blocked"})
        results.capture(str(self.run), {
            "case_id": "I-F6-01", "artifact_id": "capture-02", "path": "capture-02.pcapng",
            "sha256": hashlib.sha256(capture).hexdigest(), "transport": "tcp",
            "captured_at_utc": "2026-01-01T00:00:31Z",
        })
        events = []
        for end, tier in ((0x1234, "exact"), (0x1235, "direct")):
            for kind in ("selected", "forwarded"):
                item = {"ts": "2026-01-01T00:00:31Z", "level": "debug",
                        "event": "diameter.routing." + kind,
                        "msg": {"command_code": 316, "application_id": 16777251, "end_to_end_id": end,
                                "hop_by_hop_id": 101, "route_peer_id": "external-hss"}}
                if kind == "selected":
                    item["details"] = {"route_tier": tier, "priority": 10}
                events.append(item)
        data = (self.run / "opendsc.events.jsonl").read_bytes()
        data += "".join(json.dumps(item) + "\n" for item in events).encode()
        self.write("opendsc.events.jsonl", data)
        digest = hashlib.sha256(data).hexdigest()
        result = json.loads((self.run / "result.json").read_text())
        for reference in result["scenarios"][0]["log_event_refs"]:
            reference["sha256"] = digest
        self.write_json("result.json", result)
        for line in range(4, 8):
            results.event(str(self.run), {
                "case_id": "I-F6-01", "path": "opendsc.events.jsonl", "sha256": digest, "line": line,
            })
        observation = {"realm": dict(self.evaluation["observation"]),
                       "host": dict(self.evaluation["observation"], end_to_end_id=0x1235)}
        self.evaluate({"case_id": "I-F6-01",
                         "started_at_utc": "2026-01-01T00:00:31Z",
                         "completed_at_utc": "2026-01-01T00:00:32Z", "observation": observation})
        result = json.loads((self.run / "result.json").read_text())
        self.assertEqual(result["scenarios"][1]["status"], "passed")


if __name__ == "__main__":
    unittest.main()
