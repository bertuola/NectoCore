#!/usr/bin/env bash
set -euo pipefail

repo_root="$(git rev-parse --show-toplevel)"
cd "$repo_root"

escript scripts/check_otp.escript

rebar_version="$(rebar3 --version)"
if [[ "$rebar_version" != "rebar 3.28.0 on Erlang/OTP 29 "* ]]; then
    printf 'Unexpected rebar3 toolchain: %s\n' "$rebar_version" >&2
    exit 1
fi

elixir_version="$(elixir --version)"
if ! grep -Fxq 'Elixir 1.20.5 (compiled with Erlang/OTP 29)' <<<"$elixir_version"; then
    printf 'Unexpected Elixir toolchain:\n%s\n' "$elixir_version" >&2
    exit 1
fi

bash scripts/prepare_validator.sh
