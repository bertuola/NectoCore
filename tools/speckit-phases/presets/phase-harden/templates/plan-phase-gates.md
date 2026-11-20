
## Phase Gate Check (active phase: Harden)

> Added by the `phase-harden` preset. Evaluate the gates of the active phase in Part B of
> the constitution. Operate-phase gates are out of scope: do not plan their enforcement.

**Lane**: [Full | Light] — new interfaces, state owners, external contracts and trust
boundaries always take the Full lane in this phase.

| Harden gate | How this feature meets it | Status |
|-------------|---------------------------|--------|
| All Build gates | | |
| Dialyzer clean (blocking) | | |
| Coverage floor met (Part B value), failure paths explicitly tested | | |
| Fuzz/property tests for every new decoding or validation path | | |
| Public API documented; docs build without warnings | | |
| Log-event and alarm catalogues regenerated | | |
| Threat model updated if the attack surface changed | | |
| Dependency audit clean | | |

**Not planned in this phase**: SBOM generation, signed/verified releases, tests that
inspect CI workflow files or tool pins.
