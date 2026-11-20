
## Phase Gate Check (active phase: Build)

> Added by the `phase-build` preset. Evaluate ONLY the gates of the active phase in
> Part B of the constitution. Gates of later phases (Harden, Operate) are out of scope:
> do not plan tasks, scripts, tests or CI jobs that enforce them.

**Lane**: [Full | Light]
Light lane = the feature follows an established pattern (for example a new Diameter
interface modelled on an existing one) and adds no new state owner, supervision child,
external contract or trust boundary. Light lane produces only `spec.md` (one page) and
`tasks.md`; skip `research.md`, `data-model.md`, `contracts/` and `quickstart.md`.

| Build gate | How this feature meets it | Status |
|------------|---------------------------|--------|
| fmt, compile with warnings as errors, xref clean | | |
| Protocol behaviour tested with EUnit/CT and synthetic peers, failure paths included | | |
| Every protocol behaviour cites RFC 6733 / 3GPP TS / IR.88 (Part A) | | |
| Part A invariants respected (OTP diameter reuse, state ownership, admission, privacy masking) | | |
| ADR written only if a new architectural element is introduced | | |
| README feature-status row and CHANGELOG entry updated | | |

**Not planned in this phase**: coverage thresholds, generated-catalogue staleness checks,
strict ExDoc/doctest inventories, dependency inventories, SBOMs, release verification,
and any test that inspects CI workflow files, tool pins or documentation line numbers.
