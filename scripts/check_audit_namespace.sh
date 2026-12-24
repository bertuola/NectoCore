#!/usr/bin/env bash
# Prove journal transport ordering in a disposable rootless systemd container.
set -euo pipefail

audit_base_image="${OPENDSC_AUDIT_BASE_IMAGE:-}"
audit_systemd_version="${OPENDSC_AUDIT_SYSTEMD_VERSION:-}"
audit_dbus_version="${OPENDSC_AUDIT_DBUS_VERSION:-}"
audit_netcat_version="${OPENDSC_AUDIT_NETCAT_VERSION:-}"
if [[ ! "$audit_base_image" =~ ^docker\.io/library/ubuntu@sha256:[0-9a-f]{64}$ ]]; then
    printf 'Audit proof requires OPENDSC_AUDIT_BASE_IMAGE with an explicit Ubuntu SHA-256 digest.\n' >&2
    exit 1
fi
for version in "$audit_systemd_version" "$audit_dbus_version" "$audit_netcat_version"; do
    if [[ ! "$version" =~ ^[0-9][A-Za-z0-9.+:~_-]*$ ]]; then
        printf 'Audit proof requires exact OPENDSC_AUDIT_SYSTEMD_VERSION, OPENDSC_AUDIT_DBUS_VERSION and OPENDSC_AUDIT_NETCAT_VERSION.\n' >&2
        exit 1
    fi
done

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
fixture="$repo_root/test/fixtures/audit"
build_root="${REBAR_BASE_DIR:-_build}"
if [[ "$build_root" != /* ]]; then
    build_root="$repo_root/$build_root"
fi
image="localhost/opendsc-f15-audit-proof:systemd-255"
container=""
work=""

cleanup() {
    local result=$?
    trap - EXIT
    if [[ -n "$container" ]]; then
        podman rm --force --time 5 "$container" >/dev/null || result=1
    fi
    if [[ -n "$work" ]]; then
        rm -f -- "$work/dev-log" "$work/io.systemd.journal" \
            "$work/seqnum" "$work/socket" "$work/stdout" "$work/synced" \
            "$work/rotated" || result=1
        if [[ -d "$work/streams" ]]; then
            rmdir "$work/streams" || result=1
        fi
        # Only the directory created by this invocation is in scope.
        rmdir "$work" || result=1
    fi
    exit "$result"
}
trap cleanup EXIT

for tool in podman escript erl rebar3 timeout; do
    command -v "$tool" >/dev/null || {
        printf 'Required audit-proof tool unavailable: %s\n' "$tool" >&2
        exit 1
    }
done
escript "$repo_root/scripts/check_otp.escript"
(
    cd "$repo_root"
    REBAR_BASE_DIR="$build_root" rebar3 compile
)
otp_root="$(erl +S 2:2 -noshell -eval 'io:format("~s", [code:root_dir()]), halt().')"
ebin="$build_root/default/lib/opendsc/ebin"
[[ "$(podman info --format '{{.Host.Security.Rootless}}')" == true ]] || {
    printf 'Audit proof requires rootless Podman; refusing rootful execution.\n' >&2
    exit 1
}

podman build --build-context "audit-units=$repo_root/releases/dra/systemd" \
    --build-arg "AUDIT_BASE_IMAGE=$audit_base_image" \
    --build-arg "AUDIT_SYSTEMD_VERSION=$audit_systemd_version" \
    --build-arg "AUDIT_DBUS_VERSION=$audit_dbus_version" \
    --build-arg "AUDIT_NETCAT_VERSION=$audit_netcat_version" \
    --tag "$image" --file "$fixture/Containerfile" "$fixture"
mkdir -p "$repo_root/_build"
work="$(mktemp -d "$repo_root/_build/f15-audit-proof.XXXXXX")"
container="opendsc-f15-audit-proof-${work##*.}"

podman run --detach --name "$container" --network none \
    --systemd always --cgroupns private --cap-add SYS_ADMIN \
    --memory 512m --pids-limit 256 --stop-timeout 5 \
    --tmpfs /run --tmpfs /tmp \
    --volume "$work:/run/systemd/journal.opendsc-audit" \
    --volume "$otp_root:$otp_root:ro" \
    --volume "$ebin:/opt/opendsc-audit-ebin:ro" \
    --volume "$fixture/audit_client.escript:/opt/opendsc-audit-client.escript:ro" \
    "$image" >/dev/null

inside() {
    timeout --signal=KILL 15s podman exec "$container" timeout --signal=KILL 10s "$@"
}

broker_ack() {
    timeout --signal=KILL 10s podman exec --user 1000:2000 "$container" \
        timeout --signal=KILL 7s nc -N -U /run/opendsc-audit-sync.sock
}

inside sh -ec 'while [ ! -S /run/systemd/private ]; do sleep 0.1; done'
inside systemctl start systemd-journald@opendsc-audit.service
inside systemctl is-active --quiet systemd-journald@opendsc-audit.service
inside journalctl --version
inside uname -r
probe_id="$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')"
timeout --signal=KILL 5s escript "$fixture/send_probe.escript" "$work/socket" "$probe_id"

# Receipt must precede the sync request: separate sockets have no shared FIFO.
received=false
for ((attempt = 0; attempt < 50; attempt++)); do
    if inside journalctl --namespace=opendsc-audit --quiet --no-pager \
        --output=cat --lines=1 "OPENDSC_AUDIT_PROBE_ID=$probe_id" |
        grep -Fq "\"probe_id\":\"$probe_id\""; then
        received=true
        break
    fi
    sleep 0.1
done
[[ "$received" == true ]] || {
    printf 'FAIL: audit journal did not observe the emitted probe.\n' >&2
    exit 1
}
timeout --signal=KILL 15s podman exec --user 1000:2000 "$container" \
    timeout --signal=KILL 10s journalctl --namespace=opendsc-audit --quiet \
        --no-pager --output=cat "OPENDSC_AUDIT_PROBE_ID=$probe_id" |
    grep -Fq "\"probe_id\":\"$probe_id\""
inside journalctl --namespace=opendsc-audit --rotate
timeout --signal=KILL 10s podman exec --user 1000:2000 "$container" \
    "$otp_root/bin/escript" /opt/opendsc-audit-client.escript \
    check-store /opt/opendsc-audit-ebin healthy

inside chown 0:1000 /run/systemd/journal.opendsc-audit/io.systemd.journal
inside chmod 0660 /run/systemd/journal.opendsc-audit/io.systemd.journal
if timeout --signal=KILL 15s podman exec --user 1000:1000 "$container" \
    timeout --signal=KILL 10s journalctl --namespace=opendsc-audit --sync; then
    printf 'FAIL: expected the systemd 255 control endpoint to require root.\n' >&2
    exit 1
fi
inside chown 0:0 /run/systemd/journal.opendsc-audit/io.systemd.journal
inside chmod 0600 /run/systemd/journal.opendsc-audit/io.systemd.journal
inside systemctl start opendsc-audit-sync.socket
ack="$(broker_ack)"
[[ "$ack" == SYNCED ]] || {
    printf 'FAIL: unprivileged synchronization broker did not acknowledge.\n' >&2
    exit 1
}
inside systemd-run --quiet --wait --pipe --collect --unit=opendsc.service \
    --property=User=1000 --property=Group=2000 --property=WorkingDirectory=/tmp \
    --property=RuntimeMaxSec=8s --property=TimeoutStopSec=1s \
    --property=KillMode=control-group \
    "$otp_root/bin/escript" /opt/opendsc-audit-client.escript \
    /opt/opendsc-audit-ebin "$probe_id"
inside sh -ec 'chmod 0600 "/var/log/journal/$(cat /etc/machine-id).opendsc-audit/system.journal"'
timeout --signal=KILL 10s podman exec --user 1000:2000 "$container" \
    "$otp_root/bin/escript" /opt/opendsc-audit-client.escript \
    check-store /opt/opendsc-audit-ebin unavailable
inside sh -ec 'chmod 0640 "/var/log/journal/$(cat /etc/machine-id).opendsc-audit/system.journal"'
timeout --signal=KILL 10s podman exec --user 1000:2000 "$container" \
    "$otp_root/bin/escript" /opt/opendsc-audit-client.escript \
    check-store /opt/opendsc-audit-ebin healthy
if timeout --signal=KILL 15s podman exec --user 1001:2001 "$container" \
    timeout --signal=KILL 10s nc -N -U /run/opendsc-audit-sync.sock; then
    printf 'FAIL: unrelated user accessed the synchronization broker.\n' >&2
    exit 1
fi
inside systemctl kill --signal=STOP --kill-whom=main systemd-journald@opendsc-audit.service
ack="$(broker_ack)"
[[ -z "$ack" ]] || {
    printf 'FAIL: broker acknowledged while journald could not synchronize.\n' >&2
    exit 1
}
inside systemctl kill --signal=CONT --kill-whom=main systemd-journald@opendsc-audit.service
[[ "$(broker_ack)" == SYNCED ]] || {
    printf 'FAIL: broker did not recover after the bounded sync failure.\n' >&2
    exit 1
}
if inside journalctl --namespace=opendsc-absent --sync; then
    printf 'FAIL: synchronization did not reject an absent namespace.\n' >&2
    exit 1
fi
default_records="$(inside journalctl --quiet --no-pager --output=cat \
    "OPENDSC_AUDIT_PROBE_ID=$probe_id")"
if grep -Fq "$probe_id" <<<"$default_records"; then
    printf 'FAIL: audit probe appeared in the default journal.\n' >&2
    exit 1
fi

inside systemctl stop systemd-journald@opendsc-audit.service \
    systemd-journald@opendsc-audit.socket
machine_id="$(inside cat /etc/machine-id)"
inside journalctl --directory="/var/log/journal/$machine_id.opendsc-audit" \
    --quiet --no-pager --output=cat "OPENDSC_AUDIT_PROBE_ID=$probe_id" |
    grep -Fq "\"probe_id\":\"$probe_id\""
# Mutate only the stopped disposable journal, retaining its magic signature.
inside sh -ec 'path="/var/log/journal/$(cat /etc/machine-id).opendsc-audit/system.journal";
    cp -p "$path" "$path.f15-backup";
    printf "\377" | dd of="$path" bs=1 seek=16 count=1 conv=notrunc status=none'
timeout --signal=KILL 10s podman exec --user 1000:2000 "$container" \
    "$otp_root/bin/escript" /opt/opendsc-audit-client.escript \
    check-store /opt/opendsc-audit-ebin unavailable
inside sh -ec 'path="/var/log/journal/$(cat /etc/machine-id).opendsc-audit/system.journal";
    mv "$path.f15-backup" "$path"'
timeout --signal=KILL 10s podman exec --user 1000:2000 "$container" \
    "$otp_root/bin/escript" /opt/opendsc-audit-client.escript \
    check-store /opt/opendsc-audit-ebin healthy
if inside journalctl --namespace=opendsc-audit --sync; then
    printf 'FAIL: synchronization succeeded with the namespace stopped.\n' >&2
    exit 1
fi
inside systemctl start systemd-journald@opendsc-audit.service
inside journalctl --namespace=opendsc-audit --quiet --no-pager \
    --output=cat "OPENDSC_AUDIT_PROBE_ID=$probe_id" |
    grep -Fq "\"probe_id\":\"$probe_id\""

# Accelerated test-only policy changes stay inside this disposable namespace.
inside sh -ec 'printf "F15 general retention sentinel %s\n" "$1" |
    systemd-cat --identifier=opendsc-general-retention' sh "$probe_id"
inside journalctl --sync
inside journalctl --quiet --no-pager --output=cat \
    SYSLOG_IDENTIFIER=opendsc-general-retention | grep -Fq "$probe_id"

timeout --signal=KILL 10s podman exec --user 1000:2000 "$container" \
    "$otp_root/bin/escript" /opt/opendsc-audit-client.escript \
    retention /opt/opendsc-audit-ebin before
inside journalctl --namespace=opendsc-audit --rotate
inside sh -ec 'printf "[Journal]\nMaxRetentionSec=1s\n" \
    > /etc/systemd/journald@opendsc-audit.conf.d/zz-retention-acceptance.conf'
sleep 2
inside systemctl restart systemd-journald@opendsc-audit.service
inside journalctl --namespace=opendsc-audit --rotate
timeout --signal=KILL 10s podman exec --user 1000:2000 "$container" \
    "$otp_root/bin/escript" /opt/opendsc-audit-client.escript \
    retention /opt/opendsc-audit-ebin after
inside journalctl --quiet --no-pager --output=cat \
    SYSLOG_IDENTIFIER=opendsc-general-retention | grep -Fq "$probe_id"

inside sh -ec 'printf "[Journal]\nMaxRetentionSec=1day\n" \
    > /etc/systemd/journald@opendsc-audit.conf.d/zz-retention-acceptance.conf'
inside systemctl restart systemd-journald@opendsc-audit.service
space_id="$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')"
inside systemd-run --quiet --wait --pipe --collect --unit=opendsc.service \
    --property=User=1000 --property=Group=2000 --property=WorkingDirectory=/tmp \
    --property=RuntimeMaxSec=8s --property=TimeoutStopSec=1s \
    --property=KillMode=control-group \
    "$otp_root/bin/escript" /opt/opendsc-audit-client.escript \
    /opt/opendsc-audit-ebin "$space_id"
timeout --signal=KILL 10s podman exec --user 1000:2000 "$container" \
    "$otp_root/bin/escript" /opt/opendsc-audit-client.escript \
    retention /opt/opendsc-audit-ebin before
inside journalctl --namespace=opendsc-audit --rotate
# Incompressible bounded input triggers configured SystemMaxUse, not manual vacuum.
inside systemd-run --quiet --wait --collect --unit=opendsc-audit-volume.service \
    --property=LogNamespace=opendsc-audit --property=RuntimeMaxSec=8s \
    --property=TimeoutStopSec=1s --property=KillMode=control-group \
    /bin/bash -o pipefail -ec 'head -c 50331648 /dev/urandom | base64 -w 4000'
inside journalctl --namespace=opendsc-audit --sync
inside journalctl --namespace=opendsc-audit --rotate
timeout --signal=KILL 10s podman exec --user 1000:2000 "$container" \
    "$otp_root/bin/escript" /opt/opendsc-audit-client.escript \
    retention /opt/opendsc-audit-ebin after
inside journalctl --quiet --no-pager --output=cat \
    SYSLOG_IDENTIFIER=opendsc-general-retention | grep -Fq "$probe_id"

printf 'PASS: receipt-before-sync, native client/query, independent age/space retention, vacuumed cursors, namespace isolation, persistence, failures and least-privilege sync broker verified.\n'
