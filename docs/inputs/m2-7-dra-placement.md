# M2 step 7 — the DRA into `apps/nf` (proposal, approved scope)

Status: approved 22 December 2026. Change class: **Move**.

## Decision

The DRA's operator-visible names stay as they are until **C2**:

- the OTP applications `opendsc` and `opendsc_diameter`;
- the `{opendsc, [...]}` section of `sys.config` and the
  `application:get_env(opendsc, …)` reads;
- the public Erlang API in `docs/backends.md`: the `opendsc` facade
  (`request`, `peers/0`, `status/0`, `stop/0`, …) and the `opendsc_backend`
  behaviour;
- release, unit, path and journal names (unchanged until M4 and beyond).

C2 (deployment document and configuration) renames the application to
`necto_dra` and its modules to `necto_dra_*`, with a migration for
`sys.config`, because C2 replaces the DRA's per-node configuration anyway.

M2.7 therefore moves folders only and repairs one interface that 6c
renamed.

## 7a — `opendsc_backend` compatibility

6c renamed the public behaviour `opendsc_backend` to
`necto_diameter_backend`. Backends outside this repository declare
`-behaviour(opendsc_backend)` and may call its exported functions.

- Add `apps/opendsc/src/diameter/opendsc_backend.erl`: same `-callback`
  declarations as `necto_diameter_backend` (copied), every exported
  function delegating to `necto_diameter_backend`. No logic.
- `docs/backends.md`: if 6c rewrote `opendsc_backend` to
  `necto_diameter_backend`, restore `opendsc_backend` as the documented
  name and add one sentence that `necto_diameter_backend` is the stack's
  internal name.
- Test fixtures and test backends keep whatever 6c gave them (tests
  unchanged in this PR).

## 7b — folders

- `git mv apps/opendsc apps/nf/opendsc` and
  `git mv apps/opendsc_diameter apps/nf/opendsc_diameter`. No module or
  application renamed.
- Update every path: `rebar.config` (`project_app_dirs` already `apps/*/*`
  or `apps/*`; check), `rebar.config.script`, erlfmt globs, Dialyzer and
  coverage settings, `management/mix.exs`, `cli/`, `scripts/*`
  (installer, release and build scripts), `.github/workflows/*`, test
  fixtures with `project_app_dirs` or hard-coded `apps/opendsc` paths,
  `docs/ledger.md`.
- Layer check: applications under `apps/nf` are network functions. Add a
  small table of NF groups so that `opendsc` and `opendsc_diameter` count
  as one function (`dra`); calls between them are allowed, calls to any
  other NF are not. Remove the `legacy` class if nothing is left in it.
  Delete the three old exceptions; they are now calls inside the DRA.

## Proof

- `scripts/check.sh full` green; `check_move.py main` lists no test file
  except path-only fixture changes, each recorded in the ledger.
- Layer check output lists **no exceptions** and `N applications`
  unchanged (5).
- One planted call from `necto_diameter` to an `opendsc` module makes the
  check fail (then reverted), as in M2.5.
