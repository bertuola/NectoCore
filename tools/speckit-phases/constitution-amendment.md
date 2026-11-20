# Prompt for `/speckit-constitution` — amendment to 4.0.0 (phase model)

Paste everything below the line into `/speckit-constitution` (Claude Code or Copilot).

---

Amend `.specify/memory/constitution.md` from 3.0.0 to **4.0.0** (MAJOR: principles XI, XII,
XIII and XIX are redefined). Rationale: OpenDSC is a learning project in early
development; production-grade proof machinery applied to every change was slowing
development without improving protocol correctness. Quality gates are now scoped to an
explicit project phase, while the principles that define the product stay invariant.

Restructure the document into two parts:

**Part A — Invariant principles (apply in every phase).** Keep I to X, XIV, XV, XVI,
XVII and XVIII with their current meaning. Change only what is needed below:
- XIV Runtime: keep the exact OTP/Elixir pins; the "latest OTP 29" compatibility run is
  report-only until the Operate phase.

**Part B — Phase-scoped quality gates.** Add a line `Active phase: Build` at the top of
Part B, then this table as the single source of truth for gates:

| Gate | Build | Harden | Operate |
|---|---|---|---|
| fmt, compile warnings-as-errors, xref | blocking | blocking | blocking |
| EUnit + CT with synthetic peers, failure paths | blocking | blocking | blocking |
| Management: format, compile, mix test | blocking | blocking | blocking |
| Dialyzer (Erlang + Elixir) | nightly report | blocking | blocking |
| Fuzz / PropEr suites | nightly report | blocking | blocking |
| Coverage (rebar3 cover + mix test --cover) | nightly report | blocking ≥ 70% | blocking ≥ 80% |
| ExDoc / mix docs, warnings fatal; doctests | nightly report | blocking | blocking |
| Log-event / alarm catalogue staleness | nightly report | blocking | blocking |
| README/roadmap consistency check | nightly report | nightly report | blocking |
| Dependency audits (OSV, Hex) | nightly report | blocking | blocking |
| Dependency inventories, CycloneDX SBOM | at release tag | at release tag | blocking |
| Release verification workflow | at release tag | at release tag | at release tag |
| Pull requests required; protected main | optional | required | required + review |
| Threat-model update when attack surface changes | at phase exit | per feature | per feature |

Rewrite these principles as follows:

- **XI Test-First (redefined).** Keep the test types (EUnit, CT with real loopback
  peers, PropEr, fuzzing for decoding/validation paths) and "tests assert log events and
  alarms". Remove the unconditional 80% gate: coverage thresholds come from Part B.
  "A feature is done when the gates marked blocking for the active phase pass."
- **XII Documentation with the Code (redefined).** In every phase: `-moduledoc`/`-doc`
  for public modules, configuration reference for new settings, README feature status,
  CHANGELOG entry, ADR for each new architectural element. Generated catalogues, strict
  ExDoc, doctest inventories, OpenAPI validation and threat-model updates follow Part B.
- **XIII Small Increments (extended).** Add the Light lane: a feature that follows an
  established pattern and adds no new state owner, supervision child, external contract
  or trust boundary needs only a one-page `spec.md` and `tasks.md` (no research,
  data-model, contracts or quickstart). Everything else takes the Full lane.
- **XIX Governance (redefined).** Keep license, contribution guidelines, code of conduct,
  security policy, lock files and Dependabot. CI is organised in tiers: a fast blocking
  tier on every push and pull request (target under 10 minutes), a nightly report-only
  tier, and a release tier on tags. Which gate runs in which tier comes from Part B.
- **New XX Phase Discipline.** (1) Gates only tighten when moving forward; loosening a
  gate needs an amendment with rationale. (2) Changing `Active phase` is an amendment
  and must state the entry criteria met. Harden entry: an MVP scope frozen, a first
  external user or deployment target identified, threat model reviewed. Operate entry:
  a production deployment planned, upgrade/rollback tested, an on-call/runbook owner.
  (3) **No enforcement ahead of phase**: do not add scripts, CI jobs or tests that
  enforce gates of a later phase, and do not add tests whose subject is the content of CI
  workflow files, tool pins or documentation line numbers.

In the Governance section, keep the semantic versioning rule and add: "Compliance is
checked against Part A and against the gates of the active phase only."

Then propagate the amendment (Sync Impact Report at the top of the file):
- `.specify/templates/plan-template.md`: the Constitution Check evaluates Part A plus
  the active phase gates (the phase preset appends the gate table; do not duplicate it).
- `CLAUDE.md` and `.github/copilot-instructions.md`: replace the "full ordered
  acceptance sequence" as the definition of done with the fast tier commands; keep the
  full sequence documented as the nightly tier.
- `docs/development/testing.md`: describe the three tiers.
- Do not edit README status/coverage lines by hand (they are checked by
  `scripts/check_readme.escript`).
- Set Last Amended to today's date.
