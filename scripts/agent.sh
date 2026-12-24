#!/usr/bin/env bash
# Start Copilot CLI for NectoCore with the permissions of the full agent loop
# (docs/agent-loop.md): edit, build, test, commit, push the working branch,
# open the pull request, wait for CI, rerun known flaky jobs once.
#
# Merging stays with a person. The real guard against pushing to main is the
# GitHub ruleset on main (pull request required, no force push, no deletion);
# the deny-list below is a second line.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

branch="$(git rev-parse --abbrev-ref HEAD)"
if [[ "$branch" == "main" ]]; then
  echo "agent.sh: create a branch first (git switch -c <name>); the agent never works on main" >&2
  exit 1
fi

exec copilot \
  --allow-tool 'write' \
  --allow-tool 'shell(rebar3)' \
  --allow-tool 'shell(erl)' \
  --allow-tool 'shell(escript)' \
  --allow-tool 'shell(mix)' \
  --allow-tool 'shell(python3)' \
  --allow-tool 'shell(bash scripts/check.sh)' \
  --allow-tool 'shell(scripts/check.sh)' \
  --allow-tool 'shell(./scripts/check.sh)' \
  --allow-tool 'shell(scripts/ci_wait.sh)' \
  --allow-tool 'shell(git:*)' \
  --allow-tool 'shell(gh pr create)' \
  --allow-tool 'shell(gh pr view)' \
  --allow-tool 'shell(gh pr checks)' \
  --allow-tool 'shell(gh pr comment)' \
  --allow-tool 'shell(gh run list)' \
  --allow-tool 'shell(gh run view)' \
  --allow-tool 'shell(gh run watch)' \
  --allow-tool 'shell(gh run rerun)' \
  --allow-tool 'shell(specify)' \
  --deny-tool 'shell(git push --force)' \
  --deny-tool 'shell(git push -f)' \
  --deny-tool 'shell(git push origin main)' \
  --deny-tool 'shell(git push origin HEAD:main)' \
  --deny-tool 'shell(git reset --hard)' \
  --deny-tool 'shell(git clean)' \
  --deny-tool 'shell(git branch -D)' \
  --deny-tool 'shell(gh pr merge)' \
  --deny-tool 'shell(gh repo)' \
  --deny-tool 'shell(gh secret)' \
  --deny-tool 'shell(gh api)' \
  --deny-tool 'shell(rm)' \
  --deny-tool 'shell(sudo)' \
  "$@"
