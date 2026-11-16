#!/usr/bin/env python3
"""Capture through the privacy filter and seal only a complete zero-drop window."""

import datetime
import hashlib
import ipaddress
import json
import os
import re
import signal
import subprocess
import sys
import threading
import time

import results
from capture_rootless import PID_PREFIX, RootlessCapture

ROOT = os.path.dirname(os.path.abspath(__file__))
ID = re.compile(r"capture-[0-9]{2,3}\Z")
INTERFACE = re.compile(r"[A-Za-z0-9_.:-]{1,15}\Z")
READY_TIMEOUT = 15
STOP_TIMEOUT = 10
FILTER_REASONS = frozenset({
    "invalid Diameter common header",
    "invalid Diameter message length",
    "discontinuous TCP stream",
    "unanchored TCP stream",
    "incomplete TCP Diameter message",
    "truncated SCTP header",
    "truncated SCTP chunk header",
    "invalid SCTP chunk length",
    "invalid SCTP control flags",
    "multiple SCTP DATA chunks",
    "unsupported SCTP DATA framing",
    "invalid SCTP Diameter length",
    "unsupported SCTP chunk type",
    "capture contains no Diameter headers",
})


def filter_error(process):
    diagnostic = process.stderr.read(257)
    match = re.fullmatch(rb"Capture filter refused input: ([A-Za-z -]{1,160})\n", diagnostic)
    message = "capture privacy filter failed"
    if match is not None:
        reason = match.group(1).decode("ascii")
        if reason in FILTER_REASONS:
            message += ": " + reason
    return ValueError(message)


def timestamp(ceil=False):
    now = datetime.datetime.now(datetime.timezone.utc)
    if ceil and now.microsecond:
        now += datetime.timedelta(seconds=1)
    return now.replace(microsecond=0).strftime("%Y-%m-%dT%H:%M:%SZ")


def exclusive(path, data):
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "wb") as stream:
        stream.write(data)
        stream.flush()
        os.fsync(stream.fileno())


def cleanup_processes(tcpdump, filtering, ready_path):
    failures = []
    for name, process in (("tcpdump", tcpdump), ("privacy filter", filtering)):
        if process is not None:
            try:
                if process.poll() is None:
                    process.kill()
                    process.wait(timeout=STOP_TIMEOUT)
            except (OSError, subprocess.SubprocessError) as exc:
                failures.append(f"{name} pid {process.pid}: {exc}")
    if ready_path is not None:
        try:
            os.unlink(ready_path)
        except OSError as exc:
            failures.append(f"readiness marker: {exc}")
    if failures:
        raise ValueError("capture cleanup failed: " + "; ".join(failures))


def run(args):
    rootless = args[:1] == ["--podman-rootless"]
    if rootless:
        args = args[1:]
    if not 9 <= len(args) <= 12:
        raise ValueError("expected run, artifact, interface, address, transport, three to six ports and timeout")
    run_dir, artifact, interface, address, transport, *port_arguments = args
    ports, duration = port_arguments[:-1], port_arguments[-1]
    run_dir = results.private_directory(run_dir)
    if not ID.fullmatch(artifact) or not INTERFACE.fullmatch(interface) or transport not in ("tcp", "sctp"):
        raise ValueError("invalid capture arguments")
    try:
        address = str(ipaddress.IPv4Address(address))
        parsed_ports = [int(port) for port in ports]
    except ValueError as exc:
        raise ValueError("invalid capture address or ports") from exc
    if (any(not port.isdecimal() for port in ports) or
            any(not 1 <= port <= 65535 for port in parsed_ports) or
            not 3 <= len(parsed_ports) <= 6):
        raise ValueError("invalid capture ports")
    numeric_ports = list(dict.fromkeys(parsed_ports))
    if len(numeric_ports) < 3:
        raise ValueError("capture requires three distinct local listener ports")
    if not duration.isdecimal() or not 1 <= int(duration) <= 3600:
        raise ValueError("invalid capture timeout")

    capture = os.path.join(run_dir, artifact + ".pcapng")
    ready_path = os.path.join(run_dir, "." + artifact + ".ready")
    marker = os.path.join(run_dir, "." + artifact + ".meta.json")
    if os.path.lexists(ready_path) or os.path.lexists(marker):
        raise ValueError("capture session already exists")
    fd = os.open(capture, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    ready = threading.Event()
    diagnostics = {"ready_at": None, "drops": [], "interface_drops": [],
                   "captured": [], "received": [], "invalid": False}
    requested = {"signal": None, "end": None}
    ready_created = False

    def stop(signum, _frame):
        if requested["signal"] is None:
            requested["signal"] = signum
            requested["end"] = timestamp()

    signal.signal(signal.SIGINT, stop)
    signal.signal(signal.SIGTERM, stop)
    tcpdump = None
    filtering = None

    def read_diagnostics(stream):
        while True:
            line = stream.readline(4097)
            if not line:
                break
            if len(line) > 4096 or not line.endswith(b"\n"):
                diagnostics["invalid"] = True
                continue
            if rootless and line.startswith(PID_PREFIX):
                match = re.fullmatch(re.escape(PID_PREFIX) + rb"([1-9][0-9]*)\n", line)
                try:
                    if match is None:
                        raise ValueError("invalid rootless capture process announcement")
                    tcpdump.authorize(int(match.group(1)))
                except (ValueError, OSError):
                    diagnostics["invalid"] = True
                continue
            if b"listening on " in line:
                if diagnostics["ready_at"] is not None or (
                        rootless and tcpdump.pidfd is None):
                    diagnostics["invalid"] = True
                else:
                    diagnostics["ready_at"] = timestamp(ceil=True)
                    ready.set()
            match = re.fullmatch(rb"([0-9]+) packets dropped by kernel\n", line)
            if match:
                diagnostics["drops"].append(int(match.group(1)))
            for suffix, key in ((b"packets captured", "captured"),
                                (b"packets received by filter", "received"),
                                (b"packets dropped by interface", "interface_drops")):
                match = re.fullmatch(rb"([0-9]+) " + suffix + rb"\n", line)
                if match:
                    diagnostics[key].append(int(match.group(1)))
        stream.close()

    try:
        with os.fdopen(fd, "wb") as output:
            port_filter = " or ".join(f"port {port}" for port in numeric_ports)
            expression = f"{transport} and host {address} and ({port_filter})"
            arguments = ["-n", "-i", interface, "-s", "0", "-U", "-w", "-", expression]
            if rootless:
                tcpdump = RootlessCapture(arguments)
            else:
                tcpdump = subprocess.Popen(
                    ["tcpdump", *arguments], stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                )
            filtering = subprocess.Popen(
                [sys.executable, "-B", os.path.join(ROOT, "filter-pcapng.py")],
                stdin=tcpdump.stdout, stdout=output, stderr=subprocess.PIPE,
            )
            tcpdump.stdout.close()
            reader = threading.Thread(target=read_diagnostics, args=(tcpdump.stderr,), daemon=True)
            reader.start()
            deadline = time.monotonic() + READY_TIMEOUT
            while not ready.wait(0.05):
                if filtering.poll() is not None:
                    raise filter_error(filtering)
                if (diagnostics["invalid"] or requested["signal"] is not None or tcpdump.poll() is not None or
                        time.monotonic() >= deadline):
                    raise ValueError("capture did not become ready")
            if filtering.poll() is not None:
                raise filter_error(filtering)
            if (diagnostics["invalid"] or requested["signal"] is not None or
                    tcpdump.poll() is not None):
                raise ValueError("capture stopped before readiness")
            exclusive(ready_path, b"ready\n")
            ready_created = True
            deadline = time.monotonic() + int(duration)
            while requested["signal"] is None:
                if filtering.poll() is not None:
                    raise filter_error(filtering)
                if tcpdump.poll() is not None:
                    raise ValueError("capture stopped unexpectedly")
                if time.monotonic() >= deadline:
                    raise ValueError("capture deadline exceeded")
                time.sleep(0.05)
            if requested["signal"] != signal.SIGINT:
                raise ValueError("capture interrupted")
            if filtering.poll() is not None:
                raise filter_error(filtering)
            if tcpdump.poll() is not None:
                raise ValueError("capture stopped before requested end")
            tcpdump.send_signal(signal.SIGINT)
            if tcpdump.wait(timeout=STOP_TIMEOUT) != 0:
                raise ValueError("capture command failed")
            if filtering.wait(timeout=STOP_TIMEOUT) != 0:
                raise filter_error(filtering)
            reader.join(timeout=STOP_TIMEOUT)
            reason = None
            if reader.is_alive() or diagnostics["invalid"]:
                reason = "incomplete capture diagnostics"
            elif len(diagnostics["drops"]) != 1:
                reason = "missing kernel statistics"
            elif diagnostics["drops"] != [0]:
                reason = "kernel packet drops"
            elif diagnostics["interface_drops"] not in ([], [0]):
                reason = "invalid interface drop statistics"
            elif len(diagnostics["captured"]) != 1 or len(diagnostics["received"]) != 1:
                reason = "missing packet statistics"
            elif diagnostics["captured"] != diagnostics["received"]:
                reason = "unprocessed packets"
            elif diagnostics["ready_at"] >= requested["end"]:
                reason = "empty capture window"
            if reason is not None:
                raise ValueError("capture completeness could not be established: " + reason)
            output.flush()
            os.fsync(output.fileno())
        verify = subprocess.run(
            [sys.executable, "-B", os.path.join(ROOT, "verify-capture.py"),
             "--transport", transport, capture],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False,
        )
        if verify.returncode:
            raise ValueError("capture privacy verification failed")
        with open(capture, "rb") as stream:
            digest = hashlib.file_digest(stream, "sha256").hexdigest()
        metadata = {
            "path": artifact + ".pcapng", "sha256": digest, "transport": transport,
            "start_utc": diagnostics["ready_at"], "end_utc": requested["end"], "kernel_drops": 0,
        }
        exclusive(marker, (json.dumps(metadata, sort_keys=True) + "\n").encode())
    finally:
        original_error = sys.exc_info()[1]
        try:
            cleanup_processes(tcpdump, filtering, ready_path if ready_created else None)
        except ValueError as cleanup_error:
            if original_error is not None:
                raise ValueError(f"{original_error}; {cleanup_error}") from cleanup_error
            raise
        finally:
            if rootless and tcpdump is not None:
                tcpdump.close()
            if filtering is not None:
                filtering.stderr.close()


def main():
    try:
        run(sys.argv[1:])
    except (ValueError, OSError, subprocess.SubprocessError) as exc:
        print(f"Capture session failed: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
