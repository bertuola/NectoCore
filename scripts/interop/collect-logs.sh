#!/usr/bin/env bash
# Collect one bounded journal interval into a private run directory.
set -euo pipefail
umask 077
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

if (($# != 3 && $# != 5)) || [[ ! -d "$1" || -L "$1" ]]; then
    printf 'Usage: collect-logs.sh RUN_DIRECTORY START_UTC END_UTC [--file PRIVATE_LOG]\n' >&2
    exit 2
fi
source_log=
if (($# == 5)); then
    if [[ "$4" != --file ]]; then
        printf 'Usage: collect-logs.sh RUN_DIRECTORY START_UTC END_UTC [--file PRIVATE_LOG]\n' >&2
        exit 2
    fi
    source_log="$5"
fi
run="$(realpath -e -- "$1")"
if ! git -C "$REPO_ROOT" check-ignore -q -- "$run/" ||
    [[ "$(stat -c '%u' -- "$run")" != "$(id -u)" ||
       "$(stat -c '%a' -- "$run")" != 700 ]]; then
    printf 'Log run directory must be ignored and owner-only\n' >&2
    exit 1
fi
for timestamp in "$2" "$3"; do
    if [[ ! "$timestamp" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] ||
        [[ "$(date -u -d "$timestamp" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)" != "$timestamp" ]]; then
        printf 'Log interval must use UTC timestamps\n' >&2
        exit 1
    fi
done
if [[ ! "$2" < "$3" ]]; then
    printf 'Log interval must be increasing\n' >&2
    exit 1
fi
if [[ "$3" > "$(date -u +%Y-%m-%dT%H:%M:%SZ)" ]]; then
    printf 'Log collection interval has not ended\n' >&2
    exit 1
fi
if [[ -e "$run/opendsc.raw.jsonl" || -L "$run/opendsc.raw.jsonl" ||
      -e "$run/opendsc.events.jsonl" || -L "$run/opendsc.events.jsonl" ||
      -e "$run/opendsc.events.meta.json" || -L "$run/opendsc.events.meta.json" ||
      -e "$run/opendsc.raw.meta.json" || -L "$run/opendsc.raw.meta.json" ||
      -e "$run/opendsc.journal-error" || -L "$run/opendsc.journal-error" ]]; then
    printf 'Refusing to overwrite existing log evidence\n' >&2
    exit 1
fi
DSC_UNIT= CLEANUP_TIMEOUT=
interop_read_config "$ENV_FILE"
if [[ ! "$DSC_UNIT" =~ ^[A-Za-z0-9][A-Za-z0-9@_.:-]{0,255}$ ]]; then
    printf 'Invalid OpenDSC journal unit\n' >&2
    exit 1
fi
interop_validate_timeout "$CLEANUP_TIMEOUT"
set -o noclobber
status=0
if [[ -n "$source_log" ]]; then
    if [[ -L "$source_log" ]]; then
        printf 'Private log source must not be a symlink\n' >&2
        exit 1
    fi
    source_log="$(realpath -e -- "$source_log")" || exit 1
    if [[ "$source_log" != "$run/"* ]]; then
        printf 'Private log source must be inside the current run directory\n' >&2
        exit 1
    fi
    python3 -B - "$source_log" "$run/opendsc.raw.jsonl" <<'PY' || exit 1
import os
import stat
import sys

source, destination = sys.argv[1:]
fd = os.open(source, os.O_RDONLY | os.O_NOFOLLOW)
with os.fdopen(fd, "rb") as input_file:
    info = os.fstat(input_file.fileno())
    if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or
            info.st_mode & 0o777 != 0o600 or info.st_nlink != 1):
        raise ValueError("private log source must be owner-only")
    output_fd = os.open(destination, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    with os.fdopen(output_fd, "wb") as output_file:
        while chunk := input_file.read(65536):
            output_file.write(chunk)
        output_file.flush()
        os.fsync(output_file.fileno())
    after = os.fstat(input_file.fileno())
    if (info.st_size, info.st_mtime_ns, info.st_ctime_ns) != (
            after.st_size, after.st_mtime_ns, after.st_ctime_ns):
        raise ValueError("private log source changed during collection")
PY
    : >"$run/opendsc.journal-error"
else
    timeout --signal=TERM --kill-after=1s "${CLEANUP_TIMEOUT}s" \
        journalctl -u "$DSC_UNIT" --since "$2" --until "$3" -o cat --no-pager \
        >"$run/opendsc.raw.jsonl" 2>"$run/opendsc.journal-error" || status=$?
fi
python3 "$INTEROP_DIR/sanitize-logs.py" "$run/opendsc.raw.jsonl" \
    "$run/opendsc.events.jsonl" "$2" "$3" || exit 1
if (( status != 0 )); then
    printf 'Journal collection failed; partial private evidence was retained\n' >&2
    exit "$status"
fi
if [[ -s "$run/opendsc.journal-error" ]]; then
    printf 'Journal collection reported a warning; evidence was retained but not sealed\n' >&2
    exit 1
fi
if [[ "$3" > "$(date -u +%Y-%m-%dT%H:%M:%SZ)" ]]; then
    printf 'Clock changed before the collection interval ended; evidence was not sealed\n' >&2
    exit 1
fi
python3 -B - "$run" "$2" "$3" <<'PY'
import hashlib
import json
import os
import stat
import sys

run, start, end = sys.argv[1:]
def digest_file(name):
    fd = os.open(os.path.join(run, name), os.O_RDONLY | os.O_NOFOLLOW)
    with os.fdopen(fd, "rb") as file:
        info = os.fstat(file.fileno())
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or
                info.st_mode & 0o777 != 0o600 or info.st_nlink != 1):
            raise ValueError("log file must be owner-only")
        digest = hashlib.file_digest(file, "sha256").hexdigest()
        after = os.fstat(file.fileno())
        if (info.st_size, info.st_mtime_ns, info.st_ctime_ns) != (
                after.st_size, after.st_mtime_ns, after.st_ctime_ns):
            raise ValueError("log file changed during collection")
        return digest

events_hash = digest_file("opendsc.events.jsonl")
raw_hash = digest_file("opendsc.raw.jsonl")
for name, data in (
    ("opendsc.events.meta.json", {"start_utc": start, "end_utc": end, "sha256": events_hash}),
    ("opendsc.raw.meta.json", {"start_utc": start, "end_utc": end,
                               "raw_sha256": raw_hash, "events_sha256": events_hash}),
):
    fd = os.open(os.path.join(run, name), os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as file:
        json.dump(data, file, sort_keys=True)
        file.write("\n")
        file.flush()
        os.fsync(file.fileno())
PY
printf 'Collected private journal and sanitized events\n'
