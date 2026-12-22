#!/usr/bin/env bash
set -euo pipefail

if [[ -f "$REBAR_ROOT_DIR/scripts/check_otp.escript" ]]; then
    exit 0
fi

cd "$(dirname "$0")/.."
escript scripts/check_otp.escript
escript apps/stacks/necto_diameter/scripts/gen_s6a_s13_r19.escript
escript apps/stacks/necto_diameter/scripts/gen_sh_dictionary.escript
escript apps/stacks/necto_diameter/scripts/gen_slg_r19.escript
escript apps/stacks/necto_diameter/scripts/gen_slh_r19.escript
escript apps/stacks/necto_diameter/scripts/gen_doic_rfc8581.escript
