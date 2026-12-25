#!/usr/bin/env bash
# NectoCore: one entry point for every local and CI check.
#   scripts/check.sh            quick checks, then EUnit and Common Test on the
#                               same folders as the fast CI tier
#   scripts/check.sh full       the same, plus Elixir tests and Dialyzer
#                               (Dialyzer reports, it does not block)
#   scripts/check.sh quick      OTP version, validator, format, compile, xref,
#                               layer check
#   scripts/check.sh eunit      EUnit only, using the same folders as fast CI
#   scripts/check.sh ct-<group> Common Test for one fast CI group
# Override the folder lists
# for one run with EUNIT_DIRS=... or CT_DIRS=... in the environment.
set -euo pipefail

EUNIT_DIRS="${EUNIT_DIRS:-test/alarms/core,test/alarms/disk,test/alarms/history,test/config,test/diameter,test/lifecycle,test/logging,test/observability,test/peer,test/routing,test/support,test/transport,apps/core/necto_core/test/alarms/core,apps/core/necto_core/test/alarms/disk,apps/core/necto_core/test/alarms/history,apps/core/necto_core/test/logging,apps/core/necto_core/test/observability,apps/core/necto_log/test/logging,apps/stacks/necto_diameter/test/diameter,apps/stacks/necto_diameter/test/observability,apps/stacks/necto_diameter/test/routing}"
CT_DIRS="${CT_DIRS:-test/peer,test/diameter,test/config,test/lifecycle,test/observability,test/routing,test/transport,apps/core/necto_core/test/lifecycle}"

mode="${1:-default}"

cd "$(dirname "$0")/.."

step() { printf '\n== %s\n' "$*"; }

run_eunit() {
  local test
  for test in \
    diameter/opendsc_doic_local_tests \
    diameter/opendsc_s13_validation_prop_tests \
    diameter/opendsc_slg_validation_prop_tests \
    diameter/opendsc_slh_validation_prop_tests \
    diameter/opendsc_slh_validation_tests \
    observability/opendsc_capture_pcapng_tests \
    routing/opendsc_doic_routing_tests; do
    if [ ! -e "test/$test.erl" ]; then
      rm -f -- "${REBAR_BASE_DIR:-_build}/test/extras/test/$test.erl" \
        "${REBAR_BASE_DIR:-_build}/test/extras/test/$test.beam"
    fi
  done
  step "EUnit ($EUNIT_DIRS)"
  rebar3 eunit --dir="$EUNIT_DIRS"
}

run_ct() {
  local group="${1:-all}" dir assigned selected="" seen=","
  local -a dirs
  IFS=',' read -r -a dirs <<< "$CT_DIRS"
  for dir in "${dirs[@]}"; do
    case "$seen" in
      *,"$dir",*) echo "Duplicate Common Test folder: $dir" >&2; return 1 ;;
    esac
    seen+="$dir,"
    case "$dir" in
      test/peer) assigned=peer ;;
      test/diameter) assigned=diameter ;;
      test/config|test/lifecycle|test/observability|test/routing|test/transport|apps/core/necto_core/test/lifecycle)
        assigned=platform ;;
      *) echo "Ungrouped Common Test folder: $dir" >&2; return 1 ;;
    esac
    if [ "$group" = all ] || [ "$group" = "$assigned" ]; then
      selected="${selected:+$selected,}$dir"
    fi
  done
  [ -n "$selected" ] || { echo "Empty Common Test group: $group" >&2; return 1; }
  step "Common Test ($selected)"
  rebar3 ct --dir="$selected"
}

[ "$mode" = "eunit" ] && { run_eunit; exit 0; }
case "$mode" in
  ct-peer|ct-diameter|ct-platform) run_ct "${mode#ct-}"; exit 0 ;;
  ct-*) echo "Unknown Common Test group: $mode" >&2; exit 1 ;;
esac

step "OTP version"
escript scripts/check_otp.escript

step "Manifest validation"
escript scripts/check_manifest.escript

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

# Rebar retains old extra-source copies and beams after a test moves. Leaving
# them in a selected root directory runs the same test a second time.
while IFS=$'\t' read -r source destination _; do
  case "$destination" in
    core) app=necto_core ;;
    log) app=necto_log ;;
    *) continue ;;
  esac
  case "$source" in
    test/*.erl) ;;
    *) echo "Invalid test map path: $source" >&2; exit 1 ;;
  esac
  [[ "$source" != *".."* ]] || { echo "Invalid test map path: $source" >&2; exit 1; }
  if [[ ! -e "$source" && -f "apps/core/$app/test/${source#test/}" ]]; then
    rm -f -- "${REBAR_BASE_DIR:-_build}/test/extras/$source" \
      "${REBAR_BASE_DIR:-_build}/test/extras/${source%.erl}.beam"
  fi
done < docs/inputs/m2-8-test-map.tsv

rm -rf _build/plat-log-synthetic
run_eunit

run_ct

if [ "$mode" = "full" ]; then
  for dir in apps/nf/opendsc_management apps/core/*/; do
    if [ -f "$dir/mix.exs" ]; then
      step "Elixir: $dir"
      (cd "$dir" && mix deps.get >/dev/null && mix format --check-formatted && mix test)
    fi
  done
  step "Dialyzer (reported, not blocking)"
  rebar3 dialyzer || echo "Dialyzer reported warnings (not blocking)."
fi

step "All checks passed"
