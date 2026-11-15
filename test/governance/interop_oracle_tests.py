#!/usr/bin/env python3
"""Synthetic tests for the independent-interop evidence oracles."""

import pathlib
import io
import datetime
import json
import struct
import subprocess
import sys
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "scripts" / "interop"))
import oracles
import verify_capture_ng
import interop_log_schema_tests
import results


def message(source, target, request, hop, end=0x1234, command=316, flags=0):
    header = (b"\x01\x00\x00\x14" + bytes([(0xC0 if request else 0x40) | flags])
              + command.to_bytes(3, "big") + struct.pack("!III", 16777251, hop, end))
    ports = (3868, 2001) if source == b"\xc0\x00\x02\x0a" else (2001, 3868)
    return {"src": source, "dst": target, "src_port": ports[0], "dst_port": ports[1], "header": header}


class RelayOracleTests(unittest.TestCase):
    def setUp(self):
        self.endpoints = {
            "dsc": b"\xc0\x00\x02\x0a",
            "mme": b"\xc0\x00\x02\x14",
            "hss": b"\xc0\x00\x02\x1e",
            "alternate": b"\xc0\x00\x02\x1f",
        }
        e = self.endpoints
        self.headers = [
            message(e["mme"], e["dsc"], True, 101),
            message(e["dsc"], e["hss"], True, 201),
            message(e["hss"], e["dsc"], False, 201),
            message(e["dsc"], e["mme"], False, 101),
        ]
        self.events = [
            {"event": "diameter.routing.selected", "msg": {
                "command_code": 316, "application_id": 16777251, "end_to_end_id": 0x1234,
                "hop_by_hop_id": 101, "route_peer_id": "external-hss"}},
            {"event": "diameter.routing.forwarded", "msg": {
                "command_code": 316, "application_id": 16777251, "end_to_end_id": 0x1234,
                "hop_by_hop_id": 101, "route_peer_id": "external-hss"}},
        ]
        self.observation = {
            "source": "independent-mme-hss", "result_code": 2001,
            "request_avps_preserved": True, "answer_avps_preserved": True,
            "end_to_end_id": 0x1234,
        }

    def check(self, command=316):
        return oracles.s6a_relay(self.headers, self.events, self.observation,
                                 self.endpoints, "hss", command)

    def test_complete_relay(self):
        self.assertEqual(self.check(), "passed")

    def test_missing_wire_or_wrong_hop_is_not_passed(self):
        self.headers.pop()
        self.assertNotEqual(self.check(), "passed")
        self.headers.append(message(self.endpoints["dsc"], self.endpoints["mme"], False, 102))
        self.assertNotEqual(self.check(), "passed")

    def test_forbidden_target_or_retransmission_is_not_passed(self):
        self.headers.insert(2, message(self.endpoints["dsc"], self.endpoints["alternate"], True, 202))
        self.assertNotEqual(self.check(), "passed")
        self.headers.pop(2)
        self.headers[1] = message(self.endpoints["dsc"], self.endpoints["hss"], True, 201, flags=0x10)
        self.assertNotEqual(self.check(), "passed")

    def test_requires_correlated_events_and_endpoint_observation(self):
        self.events[1]["msg"]["end_to_end_id"] += 1
        self.assertNotEqual(self.check(), "passed")
        self.events[1]["msg"]["end_to_end_id"] -= 1
        self.observation["request_avps_preserved"] = False
        self.assertNotEqual(self.check(), "passed")

    def test_result_code_requires_integer(self):
        self.observation["result_code"] = 2001.0
        self.assertNotEqual(self.check(), "passed")

    def test_air_uses_its_own_command(self):
        self.assertNotEqual(self.check(318), "passed")
        for item in self.headers:
            header = bytearray(item["header"])
            header[5:8] = (318).to_bytes(3, "big")
            item["header"] = bytes(header)
        for event in self.events:
            event["msg"]["command_code"] = 318
        self.assertEqual(self.check(318), "passed")

    def test_oracle_consumes_verified_capture_headers(self):
        packets = []

        def packet(item, payload, sequence, flags):
            tcp = (struct.pack("!HHII", item["src_port"], item["dst_port"], sequence, 0)
                   + bytes([0x50, flags]) + struct.pack("!HHH", 4096, 0, 0) + payload)
            ip = (b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(tcp), 1, 0, 64, 6, 0)
                  + item["src"] + item["dst"])
            return b"\0" * 12 + b"\x08\x00" + ip + tcp

        for item in self.headers:
            packets.append(packet(item, b"", 100, 2))
        for item in self.headers:
            header = bytearray(item["header"])
            payload = b"private-AVP"
            payload += bytes(-len(payload) % 4)
            header[1:4] = (20 + len(payload)).to_bytes(3, "big")
            packets.append(packet(item, bytes(header) + payload, 101, 0x18))
        raw = bytearray(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
        for item in packets:
            raw.extend(struct.pack("<IIII", 1, 0, len(item), len(item)) + item)
        root = pathlib.Path(__file__).resolve().parents[2]
        result = subprocess.run(
            ["bash", "scripts/interop/capture.sh", "filter-ng"], cwd=root,
            input=bytes(raw), stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=True,
        )
        self.assertNotIn(b"private-AVP", result.stdout)
        self.headers = verify_capture_ng.extract(io.BytesIO(result.stdout), "tcp")
        self.assertEqual(self.check(), "passed")

    def test_verified_tcp_transport_observations_preserve_flags_and_precision(self):
        source, target = self.endpoints["mme"], self.endpoints["dsc"]

        def packet(payload, sequence, flags):
            tcp = struct.pack("!HHII", 2001, 3868, sequence, 0)
            tcp += bytes([0x50, flags]) + struct.pack("!HHH", 4096, 0, 0) + payload
            ip = b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(tcp), 1, 0, 64, 6, 0)
            return b"\0" * 12 + b"\x08\x00" + ip + source + target + tcp

        header = message(source, target, True, 101)["header"]
        packets = (packet(b"", 100, 2), packet(header, 101, 0x18), packet(b"", 121, 0x11))
        root = pathlib.Path(__file__).resolve().parents[2]
        for magic, scale in ((0xA1B2C3D4, 250000), (0xA1B23C4D, 250000000)):
            raw = bytearray(struct.pack("<IHHIIII", magic, 2, 4, 0, 0, 65535, 1))
            for index, item in enumerate(packets):
                raw.extend(struct.pack("<IIII", 1, index * scale, len(item), len(item)) + item)
            capture = subprocess.run(["bash", "scripts/interop/capture.sh", "filter-ng"], cwd=root,
                                     input=bytes(raw), stdout=subprocess.PIPE, check=True).stdout
            headers, transport = verify_capture_ng.extract_transport(io.BytesIO(capture), "tcp")
            self.assertEqual(len(headers), 1)
            self.assertEqual(headers[0]["timestamp_us"], 1250000)
            self.assertEqual([item["flags"] for item in transport], [2, 0x18, 0x11])
            self.assertEqual([item["timestamp_us"] for item in transport], [1000000, 1250000, 1500000])
            self.assertEqual(transport[0]["src"], source)
            self.assertEqual(transport[0]["dst"], target)
            self.assertTrue(all(set(item) == {"src", "dst", "src_port", "dst_port", "flags", "timestamp_us"}
                                for item in transport))

    def test_sctp_control_observations_discard_sensitive_chunk_contents(self):
        source, target = self.endpoints["mme"], self.endpoints["dsc"]
        private = b"PRIVATE-SCTP-CONTROL-SENTINEL"
        private += bytes(-len(private) % 4)
        diameter = message(source, target, True, 101)["header"]

        def packet(chunk):
            sctp = struct.pack("!HHII", 2001, 3868, 0, 0) + chunk
            ip = b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(sctp), 1, 0, 64, 132, 0)
            return b"\0" * 12 + b"\x08\x00" + ip + source + target + sctp

        data = (b"\x00\x03" + (16 + len(diameter)).to_bytes(2, "big") +
                struct.pack("!IHHI", 1, 0, 0, 46) + diameter)
        controls = [bytes([kind, 0]) + (4 + len(private)).to_bytes(2, "big") + private
                   for kind in (1, 3, 4, 5)]
        packets = [packet(control) for control in controls] + [packet(data)]
        raw = bytearray(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
        for index, item in enumerate(packets):
            raw.extend(struct.pack("<IIII", 1 + index // 4, (index % 4) * 250000,
                                   len(item), len(item)) + item)
        root = pathlib.Path(__file__).resolve().parents[2]
        capture = subprocess.run(["bash", "scripts/interop/capture.sh", "filter-ng"], cwd=root,
                                 input=bytes(raw), stdout=subprocess.PIPE, check=True).stdout
        self.assertNotIn(private, capture)
        headers, transport = verify_capture_ng.extract_transport(io.BytesIO(capture), "sctp")
        self.assertEqual(len(headers), 1)
        self.assertEqual([item["chunk_type"] for item in transport], [1, 3, 4, 5, 0])
        self.assertEqual([item["timestamp_us"] for item in transport],
                         [1000000, 1250000, 1500000, 1750000, 2000000])
        self.assertEqual(transport[0]["src"], source)
        self.assertEqual(transport[0]["dst"], target)
        position = 0
        for kind in (1, 3, 4, 5):
            position = capture.index(source + target, position)
            tampered = bytearray(capture)
            tampered[position + 8 + 12 + 1] = 0x80
            with self.assertRaises(verify_capture_ng.VerificationError):
                verify_capture_ng.extract_transport(io.BytesIO(tampered), "sctp")
            position += 8
            unsafe = packet(bytes([kind, 0x80]) + (4 + len(private)).to_bytes(2, "big") + private)
            bad = struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1)
            bad += struct.pack("<IIII", 1, 0, len(unsafe), len(unsafe)) + unsafe
            rejected = subprocess.run(["bash", "scripts/interop/capture.sh", "filter-ng"], cwd=root,
                                      input=bad, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            self.assertNotEqual(rejected.returncode, 0)
            self.assertNotIn(private, rejected.stdout)


class FailoverOracleTests(unittest.TestCase):
    def setUp(self):
        fixture = RelayOracleTests()
        fixture.setUp()
        self.endpoints = fixture.endpoints
        self.observation = fixture.observation
        e = self.endpoints
        self.headers = [
            message(e["mme"], e["dsc"], True, 101),
            message(e["dsc"], e["hss"], True, 201),
            message(e["dsc"], e["alternate"], True, 202, flags=0x10),
            message(e["alternate"], e["dsc"], False, 202),
            message(e["dsc"], e["mme"], False, 101),
        ]
        base = {"command_code": 316, "application_id": 16777251,
                "end_to_end_id": 0x1234, "hop_by_hop_id": 101}
        self.events = [
            {"event": "diameter.routing.selected", "msg": dict(base, route_peer_id="external-hss")},
            {"event": "diameter.routing.forwarded", "msg": dict(base, route_peer_id="external-hss")},
            {"event": "diameter.routing.selected", "msg": dict(base, route_peer_id="external-hss-alt")},
            {"event": "diameter.routing.failover", "msg": dict(base, route_peer_id="external-hss-alt"),
             "reason": {"category": "connection_failure"}},
            {"event": "diameter.routing.forwarded", "msg": dict(base, route_peer_id="external-hss-alt")},
        ]

    def check(self, command=316):
        return oracles.s6a_connection_failover(
            self.headers, self.events, self.observation, self.endpoints, command)

    def test_t_flag_and_end_to_end_are_required(self):
        self.assertEqual(self.check(), "passed")
        self.headers[2] = message(self.endpoints["dsc"], self.endpoints["alternate"], True, 202)
        self.assertNotEqual(self.check(), "passed")
        self.headers[2] = message(self.endpoints["dsc"], self.endpoints["alternate"], True, 202,
                                  end=0x1235, flags=0x10)
        self.assertNotEqual(self.check(), "passed")

    def test_connection_failure_must_be_observed(self):
        self.events[3]["reason"]["category"] = "answer_timeout"
        self.assertNotEqual(self.check(), "passed")

    def test_direct_host_connection_failure_requires_direct_selection(self):
        self.events[0]["details"] = {"route_tier": "direct"}
        observation = {"relay": self.observation, "destination_host_is_primary": True,
                       "destination_realm_matches": True}
        check = lambda: oracles.direct_connection_failover(
            self.headers, self.events, observation, self.endpoints, 316)
        self.assertEqual(check(), "passed")
        self.events[0]["details"]["route_tier"] = "exact"
        self.assertNotEqual(check(), "passed")
        self.events[0]["details"]["route_tier"] = "direct"
        observation["destination_host_is_primary"] = False
        self.assertNotEqual(check(), "passed")


class UnknownPeerOracleTests(unittest.TestCase):
    def setUp(self):
        fixture = RelayOracleTests()
        fixture.setUp()
        self.endpoints = fixture.endpoints
        unknown = b"\xc0\x00\x02\x63"
        dsc = self.endpoints["dsc"]

        def cer(source, target, flags, source_port, target_port):
            header = b"\x01\x00\x00\x14" + bytes([flags]) + (257).to_bytes(3, "big")
            return {"src": source, "dst": target, "src_port": source_port, "dst_port": target_port,
                    "header": header + struct.pack("!III", 0, 123, 456)}

        self.headers = [cer(unknown, dsc, 0x80, 2001, 3868), cer(dsc, unknown, 0x20, 3868, 2001)]
        self.events = [{"event": "diameter.peer.admission_rejected",
                        "reason": {"category": "unknown_address"}}]
        self.observation = {"source": "independent-unknown", "result_code": 3010,
                            "transport_closed": True, "peer_admitted": False,
                            "end_to_end_id": 456}

    def check(self):
        return oracles.unknown_peer(self.headers, self.events, self.observation, self.endpoints)

    def test_unknown_peer_rejection(self):
        self.assertEqual(self.check(), "passed")

    def test_peer_admission_or_missing_rejection_never_passes(self):
        self.events.append({"event": "diameter.peer.up"})
        self.assertNotEqual(self.check(), "passed")
        self.events = []
        self.assertNotEqual(self.check(), "passed")

    def test_known_source_or_wrong_result_never_passes(self):
        self.headers[0]["src"] = self.endpoints["mme"]
        self.assertNotEqual(self.check(), "passed")
        self.observation["result_code"] = 2001
        self.assertNotEqual(self.check(), "passed")


class AdmissionRejectionOracleTests(unittest.TestCase):
    def setUp(self):
        fixture = UnknownPeerOracleTests()
        fixture.setUp()
        self.endpoints = fixture.endpoints
        self.headers = fixture.headers
        self.headers[0]["src"] = self.endpoints["mme"]
        self.headers[1]["dst"] = self.endpoints["mme"]
        self.events = [{"event": "diameter.peer.admission_rejected",
                        "reason": {"category": "identity_mismatch"}}]
        self.observation = {"source": "independent-mme", "result_code": 3010,
                            "transport_closed": True, "peer_admitted": False, "end_to_end_id": 456,
                            "host_matches": False, "realm_matches": True, "configured_direction": "inbound"}

    def check(self, scenario="identity-host"):
        return oracles.admission_rejection(self.headers, self.events, self.observation,
                                            self.endpoints, scenario)

    def test_host_and_realm_mismatch_are_distinct(self):
        self.assertEqual(self.check(), "passed")
        self.assertNotEqual(self.check("identity-realm"), "passed")
        self.observation.update(host_matches=True, realm_matches=False)
        self.assertEqual(self.check("identity-realm"), "passed")

    def test_wrong_direction_requires_matching_identity_and_reason(self):
        self.observation.update(host_matches=True, realm_matches=True, configured_direction="outbound")
        self.assertNotEqual(self.check("wrong-direction"), "passed")
        self.events[0]["reason"]["category"] = "wrong_direction"
        self.assertEqual(self.check("wrong-direction"), "passed")
        self.events.append({"event": "diameter.peer.up"})
        self.assertNotEqual(self.check("wrong-direction"), "passed")

    def test_known_source_and_closed_transport_are_required(self):
        self.headers[0]["src"] = b"\xc0\x00\x02\x63"
        self.assertNotEqual(self.check(), "passed")
        self.headers[0]["src"] = self.endpoints["mme"]
        self.observation["transport_closed"] = False
        self.assertNotEqual(self.check(), "passed")


class DuplicateConnectionOracleTests(unittest.TestCase):
    def setUp(self):
        fixture = RelayOracleTests()
        fixture.setUp()
        self.endpoints = fixture.endpoints
        mme, dsc = self.endpoints["mme"], self.endpoints["dsc"]

        def packet(source, target, sport, dport, command, flags, hop, end):
            return {"src": source, "dst": target, "src_port": sport, "dst_port": dport,
                    "header": (b"\x01\x00\x00\x14" + bytes([flags]) + command.to_bytes(3, "big")
                               + struct.pack("!III", 0, hop, end))}

        self.headers = [
            packet(mme, dsc, 2002, 3868, 257, 0x80, 201, 202),
            packet(mme, dsc, 2001, 3868, 280, 0x80, 301, 302),
            packet(dsc, mme, 3868, 2001, 280, 0, 301, 302),
        ]
        self.events = [{"event": "diameter.peer.admission_rejected",
                        "reason": {"category": "duplicate_connection"}}]
        self.observation = {"source": "independent-mme", "original_connected_before": True, "duplicate_closed": True,
                            "no_cea": True, "original_healthy": True,
                            "duplicate_end_to_end_id": 202, "watchdog_end_to_end_id": 302}

    def check(self, complete=True):
        return oracles.duplicate_connection(self.headers, self.events, self.observation,
                                            self.endpoints, complete)

    def test_duplicate_rejected_original_watchdog_succeeds(self):
        self.assertEqual(self.check(), "passed")
        self.assertNotEqual(self.check(False), "passed")
        self.observation["original_connected_before"] = False
        self.assertNotEqual(self.check(), "passed")

    def test_duplicate_answer_or_original_transition_fails(self):
        original = self.headers[0]
        response = dict(original, src=original["dst"], dst=original["src"],
                        src_port=original["dst_port"], dst_port=original["src_port"],
                        header=original["header"][:4] + b"\x20" + original["header"][5:])
        self.headers.insert(1, response)
        self.assertNotEqual(self.check(), "passed")
        self.headers.pop(1)
        self.events.append({"event": "diameter.peer.down", "peer": {"id": "external-mme"}})
        self.assertNotEqual(self.check(), "passed")

    def test_original_connection_must_differ_and_watchdog_correlate(self):
        self.headers[1]["src_port"] = 2002
        self.headers[2]["dst_port"] = 2002
        self.assertNotEqual(self.check(), "passed")
        self.headers[1]["src_port"] = 2001
        self.headers[2]["dst_port"] = 2001
        self.headers[2]["header"] = self.headers[2]["header"][:-4] + (303).to_bytes(4, "big")
        self.assertNotEqual(self.check(), "passed")

    def test_watchdog_must_follow_duplicate_attempt(self):
        self.headers = [self.headers[1], self.headers[2], self.headers[0]]
        self.assertNotEqual(self.check(), "passed")


class CapabilitiesTimeoutOracleTests(unittest.TestCase):
    def setUp(self):
        fixture = RelayOracleTests()
        fixture.setUp()
        self.endpoints = fixture.endpoints
        mme, dsc = self.endpoints["mme"], self.endpoints["dsc"]

        def packet(source, target, sport, dport, flags, time):
            return {"src": source, "dst": target, "src_port": sport, "dst_port": dport,
                    "flags": flags, "timestamp_us": time}

        self.packets = [
            packet(mme, dsc, 2001, 3868, 0x02, 1000000),
            packet(dsc, mme, 3868, 2001, 0x12, 1001000),
            packet(mme, dsc, 2001, 3868, 0x10, 1002000),
            packet(dsc, mme, 3868, 2001, 0x11, 6002000),
        ]
        self.events = [{"event": "diameter.peer.capx_timeout", "peer": {"direction": "inbound"},
                        "reason": {"deadline_ms": 5000}}]
        self.observation = {"source": "independent-mme", "transport_closed": True,
                            "no_cer_sent": True, "peer_admitted": False,
                            "deadline_met": True, "deadline_ms": 5000}

    def check(self, complete=True, headers=None):
        return oracles.inbound_capabilities_timeout(
            headers or [], self.packets, self.events, self.observation, self.endpoints, complete)

    def test_silent_established_connection_closes_after_deadline(self):
        self.assertEqual(self.check(), "passed")
        self.assertNotEqual(self.check(False), "passed")
        self.packets[-1]["timestamp_us"] -= 1
        self.assertNotEqual(self.check(), "passed")

    def test_handshake_and_correct_event_are_required(self):
        self.packets[1]["flags"] = 0x10
        self.assertNotEqual(self.check(), "passed")
        self.packets[1]["flags"] = 0x12
        self.events[0]["peer"]["direction"] = "outbound"
        self.assertNotEqual(self.check(), "passed")

    def test_cer_or_admission_invalidates_timeout(self):
        item = message(self.endpoints["mme"], self.endpoints["dsc"], True, 101)
        item.update(src_port=2001, dst_port=3868)
        header = bytearray(item["header"])
        header[5:8] = (257).to_bytes(3, "big")
        header[8:12] = (0).to_bytes(4, "big")
        item["header"] = bytes(header)
        self.assertNotEqual(self.check(headers=[item]), "passed")
        header[5:8] = (280).to_bytes(3, "big")
        item["header"] = bytes(header)
        self.assertNotEqual(self.check(headers=[item]), "passed")
        self.events.append({"event": "diameter.peer.up", "peer": {"id": "external-mme"}})
        self.assertNotEqual(self.check(), "passed")


class OutboundCapabilitiesTimeoutOracleTests(unittest.TestCase):
    def setUp(self):
        fixture = RelayOracleTests()
        fixture.setUp()
        self.endpoints = fixture.endpoints
        dsc, hss = self.endpoints["dsc"], self.endpoints["hss"]

        def packet(source, target, sport, dport, flags, time):
            return {"src": source, "dst": target, "src_port": sport, "dst_port": dport,
                    "flags": flags, "timestamp_us": time}

        self.packets = [
            packet(dsc, hss, 3869, 2001, 0x02, 1000000),
            packet(hss, dsc, 2001, 3869, 0x12, 1001000),
            packet(dsc, hss, 3869, 2001, 0x10, 1002000),
            packet(dsc, hss, 3869, 2001, 0x18, 1100000),
            packet(dsc, hss, 3869, 2001, 0x11, 6100000),
        ]
        cer = message(dsc, hss, True, 101)
        cer.update(src_port=3869, dst_port=2001, timestamp_us=1100000)
        header = bytearray(cer["header"])
        header[4] = 0x80
        header[5:8] = (257).to_bytes(3, "big")
        header[8:12] = (0).to_bytes(4, "big")
        cer["header"] = bytes(header)
        self.headers = [cer]
        self.events = [
            {"event": "diameter.peer.capx_timeout", "peer": {"direction": "outbound"},
             "reason": {"deadline_ms": 5000}},
            {"event": "diameter.peer.reconnect_scheduled", "peer": {"id": "external-hss"},
             "connection": {"timer_kind": "tc", "timing_kind": "exact",
                            "delay_min_ms": 30000, "delay_max_ms": 30000}},
        ]
        self.observation = {"source": "independent-hss", "transport_closed": True,
                            "no_cea_sent": True, "peer_admitted": False, "deadline_met": True,
                            "deadline_ms": 5000, "tc_ms": 30000}

    def check(self, complete=True):
        return oracles.outbound_capabilities_timeout(
            self.headers, self.packets, self.events, self.observation, self.endpoints, complete)

    def test_missing_cea_causes_timed_close_and_tc_retry(self):
        self.assertEqual(self.check(), "passed")
        self.assertNotEqual(self.check(False), "passed")
        self.packets[-1]["timestamp_us"] -= 1
        self.assertNotEqual(self.check(), "passed")

    def test_wrong_retry_or_answer_does_not_pass(self):
        self.events[1]["connection"]["timer_kind"] = "tw"
        self.assertNotEqual(self.check(), "passed")
        self.events[1]["connection"]["timer_kind"] = "tc"
        cer = self.headers[0]
        self.headers.append(dict(cer, src=cer["dst"], dst=cer["src"],
                                 src_port=cer["dst_port"], dst_port=cer["src_port"],
                                 header=cer["header"][:4] + b"\x00" + cer["header"][5:]))
        self.assertNotEqual(self.check(), "passed")

    def test_retry_must_be_scheduled_after_timeout(self):
        self.events.reverse()
        self.assertNotEqual(self.check(), "passed")

    def test_subsecond_tc_retry_uses_the_bounded_otp_timer(self):
        self.observation["tc_ms"] = 500
        self.events[1]["connection"].update(timing_kind="bounded", delay_min_ms=500, delay_max_ms=1000)
        self.assertEqual(self.check(), "passed")


class OutboundConnectFailureOracleTests(unittest.TestCase):
    def setUp(self):
        fixture = RelayOracleTests()
        fixture.setUp()
        self.endpoints = fixture.endpoints
        dsc, hss = self.endpoints["dsc"], self.endpoints["hss"]
        self.packets = [
            {"src": dsc, "dst": hss, "src_port": 3869, "dst_port": 2001,
             "flags": 0x02, "timestamp_us": 1000000},
            {"src": hss, "dst": dsc, "src_port": 2001, "dst_port": 3869,
             "flags": 0x14, "timestamp_us": 1100000},
            {"src": dsc, "dst": hss, "src_port": 3870, "dst_port": 2001,
             "flags": 0x02, "timestamp_us": 31100000},
        ]
        self.events = [
            {"event": "diameter.peer.connect_failed", "peer": {"id": "external-hss"}},
            {"event": "diameter.peer.reconnect_scheduled", "peer": {"id": "external-hss"},
             "connection": {"timer_kind": "tc", "timing_kind": "exact",
                            "delay_min_ms": 30000, "delay_max_ms": 30000}},
        ]
        self.observation = {"source": "independent-hss", "transport_refused": True,
                            "peer_admitted": False, "tc_ms": 30000}

    def check(self, complete=True, transport="tcp"):
        return oracles.outbound_connect_failure([], self.packets, self.events, self.observation,
                                                self.endpoints, complete, transport)

    def test_refused_connection_retries_after_tc(self):
        self.assertEqual(self.check(), "passed")
        self.assertNotEqual(self.check(False), "passed")

    def test_missing_refusal_retry_or_peer_up_cannot_pass(self):
        refusal = self.packets.pop(1)
        self.assertNotEqual(self.check(), "passed")
        self.packets.insert(1, refusal)
        self.packets[-1]["timestamp_us"] = 2000000
        self.assertNotEqual(self.check(), "passed")
        self.packets[-1]["timestamp_us"] = 31100000
        self.events.append({"event": "diameter.peer.up", "peer": {"id": "external-hss"}})
        self.assertNotEqual(self.check(), "passed")

    def test_sctp_refusal_uses_observed_abort(self):
        for packet, kind in zip(self.packets, (1, 6, 1)):
            packet["chunk_type"] = kind
            packet["flags"] = 0
        self.assertEqual(self.check(transport="sctp"), "passed")
        self.packets[1]["chunk_type"] = None
        self.assertNotEqual(self.check(transport="sctp"), "passed")


class OutboundIdentityMismatchOracleTests(unittest.TestCase):
    def setUp(self):
        fixture = OutboundCapabilitiesTimeoutOracleTests()
        fixture.setUp()
        self.endpoints = fixture.endpoints
        cer = fixture.headers[0]
        cea = dict(cer, src=cer["dst"], dst=cer["src"], src_port=cer["dst_port"],
                   dst_port=cer["src_port"], timestamp_us=1200000,
                   header=cer["header"][:4] + b"\x00" + cer["header"][5:])
        self.headers = [cer, cea]
        self.packets = [
            {"src": self.endpoints["dsc"], "dst": self.endpoints["hss"],
             "src_port": 3869, "dst_port": 2001, "flags": 0x11, "timestamp_us": 1300000},
            {"src": self.endpoints["dsc"], "dst": self.endpoints["hss"],
             "src_port": 3870, "dst_port": 2001, "flags": 0x02, "timestamp_us": 31300000},
        ]
        self.events = [
            {"event": "diameter.peer.admission_rejected", "peer": {"id": "external-hss"},
             "reason": {"category": "identity_mismatch"}},
            {"event": "diameter.peer.reconnect_scheduled", "peer": {"id": "external-hss"},
             "connection": {"timer_kind": "tc", "timing_kind": "exact",
                            "delay_min_ms": 30000, "delay_max_ms": 30000}},
        ]
        self.observation = {"source": "independent-hss", "result_code": 2001, "peer_admitted": False,
                            "transport_closed": True, "host_matches": False, "realm_matches": True,
                            "tc_ms": 30000}

    def check(self, scenario="host", complete=True, transport="tcp"):
        return oracles.outbound_identity_mismatch(self.headers, self.packets, self.events,
                                                   self.observation, self.endpoints, scenario,
                                                   complete, transport)

    def test_host_and_realm_mismatch_close_and_retry(self):
        self.assertEqual(self.check(), "passed")
        self.observation.update(host_matches=True, realm_matches=False)
        self.assertEqual(self.check("realm"), "passed")
        self.assertNotEqual(self.check("host"), "passed")

    def test_incomplete_capture_admission_or_missing_retry_fails(self):
        self.assertNotEqual(self.check(complete=False), "passed")
        self.events.append({"event": "diameter.peer.up", "peer": {"id": "external-hss"}})
        self.assertNotEqual(self.check(), "passed")
        self.events.pop()
        self.packets.pop()
        self.assertNotEqual(self.check(), "passed")

    def test_answer_correlation_and_close_are_required(self):
        answer = self.headers[1]["header"]
        self.headers[1]["header"] = answer[:-4] + (999).to_bytes(4, "big")
        self.assertNotEqual(self.check(), "passed")
        self.headers[1]["header"] = answer
        self.packets[0]["timestamp_us"] = 1100000
        self.assertNotEqual(self.check(), "passed")

    def test_sctp_control_metadata_is_required(self):
        self.packets[0].update(chunk_type=6, flags=0)
        self.packets[1].update(chunk_type=1, flags=0)
        self.assertEqual(self.check(transport="sctp"), "passed")
        self.packets[0]["chunk_type"] = None
        self.assertNotEqual(self.check(transport="sctp"), "passed")


class SctpCapabilitiesTimeoutOracleTests(unittest.TestCase):
    def setUp(self):
        fixture = RelayOracleTests()
        fixture.setUp()
        self.endpoints = fixture.endpoints
        mme, dsc = self.endpoints["mme"], self.endpoints["dsc"]

        def packet(source, target, sport, dport, chunk, time):
            return {"src": source, "dst": target, "src_port": sport, "dst_port": dport,
                    "chunk_type": chunk, "flags": 0, "timestamp_us": time}

        self.packets = [
            packet(mme, dsc, 2001, 3868, 1, 1000000),
            packet(dsc, mme, 3868, 2001, 2, 1001000),
            packet(mme, dsc, 2001, 3868, 10, 1002000),
            packet(dsc, mme, 3868, 2001, 11, 1003000),
            packet(dsc, mme, 3868, 2001, 6, 6003000),
        ]
        self.events = [{"event": "diameter.peer.capx_timeout", "peer": {"direction": "inbound"},
                        "reason": {"deadline_ms": 5000}}]
        self.observation = {"source": "independent-mme", "transport_closed": True,
                            "no_cer_sent": True, "peer_admitted": False,
                            "deadline_met": True, "deadline_ms": 5000}

    def check(self):
        return oracles.inbound_capabilities_timeout(
            [], self.packets, self.events, self.observation, self.endpoints, True, "sctp")

    def test_inbound_association_times_out_after_cookie_ack(self):
        self.assertEqual(self.check(), "passed")
        self.packets[-1]["timestamp_us"] -= 1
        self.assertNotEqual(self.check(), "passed")

    def test_missing_cookie_or_unknown_control_does_not_pass(self):
        self.packets[2]["chunk_type"] = None
        self.assertNotEqual(self.check(), "passed")
        self.packets[2]["chunk_type"] = 10
        self.packets[3]["chunk_type"] = 2
        self.assertNotEqual(self.check(), "passed")

    def test_sack_and_heartbeat_are_allowed_but_repeated_handshake_is_not(self):
        extra = dict(self.packets[3], chunk_type=3, timestamp_us=1004000)
        self.packets.insert(4, extra)
        self.assertEqual(self.check(), "passed")
        extra["chunk_type"] = 1
        self.assertNotEqual(self.check(), "passed")

    def test_ack_or_complete_alone_does_not_prove_closure(self):
        for kind in (8, 14):
            self.packets[-1]["chunk_type"] = kind
            self.assertNotEqual(self.check(), "passed")


class SctpOutboundCapabilitiesTimeoutOracleTests(unittest.TestCase):
    def setUp(self):
        tcp = OutboundCapabilitiesTimeoutOracleTests()
        tcp.setUp()
        self.endpoints = tcp.endpoints
        self.headers = tcp.headers
        self.events = tcp.events
        self.observation = tcp.observation
        client, server = self.endpoints["dsc"], self.endpoints["hss"]

        def packet(source, target, sport, dport, chunk, timestamp):
            return {"src": source, "dst": target, "src_port": sport, "dst_port": dport,
                    "chunk_type": chunk, "flags": 0, "timestamp_us": timestamp}

        self.packets = [
            packet(client, server, 3869, 2001, 1, 1000000),
            packet(server, client, 2001, 3869, 2, 1001000),
            packet(client, server, 3869, 2001, 10, 1002000),
            packet(server, client, 2001, 3869, 11, 1003000),
            packet(client, server, 3869, 2001, 0, 1100000),
            packet(server, client, 2001, 3869, 3, 1200000),
            packet(client, server, 3869, 2001, 6, 6100000),
        ]

    def check(self, complete=True):
        return oracles.outbound_capabilities_timeout(
            self.headers, self.packets, self.events, self.observation, self.endpoints, complete, "sctp")

    def test_unanswered_cer_closes_and_schedules_retry(self):
        self.assertEqual(self.check(), "passed")
        self.assertNotEqual(self.check(False), "passed")
        self.packets[-1]["timestamp_us"] -= 1
        self.assertNotEqual(self.check(), "passed")

    def test_missing_control_or_wrong_close_cannot_pass(self):
        self.packets[5]["chunk_type"] = None
        self.assertNotEqual(self.check(), "passed")
        self.packets[5]["chunk_type"] = 3
        self.packets[-1]["chunk_type"] = 8
        self.assertNotEqual(self.check(), "passed")


class CapabilitiesOracleTests(unittest.TestCase):
    def setUp(self):
        fixture = RelayOracleTests()
        fixture.setUp()
        self.endpoints = fixture.endpoints
        self.headers = []
        for index, role in enumerate(("mme", "hss"), 1):
            peer, dsc = self.endpoints[role], self.endpoints["dsc"]
            for source, target, flags, sport, dport in (
                    (peer, dsc, 0x80, 2001, 3868 + index),
                    (dsc, peer, 0, 3868 + index, 2001)):
                self.headers.append({
                    "src": source, "dst": target, "src_port": sport, "dst_port": dport,
                    "header": (b"\x01\x00\x00\x14" + bytes([flags]) + (257).to_bytes(3, "big")
                               + struct.pack("!III", 0, 100 + index, 200 + index)),
                })
        self.events = [{"event": "diameter.peer.up", "peer": {"id": peer}}
                       for peer in ("external-mme", "external-hss")]
        self.observation = {
            "source": "independent-mme-hss", "mme_result_code": 2001, "hss_result_code": 2001,
            "identities_match": True, "mme_s6a_advertised": True, "hss_s6a_advertised": True,
            "dsc_relay_advertised": True,
        }

    def check(self):
        return oracles.capabilities(self.headers, self.events, self.observation, self.endpoints)

    def test_both_peers_exchange_and_are_admitted(self):
        self.assertEqual(self.check(), "passed")

    def test_missing_peer_or_wrong_capabilities_do_not_pass(self):
        self.headers.pop()
        self.assertNotEqual(self.check(), "passed")
        self.observation["dsc_relay_advertised"] = False
        self.assertNotEqual(self.check(), "passed")

    def test_both_peer_up_events_are_required(self):
        self.events.pop()
        self.assertNotEqual(self.check(), "passed")


class StructuredLoggingOracleTests(unittest.TestCase):
    def setUp(self):
        fixture = RelayOracleTests()
        fixture.setUp()
        self.endpoints = fixture.endpoints
        self.headers = []
        for index, role in enumerate(("mme", "hss"), 1):
            peer, dsc = self.endpoints[role], self.endpoints["dsc"]
            exchanges = (
                ((peer, dsc, 0x80, 2001, 3868 + index),
                 (dsc, peer, 0, 3868 + index, 2001))
                if role == "mme" else
                ((dsc, peer, 0x80, 3870, 2001),
                 (peer, dsc, 0, 2001, 3870))
            )
            for source, target, flags, sport, dport in exchanges:
                self.headers.append({
                    "src": source, "dst": target, "src_port": sport, "dst_port": dport,
                    "timestamp": 1767225631,
                    "header": (b"\x01\x00\x00\x14" + bytes([flags]) + (257).to_bytes(3, "big")
                               + struct.pack("!III", 0, 100 + index, 200 + index)),
                })
        self.observation = {
            "source": "independent-mme-hss",
            "capabilities": {
                "source": "independent-mme-hss", "mme_result_code": 2001, "hss_result_code": 2001,
                "identities_match": True, "mme_s6a_advertised": True,
                "hss_s6a_advertised": True, "dsc_relay_advertised": True,
            },
            "ulr": {"source": "independent-mme-hss", "result_code": 2001,
                    "request_avps_preserved": True, "answer_avps_preserved": True,
                    "end_to_end_id": 0x1234},
            "air": {"source": "independent-mme-hss", "result_code": 2001,
                    "request_avps_preserved": True, "answer_avps_preserved": True,
                    "end_to_end_id": 0x1235},
            "unknown_peer": {"source": "independent-unknown", "result_code": 3010,
                             "transport_closed": True, "peer_admitted": False,
                             "end_to_end_id": 0x4321},
        }
        self.raw_events = []
        for index, role in enumerate(("mme", "hss")):
            peer = self.endpoints[role]
            event = interop_log_schema_tests.event("diameter.peer.up", "info")
            event["ts"] = "2026-01-01T00:00:31.100000Z"
            event["peer"]["id"] = "external-" + role
            event["transport"]["remote_address"] = ".".join(str(item) for item in peer)
            self.raw_events.append(event)
        for command, end in ((316, 0x1234), (318, 0x1235)):
            self.headers.extend([
                self.dia_header(self.endpoints["mme"], self.endpoints["dsc"], 0xC0, command, 101, end),
                self.dia_header(self.endpoints["dsc"], self.endpoints["hss"], 0xC0, command, 201, end),
                self.dia_header(self.endpoints["hss"], self.endpoints["dsc"], 0x40, command, 201, end),
                self.dia_header(self.endpoints["dsc"], self.endpoints["mme"], 0x40, command, 101, end),
            ])
            for event_name in ("diameter.routing.selected", "diameter.routing.forwarded"):
                level = "debug"
                event = interop_log_schema_tests.event(event_name, level)
                event["ts"] = "2026-01-01T00:00:31.200000Z"
                event["msg"].update(command_code=command, application_id=16777251,
                                    end_to_end_id=end, hop_by_hop_id=101,
                                    route_peer_id="external-hss")
                self.raw_events.append(event)
        unknown = b"\xc0\x00\x02\x63"
        self.headers.extend([
            self.dia_header(unknown, self.endpoints["dsc"], 0x80, 257, 303, 0x4321, 0),
            self.dia_header(self.endpoints["dsc"], unknown, 0x20, 257, 303, 0x4321, 0),
        ])
        event = interop_log_schema_tests.event("diameter.peer.admission_rejected", "warning")
        event["ts"] = "2026-01-01T00:00:31.300000Z"
        event["reason"]["category"] = "unknown_address"
        event["transport"]["remote_address"] = "192.0.2.99"
        self.raw_events.append(event)
        start = datetime.datetime(2026, 1, 1, tzinfo=datetime.timezone.utc)
        end = start + datetime.timedelta(minutes=1)
        self.events = [results.SANITIZER.sanitize_event(event, start, end)
                       for event in self.raw_events]

    def dia_header(self, source, target, flags, command, hop, end, app=16777251):
        if source == self.endpoints["dsc"]:
            source_port = 3869 if target == self.endpoints["hss"] else 3868
            target_port = 2001
        elif target == self.endpoints["dsc"]:
            source_port = 2001
            target_port = 3869 if source == self.endpoints["hss"] else 3868
        else:
            source_port, target_port = 2001, 2001
        return {
            "src": source, "dst": target, "src_port": source_port, "dst_port": target_port,
            "timestamp": 1767225631,
            "header": (b"\x01\x00\x00\x14" + bytes([flags]) + command.to_bytes(3, "big")
                       + struct.pack("!III", app, hop, end)),
        }

    def check(self):
        return oracles.structured_logging(
            self.headers, self.events, self.raw_events, self.observation, self.endpoints,
            {"mme": "mme", "hss": "dsc"},
        )

    def test_connection_relay_and_unknown_rejection_events_match_capture(self):
        for event in self.raw_events:
            interop_log_schema_tests.SCHEMA.validate_event(event)
        self.assertEqual(self.check(), "passed")

    def test_missing_or_unreferenced_f4_events_do_not_pass(self):
        self.events.pop()
        self.assertNotEqual(self.check(), "passed")
        self.events.append({"event": "diameter.peer.up", "peer": {"id": "external-hss"},
                            "transport": {"remote_address": "192.0.2.31"}})
        self.assertNotEqual(self.check(), "passed")

    def test_rejection_event_must_identify_the_unknown_capture_source(self):
        self.raw_events[-1]["transport"]["remote_address"] = "192.0.2.20"
        self.assertNotEqual(self.check(), "passed")

    def test_invalid_f4_observation_and_t_flag_cannot_pass(self):
        self.observation["unknown_peer"]["result_code"] = 2001
        self.assertNotEqual(self.check(), "passed")
        self.observation["unknown_peer"]["result_code"] = 3010
        header = bytearray(self.headers[2]["header"])
        header[4] |= 0x10
        self.headers[2]["header"] = bytes(header)
        self.assertNotEqual(self.check(), "passed")


class OutboundCapabilitiesOracleTests(unittest.TestCase):
    def setUp(self):
        fixture = CapabilitiesOracleTests()
        fixture.setUp()
        self.endpoints = fixture.endpoints
        hss, dsc = self.endpoints["hss"], self.endpoints["dsc"]
        request = dict(fixture.headers[2], src=dsc, dst=hss, src_port=3869, dst_port=2001)
        answer = dict(fixture.headers[3], src=hss, dst=dsc, src_port=2001, dst_port=3869)
        self.headers = [request, answer]
        self.events = [{"event": "diameter.peer.connecting", "peer": {"id": "external-hss"}},
                       {"event": "diameter.peer.up", "peer": {"id": "external-hss"}}]
        self.observation = {"source": "independent-hss", "result_code": 2001,
                            "identities_match": True, "capabilities_match": True,
                            "host_ip_matches_local_bind": True}

    def check(self):
        return oracles.outbound_capabilities(self.headers, self.events, self.observation, self.endpoints, 2001)

    def test_outbound_connection_and_local_bind(self):
        self.assertEqual(self.check(), "passed")

    def test_mismatch_unordered_events_or_absent_answer_fail(self):
        self.observation["host_ip_matches_local_bind"] = False
        self.assertNotEqual(self.check(), "passed")
        self.observation["host_ip_matches_local_bind"] = True
        self.events.reverse()
        self.assertNotEqual(self.check(), "passed")
        self.events.reverse()
        self.headers.pop()
        self.assertNotEqual(self.check(), "passed")

    def test_outbound_port_must_match_config(self):
        self.assertNotEqual(oracles.outbound_capabilities(self.headers, self.events, self.observation,
                                                          self.endpoints, 2002), "passed")


class LifecycleOracleTests(unittest.TestCase):
    def setUp(self):
        fixture = CapabilitiesOracleTests()
        fixture.setUp()
        self.endpoints = fixture.endpoints
        self.headers = fixture.headers
        self.events = fixture.events

    def set_command(self, command):
        for item in self.headers:
            header = bytearray(item["header"])
            header[5:8] = command.to_bytes(3, "big")
            item["header"] = bytes(header)

    def test_watchdog_exchange_and_healthy_peers(self):
        self.set_command(280)
        self.events = [{"event": "diameter.peer.up", "peer": {"id": peer}}
                       for peer in ("external-mme", "external-hss")]
        observation = {"source": "independent-mme-hss", "mme_result_code": 2001,
                       "hss_result_code": 2001, "peers_healthy": True}
        self.assertEqual(oracles.watchdog(self.headers, self.events, observation, self.endpoints), "passed")
        self.events.append({"event": "diameter.peer.watchdog", "peer": {"id": "external-hss"},
                            "state": {"from": "okay", "to": "suspect"}})
        self.assertNotEqual(oracles.watchdog(self.headers, self.events, observation, self.endpoints), "passed")
        self.events[-1]["state"] = {}
        self.assertNotEqual(oracles.watchdog(self.headers, self.events, observation, self.endpoints), "passed")
        self.events.pop()
        self.headers.pop()
        self.assertNotEqual(oracles.watchdog(self.headers, self.events, observation, self.endpoints), "passed")

    def test_disconnect_requires_close_and_other_peer_health(self):
        self.set_command(282)
        self.headers = self.headers[:2]
        self.events = [{"event": "diameter.peer.dpr_received", "peer": {"id": "external-mme"}},
                       {"event": "diameter.peer.down", "peer": {"id": "external-mme"}}]
        observation = {"source": "independent-mme-hss", "mme_result_code": 2001,
                       "mme_closed": True, "hss_healthy": True}
        self.assertEqual(oracles.disconnect(self.headers, self.events, observation, self.endpoints), "passed")
        observation["hss_healthy"] = False
        self.assertNotEqual(oracles.disconnect(self.headers, self.events, observation, self.endpoints), "passed")

    def test_multiple_watchdog_intervals_are_allowed(self):
        self.set_command(280)
        repeat = []
        for item in self.headers:
            copy = dict(item)
            header = bytearray(copy["header"])
            struct.pack_into("!II", header, 12, 999, 1000)
            copy["header"] = bytes(header)
            repeat.append(copy)
        self.headers += repeat
        self.events = [{"event": "diameter.peer.up", "peer": {"id": peer}}
                       for peer in ("external-mme", "external-hss")]
        observation = {"source": "independent-mme-hss", "mme_result_code": 2001,
                       "hss_result_code": 2001, "peers_healthy": True}
        self.assertEqual(oracles.watchdog(self.headers, self.events, observation, self.endpoints), "passed")


class WatchdogFailureOracleTests(unittest.TestCase):
    def setUp(self):
        fixture = RelayOracleTests()
        fixture.setUp()
        self.endpoints = fixture.endpoints
        dsc, hss = self.endpoints["dsc"], self.endpoints["hss"]
        request = message(dsc, hss, True, 101)
        request.update(src_port=3869, dst_port=2001, timestamp_us=1767225631000000)
        header = bytearray(request["header"])
        header[4] = 0x80
        header[5:8] = (280).to_bytes(3, "big")
        header[8:12] = bytes(4)
        request["header"] = bytes(header)
        self.headers = [request]
        self.packets = [
            {"src": dsc, "dst": hss, "src_port": 3869, "dst_port": 2001,
             "flags": 0x11, "timestamp_us": 1767225643000000},
            {"src": dsc, "dst": hss, "src_port": 3870, "dst_port": 2001,
             "flags": 0x02, "timestamp_us": 1767225649000000},
        ]
        self.events = [
            {"ts": "2026-01-01T00:00:37Z", "event": "diameter.peer.watchdog",
             "peer": {"id": "external-hss"}, "state": {"from": "okay", "to": "suspect"}},
            {"ts": "2026-01-01T00:00:43Z", "event": "diameter.peer.watchdog",
             "peer": {"id": "external-hss"}, "state": {"from": "suspect", "to": "down"}},
            {"ts": "2026-01-01T00:00:43Z", "event": "diameter.peer.reconnect_scheduled",
             "peer": {"id": "external-hss"},
             "connection": {"timer_kind": "tw", "timing_kind": "bounded",
                            "delay_min_ms": 4000, "delay_max_ms": 8000}},
            {"ts": "2026-01-01T00:00:43Z", "event": "diameter.peer.down",
             "peer": {"id": "external-hss"}},
        ]
        self.observation = {"source": "independent-mme-hss", "no_dwa_sent": True,
                            "transport_closed": True, "mme_healthy": True,
                            "idle_before_dwr": True, "idle_since_us": 1767225625000000, "tw_ms": 6000}

    def check(self, complete=True):
        return oracles.watchdog_failure(self.headers, self.packets, self.events,
                                        self.observation, self.endpoints, complete, "tcp")

    def test_silent_outbound_peer_transitions_and_retries(self):
        self.assertEqual(self.check(), "passed")
        self.assertNotEqual(self.check(False), "passed")

    def test_answer_or_other_traffic_on_same_connection_fails(self):
        req = self.headers[0]
        answer = dict(req, src=req["dst"], dst=req["src"], src_port=req["dst_port"],
                      dst_port=req["src_port"],
                      header=req["header"][:4] + b"\x00" + req["header"][5:])
        self.headers.append(answer)
        self.assertNotEqual(self.check(), "passed")

    def test_transition_order_and_timer_bounds_are_required(self):
        self.observation["idle_since_us"] += 3000000
        self.assertNotEqual(self.check(), "passed")
        self.observation["idle_since_us"] -= 3000000
        self.events[1]["state"]["from"] = "okay"
        self.assertNotEqual(self.check(), "passed")
        self.events[1]["state"]["from"] = "suspect"
        self.events[1]["ts"] = "2026-01-01T00:00:39Z"
        self.assertNotEqual(self.check(), "passed")
        self.events[1]["ts"] = "2026-01-01T00:00:43Z"
        self.events[-2]["connection"]["timer_kind"] = "tc"
        self.assertNotEqual(self.check(), "passed")

    def test_connection_must_close_at_down(self):
        self.packets[0]["timestamp_us"] -= 3000000
        self.assertNotEqual(self.check(), "passed")
        self.packets[0]["timestamp_us"] += 3000000
        self.packets[0]["src"], self.packets[0]["dst"] = self.packets[0]["dst"], self.packets[0]["src"]
        self.packets[0]["src_port"], self.packets[0]["dst_port"] = (
            self.packets[0]["dst_port"], self.packets[0]["src_port"])
        self.assertNotEqual(self.check(), "passed")

    def test_retry_must_be_observed_within_tw_bounds(self):
        self.packets.pop()
        self.assertNotEqual(self.check(), "passed")
        self.packets.append({"src": self.endpoints["dsc"], "dst": self.endpoints["hss"],
                             "src_port": 3870, "dst_port": 2001, "flags": 0x02,
                             "timestamp_us": 1767225644000000})
        self.assertNotEqual(self.check(), "passed")
        self.packets[-1]["timestamp_us"] = 1767225649000000
        self.packets[-1]["dst_port"] = 2002
        self.assertNotEqual(self.check(), "passed")

    def test_sctp_failure_requires_known_abort_or_shutdown(self):
        self.packets[0]["chunk_type"] = 6
        self.packets[0]["flags"] = 0
        self.packets[1]["chunk_type"] = 1
        self.packets[1]["flags"] = 0
        check = lambda: oracles.watchdog_failure(
            self.headers, self.packets, self.events, self.observation, self.endpoints, True, "sctp")
        self.assertEqual(check(), "passed")
        self.packets[0]["chunk_type"] = None
        self.assertNotEqual(check(), "passed")
        self.packets[0]["chunk_type"] = 8
        self.assertNotEqual(check(), "passed")

    def test_other_diameter_traffic_during_idle_invalidates_evidence(self):
        other = dict(self.headers[0], timestamp_us=1767225627000000)
        self.headers.insert(0, other)
        self.assertNotEqual(self.check(), "passed")


class DisconnectCauseOracleTests(unittest.TestCase):
    def setUp(self):
        fixture = RelayOracleTests()
        fixture.setUp()
        self.endpoints = fixture.endpoints

    def evidence(self, role, cause):
        peer, dsc = self.endpoints[role], self.endpoints["dsc"]
        request = message(peer, dsc, True, 101)
        request.update(src_port=2001, dst_port=3869, timestamp_us=1767225631000000)
        header = bytearray(request["header"])
        header[4] = 0x80
        header[5:8] = (282).to_bytes(3, "big")
        header[8:12] = bytes(4)
        request["header"] = bytes(header)
        answer = dict(request, src=dsc, dst=peer, src_port=3869, dst_port=2001,
                      timestamp_us=1767225631100000,
                      header=bytes(header[:4] + b"\x00" + header[5:]))
        packets = [{"src": dsc, "dst": peer, "src_port": 3869, "dst_port": 2001,
                    "flags": 0x11, "timestamp_us": 1767225631200000}]
        peer_id = "external-mme" if role == "mme" else "external-hss"
        events = [{"event": "diameter.peer.dpr_received", "peer": {"id": peer_id},
                   "reason": {"disconnect_cause": cause}}]
        observation = {"source": "independent-mme-hss", "disconnect_cause": cause,
                       "result_code": 2001, "transport_closed": True, "other_peer_healthy": True}
        if role == "hss":
            events.append({"event": "diameter.peer.reconnect_scheduled", "peer": {"id": peer_id},
                           "connection": {"timer_kind": "tc", "timing_kind": "exact",
                                          "delay_min_ms": 30000, "delay_max_ms": 30000}})
            packets.append({"src": dsc, "dst": peer, "src_port": 3870, "dst_port": 2001,
                            "flags": 0x02, "timestamp_us": 1767225661200000})
            observation["tc_ms"] = 30000
        events.append({"event": "diameter.peer.down", "peer": {"id": peer_id}})
        return [request, answer], packets, events, observation

    def test_all_defined_causes_on_inbound_and_outbound_peers(self):
        for role in ("mme", "hss"):
            for cause in (0, 1, 2):
                with self.subTest(role=role, cause=cause):
                    headers, packets, events, observation = self.evidence(role, cause)
                    self.assertEqual(oracles.disconnect_cause(headers, packets, events, observation,
                                                               self.endpoints, role, cause, True, "tcp"),
                                     "passed")

    def test_missing_cause_close_or_retry_fails(self):
        headers, packets, events, observation = self.evidence("hss", 1)
        check = lambda: oracles.disconnect_cause(headers, packets, events, observation,
                                                 self.endpoints, "hss", 1, True, "tcp")
        events[0]["reason"]["disconnect_cause"] = 2
        self.assertNotEqual(check(), "passed")
        events[0]["reason"]["disconnect_cause"] = 1
        packets.pop()
        self.assertNotEqual(check(), "passed")
        packets.clear()
        self.assertNotEqual(check(), "passed")

    def test_inbound_must_not_schedule_or_initiate_reconnect(self):
        headers, packets, events, observation = self.evidence("mme", 0)
        check = lambda: oracles.disconnect_cause(headers, packets, events, observation,
                                                 self.endpoints, "mme", 0, True, "tcp")
        events.append({"event": "diameter.peer.reconnect_scheduled", "peer": {"id": "external-mme"}})
        self.assertNotEqual(check(), "passed")
        events.pop()
        packets.append({"src": self.endpoints["dsc"], "dst": self.endpoints["mme"],
                        "src_port": 3870, "dst_port": 2001, "flags": 0x02,
                        "timestamp_us": 1767225632200000})
        self.assertNotEqual(check(), "passed")

    def test_incomplete_capture_or_wrong_exchange_cannot_pass(self):
        headers, packets, events, observation = self.evidence("mme", 2)
        self.assertNotEqual(oracles.disconnect_cause(headers, packets, events, observation, self.endpoints,
                                                     "mme", 2, False, "tcp"), "passed")
        headers[1]["header"] = headers[1]["header"][:-4] + (999).to_bytes(4, "big")
        self.assertNotEqual(oracles.disconnect_cause(headers, packets, events, observation, self.endpoints,
                                                     "mme", 2, True, "tcp"), "passed")

    def test_disconnect_sctp_requires_control_metadata(self):
        headers, packets, events, observation = self.evidence("hss", 2)
        packets[0].update(chunk_type=6, flags=0)
        packets[1].update(chunk_type=1, flags=0)
        check = lambda: oracles.disconnect_cause(headers, packets, events, observation,
                                                 self.endpoints, "hss", 2, True, "sctp")
        self.assertEqual(check(), "passed")
        packets[0]["chunk_type"] = None
        self.assertNotEqual(check(), "passed")

    def test_old_closed_flow_cannot_prove_disconnect(self):
        headers, packets, events, observation = self.evidence("mme", 0)
        packets.insert(0, dict(packets[0], timestamp_us=1767225630000000))
        self.assertNotEqual(oracles.disconnect_cause(headers, packets, events, observation, self.endpoints,
                                                     "mme", 0, True, "tcp"), "passed")


class ShutdownOracleTests(unittest.TestCase):
    def setUp(self):
        fixture = RelayOracleTests()
        fixture.setUp()
        self.endpoints = fixture.endpoints
        dsc, mme, hss = (self.endpoints[key] for key in ("dsc", "mme", "hss"))

        def dpr(peer, port, end, timestamp):
            item = message(dsc, peer, True, 101 + end)
            item.update(src_port=port, dst_port=2001, timestamp_us=timestamp)
            header = bytearray(item["header"])
            header[4] = 0x80
            header[5:8] = (282).to_bytes(3, "big")
            header[8:12] = bytes(4)
            struct.pack_into("!I", header, 16, end)
            item["header"] = bytes(header)
            return item

        mme_dpr = dpr(mme, 3868, 1, 1767225631000000)
        hss_dpr = dpr(hss, 3869, 2, 1767225631100000)
        hss_dpa = dict(hss_dpr, src=hss, dst=dsc, src_port=2001, dst_port=3869,
                       timestamp_us=1767225631200000,
                       header=hss_dpr["header"][:4] + b"\x00" + hss_dpr["header"][5:])
        self.headers = [mme_dpr, hss_dpr, hss_dpa]
        self.packets = [
            {"src": dsc, "dst": hss, "src_port": 3869, "dst_port": 2001,
             "flags": 0x11, "timestamp_us": 1767225631300000},
            {"src": dsc, "dst": mme, "src_port": 3868, "dst_port": 2001,
             "flags": 0x11, "timestamp_us": 1767225633000000},
        ]
        self.events = [
            {"ts": "2026-01-01T00:00:30.900000Z", "event": "node.shutdown_started"},
            {"ts": "2026-01-01T00:00:31Z", "event": "diameter.peer.dpr_sent",
             "peer": {"id": "external-mme"}, "reason": {"disconnect_cause": 2}},
            {"ts": "2026-01-01T00:00:31.100000Z", "event": "diameter.peer.dpr_sent",
             "peer": {"id": "external-hss"}, "reason": {"disconnect_cause": 2}},
            {"ts": "2026-01-01T00:00:31.300000Z", "event": "diameter.peer.down",
             "peer": {"id": "external-hss"}},
            {"ts": "2026-01-01T00:00:33Z", "event": "diameter.peer.dpa_timeout",
             "peer": {"id": "external-mme"}, "reason": {"deadline_ms": 2000}},
            {"ts": "2026-01-01T00:00:33Z", "event": "diameter.peer.down",
             "peer": {"id": "external-mme"}},
        ]
        self.observation = {"source": "independent-mme-hss", "mme_disconnect_cause": 2,
                            "hss_disconnect_cause": 2, "hss_result_code": 2001,
                            "mme_no_dpa": True, "mme_closed": True, "hss_closed": True,
                            "shutdown_completed": True, "only_two_connected": True,
                            "dpa_timeout_ms": 2000}

    def check(self, complete=True, transport="tcp"):
        return oracles.shutdown(self.headers, self.packets, self.events, self.observation,
                                self.endpoints, complete, transport)

    def test_concurrent_dprs_and_independent_dpa_deadline(self):
        self.assertEqual(self.check(), "passed")
        self.assertNotEqual(self.check(False), "passed")

    def test_sequential_dpr_or_early_timeout_cannot_pass(self):
        self.headers[1]["timestamp_us"] += 2000000
        self.assertNotEqual(self.check(), "passed")
        self.headers[1]["timestamp_us"] -= 2000000
        self.packets[-1]["timestamp_us"] -= 1000000
        self.assertNotEqual(self.check(), "passed")

    def test_unanswered_peer_must_not_send_dpa_and_retries_are_forbidden(self):
        mme = self.headers[0]
        self.headers.append(dict(mme, src=mme["dst"], dst=mme["src"],
                                 src_port=mme["dst_port"], dst_port=mme["src_port"],
                                 timestamp_us=mme["timestamp_us"] + 100000,
                                 header=mme["header"][:4] + b"\x00" + mme["header"][5:]))
        self.assertNotEqual(self.check(), "passed")
        self.headers.pop()
        self.events.append({"ts": "2026-01-01T00:00:33Z", "event": "diameter.peer.reconnect_scheduled",
                            "peer": {"id": "external-hss"}})
        self.assertNotEqual(self.check(), "passed")

    def test_matching_cause_and_deadline_events_are_required(self):
        self.events[1]["reason"]["disconnect_cause"] = 1
        self.assertNotEqual(self.check(), "passed")
        self.events[1]["reason"]["disconnect_cause"] = 2
        self.events[4]["reason"]["deadline_ms"] = 1000
        self.assertNotEqual(self.check(), "passed")
        self.events[4]["reason"]["deadline_ms"] = 2000
        self.events[3]["ts"] = "2026-01-01T00:00:29Z"
        self.assertNotEqual(self.check(), "passed")

    def test_extra_peer_or_sctp_without_control_metadata_fails(self):
        self.events.append({"ts": "2026-01-01T00:00:31Z", "event": "diameter.peer.dpr_sent",
                            "peer": {"id": "external-hss-alt"}, "reason": {"disconnect_cause": 2}})
        self.assertNotEqual(self.check(), "passed")
        self.events.pop()
        for packet in self.packets:
            packet["chunk_type"] = 6
            packet["flags"] = 0
        self.assertEqual(self.check(transport="sctp"), "passed")
        self.packets[0]["chunk_type"] = None
        self.assertNotEqual(self.check(transport="sctp"), "passed")


class EndToEndOracleTests(unittest.TestCase):
    def setUp(self):
        fixture = RelayOracleTests()
        fixture.setUp()
        self.endpoints = fixture.endpoints
        caps = CapabilitiesOracleTests()
        caps.setUp()
        self.headers = [dict(item, timestamp_us=1767225630000000) for item in caps.headers]
        self.events = [dict(event, ts="2026-01-01T00:00:30Z") for event in caps.events]
        self.capabilities = caps.observation
        self.observations = []
        for index, (command, seconds) in enumerate(((316, 31), (318, 32), (316, 38)), 1):
            end = 0x1234 + index
            observation = dict(fixture.observation, end_to_end_id=end)
            self.observations.append(observation)
            for item in fixture.headers:
                header = bytearray(item["header"])
                header[5:8] = command.to_bytes(3, "big")
                struct.pack_into("!I", header, 16, end)
                peer = item["src"] if item["src"] != self.endpoints["dsc"] else item["dst"]
                dsc_port = 3869 if peer == self.endpoints["mme"] else (3871 if index == 3 else 3870)
                ports = (dsc_port, 2001) if item["src"] == self.endpoints["dsc"] else (2001, dsc_port)
                self.headers.append(dict(item, header=bytes(header), src_port=ports[0], dst_port=ports[1],
                                         timestamp_us=(1767225600 + seconds) * 1000000))
            for event in fixture.events:
                self.events.append(dict(event, ts=f"2026-01-01T00:00:{seconds:02d}Z",
                                        msg=dict(event["msg"], command_code=command, end_to_end_id=end)))
        recovered = dict(caps.headers[2], dst_port=3871, timestamp_us=1767225635000000)
        recovered_answer = dict(caps.headers[3], src_port=3871, timestamp_us=1767225635000000)
        self.headers.extend([recovered, recovered_answer])
        alarm = {"alarm_type": "peer_down", "alarm_object_kind": "peer",
                 "alarm_object_id": "external-hss", "alarm_replayed": False}
        self.events.extend([
            {"ts": "2026-01-01T00:00:33Z", "event": "diameter.peer.down",
             "peer": {"id": "external-hss"}},
            {"ts": "2026-01-01T00:00:34Z", "event": "alarm.raised", "details": alarm},
            {"ts": "2026-01-01T00:00:36Z", "event": "diameter.peer.up",
             "peer": {"id": "external-hss"}},
            {"ts": "2026-01-01T00:00:37Z", "event": "alarm.cleared", "details": alarm},
        ])
        self.headers.sort(key=lambda item: item["timestamp_us"])
        self.events.sort(key=lambda event: event["ts"])
        self.observation = {
            "capabilities": self.capabilities, "ulr": self.observations[0], "air": self.observations[1],
            "recovered_ulr": self.observations[2],
            "alarm": {"source": "independent-mme-hss", "hss_offline": True, "hss_recovered": True,
                      "mme_healthy": True, "hss_result_code": 2001},
        }

    def check(self, directions=None):
        return oracles.end_to_end(self.headers, self.events, self.observation, self.endpoints, directions)

    def test_ordered_relay_failure_recovery_and_resumption(self):
        self.assertEqual(self.check(), "passed")

    def test_alarm_must_clear_before_relay_resumes(self):
        next(event for event in self.events if event["event"] == "alarm.cleared")["ts"] = "2026-01-01T00:00:39Z"
        self.assertNotEqual(self.check(), "passed")

    def test_recovery_exchange_and_relay_are_required(self):
        self.headers = [item for item in self.headers if item["timestamp_us"] != 1767225635000000]
        self.assertNotEqual(self.check(), "passed")

    def test_initial_peers_must_connect_before_relay(self):
        for item in self.headers:
            if item["timestamp_us"] == 1767225630000000:
                item["timestamp_us"] = 1767225632500000
        self.headers.sort(key=lambda item: item["timestamp_us"])
        self.assertNotEqual(self.check(), "passed")

    def test_mme_must_remain_healthy_during_recovery(self):
        self.events.append({"ts": "2026-01-01T00:00:35Z", "event": "diameter.peer.down",
                            "peer": {"id": "external-mme"}})
        self.events.sort(key=lambda event: event["ts"])
        self.assertNotEqual(self.check(), "passed")

    def test_relay_uses_established_and_recovered_connections(self):
        for item in self.headers:
            if (item["timestamp_us"] == 1767225638000000 and
                    self.endpoints["hss"] in (item["src"], item["dst"])):
                key = "src_port" if item["src"] == self.endpoints["dsc"] else "dst_port"
                item[key] = 3999
        self.assertNotEqual(self.check(), "passed")

    def test_outbound_hss_connection_requires_configured_direction(self):
        hss, dsc = self.endpoints["hss"], self.endpoints["dsc"]
        for item in self.headers:
            if (hss in (item["src"], item["dst"]) and
                    int.from_bytes(item["header"][5:8], "big") == 257):
                header = bytearray(item["header"])
                header[4] = 0x80 if item["src"] == dsc else 0
                item["header"] = bytes(header)
        self.headers.sort(key=lambda item: (
            item["timestamp_us"],
            0 if item["header"][4] == 0x80 else 1))
        directions = {"mme": "inbound", "hss": "outbound"}
        self.assertEqual(self.check(directions), "passed")
        self.assertNotEqual(self.check({"mme": "inbound", "hss": "inbound"}), "passed")


class AlarmOracleTests(unittest.TestCase):
    def setUp(self):
        fixture = CapabilitiesOracleTests()
        fixture.setUp()
        self.endpoints = fixture.endpoints
        self.headers = fixture.headers[2:]
        self.events = [
            {"event": "diameter.peer.down", "peer": {"id": "external-hss"}},
            {"event": "alarm.raised", "details": {
                "alarm_type": "peer_down", "alarm_object_kind": "peer",
                "alarm_object_id": "external-hss", "alarm_replayed": False}},
            {"event": "diameter.peer.up", "peer": {"id": "external-hss"}},
            {"event": "alarm.cleared", "details": {
                "alarm_type": "peer_down", "alarm_object_kind": "peer",
                "alarm_object_id": "external-hss", "alarm_replayed": False}},
        ]
        self.observation = {"source": "independent-mme-hss", "hss_offline": True,
                            "hss_recovered": True, "mme_healthy": True, "hss_result_code": 2001}

    def test_raise_and_clear_with_recovery_exchange(self):
        self.assertEqual(oracles.peer_alarm(self.headers, self.events, self.observation, self.endpoints), "passed")

    def test_replay_or_wrong_peer_cannot_prove_alarm_transition(self):
        self.events[1]["details"]["alarm_replayed"] = True
        self.assertNotEqual(oracles.peer_alarm(self.headers, self.events, self.observation, self.endpoints), "passed")


class PrecedenceOracleTests(unittest.TestCase):
    def setUp(self):
        fixture = RelayOracleTests()
        fixture.setUp()
        self.endpoints = fixture.endpoints
        self.headers = fixture.headers
        self.events = fixture.events
        self.observation = {"realm": dict(fixture.observation), "host": dict(fixture.observation)}
        self.observation["host"]["end_to_end_id"] = 0x1235
        for item in list(self.headers):
            copy = dict(item)
            header = bytearray(copy["header"])
            struct.pack_into("!I", header, 16, 0x1235)
            copy["header"] = bytes(header)
            self.headers.append(copy)
        for item in self.events:
            if item["event"] == "diameter.routing.selected":
                item["details"] = {"route_tier": "exact", "priority": 10}
        for item in list(self.events):
            copy = dict(item, msg=dict(item["msg"], end_to_end_id=0x1235))
            if item["event"] == "diameter.routing.selected":
                copy["details"] = {"route_tier": "direct", "priority": 1}
            self.events.append(copy)

    def test_exact_and_direct_precedence(self):
        self.assertEqual(oracles.precedence(self.headers, self.events, self.observation, self.endpoints), "passed")

    def test_realm_route_cannot_prove_direct_host(self):
        self.events[2]["details"]["route_tier"] = "exact"
        self.assertNotEqual(oracles.precedence(self.headers, self.events, self.observation, self.endpoints), "passed")


class UnavailableOracleTests(unittest.TestCase):
    def setUp(self):
        fixture = RelayOracleTests()
        fixture.setUp()
        self.endpoints = fixture.endpoints
        self.headers = [fixture.headers[0], fixture.headers[3]]
        answer = bytearray(self.headers[1]["header"])
        answer[4] = 0x60
        self.headers[1]["header"] = bytes(answer)
        self.events = [{"event": "diameter.routing.rejected", "msg": {
            "command_code": 316, "application_id": 16777251, "end_to_end_id": 0x1234,
            "hop_by_hop_id": 101, "result_code": 3002}}]
        self.observation = {"source": "independent-mme-hss", "result_code": 3002,
                            "targets_not_delivered": True, "end_to_end_id": 0x1234}
        self.capture_complete = True

    def check(self):
        return oracles.unavailable_pool(self.headers, self.events, self.observation,
                                        self.endpoints, self.capture_complete)

    def test_unavailable_pool_returns_3002(self):
        self.assertEqual(self.check(), "passed")

    def test_forbidden_delivery_or_incomplete_capture_fails(self):
        self.headers.insert(1, message(self.endpoints["dsc"], self.endpoints["hss"], True, 201))
        self.assertNotEqual(self.check(), "passed")
        self.headers.pop(1)
        self.capture_complete = False
        self.assertNotEqual(self.check(), "passed")

    def test_requires_matching_answer_and_rejection_event(self):
        answer = self.headers.pop()
        self.assertNotEqual(self.check(), "passed")
        self.headers.append(answer)
        self.events[0]["msg"]["result_code"] = 3003
        self.assertNotEqual(self.check(), "passed")
        self.events[0]["msg"]["result_code"] = 3002
        self.observation["result_code"] = 3003
        self.assertNotEqual(self.check(), "passed")
        self.observation["result_code"] = 3002
        self.observation["targets_not_delivered"] = False
        self.assertNotEqual(self.check(), "passed")

    def test_unrelated_traffic_does_not_count_as_delivery(self):
        self.headers.insert(1, message(self.endpoints["dsc"], self.endpoints["hss"],
                                       True, 201, end=0x5678))
        self.assertEqual(self.check(), "passed")


class DirectNoFailoverOracleTests(unittest.TestCase):
    def setUp(self):
        fixture = RelayOracleTests()
        fixture.setUp()
        self.endpoints = fixture.endpoints
        self.headers = fixture.headers
        for item in self.headers[2:]:
            header = bytearray(item["header"])
            header[4] = 0x60
            item["header"] = bytes(header)
        self.events = fixture.events
        self.events[0]["details"] = {"route_tier": "direct"}
        self.observation = {
            "source": "independent-mme-hss", "trigger": "result_code",
            "result_code": 3004, "target_result_code": 3004,
            "answer_avps_preserved": True, "alternate_not_delivered": True,
            "destination_realm_matches": True, "alternate_available": True, "end_to_end_id": 0x1234,
        }
        self.capture_complete = True

    def check(self):
        return oracles.direct_no_failover(self.headers, self.events, self.observation,
                                          self.endpoints, self.capture_complete)

    def test_result_code_is_returned_without_failover(self):
        self.assertEqual(self.check(), "passed")
        self.observation["target_result_code"] = 3005
        self.assertNotEqual(self.check(), "passed")

    def test_timeout_returns_3002_without_failover(self):
        self.headers.pop(2)
        self.events.append({"event": "diameter.routing.rejected", "msg": {
            "command_code": 316, "application_id": 16777251, "end_to_end_id": 0x1234,
            "hop_by_hop_id": 101, "result_code": 3002}})
        self.observation.update(trigger="timeout", result_code=3002,
                                target_result_code=None, answer_avps_preserved=None)
        self.assertEqual(self.check(), "passed")
        self.headers.insert(2, message(self.endpoints["dsc"], self.endpoints["alternate"],
                                       True, 202, flags=0x10))
        self.assertNotEqual(self.check(), "passed")

    def test_direct_policy_and_complete_evidence_are_required(self):
        self.events[0]["details"]["route_tier"] = "exact"
        self.assertNotEqual(self.check(), "passed")
        self.events[0]["details"]["route_tier"] = "direct"
        self.observation["alternate_available"] = False
        self.assertNotEqual(self.check(), "passed")
        self.observation["alternate_available"] = True
        self.capture_complete = False
        self.assertNotEqual(self.check(), "passed")


if __name__ == "__main__":
    unittest.main()
