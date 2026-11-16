#!/usr/bin/env python3
"""Audit selected F4 raw-event schemas without publishing their contents."""

import datetime
import importlib.util
import json
import pathlib
import re
import sys


SECTIONS = {
    "local": {"origin_host", "origin_realm"},
    "peer": {"id", "origin_host", "origin_realm", "identity_source", "configured_origin_host",
             "configured_origin_realm", "vendor_id", "product_name", "applications", "role", "direction"},
    "transport": {"protocol", "local_address", "local_port", "remote_address", "remote_port",
                  "sctp_local_addresses", "sctp_remote_addresses", "bound_device"},
    "state": {"from", "to"},
    "reason": {"category", "detail", "deadline_ms", "disconnect_cause"},
    "connection": {"uptime_ms", "reconnect_attempt", "timer_kind", "timing_kind", "delay_min_ms",
                   "delay_max_ms", "scheduling_anchor", "observed_at_ms"},
    "msg": {"route_peer_id", "session_id_hash", "hop_by_hop_id", "end_to_end_id", "command_code",
            "application_id", "message_origin_host", "destination_realm", "result_code"},
    "impact": {"realms_without_route"},
}
EVENT_LEVELS = {
    "diameter.peer.up": "info",
    "diameter.peer.admission_rejected": "warning",
    "diameter.routing.selected": "debug",
    "diameter.routing.forwarded": "debug",
    "diameter.sctp.path_down": "warning",
    "diameter.sctp.path_up": "info",
}
LIST_FIELDS = {
    ("peer", "applications"),
    ("transport", "sctp_local_addresses"),
    ("transport", "sctp_remote_addresses"),
    ("impact", "realms_without_route"),
}
INTEGER_FIELDS = {
    ("peer", "vendor_id"), ("transport", "local_port"), ("transport", "remote_port"),
    ("reason", "deadline_ms"), ("reason", "disconnect_cause"),
    ("connection", "uptime_ms"), ("connection", "reconnect_attempt"),
    ("connection", "delay_min_ms"), ("connection", "delay_max_ms"),
    ("connection", "observed_at_ms"),
    ("msg", "hop_by_hop_id"), ("msg", "end_to_end_id"), ("msg", "command_code"),
    ("msg", "application_id"), ("msg", "result_code"),
}
PEERS = {"external-mme", "external-hss", "external-hss-alt"}
NEVER_LOG_KEYS = {
    "authentication_material", "subscriber_profile", "imsi", "msisdn", "payload",
    "packet", "session_id", "secret", "credential",
}
HASH = re.compile(r"^[0-9a-f]{64}$")
TIMESTAMP = re.compile(r"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{6}Z$")
SANITIZER_SPEC = importlib.util.spec_from_file_location(
    "interop_log_sanitizer", pathlib.Path(__file__).with_name("sanitize-logs.py")
)
SANITIZER = importlib.util.module_from_spec(SANITIZER_SPEC)
SANITIZER_SPEC.loader.exec_module(SANITIZER)


def fail(message):
    raise ValueError(message)


def validate_event(event):
    """Validate one selected connection, routing, or rejection event's F4 schema.

    This is a schema audit only; it does not establish payload privacy.
    """
    if (not isinstance(event, dict) or set(event) != set(SECTIONS) | {
            "ts", "level", "event", "node", "service", "details"}):
        fail("invalid event envelope")
    name = event["event"]
    if (not isinstance(name, str) or name not in EVENT_LEVELS or event["level"] != EVENT_LEVELS[name] or
            not isinstance(event["node"], str) or not event["node"] or event["service"] != "opendsc"):
        fail("invalid event identity or level")
    timestamp = event["ts"]
    if not isinstance(timestamp, str) or not TIMESTAMP.fullmatch(timestamp):
        fail("invalid event timestamp")
    try:
        datetime.datetime.strptime(timestamp, "%Y-%m-%dT%H:%M:%S.%fZ")
    except ValueError:
        fail("invalid event timestamp")
    for section, keys in SECTIONS.items():
        value = event[section]
        if not isinstance(value, dict) or set(value) != keys:
            fail("invalid event context")
        for key, item in value.items():
            if item is None:
                continue
            path = (section, key)
            if path in INTEGER_FIELDS and type(item) is int:
                continue
            if path in LIST_FIELDS and isinstance(item, list):
                element_type = int if path == ("peer", "applications") else str
                if all(type(element) is element_type for element in item):
                    continue
            elif path not in INTEGER_FIELDS and isinstance(item, str):
                continue
            fail("invalid nested event field")
    details = event["details"]
    if not isinstance(details, dict):
        fail("invalid event details")
    if name in ("diameter.routing.selected", "diameter.routing.forwarded"):
        msg = event["msg"]
        if (set(details) != {"route_tier", "priority"} or
                details["route_tier"] not in ("direct", "exact", "wildcard", "default") or
                type(details["priority"]) is not int or not 0 <= details["priority"] <= 65535 or
                not isinstance(msg["route_peer_id"], str) or msg["route_peer_id"] not in PEERS or
                any(type(msg[key]) is not int or not 0 <= msg[key] <= 0xFFFFFFFF
                    for key in ("command_code", "application_id", "hop_by_hop_id", "end_to_end_id")) or
                msg["session_id_hash"] is not None and
                (not isinstance(msg["session_id_hash"], str) or not HASH.fullmatch(msg["session_id_hash"]))):
            fail("invalid routing event fields")
    elif details:
        fail("unexpected event details")
    elif name == "diameter.peer.up" and (not isinstance(event["peer"]["id"], str) or
                                          event["peer"]["id"] not in PEERS):
        fail("invalid admitted peer")
    elif name == "diameter.peer.admission_rejected" and event["reason"]["category"] != "unknown_address":
        fail("invalid rejection reason")


def validate_reference(raw, sanitized, start, end):
    """Validate schema and match a private event to one sanitized observation."""
    validate_privacy(raw)
    if SANITIZER.sanitize_event(raw, start, end) != sanitized:
        fail("raw event does not match sanitized reference")


def validate_privacy(event):
    """Reject never-log fields and unbounded free-form detail in selected F4 events."""
    validate_event(event)
    reject_never_log_fields(event)
    if event["reason"]["detail"] is not None:
        fail("unbounded event detail is not valid F4 evidence")


def reject_never_log_fields(value):
    """Reject catalogued never-log field names anywhere in a raw event."""
    def inspect(value):
        if isinstance(value, dict):
            if any(key.casefold() in NEVER_LOG_KEYS for key in value):
                fail("never-log field present")
            for child in value.values():
                inspect(child)
        elif isinstance(value, list):
            for child in value:
                inspect(child)

    inspect(value)


def unique_object(pairs):
    value = {}
    for key, item in pairs:
        if key in value:
            fail("duplicate event field")
        value[key] = item
    return value


if __name__ == "__main__":
    if len(sys.argv) != 1:
        print("Usage: log-schema.py < PRIVATE_EVENT_JSON", file=sys.stderr)
        sys.exit(2)
    try:
        raw = sys.stdin.buffer.read(1048577)
        if len(raw) > 1048576:
            fail("event exceeds size limit")
        validate_event(json.loads(raw, object_pairs_hook=unique_object))
    except (UnicodeError, ValueError, TypeError) as error:
        print(f"F4 schema audit failed: {type(error).__name__}", file=sys.stderr)
        sys.exit(1)
    print("Selected event schema and prohibited-field checks passed; privacy scope is limited")
