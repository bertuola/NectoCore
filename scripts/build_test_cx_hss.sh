#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$1"
APP_DIR="$ROOT_DIR/test_apps/opendsc_test_cx_hss"
BUILD_BASE_DIR="${REBAR_BASE_DIR:-$ROOT_DIR/_build}"

if [[ "$BUILD_BASE_DIR" != /* ]]; then
    BUILD_BASE_DIR="$ROOT_DIR/$BUILD_BASE_DIR"
fi

if [[ ! -d "$APP_DIR" ]]; then
    echo "synthetic Cx HSS application directory is missing: $APP_DIR" >&2
    exit 1
fi

cd "$APP_DIR"
ERL_LIBS="$BUILD_BASE_DIR/default/lib:$BUILD_BASE_DIR/test/lib" \
    REBAR_BASE_DIR="$BUILD_BASE_DIR/test_cx_hss" rebar3 compile
