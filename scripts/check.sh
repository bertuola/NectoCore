#!/usr/bin/env bash
# NectoCore: one entry point for every local and CI check.
#   scripts/check.sh            quick checks, then EUnit and Common Test on the
#                               same folders as the fast CI tier
#   scripts/check.sh full       the same, plus Elixir tests and Dialyzer
#                               (Dialyzer reports, it does not block)
#   scripts/check.sh quick      OTP version, validator, format, compile, xref,
#                               layer check
# The folder lists below mirror OpenDSC's fast tier (.github/workflows/fast.yml).
# Each M2 move updates them together with the folders it moves. Override them
# for one run with EUNIT_DIRS=... or CT_DIRS=... in the environment.
set -euo pipefail

EUNIT_DIRS="${EUNIT_DIRS:-test/alarms/core,test/alarms/disk,test/alarms/history,test/config,test/diameter,test/lifecycle,test/logging,test/observability,test/peer,test/routing,test/support,test/transport}"
CT_DIRS="${CT_DIRS:-test/peer,test/diameter,test/config,test/lifecycle,test/observability,test/routing,test/transport}"

mode="${1:-default}"

cd "$(dirname "$0")/.."

step() { printf '\n== %s\n' "$*"; }

step "OTP version"
escript scripts/check_otp.escript

if [ -f scripts/prepare_validator.sh ]; then
  step "Locked validator"
  bash scripts/prepare_validator.sh
fi

step "Format"
rebar3 fmt --check

step "Compile (warnings as errors)"
rebar3 compile

step "Xref"
rebar3 xref

if [ -f scripts/check_layers.escript ]; then
  step "Layer check"
  escript scripts/check_layers.escript
fi

[ "$mode" = "quick" ] && { step "Quick checks passed"; exit 0; }

rm -rf _build/plat-log-synthetic
step "EUnit ($EUNIT_DIRS)"
rebar3 eunit --dir="$EUNIT_DIRS"

step "Common Test ($CT_DIRS)"
rebar3 ct --dir="$CT_DIRS"

if [ "$mode" = "full" ]; then
  for dir in management apps/core/*/; do
    if [ -f "$dir/mix.exs" ]; then
      step "Elixir: $dir"
      (cd "$dir" && mix deps.get >/dev/null && mix format --check-formatted && mix test)
    fi
  done
  step "Dialyzer (reported, not blocking)"
  rebar3 dialyzer || echo "Dialyzer reported warnings (not blocking)."
fi

step "All checks passed"
