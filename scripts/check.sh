#!/usr/bin/env bash
# NectoCore: one entry point for every local and CI check.
#   scripts/check.sh            format, compile, xref, EUnit and Common Test
#   scripts/check.sh full       the same, plus management tests and Dialyzer
#   scripts/check.sh quick      format, compile and xref only
# Extra arguments after the mode are passed to `rebar3 ct` (for example
# --dir=apps/stacks/necto_diameter/test).
set -euo pipefail

mode="${1:-default}"
shift || true

cd "$(dirname "$0")/.."

step() { printf '\n== %s\n' "$*"; }

step "OTP version"
escript scripts/check_otp.escript

if [ -x scripts/prepare_validator.sh ] || [ -f scripts/prepare_validator.sh ]; then
  step "Locked validator"
  bash scripts/prepare_validator.sh
fi

step "Format"
rebar3 fmt --check

step "Compile (warnings as errors)"
rebar3 compile

step "Xref, including the layer check"
rebar3 xref
if [ -f scripts/check_layers.escript ]; then
  escript scripts/check_layers.escript
fi

[ "$mode" = "quick" ] && { step "Quick checks passed"; exit 0; }

step "EUnit"
rebar3 eunit

step "Common Test"
rebar3 ct "$@"

if [ "$mode" = "full" ]; then
  if [ -d management ] || ls apps/core/*/mix.exs >/dev/null 2>&1; then
    step "Elixir applications"
    for dir in management apps/core/*/; do
      if [ -f "$dir/mix.exs" ]; then
        (cd "$dir" && mix deps.get >/dev/null && mix format --check-formatted && mix test)
      fi
    done
  fi
  step "Dialyzer (reported, not blocking)"
  rebar3 dialyzer || echo "Dialyzer reported warnings (not blocking)."
fi

step "All checks passed"
