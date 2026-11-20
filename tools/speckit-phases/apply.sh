#!/usr/bin/env bash
# Apply the phase model (active phase: Build) to OpenDSC.
#
# Run from the repository root, in the devcontainer or WSL (bash, git, python3, uv):
#   bash tools/speckit-phases/apply.sh all          # every step, in order
#   bash tools/speckit-phases/apply.sh <step> ...   # selected steps
#
# Steps: preflight cli preset ci tests agents commit
# The constitution amendment is NOT scripted: run /speckit-constitution with
# tools/speckit-phases/constitution-amendment.md afterwards (see README.md).

set -euo pipefail

KIT=tools/speckit-phases
BRANCH=chore/phase-model-build
SPECKIT_VERSION=v1.4.0

say() { printf '\n==> %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

[[ -f rebar.config && -d .specify && -d $KIT ]] || die "run from the OpenDSC repository root"

step_preflight() {
    say "Preflight"
    command -v git >/dev/null || die "git missing"
    command -v python3 >/dev/null || die "python3 missing"
    if [[ -n "$(git status --porcelain -- . ":(exclude)$KIT")" ]]; then
        git status --short -- . ":(exclude)$KIT"
        die "working tree has changes outside $KIT; commit or stash them first (docs/project-plan.md looked like a line-ending-only diff: try 'git diff --ignore-all-space --stat docs/project-plan.md')"
    fi
    if [[ "$(git branch --show-current)" != "$BRANCH" ]]; then
        git switch -c "$BRANCH" 2>/dev/null || git switch "$BRANCH"
    fi
    echo "on branch $(git branch --show-current)"
}

step_cli() {
    say "Spec Kit CLI ($SPECKIT_VERSION)"
    if ! command -v specify >/dev/null; then
        command -v uv >/dev/null || die "uv missing (https://docs.astral.sh/uv/)"
        uv tool install specify-cli --from "git+https://github.com/github/spec-kit.git@$SPECKIT_VERSION"
    fi
    specify --version || true
}

step_preset() {
    say "Install the phase-build preset"
    if specify preset list 2>/dev/null | grep -q 'phase-build'; then
        echo "phase-build already installed"
    else
        specify preset add --dev "$KIT/presets/phase-build" --priority 5
    fi
    specify preset list
    say "Resolution check (the phase-build append must be in the result)"
    specify preset resolve plan-template
    specify preset resolve tasks-template
}

step_ci() {
    say "CI tiers: add fast.yml, turn ci.yml into the nightly report-only tier"
    cp "$KIT/ci/fast.yml" .github/workflows/fast.yml
    python3 - <<'PY'
from pathlib import Path

ci = Path(".github/workflows/ci.yml")
raw = ci.read_bytes().decode("utf-8")
crlf = "\r\n" in raw
text = raw.replace("\r\n", "\n")
old_head = """name: F2 checks

on:
  pull_request:
  push:
    branches:
      - main
"""
new_head = """name: F2 checks (nightly, report-only in the Build phase)

# Build phase: this full pipeline is report-only. The blocking tier is fast.yml.
# Move jobs back to pull_request/push when the constitution's active phase changes.
on:
  schedule:
    - cron: "17 2 * * *"
  workflow_dispatch:
"""
cond_old = "github.event_name == 'push' && github.ref == 'refs/heads/main'"
cond_new = "github.ref == 'refs/heads/main'"

if new_head in text:
    print("ci.yml already converted")
else:
    if old_head not in text:
        raise SystemExit("ci.yml header differs from the expected one; edit manually")
    text = text.replace(old_head, new_head, 1)
    # Pages publication used to depend on 'push'; keep publishing from the nightly run.
    text = text.replace(cond_old, cond_new)
    ci.write_bytes((text.replace("\n", "\r\n") if crlf else text).encode("utf-8"))
    print("ci.yml converted")

# The governance test that pins those conditions must follow the same change.
t = Path("test/governance/opendsc_pages_metadata_tests.erl")
if t.exists():
    s = t.read_bytes().decode("utf-8")
    if cond_old in s:
        t.write_bytes(s.replace(cond_old, cond_new).encode("utf-8"))
        print("opendsc_pages_metadata_tests.erl aligned")
PY
}

step_tests() {
    say "Move product tests out of test/governance"
    mkdir -p test/fuzz
    mv_if() { [[ -f "$1" ]] && git mv "$1" "$2" && echo "moved $1 -> $2" || true; }
    mv_if test/governance/opendsc_config_tests.erl     test/config/
    mv_if test/governance/opendsc_identifier_tests.erl test/diameter/
    mv_if test/governance/opendsc_sup_tests.erl        test/lifecycle/
    mv_if test/governance/opendsc_fuzz_SUITE.erl       test/fuzz/
    if ! grep -q '"test/fuzz"' rebar.config; then
        # add test/fuzz next to test/diameter in extra_src_dirs and in ct_opts dir
        # (\r\?) keeps CRLF working copies (Windows checkout) consistent
        sed -i 's/^\( *\)"test\/diameter",\(\r\?\)$/&\n\1"test\/fuzz",\2/' rebar.config
        echo "rebar.config: test/fuzz added"
    fi
    grep -n '"test/fuzz"' rebar.config
}

step_agents() {
    say "Tell the agents which phase is active"
    local marker='<!-- phase-model -->'
    local block
    block=$(cat <<'EOF'

<!-- phase-model -->
## Active phase: Build

- Definition of done = the fast CI tier (`.github/workflows/fast.yml`): fmt, compile with
  warnings as errors, xref, product EUnit/CT suites, management format/compile/test.
- The full F2 pipeline (`ci.yml`) is a nightly, report-only tier. Look at its failures,
  but they do not block merging in this phase.
- Do not add scripts, CI jobs or tests that enforce Harden/Operate gates, and never add
  tests whose subject is the content of CI workflow files, tool pins or documentation
  line numbers (constitution Part B and principle XX).
- Light lane: a feature that follows an existing pattern needs only spec.md + tasks.md.
EOF
)
    for f in CLAUDE.md .github/copilot-instructions.md; do
        if grep -qF "$marker" "$f"; then
            echo "$f already has the phase section"
        else
            # append with the file's own line endings (CRLF on a Windows checkout)
            BLOCK="$block" python3 - "$f" <<'PY'
import os, sys
path = sys.argv[1]
data = open(path, "rb").read()
eol = b"\r\n" if b"\r\n" in data else b"\n"
block = os.environ["BLOCK"].encode("utf-8").replace(b"\n", eol) + eol
if not data.endswith(eol):
    data += eol
open(path, "wb").write(data + block)
PY
            echo "$f updated"
        fi
    done
}

step_commit() {
    say "Commit (DCO sign-off)"
    git add -A .github/workflows/fast.yml .github/workflows/ci.yml .github/copilot-instructions.md \
        CLAUDE.md rebar.config test .specify "$KIT"
    git status --short
    git commit -s -m "chore(governance): introduce phase model, Build phase CI tiers

Add a fast blocking CI tier (fast.yml) and turn the F2 pipeline into a nightly
report-only tier. Install the phase-build Spec Kit preset, move product tests
out of test/governance and record the active phase in agent instructions.
The constitution amendment to 4.0.0 follows in a separate commit."
}

run() {
    case "$1" in
        preflight|cli|preset|ci|tests|agents|commit) "step_$1" ;;
        all) for s in preflight cli preset ci tests agents commit; do "step_$s"; done ;;
        *) die "unknown step '$1' (preflight cli preset ci tests agents commit all)" ;;
    esac
}

[[ $# -gt 0 ]] || set -- all
for s in "$@"; do run "$s"; done

say "Done. Next: /speckit-constitution with $KIT/constitution-amendment.md (see $KIT/README.md)"
