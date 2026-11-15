#!/usr/bin/env python3
"""Stage only validated, current-run interop evidence for CI upload."""

import hashlib
import datetime
import json
import os
import re
import stat
import sys

import results


MAX_MANIFEST = 1048576
MAX_EVENTS = 16777216
RUN_ID = re.compile(r"^F[1-9][0-9]*-[0-9]{8}T[0-9]{6}Z-[A-Za-z0-9]{8,32}$")


def fail(message):
    raise ValueError(message)


def read_private(run, name, maximum):
    if "/" in name or name in ("", ".", ".."):
        fail("invalid evidence filename")
    fd = os.open(os.path.join(run, name), os.O_RDONLY | os.O_NOFOLLOW)
    with os.fdopen(fd, "rb") as stream:
        info = os.fstat(stream.fileno())
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or
                info.st_mode & 0o777 != 0o600 or info.st_nlink != 1):
            fail("evidence file must be owner-only")
        raw = stream.read(maximum + 1)
        if len(raw) > maximum:
            fail("evidence file exceeds size limit")
        after = os.fstat(stream.fileno())
        if (info.st_size, info.st_mtime_ns, info.st_ctime_ns) != (
                after.st_size, after.st_mtime_ns, after.st_ctime_ns):
            fail("evidence file changed during validation")
    return raw


def validate_event_files(run):
    event_path = os.path.join(run, "opendsc.events.jsonl")
    marker_path = os.path.join(run, "opendsc.events.meta.json")
    event_exists = os.path.lexists(event_path)
    marker_exists = os.path.lexists(marker_path)
    if not event_exists and not marker_exists:
        return []
    if not event_exists or not marker_exists:
        fail("sanitized event artifact is incomplete")
    try:
        raw = read_private(run, "opendsc.events.jsonl", MAX_EVENTS)
        marker_raw = read_private(run, "opendsc.events.meta.json", 4096)
    except FileNotFoundError:
        fail("sanitized event artifact changed during validation")
    marker = json.loads(marker_raw, object_pairs_hook=results.unique_object)
    if (not isinstance(marker, dict) or set(marker) != {"start_utc", "end_utc", "sha256"} or
            marker["sha256"] != hashlib.sha256(raw).hexdigest()):
        fail("sanitized event metadata does not match the event file")
    start = results.parse_timestamp(marker["start_utc"]).replace(tzinfo=datetime.timezone.utc)
    end = results.parse_timestamp(marker["end_utc"]).replace(tzinfo=datetime.timezone.utc)
    if start >= end:
        fail("sanitized event interval is invalid")
    for line in raw.splitlines():
        event = json.loads(line, object_pairs_hook=results.unique_object)
        if results.SANITIZER.sanitize_event(event, start, end) != event:
            fail("event artifact is not sanitized")
    return [("opendsc.events.jsonl", raw), ("opendsc.events.meta.json", marker_raw)]


def validate_run(run):
    raw = read_private(run, "result.json", MAX_MANIFEST)
    result = json.loads(raw, object_pairs_hook=results.unique_object)
    if not isinstance(result, dict):
        fail("invalid run result")
    expected_fields = results.REQUIRED | results.RESULT_PRIVATE_FIELDS | {
        "overall_status", "completed_at_utc", "terminal_reason", "scenarios",
    }
    if set(result) != expected_fields:
        fail("invalid run result fields")
    results.validate_metadata(run, {key: result[key] for key in results.REQUIRED})
    results.validate_private_peer_observations(
        run, result["peer_observations_ref"], result["peers"]
    )
    if result["overall_status"] not in ("passed", "failed", "blocked"):
        fail("run result is not terminal")
    if result["completed_at_utc"] is None:
        fail("terminal result has no completion time")
    results.verify_run_id_reservation(run, result["run_id"])
    results.validate_scenarios(result["scenarios"], run, result)
    return raw, result


def safe_copy(directory, name, raw):
    destination = os.open(
        os.path.join(directory, name),
        os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW,
        0o600,
    )
    with os.fdopen(destination, "wb") as stream:
        stream.write(raw)
        stream.flush()
        os.fsync(stream.fileno())
    return hashlib.sha256(raw).hexdigest()


def stage(run_path):
    run = results.private_directory(run_path)
    basename = os.path.basename(run)
    if not RUN_ID.fullmatch(basename):
        fail("invalid current run directory")

    validation_error = None
    result_raw = None
    result = None
    try:
        result_raw, result = validate_run(run)
    except (ValueError, KeyError, TypeError, OSError, json.JSONDecodeError):
        validation_error = "run_evidence_invalid"

    event_files = []
    try:
        event_files = validate_event_files(run)
    except (ValueError, KeyError, TypeError, OSError, json.JSONDecodeError):
        if validation_error is None:
            validation_error = "sanitized_logs_invalid"

    output = os.path.join(run, "staged-artifacts")
    os.mkdir(output, 0o700)
    files = []
    if result_raw is not None and validation_error is None:
        files.append(("result.json", result_raw))
        capture_hashes = {}
        for case in result["scenarios"]:
            for capture in case["capture_refs"]:
                capture_hashes[capture["path"]] = capture["sha256"]
        for name in sorted(capture_hashes):
            try:
                data = read_private(run, name, 67108864)
            except (OSError, ValueError):
                validation_error = "capture_excluded"
                continue
            if hashlib.sha256(data).hexdigest() != capture_hashes[name]:
                validation_error = "capture_excluded"
                continue
            files.append((name, data))
    for name, data in event_files:
        files.append((name, data))

    hashes = []
    for name, data in files:
        hashes.append({"path": name, "sha256": safe_copy(output, name, data)})
    manifest = {
        "run_id": basename,
        "status": result["overall_status"] if result is not None else "blocked",
        "validation": "valid" if validation_error is None else validation_error,
        "files": hashes,
    }
    manifest_raw = (json.dumps(manifest, sort_keys=True, indent=2) + "\n").encode("ascii")
    safe_copy(output, "staging-manifest.json", manifest_raw)
    directory = os.open(output, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        os.fsync(directory)
    finally:
        os.close(directory)
    if validation_error is not None:
        fail("staging completed with excluded or invalid evidence")
    return output


def main(argv):
    if len(argv) != 2:
        print("Usage: stage-artifacts.sh RUN_DIRECTORY", file=sys.stderr)
        return 2
    try:
        output = stage(argv[1])
    except (ValueError, KeyError, TypeError, OSError, json.JSONDecodeError) as exc:
        print(f"Interop artifact staging failed: {exc}", file=sys.stderr)
        return 1
    print(output)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
