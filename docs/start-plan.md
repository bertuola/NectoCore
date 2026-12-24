# NectoCore implementation start plan

Dec 20, 2026 · @Stefano Bertuola

## Summary

Implementation starts with M0: create the `nectocore` repository as a clone of OpenDSC at `19c65ec`, add the starter kit, and get the existing suite green there. Then four move increments (M1 to M4) finish the platform/Diameter split without changing behaviour, and the DRA release replaces OpenDSC’s. The first behaviour work (C1, C2, R1) follows.

Assumptions taken for open decisions 2 and 3 of the design document, so M0 is not blocked:

- **History kept:** the repository is a clone of OpenDSC, so its 172 commits and authorship stay.
- **SHA-1 object format:** inherited from OpenDSC, and what most tooling expects.

The starter kit (constitution, agent instructions, check, rename and move-check scripts, layer check, Spec Kit workflow, line-ending rules, ledger template) is attached to the chat as `nectocore-starter-kit.zip`. The two move scripts and the layer check were tested on small sample projects; review them once before first use.

Reference: the [NectoCore design document](https://claude.ai/artifact/UDig4VgSvxUQK6VqhMQP9H) holds the architecture and the reasons.

## Before starting

A short checklist; none of it involves code.

### The name

- [ ] Check that the GitHub repository name `nectocore` is free under your account (or create a `nectocore` organisation).
- [ ] Check the domain you’d want for documentation.
- [ ] Run a trademark search for “NectoCore” in the software and telecoms classes (EUIPO, WIPO). A quick web search found only a website at necto.ca, no software or telecom project.
- [ ] Check HPE’s rules for personal open-source projects in its field.

### The development environment

- [ ] Work inside WSL2 (Ubuntu 26.04) or OpenDSC’s dev container, with the repository on the Linux filesystem, not under `/mnt/d`. The Windows checkout is why about 650 OpenDSC files and 320 NeXgenCore files show as modified (line endings only), and it slows builds.
- [ ] Toolchain as pinned in OpenDSC’s `.tool-versions`: Erlang/OTP 29.1.2, rebar3 3.28.0, Elixir 1.20.5 on OTP 29.
- [ ] SCTP kernel support and `tshark` (some Common Test suites decode captures).
- [ ] GitHub Copilot CLI and the Spec Kit CLI (`specify`).
- [ ] Swap off on the development host, and the encrypted-swap unit disabled.

### The old repositories

- [ ] **OpenDSC:** keep the `.gitignore` change if wanted; restore `docs/ref_specs/IR.88-v27.0.pdf` (deleted only in the working tree); leave the untracked `specs/031-platform-backup-restore/design.md` as it is, since M0 copies it into NectoCore. Everything else showing as modified is line endings: discard it.
- [ ] **NeXgenCore and NeXgenDiameter:** stop committing to them. Their code is read from them later (C1, C2, C5 and the M2 inventories), not continued there.
- [ ] **Encrypted archive in NeXgenDiameter:** decide whether to keep it (open decision 18). If yes, back up the GPG key `BC06434F…` first.

## M0: creating the NectoCore repository

M0 is a move: nothing an operator or peer sees changes. It is done by hand, without an agent, in about an hour plus the test run. Done when `scripts/check.sh` passes in the new repository and `git status` is clean on the Linux checkout.

1. **Create an empty `nectocore` repository on GitHub** (no README, no licence; both come from OpenDSC).
2. **Clone OpenDSC with its history, inside WSL2:**

   ```sh
   git clone https://github.com/bertuola/OpenDSC.git nectocore
   cd nectocore
   git log -1 --format=%h          # must print 19c65ec
   git remote rename origin opendsc
   git remote add origin https://github.com/bertuola/nectocore.git
   git switch -c m0-bootstrap
   ```
3. **Unpack the starter kit at the repository root.** It replaces `.gitattributes`, `.github/copilot-instructions.md` and `.specify/memory/constitution.md`, and adds the scripts, the workflow and `docs/ledger.md`.
4. **Normalise line endings** with the new `.gitattributes`, in a commit of its own so it stays out of later diffs:

   ```sh
   git add .gitattributes && git add --renormalize .
   git commit -m "move: normalise line endings"
   ```
5. **Tidy the tree:** remove the committed `rebar3.crashdump`; copy the untracked backup design from the OpenDSC folder to `docs/inputs/backup-restore-design.md`. Leave `specs/` where it is: OpenDSC’s governance tests read it, and new Spec Kit specs simply continue its numbering.
6. **Generate the ledger** with the one-liner in `docs/ledger.md`, then fill Destination and Increment by directory (M2 needs it).
7. **Register the workflow:** `specify workflow add .specify/workflows/necto-behaviour/workflow.yml`, then `specify workflow info necto-behaviour` to confirm the field names.
8. **Point CI at the script:** change the `core` job in `.github/workflows/fast.yml` to run `scripts/check.sh quick` after the toolchain setup, keeping its Common Test matrix as it is.
9. **Run `scripts/check.sh`**, which runs the same checks as the fast CI tier (EUnit and Common Test on the same folders), and fix only environment problems, never test logic. `scripts/check.sh full` adds the Elixir tests and Dialyzer.
10. **Commit and push:** `move: bootstrap NectoCore from OpenDSC 19c65ec`, open the pull request, merge it into `main`.

The README still says OpenDSC after M0; it’s rewritten at M4, when the DRA release takes over.

## The starter kit

Ten files, all meant to be reviewed and edited; none of them is generated evidence.

| File | Purpose |
| --- | --- |
| `.specify/memory/constitution.md` | NectoCore constitution 1.0.0: 14 principles for the whole repository, stack and function rules, the two change classes, quality checks. Merges the NeXgenCore and NeXgenDiameter drafts and adds hot standby by design, interfaces only between functions, and the reference code rule |
| `.github/copilot-instructions.md` | What every agent session reads: layout and layer rules, change classes, commands, scope of a session, reference-only repositories |
| `scripts/check.sh` | One entry point: `quick` (format, compile, xref, layer check), default (plus EUnit and Common Test), `full` (plus Elixir tests and Dialyzer, which reports without blocking). Built from the steps in OpenDSC’s `fast.yml` |
| `scripts/agent.sh` | Starts Copilot CLI with the allow-list (edits, rebar3, erl, escript, mix, python3, the scripts, git, specify) and the deny-list (`git push`, `git reset`, `git clean`, `rm`, `sudo`) |
| `scripts/rename_modules.py` | Renames Erlang modules by prefix under given folders: `git mv` of the files, whole-word replacement of references across the repository, a dry-run mode, and `docs/rename-map.tsv` updated. Leaves names inside strings alone and lists them for review, so event names, metric names and other contracts never change in a move |
| `scripts/check_move.py` | Proves a move: every test file changed since a base commit must equal its old content with the rename map applied. Added or deleted test files fail the check |
| `scripts/check_layers.escript` | The layer check: `core` calls only core, `stacks` call stacks and core, `nf` calls stacks and core but never another `nf`. Applications outside `apps/{core,stacks,nf}` are ignored until M2 creates the layout |
| `.specify/workflows/necto-behaviour/workflow.yml` | The behaviour workflow: specify, gate, plan, tasks, analyze, gate, implement, gate. Uses only the command and gate step fields documented by Spec Kit |
| `.gitattributes`, `docs/ledger.md` | LF line endings for the whole repository (keeping OpenDSC’s validator exceptions); the migration ledger template |

Tested here: the rename and move-check scripts on a sample repository (a pure move passes; one added comment line in a test fails with a diff), and the layer check on sample applications (an `nf` calling another `nf`, and `core` calling an `nf`, are both reported). `check.sh` and the workflow file run for the first time in M0.

## M1 to M4: the move increments

All four are moves: tests unchanged, behaviour unchanged, proven by `scripts/check_move.py` and `scripts/check.sh full`. Each pull request updates the ledger lines it closes.

### M1: break the last platform-to-Diameter calls

Five static calls remain from platform code into Diameter code. Each becomes a registration behaviour that the Diameter side implements, with the same result:

| Call today | Registration that replaces it |
| --- | --- |
| `opendsc_config_schema` calls `opendsc_roles` | Applications contribute their configuration schema sections through a callback |
| `opendsc_config_schema` calls `opendsc_sctp_params` | Same schema-contribution callback |
| `opendsc_config_store` calls `opendsc_doic_sequence_store` | Applications register the state they keep next to the configuration store |
| `opendsc_backup` calls `opendsc_pseudonym` | Applications register their backup items |
| `opendsc_backup` calls `opendsc_pseudonym_keys` | Same backup-item registration |

Also search for dynamic calls with fixed module names (`apply/3`, module names in configuration): the earlier xref report counted 94 unresolved calls, and the static check misses them.

Done when no platform module calls a Diameter module, and the suite is green.

### M2: split into the NectoCore layout

M2 was completed on 23 December 2026, in eight steps and about twenty pull requests. Every step was a move: EUnit (1,671 tests) and Common Test (682 passed, 3 skipped) counts stayed equal throughout, and the layer check ends with no exceptions.

| Step | Content | Where it went |
| --- | --- | --- |
| 1 | Layout: `project_app_dirs` for `apps/*/*`, the `necto_core` application, `plat_log` → `necto_log` | `apps/core` |
| 2 | Generic state store | `necto_core` |
| 3 | Alarms, logging, audit, observability; `opendsc_log` → `necto_core_log` | `necto_core` |
| 4 | `necto_config_provider` seam; config guard, credentials, systemd, lifecycle | `necto_core` |
| 5 | Catalogue coordinator; `catalogue_compat` seam; strict layer check for core | `necto_core` |
| 6 | `necto_diameter_identity`; dictionaries and generators; validators, backend contract, DOIC helpers, SCTP parameters, capture codec | `apps/stacks/necto_diameter` |
| 7 | `opendsc_backend` compatibility; the DRA’s two applications, names unchanged | `apps/nf/opendsc`, `apps/nf/opendsc_diameter` |
| 8 | Test classifier and map; core, log and stack tests | each application’s `test/` |

Decisions taken during M2, each from reading the code:

- **One `necto_core` application** with a subfolder per subsystem, as proposed.
- **Configuration stays with the DRA.** `opendsc_config`, its schema, store and migration are the DRA’s own document model and call eight Diameter modules. Core reaches them only through the `necto_config_provider` behaviour (12 callbacks, set by application environment). The generated event and alarm catalogue is reached the same way (`catalogue_compat`).
- **The Diameter stack is a protocol library.** Peer registry, transport and the `diameter` service call the DRA’s routing, screening and configuration, so they stay in the DRA until the Diameter endpoint increment (below). Dictionary module names are unchanged, because they are bootstrap values.
- **The DRA keeps its operator-visible names until C2:** the `opendsc` and `opendsc_diameter` applications, the `{opendsc, …}` section of `sys.config`, the `opendsc` facade and the `opendsc_backend` behaviour. C2 renames them with a migration.
- **DRA tests stay in the root `test/` folder until C2**, so they move once. 197 test files remain there; 48 moved.
- **The layer check is strict:** a missing build is an error, core may call only core, a stack only stacks and core, and `opendsc` with `opendsc_diameter` count as one network function. A planted violation was shown to fail it.

Layout after M2:

```
apps/core/necto_core        platform services
apps/core/necto_log         isolated event logging library
apps/stacks/necto_diameter  Diameter protocol library and dictionaries
apps/nf/opendsc             the DRA (renamed necto_dra in C2)
apps/nf/opendsc_diameter    the DRA's Diameter catalogues
test/                       DRA, integration and governance tests
```

Follow-ups for one tooling pull request before M3:

| Item | Why |
| --- | --- |
| Harden four flaky tests: management log capture, `opendsc_sctp_SUITE` fixed port and capabilities deadline, `opendsc_sh_requests_SUITE` setup | Each failed CI once and passed on rerun |
| Timeout and retries on the CI `apt-get` step | A mirror hung one job for 20 minutes |
| Dialyzer analyses the generated dictionaries | Validators show “Unknown function” warnings |
| Three failures in `opendsc_docs_SUITE` | Present on `main` since the renames; not in the fast tier |
| `necto_alarm_roots` finds the project root without the DRA’s path | Core knows where the DRA lives |
| Update `mint`, `hpax`, `yaml_elixir` | Security advisories, one critical |
| Core tests use a test config provider | Some reach DRA modules at runtime through the seams |

### M3: split management

The Elixir management application and the CLI split into a platform part (`apps/core/necto_mgmt`) and a DRA part. Elixir module aliases (`Opendsc.*` style names) are renamed the same way; add their pairs to `docs/rename-map.tsv` so `check_move.py` covers the Elixir tests too.

### M4: the DRA release replaces OpenDSC’s

- A `dra` relx release built from the new layout; installer, systemd units, example configuration and the interop workflow move in.
- **Operator-visible names stay as they are** in M4: release and unit names, `/var/lib/opendsc`, the `opendsc-audit` journal namespace, metric and event names. Renaming them is a behaviour increment with a migration, later.
- Run the OpenDSC v1.0.0 baseline (526 cases) and the interop workflow once.
- Rewrite the README for NectoCore.
- Mark OpenDSC, NeXgenCore and NeXgenDiameter as superseded in their READMEs and archive them on GitHub (read-only).

## First behaviour increments

After M4, the work changes class: each increment runs the behaviour workflow (`specify workflow run necto-behaviour -i spec="…"`) with its three gates. The first three, in order:

| # | Increment | Specify text (the `spec` input) | Reuse |
| --- | --- | --- | --- |
| C1 | Manifest and application runtime | Each NectoCore application declares a static JSON manifest with its name, kind, redundancy modes, network contexts, configuration schemas, events, alarms, metrics, backup items and the class (replicated, rebuildable, local) of every table it owns. The build validates every manifest and fails on undeclared use; Core starts, drains and stops applications from their manifests. necto\_dra is the first application converted. | `nexgen_manifest` and `nexgen_application_runtime` from NeXgenCore (archive branch); the old manifest-bounds idea from NexGenCore-old |
| C2 | Deployment document and configuration | Replace the DRA’s per-node configuration with one versioned deployment document for all nodes: JSON Schema 2020-12 from the manifests, candidate, validate, diff and commit, with optional confirmed commit. The existing configuration keys, error messages and change classes stay the same for operators. C2 also renames the DRA application from opendsc to necto\_dra and its modules to necto\_dra\_\*, migrating the {opendsc, …} section of sys.config and keeping opendsc\_backend and the opendsc facade as compatibility names; the DRA tests move from test/ into the application. | OpenDSC’s configuration manager (moved in M2) as the base; ideas from `nexgen_config_transaction` |
| R1 | DRA as mode A | Two independent nodes serve from one deployment document; peers fail over themselves. The DRA re-routes across multiple configured peers on answer timeouts or configured result codes (`routes` settings `failover.on_timeout` and `failover.result_codes`). The failure suite covers node loss, peer loss, answer timeouts and re-routing; the first external interop run uses an external MME/HSS lab. | Existing Diameter timers and route failover configuration |

Then C3 to C6 (event envelope, 3GPP alarm model, audit chain, metric declarations) can run in parallel with R2, the mode C framework, as separate background sessions. R2 builds the multihomed SCTP mate link and dual-path heartbeats, per-application role state machine, floating address, split-brain rules, gateway witness, no preemption, and health and time checks, alongside replication and its failure suite. Mode B is mode C without replication.

Before D1 (the ePDG and 3GPP AAA), one more stack increment, **S1: Diameter endpoint API**. It moves peer management, transport and the `diameter` service from the DRA into `necto_diameter` behind an API with no DRA concepts: a function declares its identity, applications and peers from its own configuration, receives request callbacks, sends with realm-based peer selection, and gets peer alarms, events, capture, overload control and the restart indicator (Origin-State-Id) kept across takeover. The DRA becomes its first user, with routing, screening and topology hiding on top. The ePDG’s SWm and S6b dictionaries (TS 29.273) are added in the same increment.

Mode A targets are set by the already configurable Diameter timers and route failover (design decision 6a). Decide the mode C detection, takeover, replication-lag and sessions-kept targets before R2 (open decision 6b); they do not block R1.

## Daily working rhythm

One increment at a time on `main`, one branch per increment, approvals only at the gates.

1. **Branch:** `git switch -c m2-alarms` (or the increment’s name).
2. **Start the agent:** `scripts/agent.sh`. Give it one area of the tree and the increment’s goal; for moves, name the folders and the commands from the M2 block.
3. **Let it run:** builds, tests, edits and commits run without prompts. Answer a prompt with “don’t ask again in this repo” only for commands you’d allow every time.
4. **Gates:** for a move, one review before the pull request (`check_move.py` and `check.sh full` output, plus the diff). For behaviour, the workflow’s three gates.
5. **Push and merge yourself.** The agent cannot push.
6. **Parallel work:** a second increment runs as a background session in its own worktree (`git worktree add ../nectocore-<name> -b <branch>`), never in the same checkout.

What not to ask an agent for: evidence files, pins, parity reports per increment, or “stop and seek guidance” rules in specs. If a spec or task file asks for those, delete the request before implementing.

## Risks to watch

| Risk | Sign | Response |
| --- | --- | --- |
| A move quietly changes behaviour | `check_move.py` passes but a Common Test case changes result, or `rename_modules.py` lists a module name inside a string that is actually used to build a module name | Stop the move; turn that part into a behaviour increment |
| Hidden dynamic calls break the layer split | Runtime `undef` errors after M2 steps that passed xref | Search for `apply/3`, `binary_to_atom` and module names in configuration during M1, before the split |
| The stack/DRA boundary in M2 step 8 drags on | More than a few days on step 8 | Move the doubtful modules to `necto_dra` first; promote them to the stack later, when a second function needs them |
| Governance creeps back | Specs that ask for evidence files, pins, or “stop and seek guidance”; more than three gates | Delete those requests; the constitution’s quality section is the whole list |
| Operator names change too early | Unit names, paths, journal namespaces or metric names changing before M4 | Keep them until a behaviour increment with a migration |
| Name conflict found late | The trademark search finds an active “NectoCore” in software or telecoms | Do the search before M0, while renaming is still free |
| Agent copies reference code | Code in a review that resembles open5gs, osmo-ePDG or another reference-only project | Reject the change; the constitution’s reference code rule and the agent instructions say why |
