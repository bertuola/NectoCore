#!/usr/bin/env bash
set -eu

cd "$(dirname "$0")/../.."
source .specify/scripts/bash/common.sh

export SPECIFY_FEATURE_DIRECTORY=specs/012-s6a-proxy-screening
export SPECIFY_FEATURE_NO_PERSIST=1
get_feature_paths --assign --no-persist
test "$FEATURE_SPEC" = "$FEATURE_DIR/spec.md"
test "$TASKS" = "$FEATURE_DIR/tasks.md"

export SPECIFY_FEATURE_DIRECTORY='specs/path with spaces;$#'
export SPECIFY_FEATURE_NO_PERSIST=1
get_feature_paths --assign --no-persist
test "$FEATURE_DIR" = "$PWD/$SPECIFY_FEATURE_DIRECTORY"
test "$FEATURE_SPEC" = "$FEATURE_DIR/spec.md"

json=$(bash .specify/scripts/bash/check-prerequisites.sh --json --paths-only)
printf '%s' "$json" | python3 -c '
import json, os, sys
data = json.load(sys.stdin)
expected = os.path.join(os.getcwd(), os.environ["SPECIFY_FEATURE_DIRECTORY"])
assert data["FEATURE_DIR"] == expected
assert data["TASKS"] == expected + "/tasks.md"
'

export SPECIFY_FEATURE_DIRECTORY=specs/012-s6a-proxy-screening
json=$(bash .specify/scripts/bash/setup-tasks.sh --json)
printf '%s' "$json" | python3 -c '
import json, os, sys
data = json.load(sys.stdin)
assert os.path.isabs(data["FEATURE_DIR"])
assert os.path.isabs(data["TASKS_TEMPLATE"])
assert "research.md" in data["AVAILABLE_DOCS"]
assert data["TASKS_TEMPLATE_CONTENT"]
'

work=$(mktemp -d)
feature="$work/feature directory;\$#"
trap 'rm -f -- "$feature/plan.md"; rmdir -- "$feature" "$work"' EXIT
mkdir -- "$feature"
touch "$feature/plan.md"
export SPECIFY_FEATURE_DIRECTORY="$feature"
json=$(bash .specify/scripts/bash/setup-plan.sh --json)
printf '%s' "$json" | python3 -c '
import json, os, sys
data = json.load(sys.stdin)
expected = os.environ["SPECIFY_FEATURE_DIRECTORY"]
assert data["FEATURE_DIR"] == expected
assert data["FEATURE_SPEC"] == expected + "/spec.md"
assert data["IMPL_PLAN"] == expected + "/plan.md"
'
echo "Spec Kit path resolution tests passed"
