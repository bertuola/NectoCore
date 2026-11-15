#!/usr/bin/env python3
"""Verify endpoint observations are strictly sanitized before result storage."""

import json
import pathlib
import subprocess
import sys
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
SANITIZER = ROOT / "scripts" / "interop" / "sanitize-observation.py"


def s6a(end_to_end_id=1234):
    return {
        "source": "independent-mme-hss",
        "result_code": 2001,
        "request_avps_preserved": True,
        "answer_avps_preserved": True,
        "end_to_end_id": end_to_end_id,
    }


def capabilities():
    return {
        "source": "independent-mme-hss", "mme_result_code": 2001,
        "hss_result_code": 2001, "identities_match": True,
        "mme_s6a_advertised": True, "hss_s6a_advertised": True,
        "dsc_relay_advertised": True,
    }


def alarm():
    return {
        "source": "independent-mme-hss", "hss_offline": True,
        "hss_recovered": True, "mme_healthy": True, "hss_result_code": 2001,
    }


class ObservationSanitizerTests(unittest.TestCase):
    def run_sanitizer(self, case_id, value):
        return subprocess.run(
            [sys.executable, "-B", str(SANITIZER), case_id],
            input=value if isinstance(value, bytes) else json.dumps(value).encode("ascii"),
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            check=False,
        )

    def test_sanitizes_supported_ci_observations(self):
        cases = {
            "I-F1-01": {
                "source": "independent-mme-hss", "mme_result_code": 2001,
                "hss_result_code": 2001, "identities_match": True,
                "mme_s6a_advertised": True, "hss_s6a_advertised": True,
                "dsc_relay_advertised": True,
            },
            "I-F1-02": {
                "source": "independent-mme-hss", "mme_result_code": 2001,
                "hss_result_code": 2001, "peers_healthy": True,
            },
            "I-F1-03": {
                "source": "independent-mme-hss", "mme_result_code": 2001,
                "mme_closed": True, "hss_healthy": True,
            },
            "I-F1-05": {
                "source": "independent-unknown", "result_code": 3010,
                "transport_closed": True, "peer_admitted": False, "end_to_end_id": 456,
            },
            "I-F1-06": {
                "source": "independent-mme-hss", "result_code": 3010,
                "transport_closed": True, "peer_admitted": False, "end_to_end_id": 457,
                "host_matches": False, "realm_matches": True, "configured_direction": "inbound",
            },
            "I-F1-07": {
                "source": "independent-mme-hss", "result_code": 3010,
                "transport_closed": True, "peer_admitted": False, "end_to_end_id": 458,
                "host_matches": True, "realm_matches": False, "configured_direction": "inbound",
            },
            "I-F1-08": {
                "source": "independent-mme-hss", "result_code": 3010,
                "transport_closed": True, "peer_admitted": False, "end_to_end_id": 459,
                "host_matches": True, "realm_matches": True, "configured_direction": "outbound",
            },
            "I-F1-09": {
                "source": "independent-mme", "original_connected_before": True,
                "duplicate_closed": True, "no_cea": True, "original_healthy": True,
                "duplicate_end_to_end_id": 460, "watchdog_end_to_end_id": 461,
            },
            "I-F1-04": {
                "source": "independent-hss", "result_code": 2001, "peer_admitted": False,
                "transport_closed": True, "host_matches": False, "realm_matches": True, "tc_ms": 30000,
            },
            "I-F1-20": {
                "source": "independent-hss", "result_code": 2001, "peer_admitted": False,
                "transport_closed": True, "host_matches": True, "realm_matches": False, "tc_ms": 30000,
            },
            "I-F1-21": {
                "source": "independent-hss", "transport_refused": True,
                "peer_admitted": False, "tc_ms": 30000,
            },
            "I-F1-22": {
                "source": "independent-hss", "result_code": 2001,
                "identities_match": True, "capabilities_match": True,
                "host_ip_matches_local_bind": True,
            },
            "I-F1-13": {
                "source": "independent-mme-hss", "disconnect_cause": 0, "result_code": 2001,
                "transport_closed": True, "other_peer_healthy": True,
            },
            "I-F1-14": {
                "source": "independent-mme-hss", "disconnect_cause": 1, "result_code": 2001,
                "transport_closed": True, "other_peer_healthy": True,
            },
            "I-F1-15": {
                "source": "independent-mme-hss", "disconnect_cause": 2, "result_code": 2001,
                "transport_closed": True, "other_peer_healthy": True,
            },
            "I-F1-16": {
                "source": "independent-mme-hss", "disconnect_cause": 0, "result_code": 2001,
                "transport_closed": True, "other_peer_healthy": True, "tc_ms": 30000,
            },
            "I-F1-17": {
                "source": "independent-mme-hss", "disconnect_cause": 1, "result_code": 2001,
                "transport_closed": True, "other_peer_healthy": True, "tc_ms": 30000,
            },
            "I-F1-18": {
                "source": "independent-mme-hss", "disconnect_cause": 2, "result_code": 2001,
                "transport_closed": True, "other_peer_healthy": True, "tc_ms": 30000,
            },
            "I-F1-19": {
                "source": "independent-mme-hss", "mme_disconnect_cause": 2,
                "hss_disconnect_cause": 2, "hss_result_code": 2001,
                "mme_no_dpa": True, "mme_closed": True, "hss_closed": True,
                "shutdown_completed": True, "only_two_connected": True, "dpa_timeout_ms": 2000,
            },
            "I-F1-10": {
                "source": "independent-mme", "transport_closed": True,
                "no_cer_sent": True, "peer_admitted": False, "deadline_met": True,
                "deadline_ms": 5000,
            },
            "I-F1-11": {
                "source": "independent-hss", "transport_closed": True,
                "no_cea_sent": True, "peer_admitted": False, "deadline_met": True,
                "deadline_ms": 5000, "tc_ms": 30000,
            },
            "I-F1-12": {
                "source": "independent-mme-hss", "no_dwa_sent": True,
                "transport_closed": True, "mme_healthy": True, "idle_before_dwr": True,
                "idle_since_us": 1794672000000000, "tw_ms": 30000,
            },
            "I-F3-01": s6a(),
            "I-F3-02": s6a(),
            "I-F6-01": {"realm": s6a(1234), "host": s6a(1235)},
            "I-F6-02": {
                "source": "independent-mme-hss", "result_code": 3002,
                "targets_not_delivered": True, "end_to_end_id": 1236,
            },
            "I-F6-03": s6a(),
            "I-F6-04": {
                "source": "independent-mme-hss", "trigger": "timeout", "result_code": 3002,
                "target_result_code": None, "answer_avps_preserved": None,
                "alternate_not_delivered": True, "destination_realm_matches": True,
                "alternate_available": True, "end_to_end_id": 1237,
            },
            "I-F6-05": {
                "source": "independent-mme-hss", "trigger": "result_code", "result_code": 5001,
                "target_result_code": 5001, "answer_avps_preserved": True,
                "alternate_not_delivered": True, "destination_realm_matches": True,
                "alternate_available": True, "end_to_end_id": 1238,
            },
            "I-F6-06": {
                "relay": s6a(), "destination_host_is_primary": True,
                "destination_realm_matches": True,
            },
            "I-F4-01": {
                "source": "independent-mme-hss", "capabilities": capabilities(),
                "ulr": s6a(1240), "air": s6a(1241),
                "unknown_peer": {
                    "source": "independent-unknown", "result_code": 3010,
                    "transport_closed": True, "peer_admitted": False, "end_to_end_id": 1242,
                },
            },
            "I-F5-01": alarm(),
            "I-E2E-01": {
                "capabilities": capabilities(), "ulr": s6a(1250), "air": s6a(1251),
                "recovered_ulr": s6a(1252), "alarm": alarm(),
            },
        }
        for case_id, observation in cases.items():
            with self.subTest(case_id=case_id):
                result = self.run_sanitizer(case_id, observation)
                self.assertEqual(result.returncode, 0, result.stderr.decode())
                self.assertEqual(json.loads(result.stdout), observation)

    def test_rejects_payload_fields_duplicate_keys_and_invalid_values(self):
        invalid = [
            ("I-F3-01", dict(s6a(), subscriber_id=123456789012345)),
            ("I-F3-01", dict(s6a(), result_code=2001.0)),
            ("I-F1-05", dict(
                source="independent-unknown", result_code=3010, transport_closed=True,
                peer_admitted=False, end_to_end_id=456, user_name="private",
            )),
            ("I-F1-06", {
                "source": "independent-mme-hss", "result_code": 3010,
                "transport_closed": True, "peer_admitted": False, "end_to_end_id": 457,
                "host_matches": False, "realm_matches": False, "configured_direction": "inbound",
            }),
            ("I-F1-02", {
                "source": "independent-mme-hss", "mme_result_code": 2001.0,
                "hss_result_code": 2001, "peers_healthy": True,
            }),
            ("I-F1-10", {
                "source": "independent-mme", "transport_closed": True,
                "no_cer_sent": True, "peer_admitted": False, "deadline_met": True,
                "deadline_ms": True,
            }),
            ("I-F1-11", {
                "source": "independent-hss", "transport_closed": True,
                "no_cea_sent": True, "peer_admitted": False, "deadline_met": True,
                "deadline_ms": 5000, "tc_ms": 0,
            }),
            ("I-F1-12", {
                "source": "independent-mme-hss", "no_dwa_sent": True,
                "transport_closed": True, "mme_healthy": True, "idle_before_dwr": True,
                "idle_since_us": -1, "tw_ms": 30000,
            }),
            ("I-F1-16", {
                "source": "independent-mme-hss", "disconnect_cause": 1, "result_code": 2001,
                "transport_closed": True, "other_peer_healthy": True, "tc_ms": 30000,
            }),
            ("I-F1-19", {
                "source": "independent-mme-hss", "mme_disconnect_cause": 2,
                "hss_disconnect_cause": 2, "hss_result_code": 2001,
                "mme_no_dpa": True, "mme_closed": True, "hss_closed": True,
                "shutdown_completed": True, "only_two_connected": True, "dpa_timeout_ms": True,
            }),
            ("I-F6-02", {
                "source": "independent-mme-hss", "result_code": 3002.0,
                "targets_not_delivered": True, "end_to_end_id": 1236,
            }),
            ("I-F1-09", {
                "source": "independent-mme", "original_connected_before": True,
                "duplicate_closed": True, "no_cea": True, "original_healthy": True,
                "duplicate_end_to_end_id": True, "watchdog_end_to_end_id": 461,
            }),
            ("I-F6-01", {"realm": s6a(1234), "host": s6a(1234)}),
            ("I-F6-02", {
                "source": "independent-mme-hss", "result_code": 3002,
                "targets_not_delivered": True, "end_to_end_id": 1236,
                "subscriber_id": "private",
            }),
            ("I-F6-04", {
                "source": "independent-mme-hss", "trigger": "timeout", "result_code": 3002,
                "target_result_code": 3002, "answer_avps_preserved": False,
                "alternate_not_delivered": True, "destination_realm_matches": True,
                "alternate_available": True, "end_to_end_id": 1237,
            }),
            ("I-F6-05", {
                "source": "independent-mme-hss", "trigger": "result_code", "result_code": 2001,
                "target_result_code": 2001, "answer_avps_preserved": True,
                "alternate_not_delivered": True, "destination_realm_matches": True,
                "alternate_available": True, "end_to_end_id": 1238,
            }),
            ("I-F1-21", {
                "source": "independent-hss", "transport_refused": True,
                "peer_admitted": False, "tc_ms": True,
            }),
            ("I-F4-01", {
                "source": "independent-mme-hss", "capabilities": capabilities(),
                "ulr": s6a(1240), "air": s6a(1240),
                "unknown_peer": {
                    "source": "independent-unknown", "result_code": 3010,
                    "transport_closed": True, "peer_admitted": False, "end_to_end_id": 1242,
                },
            }),
            ("I-E2E-01", {
                "capabilities": capabilities(), "ulr": s6a(1250), "air": s6a(1250),
                "recovered_ulr": s6a(1252), "alarm": alarm(),
            }),
            ("I-F6-06", {
                "relay": s6a(), "destination_host_is_primary": False,
                "destination_realm_matches": True,
            }),
        ]
        for case_id, observation in invalid:
            with self.subTest(case_id=case_id):
                self.assertNotEqual(self.run_sanitizer(case_id, observation).returncode, 0)
        duplicate = (
            b'{"source":"independent-mme-hss","result_code":2001,'
            b'"result_code":2001,"request_avps_preserved":true,'
            b'"answer_avps_preserved":true,"end_to_end_id":1234}'
        )
        self.assertNotEqual(self.run_sanitizer("I-F3-01", duplicate).returncode, 0)
        self.assertNotEqual(self.run_sanitizer("I-F3-01", b" " * 65537).returncode, 0)


if __name__ == "__main__":
    unittest.main()
