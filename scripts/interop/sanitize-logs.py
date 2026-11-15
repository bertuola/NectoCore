#!/usr/bin/env python3
"""Publish only explicitly permitted fields from private run logs."""

import datetime
import json
import re
import sys


EVENTS = frozenset({
    "alarm.acknowledged", "alarm.changed", "alarm.cleared", "alarm.disabled",
    "alarm.disk_sampler.error", "alarm.disk_sampler.request_rejected", "alarm.raised",
    "diameter.peer.admission_rejected", "diameter.peer.capx_timeout",
    "diameter.peer.connect_failed", "diameter.peer.connecting", "diameter.peer.down",
    "diameter.peer.dpa_timeout", "diameter.peer.dpr_received", "diameter.peer.dpr_sent",
    "diameter.peer.reconnect_scheduled", "diameter.peer.up", "diameter.peer.watchdog",
    "diameter.routing.failover", "diameter.routing.forwarded",
    "diameter.routing.rejected", "diameter.routing.selected",
    "node.shutdown_started",
})
LEVELS = frozenset({"debug", "info", "notice", "warning", "error", "critical", "alert", "emergency"})
PEERS = frozenset({"external-mme", "external-hss", "external-hss-alt"})
REASONS = frozenset({
    "connection_failure", "answer_timeout", "result_code", "unknown_address",
    "identity_mismatch", "wrong_direction", "duplicate_connection",
})
ALARM_TYPES = frozenset({"peer_down", "realm_unreachable", "sctp_path_down"})
ROUTE_TIERS = frozenset({"direct", "exact", "wildcard", "default"})
WATCHDOG_STATES = frozenset({"initial", "okay", "suspect", "down", "reopen"})
MESSAGE_NUMBERS = frozenset({
    "command_code", "application_id", "hop_by_hop_id", "end_to_end_id", "result_code",
})
TIMESTAMP = re.compile(r"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{1,6})?Z$")


def object_without_duplicates(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("duplicate JSON field")
        result[key] = value
    return result


def timestamp(value):
    if not isinstance(value, str) or not TIMESTAMP.fullmatch(value):
        raise ValueError("invalid event timestamp")
    return datetime.datetime.fromisoformat(value[:-1] + "+00:00")


def validate_sanitized_event(event):
    """Enforce that every published value is bounded or from a fixed allowlist."""
    if (not isinstance(event, dict) or
            not {"ts", "level", "event"} <= set(event) <= {
                "ts", "level", "event", "peer", "reason", "state", "connection", "details", "msg"
            }):
        raise ValueError("invalid sanitized event")
    timestamp(event["ts"])
    if (not isinstance(event["level"], str) or event["level"] not in LEVELS or
            not isinstance(event["event"], str) or event["event"] not in EVENTS):
        raise ValueError("invalid sanitized event identity")
    peer = event.get("peer")
    if peer is not None and (
            not isinstance(peer, dict) or not peer or
            not set(peer) <= {"id", "direction"} or
            "id" in peer and (not isinstance(peer["id"], str) or peer["id"] not in PEERS) or
            "direction" in peer and
            (not isinstance(peer["direction"], str) or peer["direction"] not in {"inbound", "outbound"})):
        raise ValueError("invalid sanitized peer")
    reason = event.get("reason")
    if reason is not None:
        if not isinstance(reason, dict) or not reason or not set(reason) <= {
                "category", "deadline_ms", "disconnect_cause"}:
            raise ValueError("invalid sanitized reason")
        if ("category" in reason and
                (not isinstance(reason["category"], str) or reason["category"] not in REASONS)):
            raise ValueError("invalid sanitized reason category")
        if ("deadline_ms" in reason and
                (type(reason["deadline_ms"]) is not int or not 0 < reason["deadline_ms"] <= 0xFFFFFFFF)):
            raise ValueError("invalid sanitized deadline")
        if ("disconnect_cause" in reason and
                (type(reason["disconnect_cause"]) is not int or reason["disconnect_cause"] not in (0, 1, 2))):
            raise ValueError("invalid sanitized disconnect cause")
    state = event.get("state")
    if state is not None and (
            not isinstance(state, dict) or not state or not set(state) <= {"from", "to"} or
            any(not isinstance(value, str) or value not in WATCHDOG_STATES for value in state.values())):
        raise ValueError("invalid sanitized state")
    connection = event.get("connection")
    if connection is not None:
        if not isinstance(connection, dict) or not connection or not set(connection) <= {
                "timer_kind", "timing_kind", "delay_min_ms", "delay_max_ms"}:
            raise ValueError("invalid sanitized connection")
        if ("timer_kind" in connection and
                (not isinstance(connection["timer_kind"], str) or connection["timer_kind"] not in {"tc", "tw"}) or
                "timing_kind" in connection and
                (not isinstance(connection["timing_kind"], str) or
                 connection["timing_kind"] not in {"exact", "bounded"}) or
                any(type(connection[key]) is not int or not 0 <= connection[key] <= 0xFFFFFFFF
                    for key in ("delay_min_ms", "delay_max_ms") if key in connection)):
            raise ValueError("invalid sanitized connection values")
    details = event.get("details")
    if details is not None:
        if not isinstance(details, dict) or not details:
            raise ValueError("invalid sanitized details")
        if "alarm_type" in details:
            if (not set(details) <= {"alarm_type", "alarm_object_kind", "alarm_object_id", "alarm_replayed"} or
                    not isinstance(details["alarm_type"], str) or details["alarm_type"] not in ALARM_TYPES or
                    "alarm_object_kind" in details and
                    (not isinstance(details["alarm_object_kind"], str) or
                     details["alarm_object_kind"] != "peer") or
                    "alarm_object_id" in details and
                    (not isinstance(details["alarm_object_id"], str) or details["alarm_object_id"] not in PEERS) or
                    "alarm_replayed" in details and type(details["alarm_replayed"]) is not bool):
                raise ValueError("invalid sanitized alarm details")
        elif (not set(details) <= {"route_tier", "priority"} or
              "route_tier" in details and
              (not isinstance(details["route_tier"], str) or details["route_tier"] not in ROUTE_TIERS) or
              "priority" in details and
              (type(details["priority"]) is not int or not 0 <= details["priority"] <= 65535)):
            raise ValueError("invalid sanitized route details")
    message = event.get("msg")
    if message is not None and (
            not isinstance(message, dict) or not message or
            not set(message) <= MESSAGE_NUMBERS | {"route_peer_id"} or
            any(type(value) is not int or not 0 <= value <= 0xFFFFFFFF
                for key, value in message.items() if key != "route_peer_id") or
        "route_peer_id" in message and
        (not isinstance(message["route_peer_id"], str) or message["route_peer_id"] not in PEERS)):
        raise ValueError("invalid sanitized message")


def sanitize_event(event, start_time, end_time):
    if not isinstance(event, dict):
        raise ValueError("invalid event")
    name = event.get("event")
    if not isinstance(name, str) or name not in EVENTS:
        return None
    time = timestamp(event.get("ts"))
    if not start_time <= time <= end_time:
        raise ValueError("event outside collection interval")
    level = event.get("level")
    if not isinstance(level, str) or level not in LEVELS:
        raise ValueError("invalid event level")
    safe = {"ts": event["ts"], "level": level, "event": name}
    peer = event.get("peer")
    if isinstance(peer, dict):
        safe_peer = {}
        if peer.get("id") in PEERS:
            safe_peer["id"] = peer["id"]
        if peer.get("direction") in ("inbound", "outbound"):
            safe_peer["direction"] = peer["direction"]
        if safe_peer:
            safe["peer"] = safe_peer
    reason = event.get("reason")
    if isinstance(reason, dict):
        safe_reason = {}
        if reason.get("category") in REASONS:
            safe_reason["category"] = reason["category"]
        if (name in {"diameter.peer.capx_timeout", "diameter.peer.dpa_timeout"} and
                type(reason.get("deadline_ms")) is int and 0 < reason["deadline_ms"] <= 0xFFFFFFFF):
            safe_reason["deadline_ms"] = reason["deadline_ms"]
        if (name in {"diameter.peer.dpr_received", "diameter.peer.dpr_sent"} and
                type(reason.get("disconnect_cause")) is int and reason["disconnect_cause"] in (0, 1, 2)):
            safe_reason["disconnect_cause"] = reason["disconnect_cause"]
        if safe_reason:
            safe["reason"] = safe_reason
    state = event.get("state")
    if name == "diameter.peer.watchdog" and isinstance(state, dict):
        safe_state = {key: state[key] for key in ("from", "to") if state.get(key) in WATCHDOG_STATES}
        if safe_state:
            safe["state"] = safe_state
    connection = event.get("connection")
    if name == "diameter.peer.reconnect_scheduled" and isinstance(connection, dict):
        safe_connection = {}
        if connection.get("timer_kind") in ("tc", "tw"):
            safe_connection["timer_kind"] = connection["timer_kind"]
        if connection.get("timing_kind") in ("exact", "bounded"):
            safe_connection["timing_kind"] = connection["timing_kind"]
        for key in ("delay_min_ms", "delay_max_ms"):
            if type(connection.get(key)) is int and 0 <= connection[key] <= 0xFFFFFFFF:
                safe_connection[key] = connection[key]
        if safe_connection:
            safe["connection"] = safe_connection
    details = event.get("details")
    if isinstance(details, dict) and details.get("alarm_type") in ALARM_TYPES:
        alarm = {"alarm_type": details["alarm_type"]}
        if details.get("alarm_object_kind") == "peer" and details.get("alarm_object_id") in PEERS:
            alarm["alarm_object_kind"] = "peer"
            alarm["alarm_object_id"] = details["alarm_object_id"]
        if type(details.get("alarm_replayed")) is bool:
            alarm["alarm_replayed"] = details["alarm_replayed"]
        safe["details"] = alarm
    elif isinstance(details, dict) and name in {
            "diameter.routing.selected", "diameter.routing.forwarded", "diameter.routing.failover"}:
        route = {}
        if details.get("route_tier") in ROUTE_TIERS:
            route["route_tier"] = details["route_tier"]
        if type(details.get("priority")) is int and 0 <= details["priority"] <= 65535:
            route["priority"] = details["priority"]
        if route:
            safe["details"] = route
    message = event.get("msg")
    if isinstance(message, dict):
        numeric = {
            key: value for key, value in message.items()
            if key in MESSAGE_NUMBERS and type(value) is int and 0 <= value <= 0xFFFFFFFF
        }
        if message.get("route_peer_id") in PEERS:
            numeric["route_peer_id"] = message["route_peer_id"]
        if numeric:
            safe["msg"] = numeric
    validate_sanitized_event(safe)
    return safe


def sanitize(source, destination, start, end):
    start_time, end_time = timestamp(start), timestamp(end)
    if start_time >= end_time:
        raise ValueError("invalid collection interval")
    with open(source, encoding="utf-8") as incoming, open(destination, "x", encoding="utf-8") as outgoing:
        for line in incoming:
            event = json.loads(line, object_pairs_hook=object_without_duplicates)
            safe = sanitize_event(event, start_time, end_time)
            if safe is not None:
                outgoing.write(json.dumps(safe, sort_keys=True, separators=(",", ":")) + "\n")


if __name__ == "__main__":
    if len(sys.argv) != 5:
        print("Usage: sanitize-logs.py RAW OUTPUT START_UTC END_UTC", file=sys.stderr)
        sys.exit(2)
    try:
        sanitize(*sys.argv[1:])
    except (OSError, UnicodeError, ValueError, TypeError) as error:
        print(f"Log sanitization failed: {type(error).__name__}", file=sys.stderr)
        sys.exit(1)
