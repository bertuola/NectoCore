#!/usr/bin/env python3
"""Validate supplementary independent SCTP multihoming evidence, never F7 acceptance."""

import datetime
import hashlib
import io
import ipaddress
import json
import os
from pathlib import Path
import stat
import sys

import results
import verify_capture_ng

ROLES = {"MME": "external-mme", "HSS": "external-hss", "HSS_ALT": "external-hss-alt"}
PHASES = ("primary", "secondary", "recovered")


def event_time(event):
    return int(datetime.datetime.strptime(event["ts"], "%Y-%m-%dT%H:%M:%S.%fZ")
               .replace(tzinfo=datetime.timezone.utc).timestamp() * 1000000)


def path_failover(headers, events, exchanges, local, remote, role):
    """Require address switching on the same SCTP association (RFC 4960 section 6.4)."""
    if role not in ROLES or len(local) != 2 or len(remote) != 2 or len(exchanges) != 6:
        return False
    selected = [event for event in events if event.get("peer", {}).get("id") == ROLES[role]]
    admitted = [event for event in selected if event.get("event") == "diameter.peer.up"]
    if len(admitted) != 1:
        return False
    transport = admitted[0].get("transport", {})
    if (transport.get("protocol") != "sctp" or
        any(type(transport.get(key)) is not int or not 1 <= transport[key] <= 65535
            for key in ("local_port", "remote_port")) or
        transport.get("sctp_local_addresses") is None or
        transport.get("sctp_remote_addresses") is None or
        sorted(transport["sctp_local_addresses"]) != sorted(str(ipaddress.IPv4Address(a)) for a in local) or
        sorted(transport["sctp_remote_addresses"]) != sorted(str(ipaddress.IPv4Address(a)) for a in remote)):
        return False
    windows, identifiers, associations = {}, set(), set()
    for phase in PHASES:
        phase_headers = []
        for command in (316, 318):
            observations = [e for e in exchanges if e.get("phase") == phase and
                            e.get("command_code") == command]
            if len(observations) != 1:
                return False
            observation = observations[0]
            if (set(observation) != {"phase", "command_code", "end_to_end_id", "result_code"} or
                type(observation["result_code"]) is not int or observation["result_code"] != 2001 or
                type(observation["end_to_end_id"]) is not int or
                not 0 <= observation["end_to_end_id"] <= 0xFFFFFFFF or
                observation["end_to_end_id"] in identifiers):
                return False
            end = observation["end_to_end_id"]
            identifiers.add(end)
            matched = [h for h in headers if h["src"] in local + remote and h["dst"] in local + remote
                       and int.from_bytes(h["header"][5:8], "big") == command
                       and int.from_bytes(h["header"][8:12], "big") == 16777251
                       and int.from_bytes(h["header"][16:20], "big") == end]
            if len(matched) != 2:
                return False
            request, answer = sorted(matched, key=lambda h: h["timestamp_us"])
            path = 1 if phase == "secondary" else 0
            src, dst = (remote[path], local[path]) if role == "MME" else (local[path], remote[path])
            if ((request["src"], request["dst"], request["header"][4]) != (src, dst, 0xC0) or
                (answer["src"], answer["dst"], answer["header"][4]) != (dst, src, 0x40) or
                request["header"][12:16] != answer["header"][12:16] or
                (request["src_port"], request["dst_port"]) !=
                (answer["dst_port"], answer["src_port"]) or
                (request["dst_port"] if role == "MME" else request["src_port"]) !=
                transport["local_port"] or
                (request["src_port"] if role == "MME" else request["dst_port"]) !=
                transport["remote_port"] or
                any(type(h.get("sctp_verification_tag")) is not int or
                    not 1 <= h["sctp_verification_tag"] <= 0xFFFFFFFF for h in matched)):
                return False
            associations.add((request["src_port"], request["dst_port"],
                              request["sctp_verification_tag"], answer["sctp_verification_tag"]))
            phase_headers.extend(matched)
        windows[phase] = (min(h["timestamp_us"] for h in phase_headers),
                          max(h["timestamp_us"] for h in phase_headers))
    if len(associations) != 1 or event_time(admitted[0]) > windows["primary"][0]:
        return False
    for name, before, after in (("diameter.sctp.path_down", "primary", "secondary"),
                                ("diameter.sctp.path_up", "secondary", "recovered")):
        transitions = [event for event in selected if event.get("event") == name and
                       event.get("transport", {}).get("remote_address") ==
                       str(ipaddress.IPv4Address(remote[0])) and
                       windows[before][1] < event_time(event) < windows[after][0]]
        if len(transitions) != 1:
            return False
    return not any(event.get("event") in ("diameter.peer.down", "diameter.sctp.association_down")
                   and windows["primary"][0] <= event_time(event) <= windows["recovered"][1]
                   for event in selected)


def private_bytes(path, limit):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
    with os.fdopen(fd, "rb") as stream:
        info = os.fstat(stream.fileno())
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or
            info.st_mode & 0o777 != 0o600 or info.st_nlink != 1 or info.st_size > limit):
            raise ValueError("unsafe supplementary evidence file")
        data = stream.read(limit + 1)
        after = os.fstat(stream.fileno())
        if len(data) > limit or (info.st_size, info.st_mtime_ns, info.st_ctime_ns) != (
                after.st_size, after.st_mtime_ns, after.st_ctime_ns):
            raise ValueError("supplementary evidence changed during verification")
        return data


def observation(data):
    if (not isinstance(data, dict) or set(data) != {
            "source", "started_at_utc", "completed_at_utc", "cases"} or
        data["source"] != "independent-mme-hss" or not isinstance(data["cases"], list) or
        len(data["cases"]) != 3):
        raise ValueError("invalid independent multihoming observation")
    start = results.parse_timestamp(data["started_at_utc"])
    end = results.parse_timestamp(data["completed_at_utc"])
    if start >= end:
        raise ValueError("invalid multihoming observation interval")
    seen = set()
    for case in data["cases"]:
        if (not isinstance(case, dict) or set(case) != {"role", "exchanges"} or
            not isinstance(case["role"], str) or case["role"] not in ROLES or
            case["role"] in seen or not isinstance(case["exchanges"], list) or
            len(case["exchanges"]) != 6):
            raise ValueError("invalid multihoming role or exchanges")
        seen.add(case["role"])
        for exchange in case["exchanges"]:
            if (not isinstance(exchange, dict) or set(exchange) != {
                    "phase", "command_code", "end_to_end_id", "result_code"} or
                exchange["phase"] not in PHASES or type(exchange["command_code"]) is not int or
                exchange["command_code"] not in (316, 318) or
                any(type(exchange[key]) is not int or not 0 <= exchange[key] <= 0xFFFFFFFF
                    for key in ("end_to_end_id", "result_code"))):
                raise ValueError("unsafe multihoming exchange observation")
    return data


def validate(run, configured, created):
    run = results.private_directory(run)
    observed_raw = private_bytes(Path(run) / ".multihoming-observation.json", 65536)
    data = observation(json.loads(observed_raw, object_pairs_hook=results.unique_object))
    start, end = (results.parse_timestamp(data[key]) for key in
                  ("started_at_utc", "completed_at_utc"))
    now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
    if start < results.parse_timestamp(created) or end > now:
        raise ValueError("multihoming evidence interval is outside the current run")
    headers, captures = [], []
    for artifact in ("capture-90", "capture-91"):
        marker = json.loads(private_bytes(Path(run) / f".{artifact}.meta.json", 4096),
                            object_pairs_hook=results.unique_object)
        capture = {"artifact_id": artifact, "path": artifact + ".pcapng",
                   "sha256": marker["sha256"], "transport": "sctp",
                   "captured_at_utc": marker["start_utc"]}
        raw = private_bytes(Path(run) / capture["path"], 16777216)
        verified = verify_capture_ng.extract(io.BytesIO(raw), "sctp")
        if hashlib.sha256(raw).hexdigest() != capture["sha256"]:
            raise ValueError("multihoming capture hash mismatch")
        results.validate_capture_window(run, capture, start, end)
        headers.extend(verified)
        captures.append({"path": capture["path"], "sha256": capture["sha256"]})
    low, high = (int(t.replace(tzinfo=datetime.timezone.utc).timestamp() * 1000000)
                 for t in (start, end))
    headers = [h for h in headers if low <= h["timestamp_us"] < high + 1000000]
    raw_log = private_bytes(Path(run) / "opendsc.raw.jsonl", 16777216)
    events = [json.loads(line, object_pairs_hook=results.unique_object)
              for line in raw_log.splitlines() if line.strip()]
    for event in events:
        if not isinstance(event, dict):
            raise ValueError("invalid multihoming log event")
        results.LOG_SCHEMA.reject_never_log_fields(event)
        if event.get("event") in ("diameter.peer.up", "diameter.sctp.path_down",
                                  "diameter.sctp.path_up"):
            results.LOG_SCHEMA.validate_privacy(event)
    log_marker = json.loads(private_bytes(Path(run) / "opendsc.raw.meta.json", 4096),
                            object_pairs_hook=results.unique_object)
    if (not isinstance(log_marker, dict) or set(log_marker) != {
            "start_utc", "end_utc", "raw_sha256", "events_sha256"} or
        log_marker["raw_sha256"] != hashlib.sha256(raw_log).hexdigest() or
        log_marker["events_sha256"] != hashlib.sha256(
            private_bytes(Path(run) / "opendsc.events.jsonl", 16777216)).hexdigest() or
        results.parse_timestamp(log_marker["start_utc"]) > start or
        results.parse_timestamp(log_marker["end_utc"]) < end + datetime.timedelta(seconds=1)):
        raise ValueError("multihoming log collection does not cover the observation")
    events = [event for event in events if low <= event_time(event) < high + 1000000]
    for case in data["cases"]:
        if not path_failover(headers, events, case["exchanges"], configured["DSC"],
                             configured[case["role"]], case["role"]):
            raise ValueError("multihoming path-failover evidence did not pass")
    return {"profile": "optional-sctp-multihoming", "status": "passed",
            "f7_acceptance": False, "captures": captures,
            "started_at_utc": data["started_at_utc"], "completed_at_utc": data["completed_at_utc"],
            "observation_sha256": hashlib.sha256(observed_raw).hexdigest(),
            "configuration_sha256": {
                name: hashlib.sha256(private_bytes(Path(run) / name, 65536)).hexdigest()
                for name in ("diameter.json", "sys.config")},
            "log_sha256": hashlib.sha256(raw_log).hexdigest(),
            "cases": data["cases"]}


def write_private(run, name, value):
    results.private_directory(run)
    fd = os.open(Path(run) / name,
                 os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "w") as stream:
        json.dump(value, stream, sort_keys=True)
        stream.write("\n")
        stream.flush()
        os.fsync(stream.fileno())


def main(args):
    try:
        mode, run, *rest = args
        if mode == "record" and not rest:
            raw = sys.stdin.buffer.read(65537)
            if len(raw) > 65536:
                raise ValueError("multihoming observation exceeds size limit")
            value = observation(json.loads(raw, object_pairs_hook=results.unique_object))
            write_private(run, ".multihoming-observation.json", value)
        elif mode == "validate" and len(rest) == 9:
            configured = {role: [ipaddress.IPv4Address(a).packed for a in rest[i * 2:i * 2 + 2]]
                          for i, role in enumerate(("DSC", "MME", "HSS", "HSS_ALT"))}
            report = validate(run, configured, rest[-1])
            write_private(run, "multihoming-result.json", report)
        elif mode == "blocked" and len(rest) == 1 and rest[0] in (
                "vendor_unavailable", "evidence_invalid", "cleanup_failed"):
            write_private(run, "multihoming-result.json", {
                "profile": "optional-sctp-multihoming", "status": "blocked",
                "f7_acceptance": False, "reason": rest[0]})
        else:
            raise ValueError("invalid multihoming validator arguments")
    except (ValueError, OSError, KeyError, TypeError, verify_capture_ng.VerificationError) as error:
        print(f"Multihoming evidence failed ({type(error).__name__})", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
