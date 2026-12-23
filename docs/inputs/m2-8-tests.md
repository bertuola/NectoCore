# M2 step 8 — core and stack tests into their applications (approved scope)

Status: approved 23 December 2026. Change class: **Move**.

## Scope

- Tests of `necto_core` → `apps/core/necto_core/test/<same subfolder>`.
- Tests of `necto_diameter` → `apps/stacks/necto_diameter/test/<same subfolder>`.
- Everything else stays in root `test/` until C2 (the DRA is renamed then,
  so its tests move once): DRA tests, tests that start the DRA, governance,
  fuzz, property tests that touch DRA modules, `test/fixtures`, and support
  modules used by more than one destination.
- `necto_log` tests, if any are in root `test/`, go to `apps/core/necto_log/test`.

## Rule

A test file goes to the **lowest** application that owns every non-OTP,
non-Hex module it references, counting the support modules it uses
(transitively). References are calls, `?MODULE`-free atoms naming modules,
`-include`/`-include_lib` of project headers, CT hooks and `data_dir` use.

- Only `necto_core`/`necto_log` modules → core.
- Only `necto_diameter` (+ core) modules → stack.
- Any `opendsc*` module, a synthetic peer, or starting the DRA → stays in `test/`.
- A support module moves with its tests only if all its users move to the
  same application; otherwise it stays in `test/support`.

## PRs

| PR | Content |
| --- | --- |
| 8a | `scripts/classify_tests.escript`: applies the rule using the compiled test beams in `_build/test` (xref on the test code) plus a text scan for includes, hooks and fixture paths. Writes `docs/inputs/m2-8-test-map.tsv` (file, destination, reason). No file moves. |
| 8b | Move the core tests per the map; update `scripts/check.sh` (`EUNIT_DIRS`, CT dirs) and `.github/workflows/fast.yml` so every moved test still runs exactly once. |
| 8c | Same for the stack tests. |

## Proof

- Test counts before and after are equal: EUnit (1,671) and CT
  (all suites, cases passed/skipped) from `scripts/check.sh full`, and the
  CI job totals. Record both counts in the PR description.
- `check_move.py main` passes. It must recognise a test that changed only its
  path; if it reports moved files as added/deleted, fix the tool first (8a).
- Fixture paths: a moved suite that reads `test/fixtures/...` must still find
  it. Rebar runs from the project root, so relative paths usually keep
  working; verify, don't assume.
- Layer check unchanged (no exceptions).
