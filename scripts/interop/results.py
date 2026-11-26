#!/usr/bin/env python3
"""Initialize private run metadata without inferring peer versions."""

import datetime
import fcntl
import hashlib
import importlib.util
import ipaddress
import json
import os
import re
import stat
import subprocess
import sys
import tempfile
from contextlib import ExitStack

import oracles
import verify_capture_ng


ROOT = os.path.realpath(os.path.join(os.path.dirname(__file__), "../.."))
EVIDENCE_ROOT = os.path.join(ROOT, "interop-evidence")
REPORT_PATH = os.path.join(ROOT, "docs", "interop", "F7.md")
RUN_ID = re.compile(r"^(F[1-9][0-9]*)-([0-9]{8}T[0-9]{6}Z)-([A-Za-z0-9]{8,32})$")
VALUE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9 _+.-]{0,127}$")
ADDRESS = re.compile(r"(?<![A-Za-z0-9])(?:[0-9]{1,3}\.){3}[0-9]{1,3}(?![A-Za-z0-9])")
HOSTNAME = re.compile(r"(?i)(?<![A-Za-z0-9])[a-z][a-z0-9-]*\.[a-z][a-z0-9.-]*")
REQUIRED = {
    "run_id", "feature", "started_at_utc", "tier", "transport", "opendsc_version",
    "commit", "worktree_state", "otp_version", "rebar3_version", "tools", "peers", "timers",
}
PEER_FIELDS = {
    "role", "vendor", "product", "product_build", "diameter_stack_version",
    "identity_observed", "origin_host", "origin_realm", "address_plan", "capabilities",
}
ADDRESS_PLAN_FIELDS = {"opendsc_address", "opendsc_port", "peer_address", "peer_port"}
CAPABILITY_FIELDS = {
    "vendor_ids", "auth_application_ids", "accounting_application_ids",
    "vendor_specific_application_ids",
}
PLACEHOLDERS = {
    "unknown", "not available", "not applicable", "tbd", "unspecified", "none",
    "replace_with_actual_value", "replace with actual value", "replace_with_observed_value",
    "record_actual_value",
}
CASE_ID = re.compile(r"^I-(?:F[1-9][0-9]*|E2E)-[0-9]{2,3}$")
BLOCK_REASONS = {
    "not_reached", "vendor_unavailable", "capture_unavailable", "preflight_failed",
    "cleanup_failed", "evidence_invalid", "scenario_blocked", "independent_run_provenance",
}
SCENARIO_FIELDS = {
    "case_id", "status", "started_at_utc", "completed_at_utc", "expected", "observed",
    "log_event_refs", "capture_refs", "block_reason", "configuration_ref",
}
CONFIG_FIELDS = {"path", "sha256"}
CAPTURE_FIELDS = {"artifact_id", "path", "sha256", "transport", "captured_at_utc"}
EVENT_FIELDS = {"path", "sha256", "line"}
REPORT_CASE_FIELDS = SCENARIO_FIELDS - {"configuration_ref"}
PEER_OBSERVATIONS_PATH = ".peer-observations.json"
PEER_OBSERVATIONS_REF_FIELDS = {"path", "sha256"}
INIT_PRIVATE_FIELDS = {"private_peer_observations"}
RESULT_PRIVATE_FIELDS = {"peer_observations_ref"}
MAX_PEER_OBSERVATIONS = 65536
CASE_ORACLES = {
    "I-F1-01": ("capabilities", None, 2),
    "I-F1-02": ("watchdog", None, 2),
    "I-F1-03": ("disconnect", None, 2),
    "I-F1-04": ("outbound-identity-mismatch", "host", 2),
    "I-F1-05": ("unknown-peer", None, 1),
    "I-F1-06": ("admission-rejection", "identity-host", 1),
    "I-F1-07": ("admission-rejection", "identity-realm", 1),
    "I-F1-08": ("admission-rejection", "wrong-direction", 1),
    "I-F1-09": ("duplicate-connection", None, 1),
    "I-F1-10": ("inbound-capabilities-timeout", None, 1),
    "I-F1-11": ("outbound-capabilities-timeout", None, 2),
    "I-F1-12": ("watchdog-failure", None, 4),
    "I-F1-13": ("disconnect-cause", ("mme", 0), 2),
    "I-F1-14": ("disconnect-cause", ("mme", 1), 2),
    "I-F1-15": ("disconnect-cause", ("mme", 2), 2),
    "I-F1-16": ("disconnect-cause", ("hss", 0), 3),
    "I-F1-17": ("disconnect-cause", ("hss", 1), 3),
    "I-F1-18": ("disconnect-cause", ("hss", 2), 3),
    "I-F1-19": ("shutdown", None, 6),
    "I-F1-20": ("outbound-identity-mismatch", "realm", 2),
    "I-F1-21": ("outbound-connect-failure", None, 2),
    "I-F1-22": ("outbound-capabilities", None, 2),
    "I-F3-01": ("s6a-relay", 316, 2),
    "I-F3-02": ("s6a-relay", 318, 2),
    "I-F4-01": ("structured-logging", None, 7),
    "I-F5-01": ("peer-alarm", None, 4),
    "I-F6-01": ("route-precedence", None, 4),
    "I-F6-02": ("unavailable-pool", 316, 1),
    "I-F6-03": ("connection-failover", 316, 5),
    "I-F6-04": ("direct-no-failover", "timeout", 3),
    "I-F6-05": ("direct-no-failover", "result_code", 2),
    "I-F6-06": ("direct-connection-failover", 316, 5),
    "I-E2E-01": ("end-to-end", None, 12),
}
F7_REQUIRED_LOCAL = frozenset(CASE_ORACLES)
F7_REQUIRED_CI = frozenset({"I-F1-01", "I-F1-05", "I-F3-01", "I-F3-02", "I-F6-01", "I-F6-03"})
SANITIZER_SPEC = importlib.util.spec_from_file_location(
    "interop_sanitizer", os.path.join(ROOT, "scripts/interop/sanitize-logs.py")
)
SANITIZER = importlib.util.module_from_spec(SANITIZER_SPEC)
SANITIZER_SPEC.loader.exec_module(SANITIZER)
LOG_SCHEMA_SPEC = importlib.util.spec_from_file_location(
    "interop_log_schema", os.path.join(ROOT, "scripts/interop/log-schema.py")
)
LOG_SCHEMA = importlib.util.module_from_spec(LOG_SCHEMA_SPEC)
LOG_SCHEMA_SPEC.loader.exec_module(LOG_SCHEMA)
OBSERVATION_SPEC = importlib.util.spec_from_file_location(
    "interop_observation", os.path.join(ROOT, "scripts/interop/sanitize-observation.py")
)
OBSERVATION = importlib.util.module_from_spec(OBSERVATION_SPEC)
OBSERVATION_SPEC.loader.exec_module(OBSERVATION)
DISCONNECT_CASES = frozenset(case_id for case_id, value in CASE_ORACLES.items()
                             if value[0] == "disconnect-cause")
MISMATCH_CASES = frozenset(case_id for case_id, value in CASE_ORACLES.items()
                           if value[0] == "outbound-identity-mismatch")


def fail(message):
    raise ValueError(message)


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            fail("duplicate metadata field")
        result[key] = value
    return result


def safe_text(value):
    return (isinstance(value, str) and VALUE.fullmatch(value) and
            not ADDRESS.search(value) and not HOSTNAME.search(value) and
            value.strip().lower() not in PLACEHOLDERS)


def validate_capabilities(value):
    if not isinstance(value, dict) or set(value) != CAPABILITY_FIELDS:
        fail("missing or unknown advertised capability fields")
    for identifiers in value.values():
        if (not isinstance(identifiers, list) or len(identifiers) > 64 or
                any(type(identifier) is not int or identifier < 0 or identifier > 0xFFFFFFFF
                    for identifier in identifiers) or
                len(identifiers) != len(set(identifiers))):
            fail("invalid advertised capability identifiers")


def validate_peer_metadata(peers):
    if not isinstance(peers, list) or len(peers) != 3:
        fail("MME, primary HSS and alternate HSS metadata are required")
    roles = set()
    for peer in peers:
        if not isinstance(peer, dict) or set(peer) != PEER_FIELDS:
            fail("missing or unknown peer metadata fields")
        role = peer["role"]
        if role not in ("MME", "HSS", "HSS_ALT") or role in roles:
            fail("MME and both HSS metadata records must be distinct")
        roles.add(role)
        if not all(safe_text(peer[key]) for key in
                   ("vendor", "product", "product_build", "diameter_stack_version")):
            fail("invalid peer product or version")
        if (peer["identity_observed"] is not True or
                peer["origin_host"] != f"<{role}-Origin-Host>" or
                peer["origin_realm"] != f"<{role}-Origin-Realm>"):
            fail("peer identities must be explicitly observed and redacted")
        plan = peer["address_plan"]
        if (not isinstance(plan, dict) or set(plan) != ADDRESS_PLAN_FIELDS or
                plan["opendsc_address"] != "<OpenDSC-IP>" or
                plan["peer_address"] != f"<{role}-IP>" or
                any(type(plan[key]) is not int or not 1 <= plan[key] <= 65535
                    for key in ("opendsc_port", "peer_port"))):
            fail("invalid or unredacted peer address plan")
        capabilities = peer["capabilities"]
        if not isinstance(capabilities, dict) or set(capabilities) != {"cer", "cea"}:
            fail("CER and CEA capabilities are required for every peer")
        validate_capabilities(capabilities["cer"])
        validate_capabilities(capabilities["cea"])
    if roles != {"MME", "HSS", "HSS_ALT"}:
        fail("MME, primary HSS and alternate HSS metadata are required")


def validate_peer_observations(value, peers):
    if not isinstance(value, dict) or set(value) != {"peers"}:
        fail("invalid private peer observation fields")
    observations = value["peers"]
    if not isinstance(observations, list) or len(observations) != 3:
        fail("private observations for all three peers are required")
    by_role = {}
    peer_addresses = set()
    dsc_addresses = set()
    for item in observations:
        if (not isinstance(item, dict) or
                set(item) != {"role", "observed_origin_host", "observed_origin_realm",
                              "address_plan"}):
            fail("invalid private peer observation")
        role = item["role"]
        if role not in ("MME", "HSS", "HSS_ALT") or role in by_role:
            fail("private peer observations must identify each peer once")
        for key in ("observed_origin_host", "observed_origin_realm"):
            identity = item[key]
            if (not isinstance(identity, str) or
                    not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.-]{0,252}", identity) or
                    identity.strip().lower() in PLACEHOLDERS or
                    "replace_with" in identity.strip().lower()):
                fail("invalid observed peer identity")
        plan = item["address_plan"]
        if (not isinstance(plan, dict) or set(plan) != {
                "opendsc_address", "opendsc_port", "peer_address", "peer_port"}):
            fail("invalid private peer address plan")
        try:
            opendsc_address = ipaddress.ip_address(plan["opendsc_address"])
            peer_address = ipaddress.ip_address(plan["peer_address"])
        except (ValueError, TypeError):
            fail("invalid private peer address")
        if opendsc_address.version != 4 or peer_address.version != 4:
            fail("private peer address plan must use IPv4")
        if (any(type(plan[key]) is not int or not 1 <= plan[key] <= 65535
                for key in ("opendsc_port", "peer_port")) or
                opendsc_address == peer_address):
            fail("invalid private peer address ports")
        if peer_address in peer_addresses or opendsc_address in peer_addresses:
            fail("private peer addresses must be distinct")
        peer_addresses.add(peer_address)
        dsc_addresses.add(opendsc_address)
        by_role[role] = item
    if set(by_role) != {"MME", "HSS", "HSS_ALT"} or len(dsc_addresses) != 1:
        fail("private peer observations have incomplete or inconsistent endpoints")
    public_by_role = {peer["role"]: peer for peer in peers}
    if set(public_by_role) != set(by_role):
        fail("private peer observations do not match public peer roles")
    for role, item in by_role.items():
        public_plan = public_by_role[role]["address_plan"]
        private_plan = item["address_plan"]
        if (public_plan["opendsc_port"] != private_plan["opendsc_port"] or
                public_plan["peer_port"] != private_plan["peer_port"]):
            fail("private peer observation ports do not match run metadata")
    return value


def validate_peer_observations_reference(reference):
    if (not isinstance(reference, dict) or set(reference) != PEER_OBSERVATIONS_REF_FIELDS or
            reference["path"] != PEER_OBSERVATIONS_PATH or
            not isinstance(reference["sha256"], str) or
            not re.fullmatch(r"[0-9a-f]{64}", reference["sha256"])):
        fail("invalid private peer observation reference")


def write_peer_observations(run, value, peers):
    validate_peer_observations(value, peers)
    raw = (json.dumps(value, sort_keys=True, indent=2) + "\n").encode("utf-8")
    target = os.path.join(run, PEER_OBSERVATIONS_PATH)
    fd = os.open(target, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    created = None
    try:
        info = os.fstat(fd)
        created = (info.st_dev, info.st_ino)
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or
                info.st_mode & 0o777 != 0o600 or info.st_nlink != 1):
            fail("private peer observation file must be owner-only")
        with os.fdopen(fd, "wb") as file:
            fd = -1
            file.write(raw)
            file.flush()
            os.fsync(file.fileno())
        directory = os.open(run, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
        try:
            os.fsync(directory)
        finally:
            os.close(directory)
    except BaseException:
        if fd >= 0:
            os.close(fd)
        if created is not None:
            try:
                info = os.lstat(target)
                if (info.st_dev, info.st_ino) == created and stat.S_ISREG(info.st_mode):
                    os.unlink(target)
            except FileNotFoundError:
                pass
        raise
    return {"path": PEER_OBSERVATIONS_PATH, "sha256": hashlib.sha256(raw).hexdigest()}


def validate_private_peer_observations(run, reference, peers):
    validate_peer_observations_reference(reference)
    path = os.path.join(run, reference["path"])
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
    with os.fdopen(fd, "rb") as file:
        info = os.fstat(file.fileno())
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or
                info.st_mode & 0o777 != 0o600 or info.st_nlink != 1):
            fail("private peer observation file must be owner-only")
        raw = file.read(MAX_PEER_OBSERVATIONS + 1)
        if len(raw) > MAX_PEER_OBSERVATIONS:
            fail("private peer observation file exceeds size limit")
        after = os.fstat(file.fileno())
        if (info.st_size, info.st_mtime_ns, info.st_ctime_ns) != (
                after.st_size, after.st_mtime_ns, after.st_ctime_ns):
            fail("private peer observation file changed during validation")
    if hashlib.sha256(raw).hexdigest() != reference["sha256"]:
        fail("private peer observation hash does not match the run manifest")
    observations = json.loads(raw, object_pairs_hook=unique_object)
    validate_peer_observations(observations, peers)
    return observations


def validate_timers(value):
    if (not isinstance(value, dict) or set(value) != {"tc_ms", "tw_ms"} or
            any(type(value[key]) is not int or not 1 <= value[key] <= 3600000
                for key in ("tc_ms", "tw_ms"))):
        fail("explicit positive Tc and Tw timer values are required")


def private_directory(path):
    if not os.path.isdir(path) or os.path.islink(path):
        fail("missing or symlinked run directory")
    resolved = os.path.realpath(path)
    info = os.stat(resolved)
    if info.st_uid != os.getuid() or info.st_mode & 0o777 != 0o700:
        fail("run directory must be owner-only")
    parent = os.stat(os.path.dirname(resolved))
    if parent.st_uid != os.getuid() or parent.st_mode & 0o022:
        fail("run directory parent has unsafe ownership or permissions")
    check = subprocess.run(
        ["git", "-C", ROOT, "check-ignore", "-q", "--", resolved + "/"],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False,
    )
    if check.returncode != 0:
        fail("run directory is not ignored")
    return resolved


def validate_metadata(run, data):
    if not isinstance(data, dict) or set(data) != REQUIRED:
        fail("missing or unknown run metadata fields")
    run_id = data["run_id"]
    match = RUN_ID.fullmatch(run_id) if isinstance(run_id, str) else None
    if not match or os.path.basename(run) != run_id or data["feature"] != match[1]:
        fail("invalid run identity")
    started = data["started_at_utc"]
    try:
        expected = datetime.datetime.strptime(match[2], "%Y%m%dT%H%M%SZ").strftime(
            "%Y-%m-%dT%H:%M:%SZ"
        )
    except ValueError:
        fail("invalid run timestamp")
    if started != expected:
        fail("run timestamp does not match run identity")
    if data["tier"] not in ("local", "ci") or data["transport"] not in ("tcp", "sctp"):
        fail("invalid run tier or transport")
    if data["tier"] == "ci" and data["transport"] != "tcp":
        fail("CI supports TCP only")
    if data["worktree_state"] not in ("clean", "dirty"):
        fail("invalid worktree state")
    if not isinstance(data["commit"], str) or not re.fullmatch(r"[0-9a-f]{40,64}", data["commit"]):
        fail("invalid commit")
    for key in ("opendsc_version", "otp_version", "rebar3_version"):
        if not safe_text(data[key]):
            fail("invalid runtime version")
    tools = data["tools"]
    if not isinstance(tools, dict) or set(tools) != {"tcpdump", "python3"}:
        fail("required tool versions are missing")
    if not all(safe_text(version) for version in tools.values()):
        fail("invalid tool version")
    validate_peer_metadata(data["peers"])
    validate_timers(data["timers"])


def validate_checkout_metadata(data):
    """Verify recorded checkout identity at the start of the run."""
    command = ["git", "--no-optional-locks", "-c", "core.fsmonitor=false", "-C", ROOT]
    revision = subprocess.run(
        command + ["rev-parse", "--verify", "HEAD^{commit}"],
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, check=False, timeout=10,
    )
    if revision.returncode or revision.stdout.strip() != data["commit"].encode("ascii"):
        fail("recorded commit does not match the checkout")
    status = subprocess.run(
        command + ["status", "--porcelain=v1", "-z", "--untracked-files=normal",
                   "--ignore-submodules=none"],
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, check=False, timeout=10,
    )
    if status.returncode or ("dirty" if status.stdout else "clean") != data["worktree_state"]:
        fail("recorded worktree state does not match the checkout")


def validate_tool_metadata(data):
    """Verify local tool versions without inferring peer implementation details."""
    with open(os.path.join(ROOT, ".tool-versions"), encoding="utf-8") as file:
        pin_text = file.read(4097)
    if len(pin_text) > 4096:
        fail("tool version pin file exceeds size limit")
    pins = re.findall(r"(?m)^rebar[ \t]+([0-9]+(?:\.[0-9]+){2,3})[ \t]*(?:#.*)?$", pin_text)
    if len(pins) != 1 or pins[0] != data["rebar3_version"]:
        fail("recorded rebar3 version does not match the project pin")
    if data["tools"]["python3"] != ".".join(str(item) for item in sys.version_info[:3]):
        fail("recorded Python version does not match the running interpreter")
    environment = dict(os.environ, OPENDSC_OTP_MODE="strict")
    checks = (
        (["escript", os.path.join(ROOT, "scripts/check_otp.escript")],
         rb"OpenDSC OTP ([0-9]+(?:\.[0-9]+){2,3}) \(strict; pin \1\)\n?",
         data["otp_version"]),
        (["rebar3", "--version"], rb"rebar ([0-9]+(?:\.[0-9]+){2,3})(?:[ \t].*)?\n?",
         data["rebar3_version"]),
        (["tcpdump", "--version"], rb"tcpdump version ([A-Za-z0-9._+-]+)(?:\n.*)?",
         data["tools"]["tcpdump"]),
    )
    for command, pattern, expected in checks:
        completed = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                   check=False, timeout=15, env=environment)
        match = re.fullmatch(pattern, completed.stdout, re.DOTALL)
        if completed.returncode or match is None or match.group(1).decode("ascii") != expected:
            fail("recorded tool version does not match the runtime")


def reserve_run_id(run_id):
    root = os.open(EVIDENCE_ROOT, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        info = os.fstat(root)
        if info.st_uid != os.getuid() or info.st_mode & 0o777 != 0o700:
            fail("run ID authority must be owner-only")
        fcntl.flock(root, fcntl.LOCK_EX | fcntl.LOCK_NB)
        if exists_at(root, ".registry-recovery-pending"):
            fail("run ID registry recovery is incomplete")
        try:
            os.stat(".used-run-ids", dir_fd=root, follow_symlinks=False)
        except FileNotFoundError:
            if exists_at(root, ".registry-established"):
                fail("run ID registry is missing and requires trusted recovery")
            with os.scandir(root) as entries:
                for entry in entries:
                    if not RUN_ID.fullmatch(entry.name):
                        continue
                    directory = os.open(entry.name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=root)
                    try:
                        try:
                            os.stat("result.json", dir_fd=directory, follow_symlinks=False)
                        except FileNotFoundError:
                            continue
                        fail("existing run history requires a preserved run ID registry")
                    finally:
                        os.close(directory)
            create_authority_sentinel(root)
            os.mkdir(".used-run-ids", 0o700, dir_fd=root)
        validate_authority_sentinel(root)
        os.fsync(root)
        registry = os.open(".used-run-ids", os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=root)
        try:
            info = os.fstat(registry)
            if info.st_uid != os.getuid() or info.st_mode & 0o777 != 0o700:
                fail("run ID registry must be owner-only")
            marker = os.open(run_id, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW,
                             0o600, dir_fd=registry)
            try:
                os.fsync(marker)
            finally:
                os.close(marker)
            os.fsync(registry)
        finally:
            os.close(registry)
    finally:
        os.close(root)


def verify_run_id_reservation(run, run_id):
    root = os.open(EVIDENCE_ROOT, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        info = os.fstat(root)
        if (info.st_uid != os.getuid() or info.st_mode & 0o777 != 0o700 or
                os.path.dirname(run) != os.path.realpath(EVIDENCE_ROOT)):
            fail("run ID authority does not match the run")
        if exists_at(root, ".registry-recovery-pending"):
            fail("run ID registry recovery is incomplete")
        validate_authority_sentinel(root)
        registry = os.open(".used-run-ids", os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=root)
        try:
            info = os.fstat(registry)
            if info.st_uid != os.getuid() or info.st_mode & 0o777 != 0o700:
                fail("run ID registry must be owner-only")
            marker = os.open(run_id, os.O_RDONLY | os.O_NOFOLLOW, dir_fd=registry)
            try:
                info = os.fstat(marker)
                if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or
                        info.st_mode & 0o777 != 0o600 or info.st_nlink != 1 or info.st_size != 0):
                    fail("invalid run ID reservation")
            finally:
                os.close(marker)
        finally:
            os.close(registry)
    finally:
        os.close(root)


def exists_at(directory, name):
    try:
        os.stat(name, dir_fd=directory, follow_symlinks=False)
        return True
    except FileNotFoundError:
        return False


def validate_authority_sentinel(root):
    fd = os.open(".registry-established", os.O_RDONLY | os.O_NOFOLLOW, dir_fd=root)
    try:
        info = os.fstat(fd)
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or
                info.st_mode & 0o777 != 0o600 or info.st_nlink != 1 or info.st_size != 0):
            fail("invalid run ID authority sentinel")
    finally:
        os.close(fd)


def create_authority_sentinel(root):
    fd = os.open(".registry-established", os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW,
                 0o600, dir_fd=root)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)
    os.fsync(root)


def registry_entries(directory):
    info = os.fstat(directory)
    if info.st_uid != os.getuid() or info.st_mode & 0o777 != 0o700:
        fail("run ID registry must be owner-only")
    with os.scandir(directory) as entries:
        names = sorted(entry.name for entry in entries)
    if len(names) > 1000000:
        fail("run ID registry exceeds size limit")
    for name in names:
        if not RUN_ID.fullmatch(name):
            fail("invalid run ID registry entry")
        fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW, dir_fd=directory)
        try:
            marker = os.fstat(fd)
            if (not stat.S_ISREG(marker.st_mode) or marker.st_uid != os.getuid() or
                    marker.st_mode & 0o777 != 0o600 or marker.st_nlink != 1 or marker.st_size != 0):
                fail("invalid run ID reservation")
        finally:
            os.close(fd)
    after = os.fstat(directory)
    if (info.st_mtime_ns, info.st_ctime_ns) != (after.st_mtime_ns, after.st_ctime_ns):
        fail("run ID registry changed during verification")
    return names


def restore_run_id_registry(path, data):
    """Restore a lost ID authority only from an operator-confirmed complete backup."""
    if (not isinstance(data, dict) or set(data) != {"backup_directory", "confirmed_trustworthy"} or
            data["confirmed_trustworthy"] is not True or
            not isinstance(data["backup_directory"], str) or not os.path.isabs(data["backup_directory"])):
        fail("trusted registry backup confirmation is required")
    if os.path.realpath(path) != os.path.realpath(EVIDENCE_ROOT) or os.path.islink(path):
        fail("registry recovery requires the fixed evidence authority")
    root = os.open(EVIDENCE_ROOT, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        info = os.fstat(root)
        if info.st_uid != os.getuid() or info.st_mode & 0o777 != 0o700:
            fail("run ID authority must be owner-only")
        fcntl.flock(root, fcntl.LOCK_EX | fcntl.LOCK_NB)
        backup = os.open(data["backup_directory"], os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
        try:
            names = registry_entries(backup)
            name_set = set(names)
            digest = hashlib.sha256(("\n".join(names) + "\n").encode()).hexdigest().encode()
            with os.scandir(root) as entries:
                history = [entry.name for entry in entries if RUN_ID.fullmatch(entry.name)]
            for name in history:
                directory = os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=root)
                try:
                    if exists_at(directory, "result.json") and name not in name_set:
                        fail("backup is missing a surviving run reservation")
                finally:
                    os.close(directory)
            pending = ".registry-recovery-pending"
            if exists_at(root, pending):
                fd = os.open(pending, os.O_RDONLY | os.O_NOFOLLOW, dir_fd=root)
                with os.fdopen(fd, "rb") as file:
                    marker = os.fstat(file.fileno())
                    if (not stat.S_ISREG(marker.st_mode) or marker.st_uid != os.getuid() or
                            marker.st_mode & 0o777 != 0o600 or marker.st_nlink != 1 or
                            file.read(65) != digest):
                        fail("recovery requires the same trusted backup")
            else:
                if exists_at(root, ".used-run-ids") and exists_at(root, ".registry-established"):
                    fail("existing run ID registry must not be overwritten")
                fd = os.open(pending, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW,
                             0o600, dir_fd=root)
                with os.fdopen(fd, "wb") as file:
                    file.write(digest)
                    file.flush()
                    os.fsync(file.fileno())
                os.fsync(root)
            if not exists_at(root, ".registry-established"):
                create_authority_sentinel(root)
            validate_authority_sentinel(root)
            if not exists_at(root, ".used-run-ids"):
                os.mkdir(".used-run-ids", 0o700, dir_fd=root)
                os.fsync(root)
            registry = os.open(".used-run-ids", os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=root)
            try:
                existing = registry_entries(registry)
                if not set(existing) <= name_set:
                    fail("partial registry does not match the backup")
                for name in sorted(name_set - set(existing)):
                    fd = os.open(name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW,
                                 0o600, dir_fd=registry)
                    try:
                        os.fsync(fd)
                    finally:
                        os.close(fd)
                os.fsync(registry)
                if registry_entries(backup) != names or registry_entries(registry) != names:
                    fail("run ID registry changed during recovery")
            finally:
                os.close(registry)
            os.unlink(pending, dir_fd=root)
            os.fsync(root)
        finally:
            os.close(backup)
    finally:
        os.close(root)


def initialize(path, data):
    run = private_directory(path)
    if not isinstance(data, dict) or set(data) != REQUIRED | INIT_PRIVATE_FIELDS:
        fail("missing or unknown run initialization fields")
    metadata = {key: data[key] for key in REQUIRED}
    private_observations = data["private_peer_observations"]
    validate_metadata(run, metadata)
    validate_peer_observations(private_observations, metadata["peers"])
    validate_checkout_metadata(metadata)
    validate_tool_metadata(metadata)
    if os.path.dirname(run) != os.path.realpath(EVIDENCE_ROOT):
        fail("run must be directly under the fixed evidence authority")
    observation_reference = write_peer_observations(run, private_observations, metadata["peers"])
    result = dict(metadata, peer_observations_ref=observation_reference,
                  overall_status="running", completed_at_utc=None,
                  terminal_reason=None, scenarios=[])
    validate_private_peer_observations(run, observation_reference, metadata["peers"])
    reserve_run_id(metadata["run_id"])
    encoded = (json.dumps(result, sort_keys=True, indent=2) + "\n").encode()
    descriptor, temporary = tempfile.mkstemp(prefix=".result-init-", dir=run)
    try:
        with os.fdopen(descriptor, "wb") as file:
            file.write(encoded)
            file.flush()
            os.fsync(file.fileno())
        os.link(temporary, os.path.join(run, "result.json"), follow_symlinks=False)
    finally:
        os.unlink(temporary)
    directory = os.open(run, os.O_RDONLY | os.O_DIRECTORY)
    try:
        os.fsync(directory)
    finally:
        os.close(directory)


def parse_timestamp(value):
    try:
        parsed = datetime.datetime.strptime(value, "%Y-%m-%dT%H:%M:%SZ")
        if parsed.strftime("%Y-%m-%dT%H:%M:%SZ") != value:
            fail("invalid timestamp")
        return parsed
    except (ValueError, TypeError):
        fail("invalid timestamp")


def validate_capture(run, case_id, capture, started, transport, completed, extract=False, extract_tcp=False):
    if not isinstance(capture, dict) or set(capture) != CAPTURE_FIELDS:
        fail("invalid capture fields")
    if not isinstance(capture["artifact_id"], str) or not re.fullmatch(
            r"capture-[0-9]{2,3}", capture["artifact_id"]):
        fail("invalid capture identity")
    path = capture["path"]
    if not isinstance(path, str) or not (
            re.fullmatch(re.escape(case_id) + r"(?:-[A-Za-z0-9_-]+)?\.pcap(?:ng)?", path) or
            re.fullmatch(re.escape(capture["artifact_id"]) + r"\.pcap(?:ng)?", path)):
        fail("invalid capture path")
    if capture["transport"] != transport:
        fail("capture transport does not match run")
    if not isinstance(capture["sha256"], str) or not re.fullmatch(r"[a-f0-9]{64}", capture["sha256"]):
        fail("invalid capture hash")
    if parse_timestamp(capture["captured_at_utc"]) < started:
        fail("capture predates run")
    fd = os.open(os.path.join(run, path), os.O_RDONLY | os.O_NOFOLLOW)
    with os.fdopen(fd, "rb") as file:
        info = os.fstat(file.fileno())
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or
                info.st_mode & 0o777 != 0o600 or info.st_nlink != 1):
            fail("capture must be an owner-only regular file")
        digest = hashlib.file_digest(file, "sha256").hexdigest()
        if digest != capture["sha256"]:
            fail("capture hash mismatch")
        check = subprocess.run(
            [sys.executable, "-B", os.path.join(ROOT, "scripts/interop/verify-capture.py"),
             "--metadata", "--transport", transport, "/proc/self/fd/" + str(file.fileno())],
            pass_fds=(file.fileno(),), stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
            check=False,
        )
        if check.returncode != 0:
            fail("capture privacy verification failed")
        observed = json.loads(check.stdout, object_pairs_hook=unique_object)
        first = datetime.datetime.fromtimestamp(observed["first_timestamp"], datetime.timezone.utc).replace(
            tzinfo=None
        )
        last = datetime.datetime.fromtimestamp(observed["last_timestamp"], datetime.timezone.utc).replace(
            tzinfo=None
        )
        if (first != parse_timestamp(capture["captured_at_utc"]) or first < started or
                completed is not None and last > completed or
                not path.endswith("." + observed["format"])):
            fail("capture timestamp or format does not match")
        headers = None
        packets = None
        if extract:
            if observed["format"] != "pcapng":
                fail("scenario oracle requires a pcapng capture")
            file.seek(0)
            try:
                if extract_tcp:
                    headers, packets = verify_capture_ng.extract_transport(file, transport)
                else:
                    headers = verify_capture_ng.extract(file, transport)
            except verify_capture_ng.VerificationError:
                fail("capture oracle verification failed")
        after = os.fstat(file.fileno())
        if (info.st_size, info.st_mtime_ns, info.st_ctime_ns) != (
                after.st_size, after.st_mtime_ns, after.st_ctime_ns):
            fail("capture changed during verification")
        return first, last, headers, packets


def validate_capture_window(run, capture, start, end):
    marker_path = os.path.join(run, "." + capture["artifact_id"] + ".meta.json")
    fd = os.open(marker_path, os.O_RDONLY | os.O_NOFOLLOW)
    with os.fdopen(fd, "rb") as file:
        info = os.fstat(file.fileno())
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or
                info.st_mode & 0o777 != 0o600 or info.st_nlink != 1):
            fail("capture session metadata must be owner-only")
        raw = file.read(4097)
        if len(raw) > 4096:
            fail("capture session metadata exceeds size limit")
        marker = json.loads(raw, object_pairs_hook=unique_object)
        after = os.fstat(file.fileno())
        if (info.st_size, info.st_mtime_ns, info.st_ctime_ns) != (
                after.st_size, after.st_mtime_ns, after.st_ctime_ns):
            fail("capture session metadata changed during verification")
    if (not isinstance(marker, dict) or set(marker) != {
            "path", "sha256", "transport", "start_utc", "end_utc", "kernel_drops"} or
            any(marker[key] != capture[key] for key in ("path", "sha256", "transport")) or
            type(marker["kernel_drops"]) is not int or marker["kernel_drops"] != 0 or
            parse_timestamp(marker["start_utc"]) > start or
            parse_timestamp(marker["end_utc"]) < end + datetime.timedelta(seconds=1) or
            parse_timestamp(marker["start_utc"]) >= parse_timestamp(marker["end_utc"])):
        fail("capture session does not cover scenario")


def validate_event(run, reference, started, completed, window=None):
    if not isinstance(reference, dict) or set(reference) != EVENT_FIELDS:
        fail("invalid event reference fields")
    if reference["path"] != "opendsc.events.jsonl":
        fail("invalid event reference path")
    if not isinstance(reference["sha256"], str) or not re.fullmatch(r"[a-f0-9]{64}", reference["sha256"]):
        fail("invalid event hash")
    if type(reference["line"]) is not int or reference["line"] < 1:
        fail("invalid event line")
    if window is not None:
        fd = os.open(os.path.join(run, "opendsc.events.meta.json"), os.O_RDONLY | os.O_NOFOLLOW)
        with os.fdopen(fd, "rb") as file:
            info = os.fstat(file.fileno())
            if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or
                    info.st_mode & 0o777 != 0o600 or info.st_nlink != 1):
                fail("log collection metadata must be owner-only")
            raw = file.read(4097)
            if len(raw) > 4096:
                fail("log collection metadata exceeds size limit")
            marker = json.loads(raw, object_pairs_hook=unique_object)
            after = os.fstat(file.fileno())
            if (info.st_size, info.st_mtime_ns, info.st_ctime_ns) != (
                    after.st_size, after.st_mtime_ns, after.st_ctime_ns):
                fail("log collection metadata changed during verification")
        if (not isinstance(marker, dict) or set(marker) != {"start_utc", "end_utc", "sha256"} or
                marker["sha256"] != reference["sha256"] or
                parse_timestamp(marker["start_utc"]) > window[0] or
                parse_timestamp(marker["end_utc"]) < window[1] + datetime.timedelta(seconds=1) or
                parse_timestamp(marker["start_utc"]) >= parse_timestamp(marker["end_utc"])):
            fail("log collection does not cover scenario")
    fd = os.open(os.path.join(run, reference["path"]), os.O_RDONLY | os.O_NOFOLLOW)
    with os.fdopen(fd, "rb") as file:
        info = os.fstat(file.fileno())
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or
                info.st_mode & 0o777 != 0o600 or info.st_nlink != 1):
            fail("event file must be an owner-only regular file")
        if hashlib.file_digest(file, "sha256").hexdigest() != reference["sha256"]:
            fail("event hash mismatch")
        file.seek(0)
        first = started.replace(tzinfo=datetime.timezone.utc)
        last = (completed.replace(tzinfo=datetime.timezone.utc) + datetime.timedelta(seconds=1)
                if completed else datetime.datetime.max.replace(tzinfo=datetime.timezone.utc))
        count = 0
        selected = None
        window_events = []
        while True:
            line = file.readline(1048577)
            if not line:
                break
            if len(line) > 1048576:
                fail("event line exceeds size limit")
            value = json.loads(line, object_pairs_hook=unique_object)
            if SANITIZER.sanitize_event(value, first, last) != value:
                fail("event file is not sanitized")
            if window is not None:
                event_time = SANITIZER.timestamp(value["ts"]).replace(tzinfo=None)
                if window[0] <= event_time < window[1] + datetime.timedelta(seconds=1):
                    if len(window_events) >= 100000:
                        fail("event window exceeds size limit")
                    window_events.append(value)
            count += 1
            if count == reference["line"]:
                selected = value
        if reference["line"] > count:
            fail("event reference is missing")
        after = os.fstat(file.fileno())
        if (info.st_size, info.st_mtime_ns, info.st_ctime_ns) != (
                after.st_size, after.st_mtime_ns, after.st_ctime_ns):
            fail("event file changed during verification")
        return selected, window_events


def validate_log_schema_window(run, references, case_start, case_end, require_complete=False):
    """Bind selected raw F4 schemas to a complete sanitized collection window."""
    if not isinstance(references, list) or not 1 <= len(references) <= 100000:
        fail("missing F4 log references")

    def private_file(name):
        fd = os.open(os.path.join(run, name), os.O_RDONLY | os.O_NOFOLLOW)
        file = os.fdopen(fd, "rb")
        info = os.fstat(file.fileno())
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or
                info.st_mode & 0o777 != 0o600 or info.st_nlink != 1):
            file.close()
            fail("F4 log evidence must be owner-only")
        return file, info

    def metadata(name):
        file, info = private_file(name)
        with file:
            data = file.read(4097)
            if len(data) > 4096:
                fail("F4 log metadata exceeds size limit")
            value = json.loads(data, object_pairs_hook=unique_object)
            after = os.fstat(file.fileno())
            if (info.st_size, info.st_mtime_ns, info.st_ctime_ns) != (
                    after.st_size, after.st_mtime_ns, after.st_ctime_ns):
                fail("F4 log metadata changed during verification")
            return value

    marker = metadata("opendsc.raw.meta.json")
    if (not isinstance(marker, dict) or set(marker) != {
            "start_utc", "end_utc", "raw_sha256", "events_sha256"} or
            any(not isinstance(marker[key], str) or not re.fullmatch(r"[a-f0-9]{64}", marker[key])
                for key in ("raw_sha256", "events_sha256"))):
        fail("invalid raw log collection metadata")
    first, last = parse_timestamp(marker["start_utc"]), parse_timestamp(marker["end_utc"])
    if (first >= last or case_start > case_end or first > case_start or
            last < case_end + datetime.timedelta(seconds=1) or
            metadata("opendsc.events.meta.json") != {
                "start_utc": marker["start_utc"], "end_utc": marker["end_utc"],
                "sha256": marker["events_sha256"]}):
        fail("raw and sanitized log collections do not cover the same scenario")
    selected = set()
    for reference in references:
        if (not isinstance(reference, dict) or set(reference) != EVENT_FIELDS or
                reference["path"] != "opendsc.events.jsonl" or
                reference["sha256"] != marker["events_sha256"] or
                type(reference["line"]) is not int or not 1 <= reference["line"] <= 1000000):
            fail("F4 reference does not match the log collection")
        line = reference["line"]
        if line in selected:
            fail("duplicate F4 log reference")
        selected.add(line)
    referenced = set(selected)
    audited = set()
    audited_events = []
    with ExitStack() as stack:
        raw_file, raw_info = private_file("opendsc.raw.jsonl")
        stack.enter_context(raw_file)
        safe_file, safe_info = private_file("opendsc.events.jsonl")
        stack.enter_context(safe_file)
        for file, info, digest in ((raw_file, raw_info, marker["raw_sha256"]),
                                   (safe_file, safe_info, marker["events_sha256"])):
            if info.st_size > 268435456 or hashlib.file_digest(file, "sha256").hexdigest() != digest:
                fail("F4 log file hash or size is invalid")
            file.seek(0)
        start = first.replace(tzinfo=datetime.timezone.utc)
        end = last.replace(tzinfo=datetime.timezone.utc)
        safe_line = 0
        raw_line = 0
        while True:
            data = raw_file.readline(1048577)
            if not data:
                break
            raw_line += 1
            if raw_line > 1000000 or len(data) > 1048576:
                fail("F4 raw log exceeds line limits")
            raw = json.loads(data, object_pairs_hook=unique_object)
            if require_complete:
                LOG_SCHEMA.reject_never_log_fields(raw)
            sanitized = SANITIZER.sanitize_event(raw, start, end)
            if sanitized is None:
                continue
            safe_line += 1
            data = safe_file.readline(1048577)
            if not data or len(data) > 1048576 or json.loads(data, object_pairs_hook=unique_object) != sanitized:
                fail("raw log does not match the sanitized collection")
            if safe_line in selected:
                event_time = SANITIZER.timestamp(sanitized["ts"]).replace(tzinfo=None)
                if not case_start <= event_time < case_end + datetime.timedelta(seconds=1):
                    fail("F4 event reference is outside the scenario")
                LOG_SCHEMA.validate_reference(raw, sanitized, start, end)
                selected.remove(safe_line)
                audited.add(safe_line)
                audited_events.append(raw)
            elif (require_complete and raw.get("event") in LOG_SCHEMA.EVENT_LEVELS and
                  case_start <= SANITIZER.timestamp(raw["ts"]).replace(tzinfo=None) <
                  case_end + datetime.timedelta(seconds=1)):
                fail("scenario contains an unreferenced F4 event")
        if safe_file.read(1) or selected or require_complete and audited != referenced:
            fail("raw log does not contain all sanitized events")
        for file, info in ((raw_file, raw_info), (safe_file, safe_info)):
            after = os.fstat(file.fileno())
            if (info.st_size, info.st_mtime_ns, info.st_ctime_ns) != (
                    after.st_size, after.st_mtime_ns, after.st_ctime_ns):
                fail("F4 log file changed during verification")
    return audited_events


def private_configuration(run, name, digest=None):
    fd = os.open(os.path.join(run, name), os.O_RDONLY | os.O_NOFOLLOW)
    with os.fdopen(fd, "rb") as file:
        info = os.fstat(file.fileno())
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or
                info.st_mode & 0o777 != 0o600 or info.st_nlink != 1):
            fail("peer configuration must be an owner-only regular file")
        raw = file.read(1048577)
        if len(raw) > 1048576:
            fail("peer configuration exceeds size limit")
        if digest is not None and hashlib.sha256(raw).hexdigest() != digest:
            fail("peer configuration snapshot hash mismatch")
        data = json.loads(raw, object_pairs_hook=unique_object)
        after = os.fstat(file.fileno())
        if (info.st_size, info.st_mtime_ns, info.st_ctime_ns) != (
                after.st_size, after.st_mtime_ns, after.st_ctime_ns):
            fail("peer configuration changed during verification")
    if not isinstance(data, dict) or not isinstance(data.get("peers"), list):
        fail("invalid private peer configuration")
    return data, raw


def private_endpoints(data):
    names = {"external-mme": "mme", "external-hss": "hss", "external-hss-alt": "alternate"}
    endpoints = {}
    local = set()
    try:
        for peer in data["peers"]:
            if not isinstance(peer, dict) or peer.get("id") not in names:
                fail("unexpected private peer")
            role = names[peer["id"]]
            if role in endpoints:
                fail("duplicate private peer")
            endpoints[role] = ipaddress.IPv4Address(peer["address"]).packed
            local.add(ipaddress.IPv4Address(peer["local_address"]).packed)
    except (KeyError, ipaddress.AddressValueError, TypeError):
        fail("invalid private endpoint")
    if set(endpoints) != set(names.values()) or len(local) != 1:
        fail("incomplete private endpoint mapping")
    endpoints["dsc"] = local.pop()
    if len(set(endpoints.values())) != 4:
        fail("private endpoints must be distinct")
    return endpoints, {peer["id"]: peer for peer in data["peers"]}


def direct_host_retry_policy(config, trigger, code):
    """Require an applicable exact route and any trigger-specific retry opt-in."""
    if (trigger not in ("timeout", "result_code", "connection_failure") or
            trigger == "connection_failure" and code is not None or
            trigger != "connection_failure" and type(code) is not int):
        return False
    _, peers = private_endpoints(config)
    realm = peers["external-hss"].get("origin_realm")
    routes = config.get("routes")
    if not isinstance(realm, str) or not realm or not isinstance(routes, list):
        return False
    candidates = [
        route for route in routes
        if isinstance(route, dict) and isinstance(route.get("realm"), str) and
        route["realm"].casefold() == realm.casefold() and route.get("application_id") == 16777251
    ]
    if len(candidates) != 1:
        return False
    route = candidates[0]
    if (set(route) != {"realm", "application_id", "action", "failover", "peers"} or
            route["action"] != "relay" or not isinstance(route["peers"], list) or
            not isinstance(route["failover"], dict) or
            set(route["failover"]) != {"on_timeout", "result_codes"}):
        return False
    peer_ids = []
    for candidate in route["peers"]:
        if (not isinstance(candidate, dict) or not {"peer_id"} <= set(candidate) <=
                {"peer_id", "priority", "weight"} or not isinstance(candidate["peer_id"], str) or
                type(candidate.get("priority", 1)) is not int or
                not 0 <= candidate.get("priority", 1) <= 65535 or
                type(candidate.get("weight", 1)) is not int or
                not 1 <= candidate.get("weight", 1) <= 1000):
            return False
        peer_ids.append(candidate["peer_id"])
    if len(set(peer_ids)) != len(peer_ids) or set(peer_ids) != {"external-hss", "external-hss-alt"}:
        return False
    failover = route["failover"]
    codes = failover["result_codes"]
    if (type(failover["on_timeout"]) is not bool or not isinstance(codes, list) or
            any(type(value) is not int or not 3000 <= value <= 5999 for value in codes) or
            len(set(codes)) != len(codes)):
        return False
    if trigger == "connection_failure":
        return True
    return failover["on_timeout"] if trigger == "timeout" else code in codes


def validate_scenarios(scenarios, run, metadata):
    if not isinstance(scenarios, list):
        fail("invalid scenario records")
    seen = set()
    captures = {}
    paths = {}
    started = parse_timestamp(metadata["started_at_utc"])
    completed = (parse_timestamp(metadata["completed_at_utc"])
                 if metadata["completed_at_utc"] is not None else None)
    for case in scenarios:
        if not isinstance(case, dict) or set(case) != SCENARIO_FIELDS:
            fail("invalid scenario fields")
        case_id = case["case_id"]
        if not isinstance(case_id, str) or not CASE_ID.fullmatch(case_id) or case_id in seen:
            fail("invalid or duplicate scenario identity")
        seen.add(case_id)
        status = case["status"]
        reason = case["block_reason"]
        if (status == "passed" and reason is not None or
                status == "not_run" and reason != "not_reached" or
                status == "blocked" and reason not in BLOCK_REASONS - {"not_reached"} or
                status == "failed" and reason not in {"test_failed", "evidence_invalid", "cleanup_failed"} or
                status not in ("passed", "failed", "blocked", "not_run")):
            fail("invalid scenario status or reason")
        if not isinstance(case["log_event_refs"], list) or not isinstance(case["capture_refs"], list):
            fail("invalid scenario references")
        config = None
        reference = case["configuration_ref"]
        if reference is not None:
            if (not isinstance(reference, dict) or set(reference) != CONFIG_FIELDS or
                    reference["path"] != ".peers-" + case_id + ".json" or
                    not isinstance(reference["sha256"], str) or
                    not re.fullmatch(r"[a-f0-9]{64}", reference["sha256"]) or status == "not_run"):
                fail("invalid private configuration reference")
            config, _ = private_configuration(run, reference["path"], reference["sha256"])
        if status == "passed":
            if case_id not in CASE_ORACLES or case["expected"] != CASE_ORACLES[case_id][0]:
                fail("unsupported passing scenario")
            case_start = parse_timestamp(case["started_at_utc"])
            case_end = parse_timestamp(case["completed_at_utc"])
            if (case_start < started or case_end < case_start or
                    completed is not None and case_end > completed or
                    config is None or len(case["capture_refs"]) != 1 or
                    len(case["log_event_refs"]) < CASE_ORACLES[case_id][2]):
                fail("invalid scenario interval or evidence")
        elif (case["started_at_utc"] is not None or case["completed_at_utc"] is not None or
              case["expected"] is not None or case["observed"] is not None or
              (status == "not_run" and (case["capture_refs"] or case["log_event_refs"]))):
            fail("unverified scenario has unexpected evidence")
        references = set()
        observed_events = []
        all_events = None
        for event in case["log_event_refs"]:
            window = (case_start, case_end) if status == "passed" else None
            value, window_events = validate_event(run, event, started, completed, window)
            if status == "passed":
                event_time = SANITIZER.timestamp(value["ts"]).replace(tzinfo=None)
                if event_time < case_start or event_time >= case_end + datetime.timedelta(seconds=1):
                    fail("event is outside scenario interval")
                observed_events.append(value)
                if (case_id in ("I-F1-02", "I-F1-05", "I-F1-06", "I-F1-07", "I-F1-08", "I-F1-09", "I-F1-10", "I-F1-11",
                                "I-F1-12", "I-F1-19", "I-F1-21", "I-F6-02", "I-F6-04", "I-F6-05",
                                "I-E2E-01") or
                        case_id in DISCONNECT_CASES | MISMATCH_CASES):
                    all_events = window_events
            ref = (event["path"], event["line"])
            if ref in references:
                fail("duplicate event reference")
            references.add(ref)
        observed_headers = []
        observed_packets = []
        local_captures = set()
        for capture in case["capture_refs"]:
            _, _, headers, packets = validate_capture(
                run, case_id, capture, started, metadata["transport"], completed, status == "passed",
                status == "passed" and
                (case_id in ("I-F1-10", "I-F1-11", "I-F1-12", "I-F1-19", "I-F1-21", "I-F4-01") or
                 case_id in DISCONNECT_CASES | MISMATCH_CASES),
            )
            if status == "passed":
                if (case_id in ("I-F1-02", "I-F1-09", "I-F1-10", "I-F1-11", "I-F1-12", "I-F1-19", "I-F1-21",
                                "I-F4-01",
                                "I-F6-02", "I-F6-04", "I-F6-05", "I-E2E-01") or
                        case_id in DISCONNECT_CASES | MISMATCH_CASES):
                    validate_capture_window(run, capture, case_start, case_end)
                start_seconds = int(case_start.replace(tzinfo=datetime.timezone.utc).timestamp())
                end_seconds = int(case_end.replace(tzinfo=datetime.timezone.utc).timestamp())
                observed_headers.extend(
                    header for header in headers if start_seconds <= header["timestamp"] < end_seconds + 1
                )
                if packets is not None:
                    observed_packets.extend(packet for packet in packets
                                            if start_seconds * 1000000 <= packet["timestamp_us"] <
                                            (end_seconds + 1) * 1000000)
            artifact_id, path = capture["artifact_id"], capture["path"]
            if (artifact_id in local_captures or
                    artifact_id in captures and captures[artifact_id] != capture or
                    path in paths and paths[path] != artifact_id):
                fail("duplicate capture reference")
            local_captures.add(artifact_id)
            captures[artifact_id] = capture
            paths[path] = artifact_id
        if status == "passed":
            endpoints, peers = private_endpoints(config)
            if case["expected"] == "s6a-relay":
                outcome = oracles.s6a_relay(
                    observed_headers, observed_events, case["observed"],
                    endpoints, "hss", CASE_ORACLES[case_id][1]
                )
            elif case["expected"] == "connection-failover":
                outcome = oracles.s6a_connection_failover(
                    observed_headers, observed_events, case["observed"], endpoints, CASE_ORACLES[case_id][1]
                )
            elif case["expected"] == "direct-connection-failover":
                host = peers["external-hss"].get("origin_host")
                if (not isinstance(host, str) or not host or
                        not direct_host_retry_policy(config, "connection_failure", None)):
                    fail("direct-host connection failure lacks a matching configured route pool")
                outcome = oracles.direct_connection_failover(
                    observed_headers, observed_events, case["observed"], endpoints, CASE_ORACLES[case_id][1]
                )
            elif case["expected"] == "capabilities":
                outcome = oracles.capabilities(observed_headers, observed_events, case["observed"], endpoints)
            elif case["expected"] == "structured-logging":
                raw_events = validate_log_schema_window(
                    run, case["log_event_refs"], case_start, case_end, require_complete=True
                )
                directions = {role: peers["external-" + role].get("direction")
                              for role in ("mme", "hss")}
                if any(direction not in ("inbound", "outbound") for direction in directions.values()):
                    fail("F4 case requires explicit independent peer directions")
                initiators = {role: role if directions[role] == "inbound" else "dsc"
                              for role in ("mme", "hss")}
                outcome = oracles.structured_logging(
                    observed_headers, observed_events, raw_events, case["observed"], endpoints, initiators
                )
            elif case["expected"] == "outbound-capabilities":
                peer = peers["external-hss"]
                if (peer.get("direction") != "outbound" or
                        any(not isinstance(peer.get(key), str) or not peer[key]
                            for key in ("origin_host", "origin_realm", "local_address"))):
                    fail("missing outbound identity or local bind configuration")
                outcome = oracles.outbound_capabilities(
                    observed_headers, observed_events, case["observed"], endpoints, peer.get("port")
                )
            elif case["expected"] == "watchdog":
                required = {event.get("peer", {}).get("id") for event in observed_events
                            if event.get("event") == "diameter.peer.up"}
                if not {"external-mme", "external-hss"} <= required:
                    fail("missing healthy peer event references")
                outcome = oracles.watchdog(observed_headers, all_events, case["observed"], endpoints)
            elif case["expected"] == "disconnect":
                outcome = oracles.disconnect(observed_headers, observed_events, case["observed"], endpoints)
            elif case["expected"] == "peer-alarm":
                outcome = oracles.peer_alarm(observed_headers, observed_events, case["observed"], endpoints)
            elif case["expected"] == "end-to-end":
                directions = {role: peers["external-" + role].get("direction") for role in ("mme", "hss")}
                if oracles.end_to_end(
                        observed_headers, observed_events, case["observed"], endpoints, directions) != "passed":
                    fail("missing ordered end-to-end event references")
                outcome = oracles.end_to_end(observed_headers, all_events, case["observed"], endpoints, directions)
            elif case["expected"] == "route-precedence":
                outcome = oracles.precedence(observed_headers, observed_events, case["observed"], endpoints)
            elif case["expected"] == "unavailable-pool":
                if not any(item.get("event") == "diameter.routing.rejected" for item in observed_events):
                    fail("missing routing rejection event reference")
                outcome = oracles.unavailable_pool(
                    observed_headers, all_events, case["observed"], endpoints, True
                )
            elif case["expected"] == "direct-no-failover":
                trigger = CASE_ORACLES[case_id][1]
                observation = case["observed"]
                required = {"diameter.routing.selected", "diameter.routing.forwarded"}
                if trigger == "timeout":
                    required.add("diameter.routing.rejected")
                if (not isinstance(observation, dict) or observation.get("trigger") != trigger or
                        not required <= {item.get("event") for item in observed_events} or
                        not direct_host_retry_policy(config, trigger, observation.get("result_code"))):
                    fail("direct-host scenario lacks configured retry policy or event references")
                outcome = oracles.direct_no_failover(
                    observed_headers, all_events, observation, endpoints, True
                )
            elif case["expected"] == "duplicate-connection":
                if (peers["external-mme"].get("direction") != "inbound" or
                        not any(item.get("event") == "diameter.peer.admission_rejected" and
                                item.get("reason", {}).get("category") == "duplicate_connection"
                                for item in observed_events)):
                    fail("missing duplicate rejection or original peer evidence")
                outcome = oracles.duplicate_connection(
                    observed_headers, all_events, case["observed"], endpoints, True
                )
            elif case["expected"] == "inbound-capabilities-timeout":
                if (peers["external-mme"].get("direction") != "inbound" or
                        not any(item.get("event") == "diameter.peer.capx_timeout"
                                for item in observed_events)):
                    fail("missing inbound capabilities timeout evidence")
                outcome = oracles.inbound_capabilities_timeout(
                    observed_headers, observed_packets, all_events, case["observed"], endpoints, True,
                    metadata["transport"]
                )
            elif case["expected"] == "outbound-capabilities-timeout":
                referenced = {event.get("event") for event in observed_events}
                if (peers["external-hss"].get("direction") != "outbound" or
                        not {"diameter.peer.capx_timeout", "diameter.peer.reconnect_scheduled"} <= referenced):
                    fail("missing outbound capabilities timeout evidence")
                outcome = oracles.outbound_capabilities_timeout(
                    observed_headers, observed_packets, all_events, case["observed"], endpoints, True,
                    metadata["transport"]
                )
            elif case["expected"] == "watchdog-failure":
                referenced = [event for event in observed_events if
                              event.get("peer", {}).get("id") == "external-hss"]
                observation = case["observed"]
                if (peers["external-hss"].get("direction") != "outbound" or
                        not isinstance(observation, dict) or
                        type(observation.get("idle_since_us")) is not int or
                        not start_seconds * 1000000 <= observation["idle_since_us"] <
                        (end_seconds + 1) * 1000000 or
                        [event.get("event") for event in referenced] != [
                            "diameter.peer.watchdog", "diameter.peer.watchdog",
                            "diameter.peer.reconnect_scheduled", "diameter.peer.down"]):
                    fail("missing watchdog failure event references")
                outcome = oracles.watchdog_failure(
                    observed_headers, observed_packets, all_events, observation, endpoints, True,
                    metadata["transport"]
                )
            elif case["expected"] == "disconnect-cause":
                role, cause = CASE_ORACLES[case_id][1]
                peer_id = "external-mme" if role == "mme" else "external-hss"
                direction = "inbound" if role == "mme" else "outbound"
                referenced = [event for event in observed_events if event.get("peer", {}).get("id") == peer_id]
                expected = ["diameter.peer.dpr_received", "diameter.peer.down"]
                if role == "hss":
                    expected.insert(1, "diameter.peer.reconnect_scheduled")
                if (peers[peer_id].get("direction") != direction or
                        [event.get("event") for event in referenced] != expected):
                    fail("missing disconnect event references or configured direction")
                outcome = oracles.disconnect_cause(
                    observed_headers, observed_packets, all_events, case["observed"],
                    endpoints, role, cause, True, metadata["transport"]
                )
            elif case["expected"] == "shutdown":
                referenced = [(event.get("event"), event.get("peer", {}).get("id"))
                              for event in observed_events]
                expected = [
                    ("node.shutdown_started", None), ("diameter.peer.dpr_sent", "external-mme"),
                    ("diameter.peer.dpr_sent", "external-hss"), ("diameter.peer.down", "external-hss"),
                    ("diameter.peer.dpa_timeout", "external-mme"), ("diameter.peer.down", "external-mme"),
                ]
                if (peers["external-mme"].get("direction") != "inbound" or
                        peers["external-hss"].get("direction") != "outbound" or
                        sorted(referenced, key=str) != sorted(expected, key=str)):
                    fail("missing shutdown event references or configured directions")
                outcome = oracles.shutdown(
                    observed_headers, observed_packets, all_events, case["observed"], endpoints, True,
                    metadata["transport"]
                )
            elif case["expected"] == "outbound-identity-mismatch":
                peer = peers["external-hss"]
                referenced = [event for event in observed_events if
                              event.get("peer", {}).get("id") == "external-hss"]
                if (peer.get("direction") != "outbound" or
                        any(not isinstance(peer.get(key), str) or not peer[key]
                            for key in ("origin_host", "origin_realm")) or
                        [event.get("event") for event in referenced] != [
                            "diameter.peer.admission_rejected", "diameter.peer.reconnect_scheduled"]):
                    fail("missing outbound identity mismatch event references or configuration")
                outcome = oracles.outbound_identity_mismatch(
                    observed_headers, observed_packets, all_events, case["observed"], endpoints,
                    CASE_ORACLES[case_id][1], True, metadata["transport"]
                )
            elif case["expected"] == "outbound-connect-failure":
                referenced = [event for event in observed_events if
                              event.get("peer", {}).get("id") == "external-hss"]
                if (peers["external-hss"].get("direction") != "outbound" or
                        [event.get("event") for event in referenced] != [
                            "diameter.peer.connect_failed", "diameter.peer.reconnect_scheduled"]):
                    fail("missing connection failure event references or configuration")
                outcome = oracles.outbound_connect_failure(
                    observed_headers, observed_packets, all_events, case["observed"], endpoints, True,
                    metadata["transport"]
                )
            elif case["expected"] == "admission-rejection":
                scenario = CASE_ORACLES[case_id][1]
                direction = "outbound" if scenario == "wrong-direction" else "inbound"
                reason = "wrong_direction" if scenario == "wrong-direction" else "identity_mismatch"
                peer = peers["external-mme"]
                if (peer.get("direction") != direction or
                        any(not isinstance(peer.get(key), str) or not peer[key]
                            for key in ("origin_host", "origin_realm")) or
                        not any(item.get("event") == "diameter.peer.admission_rejected" and
                                item.get("reason", {}).get("category") == reason
                                for item in observed_events)):
                    fail("missing configured direction or rejection event reference")
                outcome = oracles.admission_rejection(
                    observed_headers, all_events, case["observed"], endpoints, scenario
                )
            else:
                if not any(item.get("event") == "diameter.peer.admission_rejected" and
                           item.get("reason", {}).get("category") == "unknown_address"
                           for item in observed_events):
                    fail("missing rejection event reference")
                outcome = oracles.unknown_peer(observed_headers, all_events, case["observed"], endpoints)
            if outcome != "passed":
                fail("scenario oracle did not pass")


def update(path, mutate, rollback=None):
    run = private_directory(path)
    lock_fd = os.open(os.path.join(run, ".result.lock"),
                      os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600)
    with os.fdopen(lock_fd, "r+b") as lock:
        info = os.fstat(lock.fileno())
        if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o777 != 0o600:
            fail("invalid result lock")
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        fd = os.open(os.path.join(run, "result.json"), os.O_RDONLY | os.O_NOFOLLOW)
        with os.fdopen(fd, "rb") as file:
            info = os.fstat(file.fileno())
            if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o777 != 0o600:
                fail("invalid result file")
            raw = file.read(1048577)
        if len(raw) > 1048576:
            fail("result exceeds size limit")
        result = json.loads(raw, object_pairs_hook=unique_object)
        if not isinstance(result, dict) or set(result) != REQUIRED | RESULT_PRIVATE_FIELDS | {
            "overall_status", "completed_at_utc", "terminal_reason", "scenarios",
        }:
            fail("invalid result fields")
        validate_metadata(run, {key: result[key] for key in REQUIRED})
        validate_peer_observations_reference(result["peer_observations_ref"])
        verify_run_id_reservation(run, result["run_id"])
        if (result["overall_status"] != "running" or result["completed_at_utc"] is not None or
                result["terminal_reason"] is not None):
            fail("result is not an unfinished run")
        validate_scenarios(result["scenarios"], run, result)
        temporary = None
        committed = False
        try:
            mutate(result)
            validate_scenarios(result["scenarios"], run, result)
            encoded = (json.dumps(result, sort_keys=True, indent=2) + "\n").encode()
            fd, temporary = tempfile.mkstemp(prefix=".result-", dir=run)
            with os.fdopen(fd, "wb") as file:
                file.write(encoded)
                file.flush()
                os.fsync(file.fileno())
            os.replace(temporary, os.path.join(run, "result.json"))
            temporary = None
            committed = True
            directory = os.open(run, os.O_RDONLY | os.O_DIRECTORY)
            try:
                os.fsync(directory)
            finally:
                os.close(directory)
        finally:
            if temporary is not None:
                os.unlink(temporary)
            if not committed and rollback is not None:
                rollback()


def unverified_case(case_id, status, reason):
    return {
        "case_id": case_id, "status": status,
        "started_at_utc": None, "completed_at_utc": None,
        "expected": None, "observed": None, "log_event_refs": [],
        "capture_refs": [], "block_reason": reason, "configuration_ref": None,
    }


def plan(path, data):
    if (not isinstance(data, dict) or set(data) != {"case_ids"} or
            not isinstance(data["case_ids"], list) or not 1 <= len(data["case_ids"]) <= 256):
        fail("invalid scenario plan")

    def initialize_cases(result):
        if result["scenarios"]:
            fail("scenario plan already initialized")
        result["scenarios"].extend(
            unverified_case(case_id, "not_run", "not_reached") for case_id in data["case_ids"]
        )

    update(path, initialize_cases)


def record(path, data):
    if not isinstance(data, dict) or set(data) != {"case_id", "status", "reason"}:
        fail("missing or unknown scenario fields")
    case = unverified_case(data["case_id"], data["status"], data["reason"])

    def append(result):
        existing = [item for item in result["scenarios"] if item["case_id"] == data["case_id"]]
        if existing:
            current = existing[0]
            if current["status"] == "not_run" and data["status"] in ("blocked", "failed"):
                current.update(case)
                return
            transition_reasons = (
                BLOCK_REASONS - {"not_reached"} if data["status"] == "blocked" else
                {"test_failed", "evidence_invalid", "cleanup_failed"}
            )
            if (current["status"] == "blocked" and data["status"] in ("blocked", "failed") and
                    data["reason"] in transition_reasons):
                current["status"] = data["status"]
                current["block_reason"] = data["reason"]
                return
            if current["status"] != "not_run" or data["status"] not in ("blocked", "failed"):
                fail("scenario record already exists")
            current.update(case)
        else:
            result["scenarios"].append(case)

    update(path, append)


def capture(path, data):
    if not isinstance(data, dict) or set(data) != CAPTURE_FIELDS | {"case_id"}:
        fail("missing or unknown capture fields")

    def attach(result):
        cases = [case for case in result["scenarios"] if case["case_id"] == data["case_id"]]
        if len(cases) != 1 or cases[0]["status"] not in ("blocked", "failed"):
            fail("capture requires a blocked or failed scenario")
        cases[0]["capture_refs"].append({key: data[key] for key in CAPTURE_FIELDS})

    update(path, attach)


def event(path, data):
    if not isinstance(data, dict) or set(data) != EVENT_FIELDS | {"case_id"}:
        fail("missing or unknown event reference fields")

    append_events(path, data["case_id"], [{key: data[key] for key in EVENT_FIELDS}])


def append_events(path, case_id, references):
    if (not isinstance(case_id, str) or not CASE_ID.fullmatch(case_id) or
            not isinstance(references, list) or not references or len(references) > 10000 or
            any(not isinstance(reference, dict) or set(reference) != EVENT_FIELDS
                for reference in references)):
        fail("invalid event reference batch")

    def attach(result):
        cases = [case for case in result["scenarios"] if case["case_id"] == case_id]
        if len(cases) != 1 or cases[0]["status"] not in ("blocked", "failed"):
            fail("event requires a blocked or failed scenario")
        cases[0]["log_event_refs"].extend(references)

    update(path, attach)


def snapshot(path, data):
    if (not isinstance(data, dict) or set(data) not in (
            {"case_id"}, {"case_id", "profile"}) or
            not isinstance(data["case_id"], str) or not CASE_ID.fullmatch(data["case_id"])):
        fail("invalid configuration snapshot request")
    profile = data.get("profile", "inbound")
    if profile not in (
            "inbound", "mme-outbound", "hss-outbound",
            "mme-outbound-host-mismatch", "mme-outbound-realm-mismatch"):
        fail("invalid configuration snapshot profile")
    run = private_directory(path)
    name = ".peers-" + data["case_id"] + ".json"
    target = os.path.join(run, name)
    created = None

    def attach(result):
        nonlocal created
        cases = [case for case in result["scenarios"] if case["case_id"] == data["case_id"]]
        if len(cases) != 1 or cases[0]["status"] != "blocked" or cases[0]["configuration_ref"] is not None:
            fail("configuration snapshot requires an unsnapshotted blocked scenario")
        source = "diameter.json" if profile == "inbound" else "peers-" + profile + ".json"
        config, raw = private_configuration(run, source)
        private_endpoints(config)
        fd = os.open(target, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
        info = os.fstat(fd)
        created = (info.st_dev, info.st_ino)
        with os.fdopen(fd, "wb") as file:
            file.write(raw)
            file.flush()
            os.fsync(file.fileno())
        cases[0]["configuration_ref"] = {"path": name, "sha256": hashlib.sha256(raw).hexdigest()}

    def rollback():
        if created is not None:
            info = os.lstat(target)
            if (info.st_dev, info.st_ino) != created:
                fail("configuration snapshot changed during rollback")
            os.unlink(target)

    update(run, attach, rollback)


def evaluate(path, data):
    if not isinstance(data, dict) or set(data) != {
            "case_id", "started_at_utc", "completed_at_utc", "observation"}:
        fail("missing or unknown evaluation fields")

    def evaluate_case(result):
        cases = [case for case in result["scenarios"] if case["case_id"] == data["case_id"]]
        if (len(cases) != 1 or cases[0]["status"] != "blocked" or
                data["case_id"] not in CASE_ORACLES):
            fail("evaluation requires a blocked scenario")
        case = cases[0]
        case["status"] = "passed"
        case["started_at_utc"] = data["started_at_utc"]
        case["completed_at_utc"] = data["completed_at_utc"]
        case["expected"] = CASE_ORACLES[data["case_id"]][0]
        case["observed"] = data["observation"]
        case["block_reason"] = None

    update(path, evaluate_case)


def validate_required_coverage(feature, tier, scenarios):
    if feature != "F7" or tier not in ("local", "ci") or not isinstance(scenarios, list):
        fail("unsupported acceptance coverage")
    if any(not isinstance(case, dict) or not isinstance(case.get("case_id"), str)
           for case in scenarios):
        fail("invalid acceptance scenario")
    identifiers = [case["case_id"] for case in scenarios]
    required = F7_REQUIRED_LOCAL if tier == "local" else F7_REQUIRED_CI
    if (len(identifiers) != len(set(identifiers)) or not required <= set(identifiers) or
            any(case.get("status") != "passed" for case in scenarios)):
        fail("required scenarios have not all passed")


def validate_independent_provenance(run, result):
    validate_metadata(run, {key: result[key] for key in REQUIRED})
    validate_private_peer_observations(
        run, result["peer_observations_ref"], result["peers"]
    )
    if result["run_id"] != os.path.basename(run):
        fail("independent peer provenance does not match the current run")
    validate_required_coverage(result["feature"], result["tier"], result["scenarios"])
    for case in result["scenarios"]:
        observation = case.get("observed")
        if OBSERVATION.validate(case["case_id"], observation) != observation:
            fail("passing scenario lacks independent-peer provenance")


def validate_published_report(result):
    expected = {
        "run": {key: result[key] for key in REQUIRED},
        "scenarios": [{key: case[key] for key in REPORT_CASE_FIELDS} for case in result["scenarios"]],
    }
    fd = os.open(REPORT_PATH, os.O_RDONLY | os.O_NOFOLLOW)
    with os.fdopen(fd, "rb") as file:
        info = os.fstat(file.fileno())
        if not stat.S_ISREG(info.st_mode):
            fail("feature report must be a regular file")
        raw = file.read(4194305)
        if len(raw) > 4194304:
            fail("feature report exceeds size limit")
        after = os.fstat(file.fileno())
        if (info.st_size, info.st_mtime_ns, info.st_ctime_ns) != (
                after.st_size, after.st_mtime_ns, after.st_ctime_ns):
            fail("feature report changed during validation")
    text = raw.decode("utf-8")
    marker = "<!-- opendsc-interop-record-v1 -->"
    blocks = re.findall(
        r"(?ms)^<!-- opendsc-interop-record-v1 -->\n"
        r"<!-- example: illustrative; reason: sanitized run record -->\n"
        r"```json\n(.*?)\n```\n<!-- /opendsc-interop-record-v1 -->[ \t]*$", text
    )
    if len(blocks) != text.count(marker) or len(blocks) != text.count("<!-- /opendsc-interop-record-v1 -->"):
        fail("malformed feature report record")
    seen = set()
    matched = False
    for block in blocks:
        record = json.loads(block, object_pairs_hook=unique_object)
        if (not isinstance(record, dict) or set(record) != {"run", "scenarios"} or
                not isinstance(record["run"], dict) or
                not isinstance(record["run"].get("run_id"), str)):
            fail("invalid feature report record")
        run_id = record["run"]["run_id"]
        if run_id in seen:
            fail("duplicate feature report run ID")
        seen.add(run_id)
        if run_id == result["run_id"]:
            if record != expected:
                fail("feature report does not match run evidence")
            matched = True
    if not matched:
        fail("run is absent from the feature report")
    return hashlib.sha256(raw).hexdigest()


def review_report(path):
    run = private_directory(path)
    fd = os.open(os.path.join(run, "result.json"), os.O_RDONLY | os.O_NOFOLLOW)
    with os.fdopen(fd, "rb") as file:
        info = os.fstat(file.fileno())
        if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o777 != 0o600:
            fail("invalid result file")
        raw = file.read(1048577)
    if len(raw) > 1048576:
        fail("result exceeds size limit")
    result = json.loads(raw, object_pairs_hook=unique_object)
    if not isinstance(result, dict) or set(result) != REQUIRED | RESULT_PRIVATE_FIELDS | {
            "overall_status", "completed_at_utc", "terminal_reason", "scenarios"}:
        fail("invalid result fields")
    validate_metadata(run, {key: result[key] for key in REQUIRED})
    validate_private_peer_observations(
        run, result["peer_observations_ref"], result["peers"]
    )
    verify_run_id_reservation(run, result["run_id"])
    if result["overall_status"] not in ("passed", "failed", "blocked"):
        fail("report review requires a completed run")
    validate_scenarios(result["scenarios"], run, result)
    try:
        started = parse_timestamp(result["started_at_utc"])
        completed = parse_timestamp(result["completed_at_utc"])
    except (ValueError, TypeError):
        fail("invalid terminal timestamp")
    allowed_reasons = {
        "passed": {None},
        "failed": {"test_failed", "evidence_invalid", "cleanup_failed"},
        "blocked": BLOCK_REASONS - {"not_reached"},
    }
    if (completed < started or result["terminal_reason"] not in allowed_reasons[result["overall_status"]] or
            result["overall_status"] == "blocked" and
            any(case.get("status") == "failed" for case in result["scenarios"])):
        fail("inconsistent terminal run status")
    record = {
        "run": {key: result[key] for key in REQUIRED},
        "scenarios": [
            {key: case[key] for key in REPORT_CASE_FIELDS}
            for case in result["scenarios"]
        ],
    }
    content = (
        "<!-- opendsc-interop-record-v1 -->\n"
        "<!-- example: illustrative; reason: sanitized run record -->\n"
        "```json\n"
        + json.dumps(record, ensure_ascii=True, indent=2, sort_keys=True)
        + "\n```\n"
        "<!-- /opendsc-interop-record-v1 -->\n"
    ).encode("utf-8")
    target = os.path.join(run, "report-review.md")
    fd, temporary = tempfile.mkstemp(prefix=".report-review.", dir=run)
    try:
        with os.fdopen(fd, "wb") as file:
            file.write(content)
            file.flush()
            os.fsync(file.fileno())
        os.link(temporary, target, follow_symlinks=False)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)
    directory_fd = os.open(run, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        os.fsync(directory_fd)
    finally:
        os.close(directory_fd)


def finish(path, data):
    if not isinstance(data, dict) or set(data) != {"status", "completed_at_utc", "reason"}:
        fail("missing or unknown terminal fields")
    if data["status"] not in ("passed", "failed", "blocked"):
        fail("invalid terminal status")
    allowed_reasons = {
        "passed": {None},
        "failed": {"test_failed", "evidence_invalid", "cleanup_failed"},
        "blocked": BLOCK_REASONS - {"not_reached"},
    }
    if data["reason"] not in allowed_reasons[data["status"]]:
        fail("invalid terminal reason")
    try:
        completed = parse_timestamp(data["completed_at_utc"])
    except (ValueError, TypeError):
        fail("invalid completion timestamp")

    def terminate(result):
        started = datetime.datetime.strptime(result["started_at_utc"], "%Y-%m-%dT%H:%M:%SZ")
        if completed < started:
            fail("completion precedes run start")
        if data["status"] == "passed":
            validate_independent_provenance(private_directory(path), result)
            validate_published_report(result)
        if data["status"] == "blocked" and any(case["status"] == "failed"
                                               for case in result["scenarios"]):
            fail("failed scenarios require a failed run")
        if (data["reason"] == "test_failed" and
                not any(case["status"] == "failed" and case["block_reason"] == "test_failed"
                        for case in result["scenarios"])):
            fail("test failure requires a failed scenario")
        if any(parse_timestamp(capture["captured_at_utc"]) > completed
               for case in result["scenarios"] for capture in case["capture_refs"]):
            fail("capture follows run completion")
        result["overall_status"] = data["status"]
        result["completed_at_utc"] = data["completed_at_utc"]
        result["terminal_reason"] = data["reason"]

    update(path, terminate)


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in (
            "init", "plan", "record", "capture", "event", "events", "snapshot", "evaluate",
            "finish", "review",
            "restore-registry"):
        print("Usage: results.sh init|plan|record|capture|event|events|snapshot|evaluate|finish RUN_DIRECTORY < JSON\n"
              "       results.sh restore-registry EVIDENCE_ROOT < JSON",
              file=sys.stderr)
        sys.exit(2)
    try:
        raw = sys.stdin.buffer.read(1048577)
        if len(raw) > 1048576:
            fail("metadata exceeds size limit")
        data = json.loads(raw, object_pairs_hook=unique_object)
        if sys.argv[1] == "init":
            initialize(sys.argv[2], data)
        elif sys.argv[1] == "plan":
            plan(sys.argv[2], data)
        elif sys.argv[1] == "record":
            record(sys.argv[2], data)
        elif sys.argv[1] == "capture":
            capture(sys.argv[2], data)
        elif sys.argv[1] == "event":
            event(sys.argv[2], data)
        elif sys.argv[1] == "events":
            if not isinstance(data, dict) or set(data) != {"case_id", "references"}:
                fail("missing or unknown event batch fields")
            append_events(sys.argv[2], data["case_id"], data["references"])
        elif sys.argv[1] == "snapshot":
            snapshot(sys.argv[2], data)
        elif sys.argv[1] == "evaluate":
            evaluate(sys.argv[2], data)
        elif sys.argv[1] == "restore-registry":
            restore_run_id_registry(sys.argv[2], data)
        elif sys.argv[1] == "review":
            if data:
                fail("report review does not accept input")
            review_report(sys.argv[2])
        else:
            finish(sys.argv[2], data)
    except (OSError, OverflowError, ValueError, TypeError, subprocess.SubprocessError) as error:
        reason = str(error) if type(error) is ValueError else type(error).__name__
        print(f"Result update failed: {reason}", file=sys.stderr)
        sys.exit(1)
    print("Updated private run metadata")
