#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"

python3 -B test/governance/interop_oracle_tests.py
python3 -B test/governance/interop_results_oracle_tests.py
python3 -B test/governance/interop_observation_tests.py
bash test/governance/interop_scenario_dispatch_tests.sh
printf 'Interop scenario-oracle checks passed; synthetic evidence is not acceptance\n'
