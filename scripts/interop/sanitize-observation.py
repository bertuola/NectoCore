#!/usr/bin/env python3
"""Bound and allowlist endpoint observations before they enter a result record."""

import json
import re
import sys


MAX_INPUT = 65536
UINT32 = 0xFFFFFFFF


def fail():
    raise ValueError("invalid or unsafe endpoint observation")


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            fail()
        result[key] = value
    return result


def integer(value, maximum):
    return type(value) is int and 0 <= value <= maximum


def s6a_observation(value, source, exact_end=None):
    fields = {
        "source", "result_code", "request_avps_preserved",
        "answer_avps_preserved", "end_to_end_id",
    }
    if (not isinstance(value, dict) or set(value) != fields or value["source"] != source or
            not integer(value["result_code"], 5999) or
            type(value["request_avps_preserved"]) is not bool or
            type(value["answer_avps_preserved"]) is not bool or
            not integer(value["end_to_end_id"], UINT32) or
            exact_end is not None and value["end_to_end_id"] != exact_end):
        fail()
    return value


def peer_alarm_observation(value):
    fields = {"source", "hss_offline", "hss_recovered", "mme_healthy", "hss_result_code"}
    if (not isinstance(value, dict) or set(value) != fields or
            value["source"] != "independent-mme-hss" or
            any(value[key] is not True for key in ("hss_offline", "hss_recovered", "mme_healthy")) or
            not integer(value["hss_result_code"], 5999) or value["hss_result_code"] != 2001):
        fail()
    return value


def validate(case_id, value):
    if case_id == "I-F1-01":
        fields = {
            "source", "mme_result_code", "hss_result_code", "identities_match",
            "mme_s6a_advertised", "hss_s6a_advertised", "dsc_relay_advertised",
        }
        if (not isinstance(value, dict) or set(value) != fields or
                value["source"] != "independent-mme-hss" or
                not integer(value["mme_result_code"], 5999) or
                not integer(value["hss_result_code"], 5999) or
                any(type(value[key]) is not bool for key in fields - {
                    "source", "mme_result_code", "hss_result_code",
                })):
            fail()
        return value
    if case_id == "I-F1-02":
        fields = {"source", "mme_result_code", "hss_result_code", "peers_healthy"}
        if (not isinstance(value, dict) or set(value) != fields or
                value["source"] != "independent-mme-hss" or
                not integer(value["mme_result_code"], 5999) or value["mme_result_code"] != 2001 or
                not integer(value["hss_result_code"], 5999) or value["hss_result_code"] != 2001 or
                value["peers_healthy"] is not True):
            fail()
        return value
    if case_id == "I-F1-03":
        fields = {"source", "mme_result_code", "mme_closed", "hss_healthy"}
        if (not isinstance(value, dict) or set(value) != fields or
                value["source"] != "independent-mme-hss" or
                not integer(value["mme_result_code"], 5999) or value["mme_result_code"] != 2001 or
                value["mme_closed"] is not True or
                value["hss_healthy"] is not True):
            fail()
        return value
    if case_id == "I-F1-05":
        fields = {"source", "result_code", "transport_closed", "peer_admitted", "end_to_end_id"}
        if (not isinstance(value, dict) or set(value) != fields or
                value["source"] != "independent-unknown" or
                not integer(value["result_code"], 5999) or
                type(value["transport_closed"]) is not bool or
                type(value["peer_admitted"]) is not bool or
                not integer(value["end_to_end_id"], UINT32)):
            fail()
        return value
    if case_id in {"I-F1-06", "I-F1-07", "I-F1-08"}:
        scenarios = {
            "I-F1-06": (False, True, "inbound"),
            "I-F1-07": (True, False, "inbound"),
            "I-F1-08": (True, True, "outbound"),
        }
        host, realm, direction = scenarios[case_id]
        fields = {
            "source", "result_code", "transport_closed", "peer_admitted", "end_to_end_id",
            "host_matches", "realm_matches", "configured_direction",
        }
        if (not isinstance(value, dict) or set(value) != fields or
                value["source"] != "independent-mme-hss" or
                not integer(value["result_code"], 5999) or value["result_code"] != 3010 or
                value["transport_closed"] is not True or value["peer_admitted"] is not False or
                not integer(value["end_to_end_id"], UINT32) or
                value["host_matches"] is not host or value["realm_matches"] is not realm or
                value["configured_direction"] != direction):
            fail()
        return value
    if case_id == "I-F1-09":
        fields = {
            "source", "original_connected_before", "duplicate_closed", "no_cea",
            "original_healthy", "duplicate_end_to_end_id", "watchdog_end_to_end_id",
        }
        if (not isinstance(value, dict) or set(value) != fields or
                value["source"] != "independent-mme" or
                any(value[key] is not True for key in (
                    "original_connected_before", "duplicate_closed", "no_cea", "original_healthy",
                )) or
                not integer(value["duplicate_end_to_end_id"], UINT32) or
                not integer(value["watchdog_end_to_end_id"], UINT32)):
            fail()
        return value
    if case_id in {"I-F1-04", "I-F1-20"}:
        host, realm = (False, True) if case_id == "I-F1-04" else (True, False)
        fields = {
            "source", "result_code", "peer_admitted", "transport_closed",
            "host_matches", "realm_matches", "tc_ms",
        }
        if (not isinstance(value, dict) or set(value) != fields or
                value["source"] != "independent-hss" or
                not integer(value["result_code"], 5999) or value["result_code"] != 2001 or
                value["peer_admitted"] is not False or value["transport_closed"] is not True or
                value["host_matches"] is not host or value["realm_matches"] is not realm or
                not integer(value["tc_ms"], UINT32) or value["tc_ms"] < 1):
            fail()
        return value
    if case_id == "I-F1-21":
        fields = {"source", "transport_refused", "peer_admitted", "tc_ms"}
        if (not isinstance(value, dict) or set(value) != fields or
                value["source"] != "independent-hss" or
                value["transport_refused"] is not True or value["peer_admitted"] is not False or
                not integer(value["tc_ms"], UINT32) or value["tc_ms"] < 1):
            fail()
        return value
    if case_id == "I-F1-22":
        fields = {
            "source", "result_code", "identities_match", "capabilities_match",
            "host_ip_matches_local_bind",
        }
        if (not isinstance(value, dict) or set(value) != fields or
                value["source"] != "independent-hss" or
                not integer(value["result_code"], 5999) or value["result_code"] != 2001 or
                any(value[key] is not True for key in (
                    "identities_match", "capabilities_match", "host_ip_matches_local_bind",
                ))):
            fail()
        return value
    if case_id in {"I-F1-13", "I-F1-14", "I-F1-15"}:
        cause = {"I-F1-13": 0, "I-F1-14": 1, "I-F1-15": 2}[case_id]
        fields = {"source", "disconnect_cause", "result_code", "transport_closed", "other_peer_healthy"}
        if (not isinstance(value, dict) or set(value) != fields or
                value["source"] != "independent-mme-hss" or
                value["disconnect_cause"] != cause or
                not integer(value["result_code"], 5999) or value["result_code"] != 2001 or
                value["transport_closed"] is not True or value["other_peer_healthy"] is not True):
            fail()
        return value
    if case_id == "I-F1-10":
        fields = {
            "source", "transport_closed", "no_cer_sent", "peer_admitted",
            "deadline_met", "deadline_ms",
        }
        if (not isinstance(value, dict) or set(value) != fields or
                value["source"] != "independent-mme" or
                any(value[key] is not True for key in (
                    "transport_closed", "no_cer_sent", "deadline_met",
                )) or value["peer_admitted"] is not False or
                not integer(value["deadline_ms"], UINT32) or value["deadline_ms"] < 1):
            fail()
        return value
    if case_id == "I-F1-11":
        fields = {
            "source", "transport_closed", "no_cea_sent", "peer_admitted",
            "deadline_met", "deadline_ms", "tc_ms",
        }
        if (not isinstance(value, dict) or set(value) != fields or
                value["source"] != "independent-hss" or
                any(value[key] is not True for key in (
                    "transport_closed", "no_cea_sent", "deadline_met",
                )) or value["peer_admitted"] is not False or
                any(not integer(value[key], UINT32) or value[key] < 1
                    for key in ("deadline_ms", "tc_ms"))):
            fail()
        return value
    if case_id == "I-F1-12":
        fields = {
            "source", "no_dwa_sent", "transport_closed", "mme_healthy",
            "idle_before_dwr", "idle_since_us", "tw_ms",
        }
        if (not isinstance(value, dict) or set(value) != fields or
                value["source"] != "independent-mme-hss" or
                any(value[key] is not True for key in (
                    "no_dwa_sent", "transport_closed", "mme_healthy", "idle_before_dwr",
                )) or type(value["idle_since_us"]) is not int or value["idle_since_us"] < 0 or
                not integer(value["tw_ms"], UINT32) or
                not 6000 <= value["tw_ms"] <= UINT32 - 2000):
            fail()
        return value
    if case_id in {"I-F1-16", "I-F1-17", "I-F1-18"}:
        cause = {"I-F1-16": 0, "I-F1-17": 1, "I-F1-18": 2}[case_id]
        fields = {
            "source", "disconnect_cause", "result_code", "transport_closed",
            "other_peer_healthy", "tc_ms",
        }
        if (not isinstance(value, dict) or set(value) != fields or
                value["source"] != "independent-mme-hss" or
                type(value["disconnect_cause"]) is not int or value["disconnect_cause"] != cause or
                value["result_code"] != 2001 or
                type(value["result_code"]) is not int or
                value["transport_closed"] is not True or value["other_peer_healthy"] is not True or
                not integer(value["tc_ms"], UINT32) or value["tc_ms"] < 1):
            fail()
        return value
    if case_id == "I-F1-19":
        fields = {
            "source", "mme_disconnect_cause", "hss_disconnect_cause", "hss_result_code",
            "mme_no_dpa", "mme_closed", "hss_closed", "shutdown_completed",
            "only_two_connected", "dpa_timeout_ms",
        }
        if (not isinstance(value, dict) or set(value) != fields or
                value["source"] != "independent-mme-hss" or
                any(type(value[key]) is not int or value[key] != expected for key, expected in (
                    ("mme_disconnect_cause", 2), ("hss_disconnect_cause", 2),
                    ("hss_result_code", 2001),
                )) or
                any(value[key] is not True for key in (
                    "mme_no_dpa", "mme_closed", "hss_closed", "shutdown_completed",
                    "only_two_connected",
                )) or not integer(value["dpa_timeout_ms"], UINT32) or
                value["dpa_timeout_ms"] < 1):
            fail()
        return value
    if case_id in {"I-F3-01", "I-F3-02", "I-F6-03"}:
        return s6a_observation(value, "independent-mme-hss")
    if case_id == "I-F6-01":
        if not isinstance(value, dict) or set(value) != {"realm", "host"}:
            fail()
        realm = s6a_observation(value["realm"], "independent-mme-hss")
        host = s6a_observation(value["host"], "independent-mme-hss")
        if realm["end_to_end_id"] == host["end_to_end_id"]:
            fail()
        return {"realm": realm, "host": host}
    if case_id == "I-F6-02":
        fields = {"source", "result_code", "targets_not_delivered", "end_to_end_id"}
        if (not isinstance(value, dict) or set(value) != fields or
                value["source"] != "independent-mme-hss" or
                not integer(value["result_code"], 5999) or value["result_code"] != 3002 or
                value["targets_not_delivered"] is not True or
                not integer(value["end_to_end_id"], UINT32)):
            fail()
        return value
    if case_id in {"I-F6-04", "I-F6-05"}:
        fields = {
            "source", "trigger", "result_code", "target_result_code", "answer_avps_preserved",
            "alternate_not_delivered", "destination_realm_matches", "alternate_available",
            "end_to_end_id",
        }
        timeout = case_id == "I-F6-04"
        if (not isinstance(value, dict) or set(value) != fields or
                value["source"] != "independent-mme-hss" or
                value["trigger"] != ("timeout" if timeout else "result_code") or
                not integer(value["result_code"], 5999) or
                (timeout and (value["result_code"] != 3002 or
                              value["target_result_code"] is not None or
                              value["answer_avps_preserved"] is not None)) or
                (not timeout and (value["result_code"] < 3000 or
                                  value["target_result_code"] != value["result_code"] or
                                  value["answer_avps_preserved"] is not True)) or
                any(value[key] is not True for key in (
                    "alternate_not_delivered", "destination_realm_matches", "alternate_available",
                )) or not integer(value["end_to_end_id"], UINT32)):
            fail()
        return value
    if case_id == "I-F6-06":
        fields = {"relay", "destination_host_is_primary", "destination_realm_matches"}
        if (not isinstance(value, dict) or set(value) != fields or
                value["destination_host_is_primary"] is not True or
                value["destination_realm_matches"] is not True):
            fail()
        return {
            "relay": s6a_observation(value["relay"], "independent-mme-hss"),
            "destination_host_is_primary": True,
            "destination_realm_matches": True,
        }
    if case_id == "I-F4-01":
        fields = {"source", "capabilities", "ulr", "air", "unknown_peer"}
        if (not isinstance(value, dict) or set(value) != fields or
                value["source"] != "independent-mme-hss"):
            fail()
        observation = {
            "source": "independent-mme-hss",
            "capabilities": validate("I-F1-01", value["capabilities"]),
            "ulr": s6a_observation(value["ulr"], "independent-mme-hss"),
            "air": s6a_observation(value["air"], "independent-mme-hss"),
            "unknown_peer": validate("I-F1-05", value["unknown_peer"]),
        }
        identifiers = (
            observation["ulr"]["end_to_end_id"], observation["air"]["end_to_end_id"],
            observation["unknown_peer"]["end_to_end_id"],
        )
        if len(set(identifiers)) != len(identifiers):
            fail()
        return observation
    if case_id == "I-F5-01":
        return peer_alarm_observation(value)
    if case_id == "I-E2E-01":
        fields = {"capabilities", "ulr", "air", "recovered_ulr", "alarm"}
        if not isinstance(value, dict) or set(value) != fields:
            fail()
        relays = {
            "ulr": s6a_observation(value["ulr"], "independent-mme-hss"),
            "air": s6a_observation(value["air"], "independent-mme-hss"),
            "recovered_ulr": s6a_observation(value["recovered_ulr"], "independent-mme-hss"),
        }
        if len({item["end_to_end_id"] for item in relays.values()}) != len(relays):
            fail()
        return {
            "capabilities": validate("I-F1-01", value["capabilities"]),
            **relays,
            "alarm": peer_alarm_observation(value["alarm"]),
        }
    fail()


def main(argv):
    if len(argv) != 2 or not re.fullmatch(r"I-(?:F[1-9][0-9]*|E2E)-[0-9]{2,3}", argv[1]):
        print("Usage: sanitize-observation.py CASE_ID", file=sys.stderr)
        return 2
    try:
        raw = sys.stdin.buffer.read(MAX_INPUT + 1)
        if len(raw) > MAX_INPUT:
            fail()
        value = json.loads(raw.decode("ascii"), object_pairs_hook=unique_object)
        safe = validate(argv[1], value)
    except (UnicodeError, json.JSONDecodeError, ValueError):
        print("Endpoint observation rejected", file=sys.stderr)
        return 1
    print(json.dumps(safe, sort_keys=True, separators=(",", ":")))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
