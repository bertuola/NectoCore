#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"

for function in interop_require_private_file interop_create_run \
    interop_validate_timeout interop_wait_for_log_event interop_validate_network interop_validate_runtime \
    interop_read_config interop_preflight interop_call_hook interop_register_process \
    interop_trigger_case interop_stop_process interop_cleanup_processes; do
    if ! grep -q "^${function}()" scripts/interop/common.sh; then
        printf 'Missing foundation function: %s\n' "$function" >&2
        exit 1
    fi
done

# shellcheck source=../../scripts/interop/common.sh
source scripts/interop/common.sh

mkdir -p interop-evidence
tmp="$(mktemp -d interop-evidence/foundation-test.XXXXXXXX)"
outside="$(mktemp -d "${TMPDIR:-/tmp}/opendsc-interop-outside.XXXXXXXX")"
owned_pid=
other_pid=
readiness_pid=
cleanup() {
    if [[ -n "$readiness_pid" ]]; then
        kill "$readiness_pid" 2>/dev/null || true
        wait "$readiness_pid" 2>/dev/null || true
    fi
    if [[ -n "$owned_pid" ]]; then
        kill "$owned_pid" 2>/dev/null || true
        wait "$owned_pid" 2>/dev/null || true
    fi
    if [[ -n "$other_pid" ]]; then
        kill "$other_pid" 2>/dev/null || true
        wait "$other_pid" 2>/dev/null || true
    fi
    rm -f -- "$tmp/config" "$tmp/invalid" "$tmp/legacy.env" "$tmp/hook" "$tmp/escape" "$tmp/injected" \
        "$tmp/readiness.log" "$tmp/readiness-link" "$tmp/readiness-hardlink" \
        "$tmp/bin/ip" "$tmp/bin/escript" "$tmp/bin/rebar3"
    rmdir "$tmp/bin" 2>/dev/null || true
    rmdir "$tmp/run" 2>/dev/null || true
    rmdir "$tmp/insecure" 2>/dev/null || true
    rmdir "$tmp" 2>/dev/null || true
    rmdir "$outside/run" 2>/dev/null || true
    rmdir "$outside" 2>/dev/null || true
}
trap cleanup EXIT

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

if interop_require_private_file "$tmp/missing" 2>/dev/null; then
    fail 'missing configuration accepted'
fi
printf 'TEST=synthetic\n' >"$tmp/config"
chmod 600 "$tmp/config"
interop_require_private_file "$tmp/config" || fail 'ignored private file rejected'
chmod 644 "$tmp/config"
if interop_require_private_file "$tmp/config" 2>/dev/null; then
    fail 'world-readable configuration accepted'
fi
chmod 600 "$tmp/config"
chmod 777 "$tmp"
if interop_require_private_file "$tmp/config" 2>/dev/null; then
    fail 'configuration in a writable shared directory accepted'
fi
chmod 700 "$tmp"
if interop_require_private_file "$root/.gitignore" 2>/dev/null; then
    fail 'tracked configuration accepted'
fi

interop_create_run "$tmp/run" || fail 'fresh run directory rejected'
[[ "$(stat -c '%a' "$tmp/run")" == 700 ]] || fail 'run directory is not owner-only'
if interop_create_run "$tmp/run" 2>/dev/null; then
    fail 'existing run directory reused'
fi
ln -s "$outside" "$tmp/escape"
if interop_create_run "$tmp/escape/run" 2>/dev/null; then
    fail 'run directory escaped the ignored evidence tree'
fi
chmod 777 "$tmp"
if interop_create_run "$tmp/insecure" 2>/dev/null; then
    fail 'run directory created in an unsafe parent'
fi
chmod 700 "$tmp"

mkdir "$tmp/bin"
cat >"$tmp/bin/ip" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
case "$*" in
    '-o -4 address show dev lab0')
        if [[ "${IP_TEST_MODE:-}" == no_local ]]; then
            printf '2: lab0    inet 192.0.2.11/24 scope global lab0\n'
        else
            printf '2: lab0    inet 192.0.2.10/24 scope global lab0\n'
        fi
        ;;
    '-o -4 route show table all default dev lab0')
        if [[ "${IP_TEST_MODE:-}" == default ]]; then
            printf 'default via 192.0.2.1 dev lab0\n'
        fi
        ;;
    '-o -4 route get '*)
        if [[ "${IP_TEST_MODE:-}" == gateway ]]; then
            printf '%s via 192.0.2.1 dev lab0 src 192.0.2.10\n' "$5"
        elif [[ "${IP_TEST_MODE:-}" == wrong_interface ]]; then
            printf '%s dev other0 src 192.0.2.10\n' "$5"
        else
            printf '%s dev lab0 src 192.0.2.10\n' "$5"
        fi
        ;;
    *) exit 1 ;;
esac
EOF
chmod 700 "$tmp/bin/ip"
export PATH="$root/$tmp/bin:$PATH"
interop_validate_network lab0 192.0.2.0/24 192.0.2.10 192.0.2.20 \
    192.0.2.30 192.0.2.31 || fail 'isolated network rejected'
if interop_validate_network lab0 192.0.2.0/24 192.0.2.10 192.0.2.20 \
    192.0.2.30 198.51.100.31 2>/dev/null; then
    fail 'peer outside test CIDR accepted'
fi
if interop_validate_network lab0 192.0.2.0/24 192.0.2.10 192.0.2.20 \
    192.0.2.30 192.0.2.30 2>/dev/null; then
    fail 'duplicate peer address accepted'
fi
if interop_validate_network lab0 192.0.2.1/24 192.0.2.10 192.0.2.20 \
    192.0.2.30 192.0.2.31 2>/dev/null; then
    fail 'noncanonical CIDR accepted'
fi
if interop_validate_network lab0 192.0.2.0/24 192.0.2.10 192.0.2.20 \
    192.0.2.30 192.0.2.255 2>/dev/null; then
    fail 'broadcast peer address accepted'
fi
for IP_TEST_MODE in default gateway wrong_interface no_local; do
    export IP_TEST_MODE
    if interop_validate_network lab0 192.0.2.0/24 192.0.2.10 192.0.2.20 \
        192.0.2.30 192.0.2.31 2>/dev/null; then
        fail 'unsafe route accepted'
    fi
done
unset IP_TEST_MODE

cat >"$tmp/bin/escript" <<'EOF'
#!/usr/bin/env bash
[[ "${OPENDSC_OTP_MODE:-}" == strict && "${RUNTIME_TEST_MODE:-}" != bad_otp ]]
EOF
cat >"$tmp/bin/rebar3" <<'EOF'
#!/usr/bin/env bash
if [[ "${RUNTIME_TEST_MODE:-}" == bad_rebar ]]; then
    printf 'rebar 3.0.0 on Erlang/OTP 29\n'
else
    printf 'rebar %s on Erlang/OTP 29\n' "$RUNTIME_EXPECTED_REBAR"
fi
EOF
chmod 700 "$tmp/bin/escript" "$tmp/bin/rebar3"
RUNTIME_EXPECTED_REBAR="$(awk '$1 == "rebar" { print $2 }' .tool-versions)"
export RUNTIME_EXPECTED_REBAR
interop_validate_runtime || fail 'pinned runtime rejected'
for RUNTIME_TEST_MODE in bad_otp bad_rebar; do
    export RUNTIME_TEST_MODE
    if interop_validate_runtime 2>/dev/null; then
        fail 'unmatched runtime accepted'
    fi
done
unset RUNTIME_TEST_MODE

cat >"$tmp/config" <<'EOF'
LAB_PROFILE=local
LAB_CIDR=192.0.2.0/24
VENDOR_LICENSE_REF=fixture-license-reference
TEST_DATA=synthetic
LAB_AUTHORIZATION=operator-confirmed
TRANSPORT=tcp
DSC_ADDR=192.0.2.10
DSC_PORT=3868
DSC_IFACE=lab0
DSC_HOST=dra.example.net
DSC_REALM=example.net
MME_HOST=mme.example.net
MME_REALM=example.net
MME_ADDR=192.0.2.20
MME_VENDOR=ExampleVendor
MME_PRODUCT=ExampleMME
MME_PRODUCT_BUILD=build-1
MME_DIAMETER_STACK_VERSION=2.0
MME_OBSERVED_ORIGIN_HOST=mme.example.net
MME_OBSERVED_ORIGIN_REALM=example.net
MME_CER_VENDOR_IDS=10415
MME_CER_AUTH_APPLICATION_IDS=16777251
MME_CER_ACCOUNTING_APPLICATION_IDS=none
MME_CER_VENDOR_SPECIFIC_APPLICATION_IDS=none
MME_CEA_VENDOR_IDS=10415
MME_CEA_AUTH_APPLICATION_IDS=16777251
MME_CEA_ACCOUNTING_APPLICATION_IDS=none
MME_CEA_VENDOR_SPECIFIC_APPLICATION_IDS=none
MME_REMOTE_PORT=3901
HSS_HOST=hss.example.net
HSS_REALM=example.net
HSS_ADDR=192.0.2.30
HSS_VENDOR=ExampleVendor
HSS_PRODUCT=ExampleHSS
HSS_PRODUCT_BUILD=build-1
HSS_DIAMETER_STACK_VERSION=2.0
HSS_OBSERVED_ORIGIN_HOST=hss.example.net
HSS_OBSERVED_ORIGIN_REALM=example.net
HSS_CER_VENDOR_IDS=10415
HSS_CER_AUTH_APPLICATION_IDS=16777251
HSS_CER_ACCOUNTING_APPLICATION_IDS=none
HSS_CER_VENDOR_SPECIFIC_APPLICATION_IDS=none
HSS_CEA_VENDOR_IDS=10415
HSS_CEA_AUTH_APPLICATION_IDS=16777251
HSS_CEA_ACCOUNTING_APPLICATION_IDS=none
HSS_CEA_VENDOR_SPECIFIC_APPLICATION_IDS=none
HSS_PORT=3869
HSS_REMOTE_PORT=3902
HSS_ALT_HOST=hss-alt.example.net
HSS_ALT_REALM=example.net
HSS_ALT_ADDR=192.0.2.31
HSS_ALT_VENDOR=ExampleVendor
HSS_ALT_PRODUCT=ExampleHSS
HSS_ALT_PRODUCT_BUILD=build-1
HSS_ALT_DIAMETER_STACK_VERSION=2.0
HSS_ALT_OBSERVED_ORIGIN_HOST=hss-alt.example.net
HSS_ALT_OBSERVED_ORIGIN_REALM=example.net
HSS_ALT_CER_VENDOR_IDS=10415
HSS_ALT_CER_AUTH_APPLICATION_IDS=16777251
HSS_ALT_CER_ACCOUNTING_APPLICATION_IDS=none
HSS_ALT_CER_VENDOR_SPECIFIC_APPLICATION_IDS=none
HSS_ALT_CEA_VENDOR_IDS=10415
HSS_ALT_CEA_AUTH_APPLICATION_IDS=16777251
HSS_ALT_CEA_ACCOUNTING_APPLICATION_IDS=none
HSS_ALT_CEA_VENDOR_SPECIFIC_APPLICATION_IDS=none
HSS_ALT_PORT=3870
HSS_ALT_REMOTE_PORT=3903
TC_MS=10000
TW_MS=30000
READINESS_TIMEOUT=120
CASE_TIMEOUT=120
CLEANUP_TIMEOUT=30
EOF
chmod 600 "$tmp/config"
interop_preflight "$tmp/config" local "$tmp" || fail 'valid manual preflight rejected'
sed 's/^MME_DIAMETER_STACK_VERSION=.*/MME_DIAMETER_STACK_VERSION=unknown/' \
    "$tmp/config" >"$tmp/invalid"
if interop_preflight "$tmp/invalid" local "$tmp" 2>/dev/null; then
    fail 'placeholder Diameter stack version accepted'
fi
sed 's/^HSS_VENDOR=.*/HSS_VENDOR=REPLACE_WITH_ACTUAL_VALUE/' "$tmp/config" >"$tmp/invalid"
if interop_preflight "$tmp/invalid" local "$tmp" 2>/dev/null; then
    fail 'sample implementation placeholder accepted'
fi
sed 's/^HSS_PRODUCT_BUILD=.*/HSS_PRODUCT_BUILD=/' "$tmp/config" >"$tmp/invalid"
if interop_preflight "$tmp/invalid" local "$tmp" 2>/dev/null; then
    fail 'missing peer build metadata accepted'
fi
sed 's/^HSS_ALT_DIAMETER_STACK_VERSION=.*/HSS_ALT_DIAMETER_STACK_VERSION=unknown/' \
    "$tmp/config" >"$tmp/invalid"
if interop_preflight "$tmp/invalid" local "$tmp" 2>/dev/null; then
    fail 'missing alternate HSS stack version accepted'
fi
sed 's/^MME_OBSERVED_ORIGIN_HOST=.*/MME_OBSERVED_ORIGIN_HOST=/' "$tmp/config" >"$tmp/invalid"
if interop_preflight "$tmp/invalid" local "$tmp" 2>/dev/null; then
    fail 'missing observed peer identity accepted'
fi
sed 's/^MME_CER_AUTH_APPLICATION_IDS=.*/MME_CER_AUTH_APPLICATION_IDS=unknown/' \
    "$tmp/config" >"$tmp/invalid"
if interop_preflight "$tmp/invalid" local "$tmp" 2>/dev/null; then
    fail 'inferred CER application IDs accepted'
fi
sed 's/^HSS_ALT_REMOTE_PORT=.*/HSS_ALT_REMOTE_PORT=/' "$tmp/config" >"$tmp/invalid"
if interop_preflight "$tmp/invalid" local "$tmp" 2>/dev/null; then
    fail 'missing alternate HSS remote port accepted'
fi
sed 's/^TW_MS=.*/TW_MS=/' "$tmp/config" >"$tmp/invalid"
if interop_preflight "$tmp/invalid" local "$tmp" 2>/dev/null; then
    fail 'missing Tw accepted'
fi
sed 's/^MME_VENDOR=.*/MME_VENDOR=private.example.net/' "$tmp/config" >"$tmp/invalid"
if interop_preflight "$tmp/invalid" local "$tmp" 2>/dev/null; then
    fail 'peer network identity accepted as implementation metadata'
fi
sed 's/^HSS_ALT_PORT=.*/HSS_ALT_PORT=3869/' "$tmp/config" >"$tmp/invalid"
chmod 600 "$tmp/invalid"
if interop_preflight "$tmp/invalid" local "$tmp" 2>/dev/null; then
    fail 'duplicate listener port accepted'
fi
sed 's/^HSS_ALT_HOST=.*/HSS_ALT_HOST=/' "$tmp/config" >"$tmp/invalid"
chmod 600 "$tmp/invalid"
if interop_preflight "$tmp/invalid" local "$tmp" 2>/dev/null; then
    fail 'missing peer identity accepted'
fi
sed 's/^HSS_ALT_HOST=.*/HSS_ALT_HOST=HSS.example.net/' "$tmp/config" >"$tmp/invalid"
if interop_preflight "$tmp/invalid" local "$tmp" 2>/dev/null; then
    fail 'duplicate peer identity accepted'
fi
sed 's/^LAB_AUTHORIZATION=.*/LAB_AUTHORIZATION=/' "$tmp/config" >"$tmp/invalid"
if interop_preflight "$tmp/invalid" local "$tmp" 2>/dev/null; then
    fail 'unconfirmed vendor authorization accepted'
fi
sed 's/^TEST_DATA=.*/TEST_DATA=real/' "$tmp/config" >"$tmp/invalid"
if interop_preflight "$tmp/invalid" local "$tmp" 2>/dev/null; then
    fail 'non-synthetic test data accepted'
fi
sed 's/^LAB_PROFILE=local$/LAB_PROFILE=ci/' "$tmp/config" >"$tmp/invalid"
if interop_preflight "$tmp/invalid" ci "$tmp" 2>/dev/null; then
    fail 'CI without a noninteractive vendor hook accepted'
fi
if [[ "$(id -u)" != 0 ]]; then
    printf 'VENDOR_HOOK=/usr/bin/true\n' >>"$tmp/invalid"
    interop_preflight "$tmp/invalid" ci "$tmp" || fail 'valid non-root CI preflight rejected'
fi
chmod 755 "$tmp"
if interop_preflight "$tmp/config" local "$tmp" 2>/dev/null; then
    fail 'shared evidence directory accepted'
fi
chmod 700 "$tmp"
if interop_preflight "$tmp/missing" local "$tmp" 2>/dev/null; then
    fail 'missing preflight configuration accepted'
fi
printf 'DSC_ADDR=$(touch %s/injected)\n' "$tmp" >>"$tmp/config"
if interop_preflight "$tmp/config" local "$tmp" 2>/dev/null; then
    fail 'executable configuration accepted'
fi
[[ ! -e "$tmp/injected" ]] || fail 'configuration was executed'
unset RUNTIME_EXPECTED_REBAR

cp scripts/interop/interop.local.env.example "$tmp/legacy.env"
chmod 600 "$tmp/legacy.env"
INTEROP_ENV="$root/$tmp/legacy.env" bash -c \
    'set -euo pipefail; source scripts/interop/common.sh; load_env; test "$TRANSPORT" = tcp' \
    || fail 'legacy helper rejected safe private configuration'
printf 'UNSAFE=$(touch %s/injected)\n' "$tmp" >>"$tmp/legacy.env"
if INTEROP_ENV="$root/$tmp/legacy.env" bash -c \
    'source scripts/interop/common.sh; load_env' >/dev/null 2>&1; then
    fail 'legacy helper accepted executable configuration'
fi
[[ ! -e "$tmp/injected" ]] || fail 'legacy helper executed private configuration'

interop_validate_timeout 1 || fail 'valid timeout rejected'
for value in 0 -1 invalid 99999999999999999999; do
    if interop_validate_timeout "$value" 2>/dev/null; then
        fail 'invalid timeout accepted'
    fi
done

printf '{}\n' >"$tmp/readiness.log"
chmod 600 "$tmp/readiness.log"
(
    sleep 0.2
    printf '{"event":"diameter.peer.up"}\n' >>"$tmp/readiness.log"
) &
readiness_pid=$!
interop_wait_for_log_event "$tmp/readiness.log" diameter.peer.up 1 2 ||
    fail 'observable readiness event was not accepted'
wait "$readiness_pid"
readiness_pid=
if interop_wait_for_log_event "$tmp/readiness.log" diameter.peer.down 1 1 2>/dev/null; then
    fail 'readiness succeeded without the requested event'
fi
ln -s "$tmp/readiness.log" "$tmp/readiness-link"
if interop_wait_for_log_event "$tmp/readiness-link" diameter.peer.up 1 1 2>/dev/null; then
    fail 'symlinked readiness log was accepted'
fi
ln "$tmp/readiness.log" "$tmp/readiness-hardlink"
if interop_wait_for_log_event "$tmp/readiness.log" diameter.peer.up 1 1 2>/dev/null; then
    fail 'hard-linked readiness log was accepted'
fi
rm -- "$tmp/readiness-hardlink"

cat >"$tmp/hook" <<'EOF'
#!/usr/bin/env bash
case "$1" in
    trigger) printf '%s\n' "$2" ;;
    slow) sleep 5 ;;
    *) exit 1 ;;
esac
EOF
chmod 700 "$tmp/hook"
argument='case; printf unsafe'
actual="$(interop_call_hook "$tmp/hook" 2 trigger "$argument")"
[[ "$actual" == "$argument" ]] || fail 'hook arguments were not preserved'
actual="$(interop_trigger_case local "$tmp/hook" I-F1-01 2)"
[[ "$actual" == I-F1-01 ]] || fail 'vendor case trigger was not invoked safely'
if interop_trigger_case ci '' I-F1-01 2 >/dev/null 2>&1; then
    fail 'CI accepted a manual-only trigger'
fi
if interop_trigger_case local '' I-F1-01 1 </dev/null >/dev/null 2>&1; then
    fail 'noninteractive local run accepted a manual-only trigger'
fi
if interop_trigger_case local "$tmp/hook" 'I-F1-01; touch unsafe' 2 >/dev/null 2>&1; then
    fail 'unsafe case identifier was accepted'
fi
if interop_call_hook "$tmp/hook" 1 slow >/dev/null 2>&1; then
    fail 'hook timeout reported success'
fi
if interop_call_hook "$tmp/missing" 1 ready >/dev/null 2>&1; then
    fail 'missing hook reported success'
fi

sleep 60 &
owned_pid=$!
sleep 60 &
other_pid=$!
interop_register_process "$owned_pid" || fail 'could not register owned process'
if interop_stop_process "$other_pid" 2>/dev/null; then
    fail 'unowned process was accepted for cleanup'
fi
interop_cleanup_processes || fail 'owned process cleanup failed'
if kill -0 "$owned_pid" 2>/dev/null; then
    fail 'owned process remains running'
fi
kill -0 "$other_pid" 2>/dev/null || fail 'unowned process was stopped'
wait "$owned_pid" 2>/dev/null || true
owned_pid=

printf 'Interop foundation checks passed\n'
