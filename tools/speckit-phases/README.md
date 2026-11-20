# Spec Kit phase model — apply kit

Moves OpenDSC from a single production-grade governance profile to the phase model:
**invariant principles (Part A) + phase-scoped gates (Part B)**, with the active phase
set to **Build**.

| File | Purpose |
|---|---|
| `apply.sh` | Scripted steps: branch, Spec Kit CLI, preset, CI tiers, test moves, agent instructions, commit |
| `constitution-amendment.md` | Prompt for `/speckit-constitution` (3.0.0 → 4.0.0) |
| `presets/phase-{build,harden,operate}/` | Local Spec Kit presets that append the phase gate check to plans and phase rules to task lists |
| `ci/fast.yml` | Blocking CI tier for the Build phase |

Run everything in the devcontainer or WSL. If Git on Windows converted this folder to
CRLF, run `sed -i 's/\r$//' tools/speckit-phases/apply.sh` first.

## 1. Prepare the working tree

```bash
cd /workspaces/OpenDSC            # or your WSL path to D:\workspace\OpenDSC
git status
# docs/project-plan.md shows a ~3300-line diff; check if it is line endings only:
git diff --ignore-all-space --stat docs/project-plan.md
# then commit it or discard it:  git restore docs/project-plan.md
```

## 2. Apply the scripted steps

```bash
bash tools/speckit-phases/apply.sh all
```

Or step by step (each step can be re-run safely):

```bash
bash tools/speckit-phases/apply.sh preflight   # clean tree check, branch chore/phase-model-build
bash tools/speckit-phases/apply.sh cli         # uv tool install specify-cli @ v1.4.0 if missing
bash tools/speckit-phases/apply.sh preset      # specify preset add --dev .../phase-build --priority 5
bash tools/speckit-phases/apply.sh ci          # add fast.yml; ci.yml -> nightly + workflow_dispatch
bash tools/speckit-phases/apply.sh tests       # move config/identifier/sup/fuzz tests out of governance
bash tools/speckit-phases/apply.sh agents      # "Active phase: Build" in CLAUDE.md + copilot-instructions
bash tools/speckit-phases/apply.sh commit      # git commit -s
```

What the `preset` step runs, if you prefer to type it yourself:

```bash
specify preset add --dev tools/speckit-phases/presets/phase-build --priority 5
specify preset list
specify preset resolve plan-template     # must end with "Phase Gate Check (active phase: Build)"
specify preset resolve tasks-template    # must end with "Phase Rules (active phase: Build)"
```

## 3. Amend the constitution

In Claude Code (or Copilot Chat), on the same branch:

```text
/speckit-constitution <paste the content of tools/speckit-phases/constitution-amendment.md below its line>
```

Review the result: version 4.0.0, Part A and Part B, `Active phase: Build`, principle XX,
and a Sync Impact Report. Then commit:

```bash
git add -A .specify CLAUDE.md .github/copilot-instructions.md docs/development/testing.md
git commit -s -m "docs(constitution): amend to 4.0.0 with phase-scoped quality gates"
```

## 4. Verify locally (the new definition of done)

```bash
rebar3 fmt --check && rebar3 compile && rebar3 xref
rebar3 eunit --dir=test/alarms/core,test/alarms/disk,test/alarms/history,test/config,test/diameter,test/lifecycle,test/logging,test/observability,test/peer,test/routing,test/support,test/transport
rebar3 ct --dir=test/config,test/diameter,test/lifecycle,test/peer,test/observability,test/routing,test/transport
rebar3 ct --dir=test/fuzz          # moved suite: check it still passes from its new place
(cd management && mix format --check-formatted && mix compile --warnings-as-errors && mix test)
```

## 5. Push, adjust required checks, merge

```bash
git push -u origin chore/phase-model-build
gh pr create --fill --base main

# If main requires status checks, replace the F2 ones (they no longer run on PRs):
gh api repos/bertuola/OpenDSC/branches/main/protection/required_status_checks   # inspect
gh api -X PATCH repos/bertuola/OpenDSC/branches/main/protection/required_status_checks \
  -F strict=true -f 'contexts[]=Fast / core' -f 'contexts[]=Fast / management'

# After merging, start one nightly run by hand to see the report-only baseline:
gh workflow run "F2 checks (nightly, report-only in the Build phase)" --ref main
```

## Later: moving to the Harden phase

```bash
git switch -c chore/phase-harden
specify preset remove phase-build
specify preset add --dev tools/speckit-phases/presets/phase-harden --priority 5
# /speckit-constitution "Set Active phase to Harden. Entry criteria met: <list>.
#                        Update Part B consumers; MINOR version bump."
# Move the Harden 'blocking' gates (Dialyzer, fuzz, coverage >= 70%, docs, catalogues,
# dependency audits) from ci.yml into fast.yml (or put ci.yml back on pull_request).
# Update the 'Active phase' section in CLAUDE.md and .github/copilot-instructions.md.
```

## Reusing in a new project

Keep `presets/` and `constitution-amendment.md` in your own repository (for example
`speckit-phases`), then in a new project:

```bash
specify init my-project --integration claude     # or copilot
cd my-project
specify preset add --dev ../speckit-phases/presets/phase-build --priority 5
# /speckit-constitution: write Part A for the product, paste Part B and principle XX
```

## Rollback

```bash
specify preset remove phase-build
git revert <commit>      # restores ci.yml triggers, test locations and agent instructions
```
