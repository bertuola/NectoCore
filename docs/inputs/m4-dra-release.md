# M4 — the DRA release from the NectoCore layout (proposal)

Status: proposal, 24 December 2026. Change class: **Move**. M4 ends the move
phase; after it, every increment is a behaviour increment.

## Findings

- `release.yml` runs only on `v*` tags, and no pull-request check builds the
  release. The release has not been built since M0, so nothing yet proves that
  it contains `necto_log`, `necto_core` and `necto_diameter` and starts.
- The "526-case baseline" in the start plan is NeXgenDiameter's parity report
  (`docs/parity/…`), a product of the old governance. NectoCore kept OpenDSC's
  own suite unchanged through M2 and M3, with equal counts at every step, so
  the parity report is not needed. M4 records the final counts instead.

## Names kept

Operator-visible names stay until C2: release name `opendsc`, install path
`/opt/opendsc`, `opendsc.service` and the audit units, journal namespace
`opendsc-audit`, state directory `/var/lib/opendsc`, escripts
`opendsc-management` and `opendsc-backup`, metric and event names.

## Parts

| PR | Content |
| --- | --- |
| 4a | **Release profile.** Move `config/sys.config`, `config/vm.args`, `config/systemd/`, `config/diameter.json` and the disk-sampler overlay sources into `releases/dra/`. `rebar.config` relx points there; release name and version unchanged. Update `first_install.py`, `prepare_release.sh`, `verify_release.escript`, `check_management_release.sh`, `release.yml`, docs that give paths. Add `workflow_dispatch` to `release.yml`. |
| 4b | **Proof.** `rebar3 release` locally; `verify_release.escript`; `check_management_release.sh`; list `lib/` of the release and confirm `necto_log`, `necto_core`, `necto_diameter`, `opendsc`, `opendsc_diameter`, `opendsc_management`; start `bin/opendsc foreground` with the example configuration and confirm readiness (systemd notify or `opendsc:status()`), then stop it. Run `release.yml` once by `workflow_dispatch` on the branch. Record EUnit, CT and management counts against M0 in `docs/ledger.md`. |
| 4c | **Interop.** Run `interop.yml` once by `workflow_dispatch` (self-hosted runner `opendsc-interop`). Record the result in the ledger. |
| 4d | **README** rewritten for NectoCore: what it is, layout, build, test, the DRA as the first function, links to `docs/design.md` and `docs/start-plan.md`. |

After merge, by hand on GitHub: mark OpenDSC, NeXgenCore and NeXgenDiameter
as superseded in their READMEs, then archive them (read-only).

## Proof rules

- No file content change in moved configuration files (`git mv` only, 100%).
- Release `lib/` lists the six applications above; the start reaches ready.
- Test counts unchanged: EUnit 1,671; CT 682 passed / 3 skipped; management 604.
