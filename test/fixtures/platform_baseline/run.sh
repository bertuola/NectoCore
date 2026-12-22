#!/usr/bin/env bash
set -euo pipefail

ROOT="$(CDPATH="" cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
GENERATOR="$ROOT/scripts/gen_platform_baseline.escript"
FIXTURES="$ROOT/test/fixtures/platform_baseline"

run_fixture() {
    local name="$1"
    local expected_status="$2"
    local output
    local actual_status

    set +e
    output=$(escript "$GENERATOR" --fixture "$FIXTURES/$name" 2>&1)
    actual_status=$?
    set -e

    if [[ "$actual_status" -ne "$expected_status" ]]; then
        printf 'fixture %s: expected exit %s, got %s\n%s\n' \
            "$name" "$expected_status" "$actual_status" "$output" >&2
        return 1
    fi
    printf '%s' "$output"
}

nested="$(run_fixture nested-repeated-groups.json 0)"
printf '%s' "$nested" | python3 -c '
import json, sys
report = json.load(sys.stdin)
assert report["declared_case_count"] == 3
coverage = report["module_coverage"]["opendsc_sample"]
assert coverage["covered_lines"] == 2
assert coverage["executable_lines"] == 2
assert coverage["percent"] == 100.0
'

repeated="$(run_fixture repeated-group-occurrences.json 0)"
printf '%s' "$repeated" | python3 -c '
import json, sys
report = json.load(sys.stdin)
assert report["declared_case_count"] == 5
'

unknown="$(run_fixture unknown-group.json 1)"
if [[ "$unknown" != *"invalid_fixture"* ]]; then
    printf 'unknown-group fixture did not fail explicitly\n%s\n' "$unknown" >&2
    exit 1
fi

cycle="$(run_fixture group-cycle.json 1)"
if [[ "$cycle" != *"invalid_fixture"* ]]; then
    printf 'group-cycle fixture did not fail explicitly\n%s\n' "$cycle" >&2
    exit 1
fi

zero="$(run_fixture zero-coverage.json 1)"
if [[ "$zero" != *"invalid_fixture"* ]]; then
    printf 'zero-coverage fixture did not fail explicitly\n%s\n' "$zero" >&2
    exit 1
fi

for name in malformed.json missing-export-module.json different-line-sets.json secret-field.json; do
    invalid="$(run_fixture "$name" 1)"
    if [[ "$invalid" != *"invalid_fixture"* ]]; then
        printf 'invalid fixture %s did not fail explicitly\n%s\n' "$name" "$invalid" >&2
        exit 1
    fi
    if [[ "$invalid" == *"ghp_fixture_secret_sentinel"* ]]; then
        printf 'invalid fixture %s leaked fixture content\n' "$name" >&2
        exit 1
    fi
done

for name in interop-success.json interop-failure.json interop-unavailable.json; do
    result="$(run_fixture "$name" 0)"
    printf '%s' "$result" | python3 -c '
import json, sys
report = json.load(sys.stdin)
assert report["interop"]["status"] == sys.argv[1]
' "$(basename "$name" .json | sed 's/interop-//')"
done

for name in interop-mismatched-sha.json interop-wrong-workflow.json interop-secret-reason.json; do
    invalid="$(run_fixture "$name" 1)"
    if [[ "$invalid" != *"invalid_fixture"* ]]; then
        printf 'invalid interop fixture %s did not fail explicitly\n%s\n' "$name" "$invalid" >&2
        exit 1
    fi
    if [[ "$invalid" == *"ghp_fixture_secret_sentinel"* ]]; then
        printf 'invalid interop fixture %s leaked fixture content\n' "$name" >&2
        exit 1
    fi
done

printf '%s\n' "Platform baseline fixtures passed"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
CANDIDATE="$TMP/candidate"
mkdir -p "$CANDIDATE/src" "$CANDIDATE/test/empty" "$CANDIDATE/test/sample"
cat >"$CANDIDATE/src/opendsc_sample.erl" <<'EOF'
-module(opendsc_sample).
-export([value/0]).
value() -> ok.
EOF
cat >"$CANDIDATE/src/opendsc.app.src" <<'EOF'
{application, opendsc, [{vsn, "1.0.0"}]}.
EOF
cat >"$CANDIDATE/rebar.config" <<'EOF'
{release, {opendsc, "1.0.0"}, [opendsc]}.
{cover_excl_mods, []}.
{profiles, [{test, [{ct_opts, [{dir, ["test/empty", "test/sample"]}]}]}]}.
EOF
cat >"$CANDIDATE/.tool-versions" <<'EOF'
erlang 29.1.2
rebar 3.28.0
elixir 1.18.4
EOF
git -C "$CANDIDATE" init -q
git -C "$CANDIDATE" config user.name "Baseline Fixture"
git -C "$CANDIDATE" config user.email "fixture@example.invalid"
git -C "$CANDIDATE" add .
git -C "$CANDIDATE" commit -qm "baseline fixture candidate"
REVISION="$(git -C "$CANDIDATE" rev-parse HEAD)"
git -C "$CANDIDATE" tag v1.0.0 "$REVISION"

python3 - "$TMP/provisional.json" "$REVISION" <<'PY'
import json, sys
report = {
    "schema_version": "1",
    "generated_at": "2026-12-11T12:00:00Z",
    "baseline": {
        "revision": sys.argv[2],
        "tag": None,
        "status": "provisional",
        "release_verification": "not_established",
    },
    "toolchain": {"otp": "29.1.2", "rebar3": "3.28.0"},
    "compile": {"outcome": "passed", "exit_status": 0},
    "eunit": {"outcome": "failed", "exit_status": 1},
    "common_test": {
        "outcome": "passed",
        "exit_status": 0,
        "directories": [
            {"directory": "test/empty", "suite_count": 0, "declared_case_count": 0},
            {"directory": "test/sample", "suite_count": 0, "declared_case_count": 0},
        ],
    },
    "coverage": {
        "outcome": "passed",
        "exit_status": 0,
        "exports": ["eunit.coverdata", "ct.coverdata"],
        "modules": [
            {
                "module": "opendsc_sample",
                "covered_lines": 1,
                "executable_lines": 1,
                "percent": 100.0,
            }
        ],
    },
    "interop": {
        "status": "unavailable",
        "reason": "No verified workflow result was available.",
        "run_url": None,
        "tested_commit": None,
    },
}
with open(sys.argv[1], "w", encoding="utf-8") as output:
    json.dump(report, output)
PY

if escript "$GENERATOR" --repo-root "$CANDIDATE" --revision "$REVISION" \
    --finalize "$TMP/provisional.json" --output "$TMP/final.json" \
    --diagnostic "$TMP/final-diagnostic.json"; then
    :
else
    printf 'valid local candidate finalization failed\n' >&2
    exit 1
fi
python3 - "$TMP/final.json" "$REVISION" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as report_file:
    report = json.load(report_file)
assert report["baseline"]["revision"] == sys.argv[2]
assert report["baseline"]["status"] == "final"
assert report["baseline"]["tag"] == "v1.0.0"
assert report["baseline"]["release_verification"] == "not_established"
assert report["common_test"]["directories"][0]["suite_count"] == 0
assert report["eunit"]["outcome"] == "failed"
assert report["eunit"]["exit_status"] == 1
PY

RELOCATED="$TMP/relocated"
mkdir -p "$RELOCATED/apps/nf/opendsc/src" "$RELOCATED/apps/nf/opendsc_diameter/src" \
    "$RELOCATED/test/empty" "$RELOCATED/test/sample"
cp "$CANDIDATE/src/opendsc_sample.erl" "$RELOCATED/apps/nf/opendsc/src/opendsc_sample.erl"
cp "$CANDIDATE/src/opendsc.app.src" "$RELOCATED/apps/nf/opendsc/src/opendsc.app.src"
cat >"$RELOCATED/apps/nf/opendsc_diameter/src/opendsc_diameter_sample.erl" <<'EOF'
-module(opendsc_diameter_sample).
-export([value/0]).
value() -> ok.
EOF
cp "$CANDIDATE/rebar.config" "$CANDIDATE/.tool-versions" "$RELOCATED/"
git -C "$RELOCATED" init -q
git -C "$RELOCATED" config user.name "Baseline Fixture"
git -C "$RELOCATED" config user.email "fixture@example.invalid"
git -C "$RELOCATED" add .
git -C "$RELOCATED" commit -qm "relocated baseline fixture candidate"
RELOCATED_REVISION="$(git -C "$RELOCATED" rev-parse HEAD)"
git -C "$RELOCATED" tag v1.0.0 "$RELOCATED_REVISION"
python3 - "$TMP/provisional.json" "$TMP/relocated-provisional.json" "$RELOCATED_REVISION" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as source:
    report = json.load(source)
report["baseline"]["revision"] = sys.argv[3]
report["coverage"]["modules"].append({
    "module": "opendsc_diameter_sample",
    "covered_lines": 1,
    "executable_lines": 1,
    "percent": 100.0,
})
with open(sys.argv[2], "w", encoding="utf-8") as output:
    json.dump(report, output)
PY
if ! escript "$GENERATOR" --repo-root "$RELOCATED" --revision "$RELOCATED_REVISION" \
    --finalize "$TMP/relocated-provisional.json" --output "$TMP/relocated-final.json" \
    --diagnostic "$TMP/relocated-diagnostic.json"; then
    printf 'relocated candidate finalization failed\n' >&2
    cat "$TMP/relocated-diagnostic.json" >&2
    exit 1
fi

set +e
bad_revision="$(printf '0%.0s' {1..40})"
output=$(escript "$GENERATOR" --repo-root "$CANDIDATE" --revision "$bad_revision" \
    --finalize "$TMP/provisional.json" --output "$TMP/wrong.json" \
    --diagnostic "$TMP/wrong-diagnostic.json" 2>&1)
actual_status=$?
set -e
if [[ "$actual_status" -eq 0 || ! -f "$TMP/wrong-diagnostic.json" || -e "$TMP/wrong.json" ]]; then
    printf 'revision mismatch did not fail safely\n%s\n' "$output" >&2
    exit 1
fi
if [[ "$output" == *"$REVISION"* ]]; then
    printf 'revision mismatch diagnostic leaked an unexpected value\n' >&2
    exit 1
fi
printf '%s\n' "Platform baseline finalization fixtures passed"
