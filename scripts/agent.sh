#!/usr/bin/env bash
# Start GitHub Copilot CLI in this repository with NectoCore's allow-list.
# Everything up to a commit runs without prompts; pushing, deleting and sudo
# are refused whatever the agent tries. Extra arguments go to `copilot`
# (for example: scripts/agent.sh -p "..." for a non-interactive run).
set -euo pipefail
cd "$(dirname "$0")/.."

exec copilot \
  --allow-tool='write' \
  --allow-tool='shell(rebar3)' \
  --allow-tool='shell(erl)' \
  --allow-tool='shell(escript)' \
  --allow-tool='shell(mix)' \
  --allow-tool='shell(python3)' \
  --allow-tool='shell(./scripts/check.sh)' \
  --allow-tool='shell(scripts/check.sh)' \
  --allow-tool='shell(git:*)' \
  --allow-tool='shell(specify)' \
  --deny-tool='shell(git push)' \
  --deny-tool='shell(git reset)' \
  --deny-tool='shell(git clean)' \
  --deny-tool='shell(rm)' \
  --deny-tool='shell(sudo)' \
  "$@"
