#!/usr/bin/env python3
"""Synthetic checks of the interoperability lab's F4 event schema audit."""

import importlib.util
import datetime
import json
import pathlib
import subprocess
import sys
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("interop_log_schema", ROOT / "scripts/interop/log-schema.py")
SCHEMA = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(SCHEMA)
SANITIZER_SPEC = importlib.util.spec_from_file_location(
    "interop_log_sanitizer", ROOT / "scripts/interop/sanitize-logs.py"
)
SANITIZER = importlib.util.module_from_spec(SANITIZER_SPEC)
SANITIZER_SPEC.loader.exec_module(SANITIZER)


def event(name, level):
    value = {
        "ts": "2026-01-01T00:00:30.123456Z", "level": level, "event": name,
        "node": "opendsc@node", "service": "opendsc",
        "local": {"origin_host": None, "origin_realm": None},
        "peer": {"id": None, "origin_host": None, "origin_realm": None,
                 "identity_source": None, "configured_origin_host": None, "configured_origin_realm": None,
                 "vendor_id": None, "product_name": None, "applications": None, "role": None,
                 "direction": None},
        "transport": {"protocol": None, "local_address": None, "local_port": None, "remote_address": None,
                      "remote_port": None, "sctp_local_addresses": None, "sctp_remote_addresses": None,
                      "bound_device": None},
        "state": {"from": None, "to": None},
        "reason": {"category": None, "detail": None, "deadline_ms": None, "disconnect_cause": None},
        "connection": {"uptime_ms": None, "reconnect_attempt": None, "timer_kind": None, "timing_kind": None,
                       "delay_min_ms": None, "delay_max_ms": None, "scheduling_anchor": None,
                       "observed_at_ms": None},
        "msg": {"route_peer_id": None, "session_id_hash": None, "hop_by_hop_id": None,
                "end_to_end_id": None, "command_code": None, "application_id": None,
                "message_origin_host": None, "destination_realm": None, "result_code": None},
        "impact": {"realms_without_route": None}, "details": {},
    }
    if name == "diameter.peer.up":
        value["peer"]["id"] = "external-mme"
    if name in ("diameter.routing.selected", "diameter.routing.forwarded"):
        value["msg"].update(route_peer_id="external-hss", command_code=316, application_id=16777251,
                            hop_by_hop_id=101, end_to_end_id=1234, session_id_hash="a" * 64)
        value["details"] = {"route_tier": "exact", "priority": 10}
    if name == "diameter.peer.admission_rejected":
        value["reason"]["category"] = "unknown_address"
    return value


class EventSchemaTests(unittest.TestCase):
    def test_sanitized_output_contains_only_bounded_or_enumerated_values(self):
        value = event("diameter.peer.up", "info")
        value["node"] = "PRIVATE-NODE"
        value["peer"].update(origin_host="PRIVATE-HOST", configured_origin_realm="PRIVATE-REALM")
        value["transport"].update(local_address="192.0.2.10", remote_address="PRIVATE-ADDRESS")
        value["reason"]["detail"] = "PRIVATE-REASON"
        value["details"]["subscriber_profile"] = "PRIVATE-AVP-SENTINEL"
        value["msg"].update(message_origin_host="PRIVATE-HOST", destination_realm="PRIVATE-REALM",
                            session_id_hash="f" * 64, command_code=316)
        start = datetime.datetime(2026, 1, 1, tzinfo=datetime.timezone.utc)
        end = start + datetime.timedelta(minutes=1)
        safe = SANITIZER.sanitize_event(value, start, end)
        encoded = json.dumps(safe, sort_keys=True)
        self.assertNotIn("PRIVATE-", encoded)
        self.assertNotIn("192.0.2.10", encoded)
        self.assertNotIn("session_id_hash", encoded)
        self.assertEqual(safe["peer"], {"id": "external-mme"})
        self.assertEqual(safe["msg"], {"command_code": 316})
        SANITIZER.validate_sanitized_event(safe)
        unsafe = json.loads(encoded)
        unsafe["peer"]["id"] = "PRIVATE-HOST"
        with self.assertRaises(ValueError):
            SANITIZER.validate_sanitized_event(unsafe)

    def test_selected_connection_relay_and_rejection_events(self):
        for name, level in (("diameter.peer.up", "info"), ("diameter.routing.selected", "debug"),
                            ("diameter.routing.forwarded", "debug"),
                            ("diameter.peer.admission_rejected", "warning")):
            with self.subTest(name=name):
                SCHEMA.validate_event(event(name, level))

    def test_missing_null_field_and_unknown_payload_field_fail(self):
        value = event("diameter.peer.up", "info")
        del value["connection"]["uptime_ms"]
        with self.assertRaises(ValueError):
            SCHEMA.validate_event(value)
        value = event("diameter.peer.up", "info")
        value["msg"]["payload"] = "PRIVATE-AVP-SENTINEL"
        with self.assertRaises(ValueError):
            SCHEMA.validate_event(value)

    def test_numeric_fields_and_context_types_are_not_coerced(self):
        value = event("diameter.peer.up", "info")
        value["connection"]["uptime_ms"] = True
        with self.assertRaises(ValueError):
            SCHEMA.validate_event(value)
        value["connection"]["uptime_ms"] = 42
        value["peer"]["applications"] = ["16777251"]
        with self.assertRaises(ValueError):
            SCHEMA.validate_event(value)
        value["peer"]["applications"] = [16777251]
        SCHEMA.validate_event(value)

    def test_timestamp_level_and_event_specific_fields_are_required(self):
        value = event("diameter.routing.selected", "debug")
        value["ts"] = "2026-01-01T00:00:30Z"
        with self.assertRaises(ValueError):
            SCHEMA.validate_event(value)
        value["ts"] = "2026-01-01T00:00:30.123456Z"
        value["level"] = "info"
        with self.assertRaises(ValueError):
            SCHEMA.validate_event(value)
        value["level"] = "debug"
        value["msg"]["session_id_hash"] = "not-a-hash"
        with self.assertRaises(ValueError):
            SCHEMA.validate_event(value)
        value["msg"]["session_id_hash"] = "a" * 64
        value["details"]["priority"] = True
        with self.assertRaises(ValueError):
            SCHEMA.validate_event(value)

    def test_audit_does_not_accept_unknown_events_or_sensitive_detail_keys(self):
        value = event("diameter.peer.up", "info")
        value["details"]["authentication_vector"] = "PRIVATE"
        with self.assertRaises(ValueError):
            SCHEMA.validate_event(value)
        value = event("unknown.event", "info")
        with self.assertRaises(ValueError):
            SCHEMA.validate_event(value)

    def test_privacy_audit_rejects_never_log_fields_and_free_form_detail(self):
        value = event("diameter.peer.up", "info")
        value["details"]["subscriber_profile"] = "PRIVATE-AVP-SENTINEL"
        with self.assertRaises(ValueError):
            SCHEMA.validate_privacy(value)
        value = event("diameter.peer.admission_rejected", "warning")
        value["reason"]["category"] = "unknown_address"
        value["reason"]["detail"] = "PRIVATE-AVP-SENTINEL"
        with self.assertRaises(ValueError):
            SCHEMA.validate_privacy(value)

    def test_cli_does_not_echo_private_event_values(self):
        value = event("diameter.peer.up", "info")
        command = [sys.executable, "-B", str(ROOT / "scripts/interop/log-schema.py")]
        passed = subprocess.run(command, input=json.dumps(value).encode(), stdout=subprocess.PIPE,
                                stderr=subprocess.PIPE, check=False)
        self.assertEqual(passed.returncode, 0)
        self.assertIn(b"privacy scope is limited", passed.stdout)
        value["msg"]["payload"] = "PRIVATE-AVP-SENTINEL"
        failed = subprocess.run(command, input=json.dumps(value).encode(), stdout=subprocess.PIPE,
                                stderr=subprocess.PIPE, check=False)
        self.assertNotEqual(failed.returncode, 0)
        self.assertNotIn(b"PRIVATE-AVP-SENTINEL", failed.stdout + failed.stderr)

    def test_raw_event_must_match_the_referenced_sanitized_event(self):
        value = event("diameter.peer.up", "info")
        safe = {"ts": value["ts"], "level": "info", "event": "diameter.peer.up",
                "peer": {"id": "external-mme"}}
        start = datetime.datetime(2026, 1, 1, tzinfo=datetime.timezone.utc)
        end = start + datetime.timedelta(minutes=1)
        SCHEMA.validate_reference(value, safe, start, end)
        safe["peer"]["id"] = "external-hss"
        with self.assertRaises(ValueError):
            SCHEMA.validate_reference(value, safe, start, end)
        safe["peer"]["id"] = "external-mme"
        value["msg"]["payload"] = "PRIVATE-AVP-SENTINEL"
        with self.assertRaises(ValueError):
            SCHEMA.validate_reference(value, safe, start, end)


if __name__ == "__main__":
    unittest.main()
