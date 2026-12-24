#!/usr/bin/env bash
# Wait for the pull request of the current branch to finish CI and report.
#
#   scripts/ci_wait.sh            # current branch
#   scripts/ci_wait.sh <branch>
#
# Exit 0: all checks green (possibly after one rerun of known flaky failures).
# Exit 1: a failure that is not on the known-flaky list, or still red after
#         one rerun. The failing tests and job names are printed.
# Exit 2: usage or setup problem (no PR, gh not logged in).
#
# Known flaky cases live in test/flaky-tests.txt, one substring per line
# (for example "opendsc_sctp_SUITE ==> sctp.capabilities_deadlines" or a
# whole suite name). Lines starting with # are comments.
set -euo pipefail

branch="${1:-$(git rev-parse --abbrev-ref HEAD)}"
repo="$(gh repo view --json nameWithOwner -q .nameWithOwner)"
flaky_file="test/flaky-tests.txt"

pr="$(gh pr list --head "$branch" --state open --json number -q '.[0].number')"
if [[ -z "$pr" ]]; then
  echo "ci_wait: no open pull request for branch $branch" >&2
  exit 2
fi

latest_run() {
  gh run list --branch "$branch" --limit 1 --json databaseId -q '.[0].databaseId'
}

# Print the failing test lines of one job (Common Test, EUnit, ExUnit).
failed_tests() {
  gh api "repos/$repo/actions/jobs/$1/logs" 2>/dev/null \
    | grep -v '{"connection' \
    | grep -E '==> .*FAILED|^\S+\s+[0-9]+\) (test|property) |tests, [1-9][0-9]* failures|README check failed|not formatted' \
    | sed -E 's/^[0-9T:.Z-]+ //' | sort -u || true
}

is_known_flaky() {
  [[ -f "$flaky_file" ]] || return 1
  while IFS= read -r pattern; do
    [[ -z "$pattern" || "$pattern" == \#* ]] && continue
    [[ "$1" == *"$pattern"* ]] && return 0
  done <"$flaky_file"
  return 1
}

wait_and_classify() {
  local run="$1"
  gh run watch "$run" --exit-status >/dev/null 2>&1 && return 0
  local unknown=0 any=0
  while IFS=$'\t' read -r job name; do
    [[ -z "$job" ]] && continue
    echo "FAILED JOB: $name ($job)"
    local lines; lines="$(failed_tests "$job")"
    if [[ -z "$lines" ]]; then
      echo "  no test failure found in the log (infrastructure or setup step?)"
      any=1
      continue
    fi
    while IFS= read -r line; do
      any=1
      if is_known_flaky "$line"; then
        echo "  known flaky: $line"
      else
        echo "  NEW FAILURE: $line"
        unknown=1
      fi
    done <<<"$lines"
  done < <(gh run view "$run" --json jobs \
             -q '.jobs[] | select(.conclusion=="failure") | "\(.databaseId)\t\(.name)"')
  [[ "$unknown" -eq 1 ]] && return 1
  [[ "$any" -eq 1 ]] && return 3   # only flaky or infrastructure failures
  return 1
}

run="$(latest_run)"
echo "ci_wait: PR #$pr, branch $branch, run $run"
set +e
wait_and_classify "$run"; status=$?
set -e

if [[ "$status" -eq 0 ]]; then
  echo "ci_wait: all checks green"
  exit 0
fi
if [[ "$status" -eq 3 ]]; then
  echo "ci_wait: only known flaky or infrastructure failures; rerunning failed jobs once"
  gh run rerun "$run" --failed
  sleep 15
  set +e
  wait_and_classify "$run"; status=$?
  set -e
  if [[ "$status" -eq 0 ]]; then
    echo "ci_wait: green after one rerun"
    exit 0
  fi
fi
echo "ci_wait: CI is red; see the lines above"
exit 1
