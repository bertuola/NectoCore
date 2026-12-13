# OpenDSC — Open Diameter Signaling Controller

Spec Kit project plan for a Diameter DRA/DEA and edge middleware on the BEAM.

## Project name

**OpenDSC** stands for **Open Diameter Signaling Controller**. "Diameter Signaling Controller" is the industry's name for a product combining DRA, DEA and interworking functions, so telecom people would recognise the category straight away. The downside is that it reads like a generic category label, so collisions are likely: check availability on GitHub and hex.pm, and search for existing "OpenDSC" projects in the Diameter space, before publishing.

Scope note: OpenDSC covers the DRA and DEA functions and adds edge middleware for backend applications. Protocol interworking functions (for example Diameter to MAP) are not on the current roadmap.

Names: the Erlang core is the OTP application `opendsc` (its public API module is also `opendsc`), every module uses the `opendsc_` prefix, and the backend behaviour is `opendsc_backend`. These names are used from F1 onward.

## Contents

0. [Project name](#project-name)
1. [About this document](#1-about-this-document)
2. [Project summary](#2-project-summary)
3. [Architecture](#3-architecture)
4. [Toolchain and setup](#4-toolchain-and-setup)
5. [Spec Kit workflow per feature](#5-spec-kit-workflow-per-feature)
6. [Constitution](#6-constitution)
7. [Roadmap](#7-roadmap)
8. [Feature commands](#8-feature-commands)
9. [Design reference](#9-design-reference)
10. [Diameter interfaces](#10-diameter-interfaces)
11. [Specifications baseline](#11-specifications-baseline)
12. [Review checklist](#12-review-checklist)
13. [Open decisions](#13-open-decisions)
14. [Design rationale](#14-design-rationale)
15. [Name candidates considered](#15-name-candidates-considered)

---

## 1. About this document

This file collects every decision taken so far and the Spec Kit commands that implement them. Keep it in the repository (for example `docs/project-plan.md`) so it is versioned with the code, and point Copilot at it when a plan needs context ("see docs/project-plan.md, section 9").

Increment specifications: every feature is refined into its own specification before implementation (section 5) and kept in `docs/increments/Fn.md`. This plan holds the roadmap, the constitution, the shared design reference and the Spec Kit texts, and links to those files.

Companion file: `diameter-agent-specifications.xlsx` tracks each specification (version pinned, reading and implementation status). Its roadmap sheet predates the renumbering in this document; section 7 here is authoritative.

Command syntax: the commands are written as `/speckit-<name>`. Some Spec Kit versions and agent setups use `/speckit.<name>` instead; use whichever form Copilot Chat autocompletes after typing `/speckit`.

## 2. Project summary

| Topic                    | Decision                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| ------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Name                     | OpenDSC (Open Diameter Signaling Controller)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| Purpose                  | Open-source learning project                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| Standards                | IETF RFC 6733, GSMA IR.88, 3GPP Release 19 (frozen December 2025)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| Roles                    | Relay agent, proxy agent (DRA/DEA), edge middleware for in-node backend applications; selectable per Diameter application and realm                                                                                                                                                                                                                                                                                                                                                                                                                      |
| Excluded role            | Redirect agent                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| Build order              | DRA first: peer connectivity (F1), then routing and the platform (F2–F11); DEA border functions from F12                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| Base protocol            | Reused from Erlang/OTP `diameter` (peer FSM, CER/DWR/DPR, codec, transport)                                                                                                                                                                                                                                                                                                                                                                                                                                                                              |
| Language                 | Hybrid: Erlang core (rebar3), Elixir layer for management API, CLI and observability glue                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| Platform                 | Linux is the only supported deployment target; Windows deployment, release assets and feature parity are not required. Historical Windows evidence and compatibility behavior are retained without a support commitment. Individual Linux feature and release acceptance gates remain separate; see the [platform policy](installation.md#supported-platform-policy). Erlang/OTP 29 is pinned to an exact patch release in CI (29.1.2 as of October 2026); Elixir 1.20.x (1.20.2 as of October 2026), which requires OTP 27+ and is compatible with OTP 29 |
| Interfaces (build order) | S6a/S6d → S13/S13' → Cx → Sh → SLg → SLh → Gy/Ro → SWx/S6b/SWm/SWd (F24) → Gx/Rx/S9 (with PCRF session binding, F25). Dx and Dh are deferred.                                                                                                                                                                                                                                                                                                                              |
| DEA border functions     | Topology hiding, per-partner screening, dictionary validation, overload control (DOIC)                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| Transports               | TCP, SCTP single-homed and multihomed, TLS over TCP; DTLS over SCTP as stretch goal                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| High availability        | Not now; design kept open (state behind a storage behaviour)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| Configuration            | Bootstrap in release config; operational data as JSON; runtime changes through a config manager publishing a `persistent_term` snapshot                                                                                                                                                                                                                                                                                                                                                                                                                  |
| Management               | Runtime REST API and CLI (Elixir layer)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| Observability            | Structured JSON logs, Prometheus metrics, pcap export, OpenTelemetry tracing                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| Operations               | SASL and `os_mon` in the release; alarm management based on ITU-T X.733 / 3GPP TS 32.111                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| Backends                 | In-node through the `opendsc_backend` behaviour, or external over REST (HTTP/2, JSON) through a REST adapter that is itself a `opendsc_backend` implementation                                                                                                                                                                                                                                                                                                                                                                                           |
| Testing                  | Local synthetic/loopback Diameter peers, Wireshark checks and fuzzing; external independent-stack interoperability is optional evidence only (F7)                                                                                                                                                                                                                                                                                                                                                                                                        |
| Security                 | Peer admission and authorization, TLS identity validation, management RBAC with audit log, threat model                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| Privacy                  | Sensitive-data classes; authentication material never logged or captured; bounded metric labels                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| Lifecycle                | systemd readiness, graceful shutdown with DPR, backup and restore, upgrade with rollback                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| Governance               | OSI license (Apache-2.0 recommended), CI with Dialyzer, xref, coverage and dependency audits, security policy                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| Performance              | Functional correctness only                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              |
| Runtime                  | Bare metal or VMs; Linux OTP releases under systemd planned for F11                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| Developer experience     | Erlang: comfortable. Elixir: new (learning through the ops layer)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |

## 3. Architecture

```
                        Diameter peers (MME, SGSN, PCRF, IPX partners)
                                          |
+-----------------------------------------v-----------------------------------------+
|  Edge layer — applied to every request, in every role                              |
|  [Peers & transport]  [Screening & topology hiding]  [Validation]  [Overload]     |
|  Structured logging and alarms throughout                                          |
+-----------------------------------------+-----------------------------------------+
                                          |
                                 Routing decision
                     (realm, host, application, session affinity)
                         /                                  \
              Relay / proxy (DRA, DEA)              Local delivery (middleware)
                        |                                     |
              Other Diameter nodes                  opendsc_backend behaviour
                                                      /               \
                                            In-node module        REST adapter
                                            (same release)       (HTTP/2, JSON)
                                                                       |
                                                              External backends
                                                         (HSS, PCRF, OCS logic in
                                                              any language)

+------------------------------------------------------------------------------------+
|  Elixir ops layer: REST API, CLI, metrics, tracing  →  calls the opendsc public API |
+------------------------------------------------------------------------------------+
```

Dependency rules:

- The Elixir layer depends on `opendsc`; `opendsc` never depends on the Elixir layer.
- Backends depend on the `opendsc` API and implement `opendsc_backend`; `opendsc` resolves backend modules from configuration at start-up and never depends on them at compile time.
- Local delivery is a routing outcome next to relay and proxy; nothing bypasses the edge layer.
- The REST adapter is a separate OTP application that implements `opendsc_backend` like any in-node backend, so the core does not change and deadlines, duplicate detection and error answers apply to REST backends too.

## 4. Toolchain and setup

Prerequisites:

- Windows may be used for contributor checks, but it is not a deployment target. Build supported release artifacts on Linux for the server's architecture; Windows build output is not deployable.
- Erlang/OTP 29, pinned to an exact patch release (29.1.2 as of October 2026), and rebar3. OTP 27 is the technical minimum for the built-in `json` module, but OTP 29 is the project baseline for its documentation and safety checks and its 2026 security fixes (section 14.17).
- Elixir 1.20.x when the ops layer starts (F15), pinned to an exact patch release (1.20.2 as of October 2026): it requires OTP 27+ and is compatible with OTP 29, while Elixir 1.19 only states support for OTP 28.1+. Pin versions per project with `mise` or `asdf`.
- Python 3.11+ and `uv` (for Spec Kit), git.
- SCTP: `sudo modprobe sctp` (make it persistent) and the `lksctp-tools` package.
- Wireshark / tcpdump for independent protocol checks.

VS Code extensions: GitHub Copilot Chat (Agent mode), Erlang Language Platform (ELP), ElixirLS.

Create the project:

```bash
uv tool install specify-cli
specify init opendsc --integration copilot
cd opendsc
git init            # only if specify did not create a repository
code .
```

### Test coverage

Add to `rebar.config` of the core:

```erlang
{cover_enabled, true}.
{cover_opts, [verbose]}.
%% Generated from .dia dictionaries; their correctness is checked against the TS, not by coverage.
{cover_excl_mods, [opendsc_s6a]}.   %% extend with each generated dictionary module
```

Run before every merge:

```bash
rebar3 eunit --cover
rebar3 ct --cover
rebar3 cover --verbose --min_coverage=80   # aggregates EUnit and CT data; fails below 80%
```

The HTML report is written under `_build/test/cover/`. For the Elixir layer: `mix compile --warnings-as-errors` and `mix test --cover --warnings-as-errors`, so Elixir 1.20 type violations fail the build like OTP 29's warnings do on the Erlang side.

### Documentation

The documentation has three areas:

- **User documentation** in `docs/`, for operators, administrators and integrators.
- **Developer documentation** in `docs/development/`, for contributors extending OpenDSC.
- **API reference**, generated by ExDoc from the `-moduledoc` and `-doc` attributes in the source, never written by hand. It is built into `doc/`, which is listed in `.gitignore`, and published to GitHub Pages on every merge to main (https://bertuola.github.io/OpenDSC/).

Repository layout:

```
README.md                      entry point: what OpenDSC is, status, quick start (updated every feature)
CHANGELOG.md                   one entry per feature (Keep a Changelog format)
CONTRIBUTING.md                how to contribute; links to docs/development/ (F2)
CODE_OF_CONDUCT.md, SECURITY.md, LICENSE                                       (F2)
docs/                          hand-written documentation, committed
  project-plan.md              this document
  increments/Fn.md             increment specifications produced by refinement (section 5)
  adr/NNNN-<title>.md          architecture decision records
  getting-started.md           first run of a release against test peers
  installation.md              building and installing a release
  configuration.md             bootstrap settings and operational JSON reference
  deployment.md                systemd, upgrades and rollback
  architecture.md              roles, layers and data flows, for users
  backends.md                  integrating backends: opendsc_backend and REST
  security/
    threat-model.md            FS.19 interconnect threats and the node's own attack surface
  operations/
    log-events.md              generated from the log event registry
    alarms.md                  generated from the alarm definitions, with operator actions
    lifecycle.md               start-up, shutdown, backup, restore, upgrade, rollback
    troubleshooting.md         symptoms, the log events and alarms to check, actions
    monitoring.md              metrics, health checks, what to alert on
  interop/
    <feature>.md               interoperability results with captures (from F7)
  api/
    management.openapi.json    management API (F15)
    backends.openapi.json      REST backend contract (F16)
  development/
    architecture.md            internal design: supervision tree, processes, ETS tables, state model
    coding-guidelines.md       naming, formatting, logging and error-handling conventions
    module-design.md           module boundaries and the public API
    behaviours.md              opendsc_backend and other behaviours, callback contracts
    backend-development.md     writing an in-node or REST backend, step by step
    event-processing.md        request pipeline, routing decisions, log and alarm emission
    testing.md                 test layers, test peers, coverage, fuzzing, interoperability lab
doc/                           generated API reference (ExDoc output); not committed
```

F2 creates every page in this structure: filled for what exists after F1, otherwise a short placeholder that names the feature completing it (for example `deployment.md` in F11, `monitoring.md` in F17). Every later feature updates the pages it affects (principle 12), so the ExDoc build never refers to a missing file. CONTRIBUTING.md links to `docs/development/` instead of repeating it.

README.md structure (kept in this order; sections marked \* change with most features):

1. Title, one-line description, CI and coverage badges, learning-project notice
2. What OpenDSC is: roles (relay, proxy DRA/DEA, edge middleware) and supported interfaces \*
3. Status: feature table mirroring section 7 of this plan \*
4. Capabilities available now, and limitations \*
5. Requirements: OTP and Elixir versions, rebar3, SCTP prerequisites \*
6. Quick start: build, test, run a release \*
7. Configuration: bootstrap versus operational JSON, minimal example \*
8. Documentation: links to `docs/` (architecture, configuration, operations, API, interop results) \*
9. Standards: main specifications with links to section 11 of this plan
10. Project layout
11. Contributing, security policy, license

Update rule: every feature updates the starred sections it affects in the same pull request. The status table is updated when the feature branch merges, and the CHANGELOG entry and the README status must agree. A CI check fails if the README status table and the roadmap in this plan disagree.

API documentation with ExDoc. Since OTP 27, `-moduledoc` and `-doc` attributes in Erlang source are rendered by ExDoc. Documentation settings in the core's `rebar.config`:

```erlang
%% Documentation generation
{project_plugins, [
    rebar3_ex_doc
]}.

{ex_doc, [
    {main, "README.md"},

    {extras, [
        {"README.md", #{title => "Overview"}},
        {"docs/installation.md", #{title => "Installation and configuration"}},
        {"docs/architecture.md", #{title => "Architecture"}},
        {"docs/backends.md", #{title => "Backends"}},
        {"docs/security/threat-model.md", #{title => "Security"}},
        {"docs/operations/log-events.md",
            #{title => "Log Events"}},
        {"docs/operations/alarms.md",
            #{title => "Alarms"}},
        {"docs/operations/lifecycle.md",
            #{title => "Lifecycle"}},
        {"docs/operations/troubleshooting.md",
            #{title => "Troubleshooting"}},
        {"docs/operations/monitoring.md",
            #{title => "Monitoring"}},
        {"docs/development/architecture.md",
            #{title => "Developer: Internal architecture"}},
        {"docs/development/coding-guidelines.md",
            #{title => "Developer: Coding guidelines"}},
        {"docs/development/module-design.md",
            #{title => "Developer: Module design"}},
        {"docs/development/behaviours.md",
            #{title => "Developer: Behaviours"}},
        {"docs/development/backend-development.md",
            #{title => "Developer: Backend development"}},
        {"docs/development/event-processing.md",
            #{title => "Developer: Event processing"}},
        {"docs/development/testing.md",
            #{title => "Developer: Testing"}},
        {"CHANGELOG.md", #{title => "Changelog"}},
        {"LICENSE", #{title => "License"}}
    ]},

    {source_url,
        "https://github.com/bertuola/OpenDSC"},

    {homepage_url,
        "https://github.com/bertuola/OpenDSC"},

    {with_mermaid, true}
]}.
```

Notes on this configuration:

- `README.md` is listed in `extras` as well as in `main`, because the main page must be one of the extras for ExDoc to find it.
- Every extra must exist when `rebar3 ex_doc` runs. F2 creates all of them, as placeholders where a later feature completes the content.
- The "Developer:" prefix groups the developer pages in the navigation. If the pinned `rebar3_ex_doc` passes ExDoc's `groups_for_extras` option through, use real groups instead of the prefix.
- ExDoc writes the API reference to `doc/`, which is listed in `.gitignore`; CI builds it and publishes it to GitHub Pages.
- `with_mermaid` renders Mermaid diagrams in the documentation, for example in `docs/architecture.md`. Check this option, and the string form of the paths, against the `rebar3_ex_doc` version pinned in the project.

Run before every merge:

```bash
scripts/gen_catalogues.escript   # regenerate log-events.md and alarms.md from the registries
rebar3 ex_doc                    # core API docs, must build without warnings
rebar3 ct --suite test/governance/opendsc_docs_SUITE   # ct_doctest: examples in module docs and docs/*.md must run
mix docs                         # Elixir layer (from F15)
```

A test compares the committed catalogues with freshly generated ones and fails if they differ, so a new log event or alarm cannot be merged without its documentation.

OTP 29 adds two documentation checks used by CI: `xref` reports calls to functions that lack documentation (`undocumented_function_calls`) or are marked `-doc false` (`private_function_calls`), and `ct_doctest` runs the code examples in module docs and documentation files, so examples cannot go stale. Check the exact `ct_doctest` API and whether rebar3's `xref_checks` accepts the new analyses; otherwise run them from a small escript.

Conventions for documentation attributes (OTP 27 and later):

- Every public module has a `-moduledoc` with its purpose and responsibilities. Every exported function has a `-doc` with a description, parameters, return values and error conditions; exported types and behaviour callbacks are documented too.
- **Configuration parameters are documented where they are used.** The `-moduledoc` of every module that reads configuration ends with a `## Configuration` section: one row per parameter the module reads, whether from the release configuration (bootstrap settings) or from the operational JSON file. A module that reads no configuration says so in one line ("This module reads no configuration."), so a missing section is always an error, never an omission by design. Columns:

  | Column       | Content                                                                                                              |
  | ------------ | -------------------------------------------------------------------------------------------------------------------- |
  | Parameter    | Key in the `opendsc` application environment, or JSON path in the operational file (for example `peers[].direction`) |
  | Source       | Bootstrap (release configuration) or operational (JSON file)                                                         |
  | Type         | Erlang or JSON type, with unit for durations (`ms`)                                                                  |
  | Default      | Default value, or "required"                                                                                         |
  | Valid values | Range, enumeration or format (for example "≥ 6000", `"inbound"` or `"outbound"`, DiameterIdentity)                   |
  | Change class | Cold (restart), warm (transport change) or hot (snapshot swap); until F10 every parameter is read at start-up only   |
  | Effect       | What the parameter controls, and what happens on an invalid value                                                    |

  `docs/installation.md` remains the user-facing reference and lists the same parameters by topic rather than by module. The configuration schema module (`opendsc_config`) records, for every parameter, the module that reads it. A Common Test case reads each module's documentation with `code:get_doc/1` and fails when a parameter declared in the schema for that module is missing from its Configuration section, when the section lists a parameter the schema does not declare, or when `docs/installation.md` misses a parameter.

- Long module documentation can live in a Markdown file with `-moduledoc {file, Path}`, which keeps source files short. F2 checks how a relative `Path` is resolved (it may be relative to the source file, in which case a page in `docs/` needs a path such as `"../docs/..."`) and fixes one convention.
- Public functions carry `since` metadata naming the release that introduced them, and deprecated ones carry `deprecated` metadata.
- Internal functions that must stay exported are marked `-doc false`, so `xref` reports calls to them from other modules.
- The compiler stores the documentation in the compiled modules (EEP-48 documentation chunks), which ExDoc reads. A test checks that `code:get_doc/1` returns documentation for every public module.

Example, following the alarm design of section 9.3:

Parameter names and defaults in this example are illustrative; F5 defines the real ones.

```erlang
-module(opendsc_alarm).
-moduledoc """
Alarm manager. Keeps the active alarms and a bounded history, applies
hysteresis and the start-up grace period, and logs every transition.
Alarms are derived from the current state and are never persisted.

## Configuration

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
|---|---|---|---|---|---|---|
| `alarm_grace_period_ms` | Bootstrap | integer, ms | 60000 | ≥ 0 | Cold | Peer and realm alarms are suppressed for this long after start-up; invalid value: start-up fails with a configuration error |
| `alarm_history_size` | Bootstrap | integer | 1000 | 1–100000 | Cold | Number of alarm transitions kept in the history ring buffer |
""".

-export([raise/4, clear/2]).

-doc #{since => <<"0.5.0">>}.
-doc """
Raises an alarm, or updates it in place when the same alarm type and
managed object are already active (for example a severity escalation).

Returns `ok`, or `{error, unknown_alarm_type}` when the type is not
declared in `opendsc_alarm_defs`.
""".
-spec raise(alarm_type(), managed_object(), severity(), map()) ->
    ok | {error, unknown_alarm_type}.
```

## 5. Spec Kit workflow per feature

Every feature normally goes through the same process: it is refined into an increment specification first, then built with Spec Kit. If refinement ordering was missed, complete the recovery in constitution Principle XIII before planning or implementation proceeds. Run one command at a time in Copilot Chat and review the result before continuing. Commit after every step.

| Step | Command or activity               | Notes                                                                                                                                                            |
| ---- | --------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 0    | Refine                            | One question at a time, each building on the previous answers, until the definition of ready below is met; output: `docs/increments/Fn.md`                       |
| 1    | `/speckit-specify <feature text>` | What and why only; the text comes from the increment specification                                                                                               |
| 2    | `/speckit-clarify`                | Mandatory: settle the increment's open items and anything new; correct telecom details directly in `spec.md`                                                     |
| 3    | `/speckit-plan <technical hints>` | Technical choices; the text comes from the increment specification                                                                                               |
| 4    | `/speckit-tasks`                  |                                                                                                                                                                  |
| 5    | `/speckit-analyze`                | Catch gaps between spec, plan, tasks and constitution before coding                                                                                              |
| 6    | `/speckit-implement`              |                                                                                                                                                                  |
| 7    | `/speckit-converge`               | Repeat implement and converge until it reports converged                                                                                                         |
| 8    | Protocol verification             | Run local synthetic/loopback regression tests; tcpdump/Wireshark and external interoperability are optional supplementary checks (see section 12)                |
| 9    | Documentation                     | Regenerate catalogues, build ExDoc without warnings, update README.md (status table and affected sections), configuration reference, OpenAPI, ADRs and CHANGELOG |
| 10   | Close                             | Merge the feature branch, tag (`v0.N.0`), update the roadmap status, amend the constitution if the feature revealed a missing principle                          |

Refinement (step 0) shapes the increment before Spec Kit sees it; `/speckit-clarify` (step 2) then resolves ambiguities in the `spec.md` that Spec Kit generated. Refine one increment ahead of implementation, not the whole roadmap at once: what is learned building one increment changes how the next should look.

### Definition of ready

Before an increment normally goes to `/speckit-specify`, its specification in `docs/increments/Fn.md` must contain:

- [ ] A scope table: in scope, out of scope, and which later increment covers each excluded item.
- [ ] Numbered functional requirements (FR-n).
- [ ] Configuration items with types, defaults, valid values and change class, each assigned to the module that reads it (it will appear in that module's `-moduledoc` Configuration section).
- [ ] Log events and alarms with triggers and fields.
- [ ] Numbered acceptance scenarios, each mapped to the requirements it covers.
- [ ] Quality, documentation, packaging and naming decisions.
- [ ] Every conflict with the constitution resolved, by an amendment or a documented exception.
- [ ] Open items, each marked to decide in `/speckit-clarify` or to verify against the OTP documentation.
- [ ] The `/speckit-specify` and `/speckit-plan` texts.

If refinement shows an increment is too large to meet the definition of ready in one session, it is split, and the roadmap and README are updated in the same change, as happened with the original F1.

### Refinement prompt

Start every refinement session with the same prompt:

```
We are refining increment Fn of OpenDSC (see docs/project-plan.md: roadmap, constitution, design reference, and the specs of earlier increments in docs/increments/). Ask me one question at a time, each building on my previous answers, with 2–4 options and the context I need to choose. Cover scope, behaviour, configuration, logging and alarms, acceptance, quality, documentation, packaging, and any conflict with the constitution. Stop when the definition of ready is met, then summarise the decisions and write the increment spec.
```

## 6. Constitution

Run once now; it replaces the earlier constitution and its amendments. Re-run `/speckit-constitution` whenever a principle changes.

> Amended to 4.0.0 on 2026-11-20: Part B phase-scoped gates (active phase Build); principles 11, 12 and 19 redefined; 13, 14, 15 and 18 extended; 20 (Phase Discipline) and 21 (Audit) added. The authoritative text is `.specify/memory/constitution.md`; the prompt below is the 3.0.0 baseline.

```
/speckit-constitution Create the constitution for OpenDSC (Open Diameter Signaling Controller), an open-source learning project: a Diameter node built on the BEAM, following IETF RFC 6733 and GSMA IR.88.

Purpose and roles
- The node operates in three roles, selectable per Diameter application and realm: relay agent, proxy agent (DRA/DEA), and edge middleware that terminates Diameter on behalf of backend applications (for example HSS, PCRF or OCS logic). The redirect agent role, including the redirect DRA of 3GPP TS 29.213, is out of scope.

Principles
Principles apply from F1 unless they name the feature from which they take effect; features before that point are back-filled or re-verified as the principle states. F1 follows its increment specification (docs/increments/F1.md), which is consistent with these principles.
1. Correctness and standards traceability first. Every protocol behaviour references the defining clause of RFC 6733, the relevant 3GPP technical specification (Release 19, or the latest earlier release for a specification that has no Release 19 version), GSMA IR.88 or GSMA FS.19. Behaviour that is not yet understood from the specifications is recorded as an open question in the plan, never assumed. Performance is not a goal.
2. Reuse Erlang/OTP's diameter application for the base protocol (peer state machine, CER/DWR/DPR, codec, transport, failover retransmission). Never reimplement it. Generated dictionaries are verified line by line against the defining specification (AVP codes, flags, Vendor-Id 10415).
3. Hybrid architecture. The protocol core is an Erlang OTP application built with rebar3 and exposes a documented Erlang API. The management API, CLI, REST adapter and observability glue are written in Elixir. The core never depends on the Elixir layer.
4. One edge layer and an explicit protocol model. Peer and transport management, admission, screening, topology hiding, validation, overload control, structured logging and alarms apply to every request, each from the feature that introduces it: peer management, admission and lifecycle logging in F1, alarms in F5, screening and validation in F12, topology hiding in F14, overload control in F26. F1 forwards nothing and answers every application request with DIAMETER_UNABLE_TO_DELIVER (3002); routing starts in F3. Request routing follows RFC 6733 section 6.1 with a documented precedence (local identity, Destination-Host of a connected peer, realm and Application-Id routing table, default route), peer eligibility, peer selection and failover. Relay, proxy and middleware behaviour, including exactly which identifiers and AVPs each role may add, change or remove, follow RFC 6733 and are documented in one table. Local delivery to a backend is a routing outcome alongside relay and proxy, never a path that bypasses the edge layer.
5. Backend integration. Backends integrate in-node, by implementing the opendsc_backend behaviour and calling the core's public request API, or externally over REST, through a REST adapter that itself implements opendsc_backend. Both support answering and originating requests. The core never depends on backend modules or on the REST adapter at compile time. The middleware, not the backend, enforces answer deadlines, construction of error answers, and duplicate handling as defined in the design reference (correlation by Origin-Host and End-to-End Identifier, concurrent duplicates, bounded duplicate window, per-application semantics). In relay and proxy roles the node does not eliminate duplicates; it forwards them and preserves the T flag. The JSON representation of Diameter messages used by the REST interface is a versioned public contract described by an OpenAPI document.
6. OTP design principles and explicit state. Supervision trees and let-it-crash. Transaction state, application session state, routing affinity, bindings and duplicate caches are distinct concepts with separate owners and lifetimes, documented in one state model. No session state inside per-peer or per-request processes. All session, affinity, binding and mapping state lives behind a single storage behaviour (ETS first, replaceable later for high availability).
7. Configuration. Node bootstrap settings live in the release configuration. Operational data (peers, routes, policies, backends) is JSON with a schema version, validated against one schema, owned by a single config manager and published to the request path as one immutable persistent_term snapshot. Network-driven state lives in ETS, never in persistent_term. Changes are classified hot (snapshot swap), warm (transport add/remove) or cold (restart required). Applying a change is all-or-nothing: if any step fails, completed steps are compensated and the node returns to the previous configuration. The node keeps the last N versions and a last-known-good copy for start-up recovery, and supports explicit rollback. The configuration manager, the persistent_term snapshot, change classes, all-or-nothing application, version history, last-known-good recovery and the schema version apply from F10. Until then (F1 to F9), operational data is read once at start-up from the JSON file: invalid entries are skipped and logged, a missing file starts the node with no peers and a warning, and the file carries no schema version; F10 reads such a file as schema version 1 and decides, during its refinement, whether the skip-and-log rule is kept. No YAML.
8. Structured logging. Every log entry is one JSON object with a stable event name and a defined field set; free-text messages alone are not allowed. Every event concerning a Diameter peer carries the full peer context: local identity, peer Origin-Host and Origin-Realm with their source (CER/CEA or configuration), configured peer id, transport, local and remote addresses and ports, and connection role. Both languages log through OTP logger handlers with one shared JSON formatter configuration; Elixir Logger backends (deprecated since Elixir 1.20) are not used. Sensitive data is handled as principle 16 requires.
9. Alarm management. The release includes SASL and os_mon. All alarms flow through SASL's alarm_handler into a supervised alarm manager using an ITU-T X.733 / 3GPP TS 32.111 model: alarm type plus managed object as identity, perceived severity, event type, probable cause, specific problem, timestamps and acknowledgement. Alarms represent conditions, logs represent events; every alarm transition is also logged. F5 implements peer, realm, capabilities, duplicate-connection, memory and disk alarms, with persistent transition history on Linux. A legacy Windows compatibility path disables F5; Windows is not a supported target. F5's local Linux persistence, privacy, sampler-service, reboot, slow-storage and fault acceptance passed T025 on pinned OTP 29.1.2; production-deployment, hosted and release acceptance remain open.
10. Feature specification content. Every feature specification lists the log events, alarms (raise condition, clear condition, severity), configuration items and security and privacy considerations it introduces, and their acceptance tests.
11. Test-first with measured coverage. EUnit for units, Common Test for integration with real Diameter peers over loopback, PropEr for routing, screening and validation properties, and generated malformed input (fuzzing) for every decoding and validation path; fuzzing applies from F2, which adds it for F1's peer-file validation and capabilities-exchange admission. Coverage of the Erlang core is collected with rebar3 cover across both EUnit and Common Test runs (rebar3 eunit --cover, rebar3 ct --cover, then rebar3 cover) and must be at least 80%, enforced with rebar3 cover --min_coverage=80. Generated dictionary modules are excluded with cover_excl_mods, and every exclusion is justified by a comment in rebar.config. The Elixir layer uses mix test --cover with the same threshold. Coverage is a floor, not a goal: error answers, timeouts and failure paths are covered by explicit tests. Tests assert log events and alarms. A feature is done only when its tests pass and the coverage threshold is met. Until CI exists (F2), these checks are run locally before merging, together with compilation with warnings as errors, xref and Dialyzer.
12. Documentation is produced with the code, in every step. This applies from F2 (governance and CI) onward; F2 back-fills the documentation of F1, which delivers only a README and a configuration reference. Every plan and task list includes documentation tasks, and each feature delivers, alongside its code: module and function documentation for every public module (Erlang -moduledoc and -doc attributes, Elixir @moduledoc and @doc), where the -moduledoc (or @moduledoc) of every module that reads configuration contains a Configuration section listing each parameter it reads with its name, source, type, default, valid values, change class and effect, and a module that reads no configuration states so explicitly, rendered with ExDoc (rebar3 ex_doc for the core, mix docs for the Elixir layer) without warnings, with every documentation example executed by ct_doctest and no calls to undocumented functions reported by xref; updates to the configuration reference for every new bootstrap or operational setting; the log event catalogue and the alarm catalogue (each alarm with meaning, raise and clear conditions, severity and operator action), both generated from the definitions in code so they cannot drift from the implementation; the OpenAPI document (JSON) for any REST change; an architecture decision record for every significant design decision; updates to the threat model when the attack surface changes; an update of README.md (feature status table, capabilities, requirements, quick start, configuration example and documentation links) so the README always describes the current state of the project; and a CHANGELOG entry. The documentation is organised in three areas: user documentation, developer documentation and a generated API reference, which is never written by hand; public functions carry since metadata. A feature is done only when its documentation is complete and the generated documents are up to date.
13. Small increments, refined before they are built. Every feature is normally refined into an increment specification meeting the definition of ready before /speckit-specify. If that ordering was missed, record and reconcile the artifacts, meet the definition of ready, and obtain documented maintainer acceptance before planning or implementation, as specified in the constitution. A feature too large to refine in one session is split, and the roadmap is updated in the same change. Every feature leaves the system buildable and runnable, and is tagged when merged.
14. Runtime. The system is delivered as OTP releases run under systemd on bare metal or virtual machines; systemd integration applies from F11, and earlier features run with rebar3 shell or as a plain rebar3 release. The platform baseline is Erlang/OTP 29, pinned to an exact patch release in CI and in releases; new OTP patch releases are tracked and adopted promptly, because they carry security fixes for diameter, SCTP and TLS. The Elixir layer uses Elixir 1.20.x, also pinned to an exact patch release. Experimental language features (such as native records in OTP 29) are not used.
15. Security by default. Each peer is configured with exactly one connection direction. An inbound connection is admitted only if the Origin-Host, Origin-Realm and source IP address in its CER all match one configured inbound peer; otherwise the CER is answered with DIAMETER_UNKNOWN_PEER and the connection closed, including when the source address matches no peer or matches a peer configured as outbound. A second connection from an already-connected inbound peer is rejected and the existing one kept. For outbound peers, the Origin-Host and Origin-Realm in the CEA must match the configuration. With TLS, the peer certificate identity must match the peer's Diameter identity. From F12, each peer is authorized for specific realms, applications and commands, and everything else is denied; before that, F1 answers every application request with an error and F3 and F6 relay only along configured routes. Management access requires authentication and role-based authorization, and every change is recorded in an audit log. Secrets (private keys, pseudonym keys, tokens) never appear in logs, configuration exports, captures or the repository. A threat model covering GSMA FS.19 interconnect threats and the node's own attack surface is maintained in the documentation from F2, which back-fills it for F1.
16. Privacy. Subscriber and security-sensitive data is classified: authentication material (authentication vectors and keys) is never logged, traced, exported or captured in clear; subscriber identifiers (IMSI, MSISDN, IMEI and IMEISV), UE IP addresses and location information are masked by default in logs, traces and packet captures, and unmasked capture requires an explicit, time-limited and audited administrator action. Metric labels use only bounded value sets taken from configuration (peer id, application, command, result-code class), never values received from the network. Logs and captures have a defined retention: journald is the sole log destination, and F4 documents the host-managed journald retention policy without adding an application-managed rotating-file sink; capture retention is defined in F17. F1 decodes no application messages, so its logs cannot contain subscriber data.
17. Synthetic protocol verification. Every feature that adds or changes Diameter application, transport or routing behaviour is verified with local synthetic or loopback Diameter peers and focused regression tests; these tests are the required acceptance basis. Independently implemented Diameter stacks are optional interoperability evidence only. Their absence does not block feature acceptance, and project-owned synthetic results MUST NOT be described as proof of independent interoperability. F7 provides local synthetic test coverage and may retain external results as optional or historical evidence.
18. Operational lifecycle. On stop, the node sends DPR with Disconnect-Cause DO_NOT_WANT_TO_TALK_TO_YOU to every connected peer and waits a bounded time for each DPA (from F1). From F11 it also reports readiness to systemd only when configuration and services are up, drains in-flight requests within a bound before disconnecting, has documented and tested backup and restore of configuration and keys, and supports upgrades with a tested rollback path, including configuration schema migration.
19. Governance. The project has an OSI-approved license, contribution guidelines, a code of conduct and a security policy with private vulnerability reporting. A CI pipeline runs on every pull request and on the main branch: formatting checks, compilation with warnings as errors (including OTP 29's default warnings, its warnings for calls to unsafe functions, and the type violations reported by Elixir 1.20's type checker), xref (including unsafe and undocumented function calls), Dialyzer, all tests with the coverage gate, documentation builds with the catalogue staleness check, and dependency audits; every merge to main publishes the generated documentation to GitHub Pages. Dependencies are pinned with lock files and monitored for vulnerabilities. The main branch is protected and changes merge only through pull requests with green CI. Governance and CI apply from F2, which follows F1; F1 runs the same checks locally (principle 11).
```

## 7. Roadmap

The order is DRA first, DEA second: F1–F11 build the routing agent inside the home network and the platform around it; the DEA border functions start with F12 (proxy and screening) and F14 (topology hiding). F1 replaces the original F1, which proved too large for one increment; its message relaying moved to F3. Features are refined one ahead of implementation (section 5); refined ones have a specification listed in section 9.13.

| ID  | Feature                                                                                                                                   | Main specs                                 | Depends on                                                                                                                                                                     | Status                                                                                                                    |
| --- | ----------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------- |
| F1  | Peer connectivity: TCP connections, capabilities exchange as a relay, admission, watchdog, disconnect, lifecycle logging (DRA foundation) | RFC 6733, RFC 3539                         | —                                                                                                                                                                              | Implemented locally; local acceptance and external TCP F1 cases passed                                                    |
| F2  | Project governance and CI; back-fills F1 documentation                                                                                    | —                                          | F1                                                                                                                                                                             | In progress; acceptance gates open                                                                                        |
| F3  | S6a/S6d relay routing: realm routes, Route-Record, loop detection                                                                         | RFC 6733 §6.1, TS 29.272                   | F2 sequencing retained; user-approved F3 feature acceptance is independent of unfinished complete F2 inventory/provenance/audit work; main-integration/release gates unchanged | Implemented locally; F3 acceptance verified                                                                               |
| F4  | Structured logging completion (routing events, masking, catalogue)                                                                        | RFC 3339                                   | F3                                                                                                                                                                             | Implemented locally; F4 local acceptance verified                                                                         |
| F5  | Alarm management (SASL, os_mon), including the duplicate-connection alarm                                                                 | ITU-T X.733, TS 32.111-2                   | F4                                                                                                                                                                             | Implemented locally; Linux acceptance passed (T025)                                                                       |
| F6  | Routing model: Destination-Host precedence, priority and weight, failover                                                                 | RFC 6733 §5.5, §6.1                        | F5                                                                                                                                                                             | Implemented locally; F6 acceptance gates verified                                                                         |
| F7  | Local synthetic acceptance and optional external interoperability evidence for F1–F6                                                      | —                                          | F6                                                                                                                                                                             | Local synthetic suites pass; dependency inventory/audit gates remain unresolved; external interop optional                 |
| F8  | SCTP transport, single-homed and multihomed                                                                                               | RFC 9260                                   | F6                                                                                                                                                                             | Implemented locally; privileged validation passed; external interop optional                                              |
| F9  | TLS over TCP with identity validation                                                                                                     | RFC 6733 §13, RFC 8446, RFC 9325, RFC 9525 | F7                                                                                                                                                                             | Implementation deferred; T004 public certificate/session-to-Diameter-owner handoff remains unresolved                     |
| F10 | Runtime configuration manager with rollback, recovery and peer Diameter timer sets                                                         | RFC 8259                                   | F6                                                                                                                                                                             | In progress; acceptance gates open                                                                                        |
| F11 | Operational lifecycle (readiness, graceful shutdown, backup, upgrade, rollback)                                                           | RFC 6733 §5.4                              | F10                                                                                                                                                                            | In progress; acceptance gates open                                                                                        |
| F12 | S6a/S6d proxy mode with screening, validation, realm defaults and named identifiers (DEA)                                                  | IR.88, FS.19                               | F10                                                                                                                                                                            | In progress; peer validation mode implemented; production dictionary and standards gates open                            |
| F13 | Edge middleware with in-node backends                                                                                                     | RFC 6733, TS 29.272                        | F12                                                                                                                                                                            | In progress; implementation and acceptance gates open                                                                     |
| F14 | Topology hiding (DEA)                                                                                                                     | IR.88                                      | F12                                                                                                                                                                            | Implementation in progress; standards and full acceptance gates open                                                                                                                   |
| F15 | Elixir management API and CLI (RBAC, audit)                                                                                               | RFC 9110, RFC 9457                         | F10, F11                                                                                                                                                                       | In progress; release integration and acceptance gates open                                                                |
| F16 | REST backend interface for the middleware                                                                                                 | RFC 9110, RFC 9113, RFC 9457               | F13, F15                                                                                                                                                                       | Not started                                                                                                               |
| F17 | Observability: metrics, pcap export, tracing (privacy, cardinality)                                                                       | —                                          | F4                                                                                                                                                                             | In progress                                                                                                               |
| F18 | S13/S13' equipment identity check (MME/SGSN to EIR)                                                                                       | TS 29.272                                  | F10, F12, F13, F17                                                                                                                                                             | In progress; dependency and acceptance gates open                                                                    |
| F19 | Cx (IMS CSCF to HSS)                                                                                                                      | TS 29.228, TS 29.229                       | F18                                                                                                                                                                            | Not started                                                                                                               |
| F20 | Sh (application server to HSS)                                                                                                            | TS 29.328, TS 29.329                       | F19, F17 (privacy-safe capture acceptance)                                                                                                                                     | Implementation started; foundation and focused tests in place; relay/proxy/middleware and privacy acceptance remain open |
| F21 | SLg (GMLC to MME, location services)                                                                                                      | TS 29.172                                  | F20                                                                                                                                                                            | Implementation started; focused relay/proxy/middleware/privacy tests pass; dependency and acceptance gates remain open |
| F22 | SLh (GMLC to HSS, location routing)                                                                                                       | TS 29.173                                  | F21                                                                                                                                                                            | Implementation in progress; focused relay/proxy/middleware, F21 end-to-end and privacy checks pass; acceptance gates remain open |
| F23 | Gy/Ro online charging                                                                                                                     | RFC 8506, TS 32.299                        | F22                                                                                                                                                                            | Not started                                                                                                               |
| F24 | SWx/S6b/SWm/SWd (3GPP EPS AAA interfaces)                                                                                                 | TS 29.273                                  | To be refined                                                                                                                                                                  | Not started                                                                                                               |
| F25 | Gx/Rx/S9 with PCRF session binding                                                                                                        | TS 29.212/213/214/215                      | F23                                                                                                                                                                            | Implementation deferred                                                                                                  |
| F26 | DOIC overload control                                                                                                                     | RFC 7683, RFC 8581                         | F12                                                                                                                                                                            | Not started                                                                                                               |

F1 implementation and local acceptance, including T051, passed on 2026-11-09 using
Linux OTP 29.1.2 shell and plain-release runs with an isolated F5 history path.
On 2026-11-13, a configured-path release smoke and the five F1 TCP cases against
external MME/HSS peers passed using a release built from the uncommitted worktree.
See the [interop report](interop/mme-hss.md#packaged-tcp-two-peer-wire-evidence-on-2026-11-13).
F1 has not been tagged or released; production deployment acceptance remains open,
including investigation of the startup alarm-sampling error.

Dx (I-CSCF/S-CSCF to SLF) and Dh (application server to SLF) remain deferred and have no feature number.

### Platform and operations track (added 2026-11-20)

These increments come from the decisions of 2026-11-20: phase model, platform split, 1+1
deployment, FCAPS, upgrade classes, audit, networking management and web UI. They are refined one ahead of
implementation like F1–F26; their order relative to F18–F26 is set when each is refined.
The Phase column is the phase in which each is expected to land.

| ID | Increment | Main specs | Depends on | Phase | Status |
| --- | --- | --- | --- | --- | --- |
| G1 | Phase model and constitution 4.0.0: CI tiers, phase-build preset, Part B gates, upgrade classes, audit principle | — | F2 | Build | In progress |
| G2 | Upgrade-safe review of existing modules: versioned state and ETS records, code_change/3, no stored functions, MFA callbacks | — | G1 | Build | Not started |
| P0 | Platform parity baseline: Common Test/coverage evidence, v1.0.0 source baseline, and platform-boundary ADR | — | G1 | Build | Not started |
| P1 | Multi-application layout (apps/opendsc), no behaviour change | — | G1 | Build | Implemented and fast-checked locally; merge and release acceptance open |
| P2 | Extract plat_log: JSON formatter, event allowlist, masking, catalogue behaviour | RFC 3339 | P1 | Build | Not started |
| P3 | Extract plat_alarm: X.733 model, SASL adapter, history, alarm-definition behaviour | ITU-T X.733, TS 32.111 | P2 | Build | Not started |
| P4 | Extract plat_store: storage behaviour and ETS implementation | — | P1 | Build | Not started |
| P5 | Extract plat_config: schema, snapshot, apply/compensate callbacks, history, rollback | RFC 8259 | P3, P4 | Build | Not started |
| P6 | Extract plat_obs and plat_mgmt: metrics and tracing; Elixir management framework | — | P5, F17 | Build | Not started |
| A1 | Platform audit trail: every actor and action (Principle XXI), sequence numbers, external export, fail closed | — | F15, P2 | Build | Not started |
| M1 | FM: notification sequence numbers, active-alarm synchronisation, X.733 event types and probable causes | TS 32.111, ITU-T X.733, X.736 | P3 | Build | Not started |
| M2 | PM: measurement definitions, reporting periods with suspect flag | TS 32.404, TS 28.550 | F17 | Build | Not started |
| M3 | CM: managed-object model, change notifications with configuration version and checksum | TS 28.622, TS 28.532 | P5 | Build | Not started |
| M4 | Northbound VES for FM and PM: heartbeat, threshold monitoring, storm control | ONAP VES, TS 28.550 | M1, M2 | Harden | Not started |
| M5 | CM confirmed commit and candidate datastore | RFC 6241 | M3 | Harden | Not started |
| H1 | VRF-aware transports and listeners (bind_to_device), per-VRF admission | RFC 9260 | F8, F10 | Build | Not started |
| N1 | Platform network model and monitoring (plat_net): declared interfaces, VRFs, addresses, routes and bonds per node; netlink-based link, address and route state; alarms and PM for links and SCTP paths | RFC 9260 | P3, H1 | Build | Not started |
| N2 | Network configuration management: apply the declared model to the host through a privileged helper (systemd-networkd or nmstate), validate, confirmed commit with automatic rollback on lost management access, audit | RFC 6241 | N1, M5, A1 | Harden | Not started |
| H2 | 1+1 pair: node identities, shared and per-node configuration, pair consistency checks | RFC 6733 §5.5.4 | H1, N1, M3 | Harden | Not started |
| H3 | Binding store spike: Khepri with a witness node versus owner-based two-node replication; decide before F25 | TS 29.213 | P4, H2 | Harden | Not started |
| U1 | Hot-upgrade tooling: relup generation, upgrade and downgrade test under synthetic traffic | — | G2, F11 | Harden | Not started |
| W1 | Web UI, read-only (Phoenix LiveView): pair status, peers, alarms, configuration version, PM | — | F15, M1, M2 | Build | Not started |
| W2 | Web UI alarm handling and configuration editing with confirmed commit | — | W1, M5, A1 | Harden | Not started |

Stretch goals: DTLS over SCTP (RFC 6083, custom `diameter_transport` module), load information conveyance (RFC 8583), DRMP (RFC 7944). Hot code upgrades and high availability are now planned increments (U1, H2, H3).

## 8. Feature commands

Each feature lists the `/speckit-specify` text (what and why) and the `/speckit-plan` text (technical hints). The remaining steps follow section 5. Detailed rules referenced by the specs are in section 9.

### F1 — Peer connectivity (DRA foundation)

Replaces the original F1, which proved too large for one increment; its message relaying moved to F3. F1 delivers the RFC 6733 peer state machine and nothing above it. Refined and ready: the increment specification (scope, functional requirements, settings, peer file, log events, acceptance scenarios, open items) is [docs/increments/F1.md](increments/F1.md), a copy of the Claude Doc [OpenDSC increment 1 — Peer connectivity](https://claude.ai/artifact/8kWs1yTaGnXpEX2S5Mnqmc). The constitution in section 6 is aligned with F1: principles 7, 9, 11, 12, 14, 15, 16, 17, 18 and 19 state what applies to F1 and from which later feature the rest takes effect. Settle F1's open items during `/speckit-clarify`.

```
/speckit-specify Build the first increment of OpenDSC, a Diameter routing agent for use inside an operator's home network: peer connectivity only, with no message forwarding. Each configured peer is either outbound (the node connects to it) or inbound (it connects to the node), over TCP, using IPv4 or IPv6. The node has one listener (one address, default port 3868). It performs the RFC 6733 capabilities exchange as a pure relay, advertising only the Relay Application-Id, with Origin-Host and Origin-Realm from configuration, Host-IP-Address equal to the local address of each connection, a configurable Vendor-Id defaulting to 10415, Supported-Vendor-Id 10415 and Product-Name "OpenDSC", without Firmware-Revision or Origin-State-Id; the exchange must complete within a configurable timeout (default 5 s) in both directions. An inbound connection is accepted only if the Origin-Host, Origin-Realm and source IP address in its CER all match one configured inbound peer; otherwise the node answers DIAMETER_UNKNOWN_PEER (3010) and closes, including when the source address matches no peer or matches a peer configured as outbound. A second connection from an already-connected inbound peer is rejected and the existing connection kept. The watchdog follows RFC 3539 with one global Tw (default 30 s, minimum 6 s). Outbound peers are reconnected after one global Tc (default 30 s) whenever the connection fails or closes, including after a DPR with any Disconnect-Cause. When stopped, the node sends DPR with DO_NOT_WANT_TO_TALK_TO_YOU to every peer and waits up to a configurable timeout (default 2 s) for each DPA. Any application request is answered with DIAMETER_UNABLE_TO_DELIVER (3002). Bootstrap settings come from the release configuration; peers come from a JSON file with id, Origin-Host, Origin-Realm, direction, one IP address, a port for outbound peers and an optional local bind address; invalid entries are skipped and logged, and a missing file starts the node with no peers and a warning. Every peer lifecycle and configuration event is logged as structured JSON with the full peer context: connection attempts, connect failures, scheduled reconnects, capabilities-exchange timeouts, admission rejections with their reason, peer up and down, watchdog state changes, DPR sent and received, and DPA timeouts. Logs are the only view of peer state in this increment. Acceptance: the scenarios listed in the increment specification (outbound and inbound connection, CER content, each admission rejection, duplicate connection, capabilities timeout, watchdog failure, DPR handling, stop, application request, invalid and missing peer file) pass with the expected log events. Out of scope: routing and forwarding, proxy and DEA functions, SCTP, TLS, election, alarms, runtime configuration changes, management interfaces, metrics, systemd integration.
```

```
/speckit-plan Erlang/OTP 29 (pinned 29.1.2) with rebar3; one OTP application opendsc, module prefix opendsc_. Use OTP diameter: one service with Origin-Host, Origin-Realm, Vendor-Id from the bootstrap configuration, Supported-Vendor-Id 10415, Product-Name "OpenDSC", Auth-Application-Id the Relay Application-Id, no Firmware-Revision or Origin-State-Id, and Host-IP-Address left for the transport to fill with each connection's local address. Transports with diameter_tcp: one listening transport on the configured address and port, and one connecting transport per outbound peer with its remote address, port and optional local bind address. Timers: connect_timer = Tc, watchdog_timer = Tw, capx_timeout = capabilities-exchange timeout, dpr_timeout = DPA timeout, all from bootstrap settings. Admission in capabilities_cb: compare Origin-Host, Origin-Realm and the remote address against the inbound peer table and answer 3010 on any mismatch, with the rejection reason passed to the log event; handle duplicate connections with restrict_connections or in capabilities_cb. Shutdown: disconnect_cb returning DO_NOT_WANT_TO_TALK_TO_YOU at application stop. A relay callback module answers every application request with 3002 (protocol error). Configuration: bootstrap settings via application environment (sys.config); peer file parsed with OTP's json module, validated by a hand-written module that returns valid peers plus a list of errors. Logging: OTP logger with map-based reports and a JSON formatter (for example logger_formatter_json), event names as specified; a peer registry in ETS, filled from diameter:subscribe/1 events and the transport configuration, so down events keep the full peer context. Tests: Common Test suites with test peers built on OTP diameter (outbound and inbound, IPv4 and IPv6, shortened timers), plus raw gen_tcp test peers for misbehaving cases (no CER, wrong identity, silent after CER, duplicate connection); a capturing logger handler to assert events. Definition of done, run locally: warnings as errors, xref, Dialyzer, EUnit and Common Test with rebar3 cover --min_coverage=80. Deliver README and docs/installation.md. Packaging: rebar3 shell and rebar3 release.
```

### F2 — Project governance and CI

```
/speckit-specify Establish project governance and continuous integration right after F1, before further features are built. Choose and apply an OSI-approved license and record the decision. Add README (with the structure defined in the project plan, including a feature status table that mirrors the roadmap), CONTRIBUTING (including how to propose changes and sign off contributions), CODE_OF_CONDUCT, SECURITY (private vulnerability reporting, supported versions, response expectations) and CHANGELOG. Add a CI pipeline that runs on every pull request and on the main branch: formatting check, compilation with warnings as errors, cross-reference check, static type analysis, unit and integration tests with the 80% coverage gate, documentation build and catalogue staleness check, and dependency vulnerability audit. Dependencies are pinned with lock files and monitored for vulnerabilities. Release tags produce a software bill of materials. The main branch is protected; changes merge only through pull requests with green CI. Back-fill F1's documentation to the full set required by principle 12: module documentation for every public module, including a Configuration section in the module documentation of every module that reads F1's bootstrap settings or peer file, the ExDoc build, the generated log event catalogue covering F1's events, a CHANGELOG entry and ADRs for F1's decisions (for example Vendor-Id 10415 and the DO_NOT_WANT_TO_TALK_TO_YOU disconnect cause). Create the full documentation structure (user documentation, developer documentation, generated API reference), filled for what exists after F1 and with placeholders naming the feature that completes each remaining page, and publish the generated documentation to GitHub Pages on every merge to main. F1's code, already on Erlang/OTP 29 with the final names, must pass every CI check, including OTP 29's default compiler warnings (deprecated catch, variables exported from subexpressions, and/or operators, alias matches such as {a,B} = {X,Y}) and without the obsolete guard tests that OTP 30 removes. Acceptance: a pull request that introduces a compiler warning, a call to an unsafe or undocumented function, a failing documentation example, a Dialyzer error, a coverage drop below the threshold, a stale catalogue or a dependency with a known vulnerability fails CI.
```

```
/speckit-plan Follow specs/002-governance-ci/plan.md, research.md and contracts. Use GitHub Actions with canonical .tool-versions pins OTP 29.1.2/rebar3 3.28.0, separate latest29 advisory mode and read-only fork verification. SHA-pin actions; cache by exact versions/locks/options without restoring stale coverage. Use erlfmt, warnings-as-errors, native xref, Dialyzer, fresh EUnit/CT combined coverage >=80%, native ct_doctest:module/file APIs for module and Markdown examples, exact API/schema/reader completeness, deterministic catalogue --check and README/roadmap consistency. Build strict ExDoc with scripts/ex_doc_strict.escript using the verified locked bundled executable; retain inline docs and existing docs/development paths. Supplement rebar.lock with config/tooling.lock and rebar.config.script exact test/plugin/transitive constraints before resolution, including bundled tools; reconcile rebar3_sbom inventories into complete CycloneDX and audit its canonical identities through the approved native OTP OSV v1 HTTPS provider, proving real affected Hex lookup, unfiltered advisories, exhaustive pagination and fail-closed errors. Dependabot monitors Actions only; updates.yml proposes deduplicated Hex/tool/OTP patch PRs. Propagate distinct nominal host/realm/peer-id/session-id types through production signatures without runtime representation changes. Add bounded PropEr F1 backfill, event registry, full docs and threat model, six agreed MADR ADRs, and early isolated formatting-only PR plus surviving main-history hash. Protect main with PR-only strict freshness, zero reviews while solo, all merge methods and no direct/force/deletion/routine-admin bypass. Publish Pages only after required main success with revision/stale-deploy checks. Reconcile existing 0.1.0 metadata and produce actual immutable v0.1.0 with complete shipped/development inventory and toolchain references; retain F1's completed T051 shell/release evidence and collect post-tag evidence in a follow-up PR.
```

### F3 — S6a/S6d relay routing

Adds message forwarding on top of F1, as the thinnest useful routing step: one peer per realm route. Multiple peers, priorities, Destination-Host precedence and failover follow in F6.

```
/speckit-specify Extend OpenDSC with S6a/S6d message forwarding inside the home network, on top of the peer connectivity of F1. Each route maps a Destination-Realm to one configured peer. Requests are forwarded according to the RFC 6733 relay rules: Route-Record inserted with the identity of the peer the request came from, Hop-by-Hop Identifier replaced on each hop and restored in the answer, End-to-End Identifier and all other AVPs unchanged. Answers return to the peer the request came from. A request for a realm with no route is answered with DIAMETER_REALM_NOT_SERVED (3003), replacing the catch-all DIAMETER_UNABLE_TO_DELIVER (3002) of F1; a request whose route peer is not connected is answered with 3002; a loop detected through Route-Record is answered with DIAMETER_LOOP_DETECTED (3005). Routes are read at start-up from the JSON operational file, next to the peers, with the same skip-and-log rule for invalid entries. Log events: request forwarded (debug), request rejected by routing (result code with the message's Session-Id, Hop-by-Hop and End-to-End Identifiers, command code, Application-Id, Origin-Host and Destination-Realm). Include test MME and HSS peers that exchange Update-Location and Authentication-Information requests through the node. Acceptance: ULR/ULA and AIR/AIA pass through the node unchanged except for Route-Record and hop-by-hop handling; an unknown realm gets 3003; a disconnected route peer gets 3002; a looped request gets 3005. Out of scope: several peers per route, Destination-Host routing, load sharing and failover (F6), proxy behaviour (F12).
```

```
/speckit-plan Extend the OTP diameter relay service of F1: the relay callback forwards requests (handle_request returning the relay instruction, with pick_peer/4 selecting the route's peer by its configured identity); verify the relay return values and how Route-Record and the Hop-by-Hop Identifier are handled against the OTP 29 diameter documentation. Routes array in the JSON file (realm, peer_id), validated by the existing configuration module. Write the S6a/S6d dictionary (.dia, 3GPP TS 29.272 Release 19, Vendor-Id 10415) for the test MME and HSS only; the relay itself does not decode S6a. Common Test: test MME and test HSS on OTP diameter, plus a third test node to provoke a loop; assert forwarded messages field by field and the routing log events. Emit telemetry events for relayed requests. Definition of done as in F1, now enforced by the CI of F2.
```

### F4 — Structured logging completion

```
/speckit-specify Complete structured logging on top of F1 peer lifecycle and configuration events and F3 routing events. Emit one realm-unreachable event when a previously usable configured realm route becomes unavailable; include connection uptime and reconnect attempt on peer lifecycle events and full safe message context on routing events. Declare sensitivity for every logged field; partially mask IMSI (retain MCC/MNC), MSISDN (retain country code), IPv4 (retain two octets) and IPv6 (retain /48), while never logging authentication or subscriber-profile data. Format safe supervisor/crash reports in the same JSON stream. Retention is host-managed journald policy only; do not add an application file sink, rotation or unmasked mode. Migrate atomically to nested event fields and UTC RFC 3339 `ts` with six fractional digits, updating all consumers. Preserve F3's SHA-256 Session-Id hash and never log raw Session-Id or application payload. Acceptance: route loss emits exactly one event per outage, recovery enables a later outage event, no sensitive marker appears in logs, and the complete generated catalogue documents every event/field sensitivity. Out of scope: alarms, metrics, tracing, pcap export and rotating files.
```

```
/speckit-plan Extend the existing OTP Logger pipeline with one authoritative nested field/sensitivity registry, field-directed masking, a safety filter, UTC RFC 3339 timestamps with microseconds, and safe OTP reports. Keep route usability/deduplication in the existing private ETS registry. Attach and restore the logger filter/formatter through application lifecycle callbacks. Generate the field path/sensitivity/event trigger catalogue; test with the existing capturing handler and loopback peer suites. Use journald only for retention; add no file handler, dependency, runtime setting or unmasked mode. Schema: section 9.2; privacy: section 9.10.
```

### F5 — Alarm management

```
/speckit-specify Add alarm management. Alarms raised by the node and by OTP's os_mon pass through SASL's alarm_handler into an alarm manager that keeps the active alarms and a bounded history. Each alarm is identified by alarm type and managed object and has perceived severity, event type, probable cause, specific problem, first-raised, last-changed and cleared times, and acknowledgement state. Raising an active alarm updates it rather than duplicating it; severity can escalate in place; acknowledging does not clear it. Raise and clear conditions use hysteresis, and peer and realm alarms are suppressed during a configurable start-up grace period, after which they reflect the real state. Initial alarms: peer down (major), realm unreachable (critical), capabilities exchange failed (major), duplicate peer connection (raised when F1 rejects a second connection from an already-connected inbound peer; severity and clear condition defined in this feature's clarification), memory high and disk almost full (from os_mon). Every alarm transition emits a structured log event (alarm raised, alarm changed, alarm cleared, alarm acknowledged). Active alarms, history and acknowledgement are available through the core's Erlang API. Acceptance: stopping the test HSS for longer than the debounce time raises one peer-down alarm and one realm-unreachable alarm; restarting it clears both; a peer that flaps faster than the debounce time raises no alarm; no peer alarms are raised during the grace period at start-up.
```

```
/speckit-plan Include sasl and os_mon in the release and configure os_mon thresholds (system_memory_high_watermark, disk_almost_full_threshold) in the release configuration. Replace SASL's default alarm handler with gen_event:swap_handler(alarm_handler, {alarm_handler, swap}, {opendsc_alarm_handler, Args}); the handler only forwards notifications to the opendsc_alarm gen_server and contains no logic that can crash. opendsc_alarm owns an ETS table of active alarms keyed by {AlarmType, ManagedObject}, a bounded ring buffer of transitions, per-type hysteresis timers and the start-up grace period. Public API: opendsc_alarm:raise/4, opendsc_alarm:clear/2, opendsc_alarm:active/0, opendsc_alarm:history/1, opendsc_alarm:ack/2. Map os_mon alarm ids onto the model (environmental event type). Alarms are derived from current state and are not persisted. Declare every alarm type (event type, severities, probable cause, raise and clear conditions, operator action) in one module, opendsc_alarm_defs, from which docs/operations/alarms.md is generated by the same script, with a staleness test. Common Test suites drive peer up/down with the test HSS and assert on alarms and their log events. Alarm model and catalogue: docs/project-plan.md section 9.3.
```

### F6 — Routing model

```
/speckit-specify Complete the routing model of RFC 6733, building on the single-peer realm routes of F3. Routing table: entries keyed by realm and Application-Id, each with an action (relay in this feature; proxy and local are added by F12 and F13) and an ordered list of peers with priority and weight, plus an optional default route. Request routing precedence: (1) Destination-Host equal to a local identity: local processing; (2) Destination-Host identifying a directly connected peer that is eligible: that peer; (3) routing table lookup by Destination-Realm and Application-Id; (4) default route; otherwise DIAMETER_REALM_NOT_SERVED or DIAMETER_UNABLE_TO_DELIVER as RFC 6733 defines. A peer is eligible only if its connection is open and it advertised the application, or the Relay Application-Id, in capabilities exchange. Among eligible peers the highest priority wins; equal priorities share load by weight. When a peer connection fails with requests pending, those requests are retransmitted to an alternate eligible peer with the T flag set, as the RFC 6733 failover procedure requires; if none exists, they are answered with DIAMETER_UNABLE_TO_DELIVER. Peer admission is already provided by F1. Every step of the precedence is documented in the routing reference. Log events: route selected (debug level), failover performed. Alarm: none new. Acceptance: tests cover each precedence step, priority and weight selection, and failover with the T flag.
```

```
/speckit-plan Peer selection in the pick_peer/4 callback, filtering the candidates OTP diameter offers by the routing table and by peer state from ETS, then choosing by priority and weight. Failover: OTP diameter retransmits pending requests to an alternate peer selected by pick_peer and calls prepare_retransmit/3 with the T flag already set in the header (confirmed in the diameter release notes); implement only the routing-table and affinity rules on top. Routing table compiled to a map keyed by {Realm, ApplicationId}, ready for the persistent_term snapshot of F10; the routes array of F3 is extended with application_id, priority and weight, keeping existing files valid. PropEr properties: the selected peer is always eligible; a higher-priority eligible peer is never skipped; weights converge to their configured ratio. Routing reference: docs/project-plan.md section 9.5.
```

### F7 — Interoperability lab

```
/speckit-specify Provide local synthetic/loopback peer regression coverage for F1, F3 and F6 behavior, with the project's focused tests and governance checks as the required acceptance basis. External independent-stack runs may be recorded as optional interoperability evidence, but are not required in local acceptance or CI and synthetic results must not be presented as independent interoperability.
```

```
/speckit-plan Use the existing synthetic loopback peers and governance fixtures as the required local verification path, and run their focused tests in ordinary CI. Keep any external-peer orchestration opt-in; its reports must be clearly labeled optional and cannot replace required local tests or claim synthetic tests prove independent interoperability.
```

### F8 — SCTP transport

```
/speckit-specify Extend the agent so each configured peer can use SCTP as well as TCP, per RFC 6733 section 2.1, with the transport selected per peer in the configuration, for both inbound and outbound connections. Support single-homed and multihomed associations (several local and remote addresses per peer). When one path of a multihomed association fails, traffic continues on the remaining path without the Diameter connection going down. Log events: association up and down with all local and remote addresses, path down and path up with the affected address. Alarm: SCTP path down (minor), raised while a path of a live association is unavailable and cleared when it returns. The existing relay behaviour and its tests must work unchanged over SCTP; verify SCTP behavior with local synthetic/loopback peers, while external interoperability remains optional. Out of scope: TLS and DTLS.
```

```
/speckit-plan Use OTP diameter_sctp; configure multiple local addresses and the remote address list per peer, and check every diameter_sctp option against the OTP documentation. Verify whether diameter_sctp exposes SCTP peer address change notifications; if it does not, document the gap in the plan and propose how path state can be observed. Tests: the existing Common Test suites parameterised over tcp and sctp; multihoming on loopback using 127.0.0.1 and 127.0.0.2; path-failure tests in a separate Common Test group that uses two Linux network namespaces joined by two veth pairs and brings one link down mid-test (requires root, run on demand). Set diameter_sctp's unordered option explicitly as RFC 6733 recommends to avoid head-of-line blocking, and document the chosen value. The OTP 29 baseline includes the 2026 fix for a buffer overflow when parsing SCTP ERROR or ABORT chunks (also fixed in OTP 28.5.0.2); never run SCTP on an unpatched release. Prerequisites: sctp kernel module loaded, lksctp-tools installed.
```

### F9 — TLS over TCP with identity validation

```
/speckit-specify Allow peers on TCP to be secured with TLS, selected per peer in the configuration, with TLS established at connection start as recommended by RFC 6733 (not the deprecated in-band security negotiation). Both sides authenticate with certificates verified against configured trust anchors. The identity in the peer certificate (subject alternative name) must match the peer's configured Diameter identity, and the Origin-Host the peer then sends in CER must match it too; any mismatch rejects the connection. Protocol versions and cipher suites follow current recommendations for secure use of TLS. Certificates and keys can be replaced without restarting the node. Log events: TLS handshake failed (reason and full peer context), TLS identity mismatch, TLS established (protocol version and cipher suite), certificate reloaded. Alarm: TLS certificate expiring, raised as warning 30 days before expiry, major at 7 days and critical when expired, for the node's own certificates; cleared when the certificate is replaced. Private keys never appear in logs or exports. Acceptance: mutual authentication succeeds; an untrusted certificate, an expired certificate and a certificate whose identity does not match the Origin-Host are each rejected. Out of scope: DTLS over SCTP.
```

```
/speckit-plan Use diameter_tcp with OTP ssl options, TLS 1.2 and 1.3 only, following RFC 9325. Identity check per RFC 9525: match the configured DiameterIdentity against the certificate's DNS subject alternative names (ssl server_name_indication and customize_hostname_check, or a verify_fun), and compare the CER Origin-Host with the authenticated identity in capabilities_cb. Certificate and key paths are bootstrap settings; reload re-establishes listeners and outbound transports gracefully (warm change through the config manager once F10 exists). A periodic check reads certificate expiry dates and drives the expiring-certificate alarm. Common Test generates a private test CA and certificates at suite start and covers mutual authentication, an untrusted certificate, an expired certificate and an identity mismatch. OTP 29 makes the post-quantum hybrid group x25519mlkem768 the most preferred TLS key exchange group by default: keep the default, verify with a local synthetic TLS peer configured without it that a classical group is negotiated, and record the negotiated group in the TLS established log event; external interoperability is optional. OTP 28 also optimised the SSL application and modernised the public_key ASN.1 modules with a compatible API.
```

### F10 — Runtime configuration manager with rollback and recovery

```
/speckit-specify Allow operational configuration (peers, routing, and supported later-feature sections) to be changed at run time through one audited core configuration authority. Validate the complete candidate with the same schema used for the operational document; prepare its immutable snapshot and required resources; apply warm transport actions with committed-only visibility and compensation; then persist atomically. Apply failure restores the prior version and transport intent, or stops fail-closed if compensation fails. Persistence failure leaves the applied version active but not persisted, raises the alarm and retries without allowing an obsolete retry to overwrite newer state. Retain the last N applied versions and a separately promoted last-known-good; explicit rollback applies retained contents as a new version. Unsupported schema versions and obsolete shapes are rejected; the first supported deployment is fresh provisioning, not a migration from development formats. Startup uses a valid last-known-good copy if the primary is invalid and refuses to start if neither is valid.

The operational document may define named `diameter_timer_sets` containing optional `tc_ms`, `tw_ms`, `capx_timeout_ms` and `dpa_timeout_ms` values; a peer may select one using `diameter_timer_set`. An absent assignment or profile field inherits the current corresponding bootstrap global value, with no new timer defaults or bounds. Unknown fields/references, invalid values and deletion of a referenced set reject the whole candidate. A profile change affecting peers fans out as one warm configuration version: retire transports with their old timer settings and start replacements with candidate settings. In-flight requests and inbound reconnects may be disrupted; rollback restores configuration and transport intent, not old sockets or requests. Preserve OTP's direction-specific Tc/Tw/Capx/DPA behavior; do not use peer identity learned only after CER to select Capx. Application request timers, incoming-DPR closure grace and SCTP heartbeat/RTO are outside these sets. Determine and document schema compatibility for the optional fields before implementation; do not presume migration or compatibility results. Timer-set support is a requirement, not an implementation claim.

Changes use the versioned core API. Acceptance includes coherent snapshots, valid and rejected profile references, per-profile bootstrap inheritance, multi-peer warm fan-out, old-timer retirement, compensation/fail-closed behavior and bounded diagnostics. CLI/REST presentation remains an F15 dependency.
```

```
/speckit-plan Keep opendsc_config as the serialized owner of operational writes. Preserve immutable versioned snapshots, prepare/apply/compensate/persist ordering, atomic publication, retained history, startup last-known-good recovery and explicit rollback. Validate explicit supported schema versions and reject unsupported/obsolete inputs; investigate and document the compatibility impact of timer fields and future N/N-1 releases rather than assuming migration. Timer-profile updates reconcile all referencing peers in one warm change, using old timers to retire old transports and candidate timers for replacements; prove fan-out, compensation and diagnostics with focused tests. Preserve OTP's connection/watchdog ownership and direction-specific timer semantics. No profile value may select Capx from peer identity learned only after CER. Existing in-flight requests and inbound reconnects may be disrupted, and rollback does not resurrect sockets or requests. Keep application request deadlines, incoming-DPR grace and SCTP heartbeat/RTO separate. Design notes: docs/project-plan.md sections 9.1 and 14.9.
```

### F11 — Operational lifecycle

```
/speckit-specify Define the node's operational lifecycle. Start-up: readiness is reported to systemd only after configuration is loaded and all Diameter services and listeners are up; liveness and readiness are also available through the core API (and through HTTP from F15). Graceful shutdown on systemd stop: stop accepting new connections and new requests, send DPR with Disconnect-Cause DO_NOT_WANT_TO_TALK_TO_YOU to all peers, as F1 already does,, let in-flight requests complete within a configurable drain time, answer requests still pending at the deadline with DIAMETER_UNABLE_TO_DELIVER, then stop. Backup and restore: documented commands export and import the operational configuration with its version history, the bootstrap configuration, certificates and keys (runtime session state is not backed up); a restore is verified by a test. Upgrade: a documented procedure installs a new release, migrates the configuration schema and starts it; rollback returns to the previous release with its configuration; both are tested with local synthetic peers and repository checks. External interoperability is optional. Log events: node starting, node ready, shutdown started, peer disconnect sent, drain completed, backup created, restore completed, upgrade started and completed, rollback performed. Alarm: none new. Acceptance: systemd reports the unit active only when the node is ready; stopping the node sends DPR to every peer and loses no answered request; an upgrade followed by a rollback returns to the original version and configuration.
```

```
/speckit-plan Use a systemd unit with Type=notify and an Erlang integration library for READY=1, STOPPING=1 and the watchdog; report readiness only after configuration is committed and local services/listeners are up, without waiting for remote peers. In prep_stop/1 notify STOPPING, refuse new connections and requests, drain in-flight requests to the configured deadline (answer pending requests with 3002), then remove peer transports with the configured cause-2 disconnect_cb and join bounded DPA/teardown outcomes. Set the systemd stop timeout above the complete drain and shutdown budget. Consider OTP 28 priority messages (EEP 76) only for low-volume lifecycle control, with deadlines as the correctness bound. Provide backup/restore as release commands or an escript; preserve certificate and key file modes. Build releases with rebar3 release in side-by-side versioned directories so rollback switches to the prior release and restores its matching configuration backup. Hot code upgrade remains a stretch goal. Lifecycle reference: docs/project-plan.md section 9.11.
```

### F12 — S6a proxy mode with screening and validation

```
/speckit-specify Add proxy agent behaviour for S6a/S6d, selectable per application and realm instead of relay. In proxy mode the node inspects each request, applies per-roaming-partner screening, and can then forward, modify or reject it. The identifiers and AVPs each role may add, change or remove are exactly those in the protocol behaviour reference: in relay mode only what RFC 6733 requires of relays; in proxy mode additionally the modifications defined by configured policy (topology hiding from F14, screening actions), each of which is logged at debug level; Proxy-Info AVPs are preserved and returned in answers. Screening rules per partner, following the categories of GSMA FS.19 and the DEA role in GSMA IR.88: allowed origin realms, allowed Application-Ids, allowed command codes, and the action for a rejected message (answer with a configured Result-Code, or discard). Anti-spoofing: a request received from a partner's connection whose Origin-Realm is not among the realms configured for that partner is screened out. Messages are validated against the S6a/S6d dictionary; each peer has an optional `validation_mode` (`strict` by default, or `non_strict`). Strict mode preserves validator rejection. Non-strict mode logs and may forward safely decoded messages rejected by application validation, including correlated answers; it does not relax decoding, correlation, admission, screening, routing eligibility or loop protection. This is an explicit interoperability exception, not standards compliance. Screening rules are part of runtime configuration. Log events: request screened out (partner, rule, action), Origin-Realm spoofing detected, request failed validation, and tolerated validation (safe peer and AVP identifiers only). Alarm: none new. Acceptance: a ULR from an allowed partner is proxied with only the permitted changes; a ULR from a realm not allowed for that partner is rejected with the configured action; a request with a spoofed Origin-Realm is screened out; a strict-mode request missing a mandatory AVP is answered with the correct error; non-strict mode forwards a safely decoded validator-rejected message with a warning but never forwards undecodable input; fuzzed malformed messages never crash the node or bypass independent authorization/routing guards.
```

```
/speckit-plan The agent now decodes S6a/S6d messages, so it loads the TS 29.272 dictionary from F3. Build an explicit request pipeline: decode, validate, admit, screen, route, act (forward, modify, reject, discard); each stage is a pure function over the request and the configuration snapshot where possible, so it can be unit-tested and property-tested. Use the error information OTP diameter reports on decode to build RFC 6733 error answers. Build proxy behaviour on the proxy and resend options of handle_request/3 (documented in diameter 2.5.2). Harden the service against malicious peers with incoming_maxlen (discard oversized messages) and string_decode set to false (keep OctetString-derived values as binaries, avoiding large copies between processes); diameter_app callbacks must expect binaries. Use OTP 29's is_integer/3 guard for range checks on AVP values and result-code classes. Screening rules are compiled into the persistent_term snapshot by opendsc_config. PropEr properties for rule matching (no allowed message is rejected, no disallowed message passes) and a fuzzing property that generates malformed messages from the dictionary. A modification audit in tests compares forwarded messages with received ones and fails on any change not allowed for the role. Protocol behaviour reference: docs/project-plan.md section 9.6.
```

F12 refinement: When `partners` is empty, the default is allow-all only for
equal, finite, nonempty inbound-origin and explicit outbound-destination realm
sets with enabled route candidates, compared by case-insensitive exact realm
identity. Asymmetric, empty, missing/indeterminate or unbounded topology
remains default-deny. Configured partner policies infer allow-all only for
their own equal nonempty realm sets; explicit `allow_all` remains scoped to
that partner/realm relationship. Accept documented case-insensitive
Application-Id and S6a/S6d command names while retaining unsigned numeric and
decimal-string compatibility; resolve command names within the configured
Application-Id and dictionary context. The S6a/S6d command names are
ULR/CLR/AIR/IDR/DSR/PUR/RSR/NOR (316-323 respectively). These are F12
requirements; they do not imply production dictionary or acceptance status.
Each peer also has an optional `validation_mode`: `strict` by default or
`non_strict`. Non-strict logs and may pass safely decoded S6a/S6d messages
rejected by application validation, while retaining decoding, correlation,
admission, screening, route and loop guards. Peer validation-mode
configuration and request/answer handling are implemented; production
dictionary and broader standards/acceptance gates remain open.

### F13 — Edge middleware with in-node backends

```
/speckit-specify Allow the node to act as edge Diameter middleware for backend applications running in the same release. A backend is bound by configuration to a local Diameter identity and one or more applications; the node advertises those applications in capabilities exchange under that identity and delivers matching requests to the backend after the full edge layer (admission, screening, validation, overload control) has run. Backends answer with a message, a Result-Code or an Experimental-Result, and can originate requests toward the network through the same routing as relayed traffic. If a backend fails or exceeds its configured deadline, the node answers on its behalf with DIAMETER_UNABLE_TO_COMPLY or DIAMETER_TOO_BUSY. Duplicate handling, in this role only: requests are correlated by Origin-Host and End-to-End Identifier whether or not the T flag is set, since the T flag is only a hint of retransmission; a duplicate that arrives while the original is still being processed is not delivered again and receives the original's answer when it is ready; a duplicate of a completed request receives the stored answer within a configurable duplicate window that does not exceed the four-minute End-to-End Identifier uniqueness period of RFC 6733; after the window a request is treated as new. Each backend binding states whether duplicate handling is enabled and whether the backend also performs application-level duplicate detection (for example with CC-Request-Number). The duplicate store is bounded in size, evicts the oldest entries when full, and does not survive restart, which is documented. Log events: request delivered, backend answered, backend failed, backend deadline exceeded, duplicate joined to in-flight request, duplicate answered from store, duplicate store eviction, backend-originated request sent. Alarm: backend failing (major), raised when timeouts or crashes exceed a configured rate, cleared when the rate falls below the clear threshold. Acceptance: the existing test HSS is reimplemented as a backend, serves Update-Location and Authentication-Information through the node, rejects an unknown IMSI with Experimental-Result 5001 (Vendor-Id 10415), and originates a Cancel-Location-Request to the test MME; a retransmitted ULR arriving while the original is in progress reaches the backend once and both receive the same answer.
```

```
/speckit-plan Define the opendsc_backend behaviour with handle_request(Command, Message, Context) returning {answer, Message} | {result, ResultCode} | {experimental_result, VendorId, Code}, and the outbound API opendsc:request(LocalIdentity, Application, Command, Message, Opts). Messages are maps (OTP diameter decode_format map); verify the exact message shape and grouped AVP representation against the OTP documentation before fixing the contract. One diameter service per hosted local identity. If request handling is distributed with diameter_dist:route_session/2, the baseline must include diameter 2.7.2 or later (OTP 29.0.4+), which fixes a loop and a crash on zero-length AVPs. The callback runs in a monitored process with a timer derived from the configured deadline. Duplicate handling: an ETS in-flight table keyed by {Origin-Host, End-to-End Identifier} holding waiting callers, and a completed table holding answers with expiry; both behind the storage behaviour, with a size limit. Backends are separate OTP applications in the release; opendsc resolves backend modules from configuration at start-up (existing atoms only), checks they implement opendsc_backend, and refuses to start that service otherwise. References: docs/project-plan.md sections 9.4 and 9.8.
```

### F14 — Topology hiding

The increment refinement is in [docs/increments/F14.md](increments/F14.md);
the specification is [specs/014-topology-hiding/spec.md](../specs/014-topology-hiding/spec.md);
the completed plan, research, data model, protocol contract, and validation guide
are in [specs/014-topology-hiding/](../specs/014-topology-hiding/); the scheme
decision is [ADR-0016](adr/0016-f14-topology-hiding-pseudonyms.md). Implementation
has not started.

```
/speckit-specify Add topology hiding for traffic toward roaming partners, per GSMA IR.88. Transformation rules are defined per application and direction and cover every identity-bearing AVP: on egress Origin-Host, Route-Record, Proxy-Host inside Proxy-Info, Error-Reporting-Host, and Session-Id values whose leading part is an internal host; on ingress Destination-Host and transformed Session-Id values; plus application-specific AVPs carrying host names, identified from each technical specification and listed in the rules. Pseudonyms are deterministic, reversible and valid Diameter identities, and carry a key identifier so keys can rotate: old keys remain available for decoding during a configurable retention period that is longer than the time a partner may keep a host name (a partner's HSS can keep an MME host name for days). Key generation, storage, rotation, backup and recovery are documented; losing all copies of a key makes its pseudonyms unresolvable, which the documentation states. Restoring a pseudonym works after a node restart, including for server-initiated requests such as Cancel-Location and Insert-Subscriber-Data addressed to a hidden MME. A pseudonym that cannot be resolved causes the request to be answered with DIAMETER_UNABLE_TO_DELIVER. Loop detection keeps working for the node's own identity. Hiding is enabled per partner in the runtime configuration. Log events: identity hidden (debug), pseudonym resolved (debug), pseudonym unresolvable, key rotated. Logs record both the internal host and its pseudonym for operators; keys never appear in logs. Alarm: pseudonym resolution failing (major), raised when unresolvable pseudonyms exceed a configured rate. Acceptance: a partner never sees an internal host name in any AVP during attach, location update and cancel-location flows; a CLR addressed to a pseudonym reaches the correct internal MME after a node restart and after a key rotation.
```

```
/speckit-plan Compare two schemes and justify the choice in an ADR: deterministic authenticated encryption (AES-SIV, RFC 5297; check whether OTP crypto supports it) with the ciphertext encoded as DNS-safe base32 labels of at most 63 characters, or keyed HMAC pseudonyms with a persisted mapping table behind the storage behaviour and included in backups. Pseudonym format: <key-id label>.<encoded labels>.<partner-facing realm>. Key material in files referenced from the bootstrap configuration, with restrictive permissions, never logged or exported in clear. Rules per application kept in configuration, starting with S6a/S6d; derive the application-specific host-bearing AVPs from TS 29.272 and record them. Egress hide and ingress restore are pipeline stages. Wireshark checks and an automated leak test (search every forwarded message for internal host names) on every Common Test flow.
```

### F15 — Elixir management API and CLI

```
/speckit-specify Add a management interface for operators: a REST API and a command-line tool covering peers (list with live status, add, remove), the routing table, screening and topology-hiding policies, backend bindings, configuration versions (list, view, roll back), alarms (list active, view history, acknowledge), backup and restore, and liveness and readiness. All changes go through the core's configuration manager, so validation, rollback, persistence and logging behave exactly as in F10. Cold changes are reported as requiring a restart. Access requires authentication with a per-user token over TLS and is authorized by role: viewer (read only), operator (acknowledge alarms, start packet captures, roll back to a previous configuration) and administrator (all changes, unmasked captures, key operations). Every change and every privileged action is written to an audit log (who, what, when, configuration version, result). The API is described by an OpenAPI document and returns errors as problem details. Log events: management request (user, role, operation, result), authorization denied. Alarm: none new. Acceptance: every operation available through the core's Erlang API is available through REST and the CLI with the same results; each role can perform exactly its permitted operations; every change appears in the audit log.
```

```
/speckit-plan Create an Elixir 1.20.x Mix application in the same repository that depends on opendsc as a path dependency (rebar3 project). HTTP with Plug and Bandit over TLS; JSON with Elixir's built-in JSON module; OpenAPI 3.1 document (JSON) maintained alongside the router; errors per RFC 9457. Tokens stored hashed; roles in the operational configuration; the audit log is a separate structured log stream with its own retention. The CLI is a thin client over the REST API (Mix release command or escript) using OptionParser, whose errors list the available options since Elixir 1.19. Logging uses the core's OTP logger handler and JSON formatter configuration, no Logger backends. The Elixir layer calls only the documented opendsc API. ExUnit for the HTTP layer with tests per role, asserting on the JSON log events with ExUnit.CaptureLog and its :formatter option (Elixir 1.20); Common Test remains the source of truth for the core. Update the release so the Elixir application is included and started after opendsc, and add the Elixir steps to CI: mix format --check-formatted, mix compile --warnings-as-errors, mix test --cover --warnings-as-errors, Dialyzer through dialyxir (Elixir 1.20 infers and checks types but has no user-written signatures yet, so Dialyzer stays), mix docs, mix deps.audit and mix hex.audit.
```

### F16 — REST backend interface for the middleware

```
/speckit-specify Allow backend applications running outside the BEAM, in any language, to be served by the edge middleware through a REST interface. A backend binding can be of type module (in-node, as in F13) or REST. For a REST binding, the node delivers each request, after the full edge layer, as an HTTP POST with a JSON body to the backend's configured URL, and turns the JSON response into the Diameter answer (message, Result-Code or Experimental-Result). Backends originate Diameter requests (for example Cancel-Location-Request) by calling a REST endpoint on the node and receive the Diameter answer in the HTTP response. The JSON representation of Diameter messages is a versioned public contract described by an OpenAPI document and complete for every case: AVPs keyed by dictionary name; grouped AVPs as nested objects; repeated AVPs as arrays in received order; an AVP that the dictionary allows only once but appears more than once is rejected before delivery with DIAMETER_AVP_OCCURS_TOO_MANY_TIMES; AVPs whose position the dictionary fixes are placed correctly by the node when encoding; 64-bit integers as strings; OctetString values as base64; addresses and times as text; unknown AVPs preserved in a separate list with code, vendor, flags and raw data, while an unknown AVP with the M flag is answered with DIAMETER_AVP_UNSUPPORTED before reaching the backend. Idempotency: each delivery carries a stable request identifier derived from Origin-Host and End-to-End Identifier, so a backend can recognise redelivery; the node redelivers to another instance only for applications configured as safe to retry; backend-originated requests accept an idempotency key and the node sends at most one Diameter request per key within a configured window. Versioning: the major version is in the path; within a major version only additive changes are allowed; consumers ignore unknown fields; deprecations are announced at least one minor release ahead; each supported version has contract tests. HTTP errors, timeouts and invalid responses count as backend failures, so deadlines, error answers and the backend-failing alarm behave exactly as for in-node backends. A REST binding can list several backend instances; requests of the same Diameter session always reach the same instance. Connections in both directions use TLS and are authenticated (mutual TLS or bearer token); authentication material in messages travels only over these connections and is never logged. Errors returned by the node's endpoint use problem details. Log events: backend HTTP request sent (instance, status, latency), backend HTTP error, backend-originated REST request received (caller, command, result), idempotent replay detected. Alarm: backend unreachable (major), raised when health checks to all instances of a REST binding fail, cleared when one instance is healthy again. Acceptance: an HTTP test backend implemented as a standalone service serves Update-Location and Authentication-Information through the node, rejects an unknown IMSI with Experimental-Result 5001 (Vendor-Id 10415) and originates a Cancel-Location-Request through the REST endpoint; the same Common Test flows pass as with the in-node test HSS; contract tests cover repeated, unknown and mandatory-unknown AVPs and idempotent replay.
```

```
/speckit-plan Implement the REST adapter as a separate OTP application in Elixir that implements the opendsc_backend behaviour, so opendsc is unchanged. Outbound HTTP with Finch (HTTP/2, connection pools per backend instance); inbound endpoint with Plug and Bandit on its own listener and port, separate from the management API of F15. A JSON codec module converts OTP diameter map messages to and from the JSON contract using dictionary type and occurrence information; it reads mandatory AVPs with Map.fetch!/2 so Elixir 1.20's map typing catches missing keys at compile time, and relies on protocol type checking (Elixir 1.19) to flag values the JSON encoding protocol cannot encode; StreamData or PropEr round-trip properties for every Diameter data type and for repeated and unknown AVPs. Instance selection by consistent hashing of Session-Id. The HTTP timeout is derived from the context deadline minus a safety margin, so the core's deadline always fires last. Idempotency keys stored with expiry behind the storage behaviour. Periodic health checks per instance drive the backend-unreachable alarm through opendsc_alarm. Maintain the OpenAPI 3.1 document (JSON) in docs/api/ and add contract tests per supported version. The inbound endpoint calls only the documented opendsc:request API. Contract details: docs/project-plan.md section 9.4.
```

### F17 — Observability

```
/speckit-specify Add metrics, packet capture export and tracing, with privacy and cardinality rules. Metrics: requests and answers per configured peer, application, command and result-code class; answer latency; peer state; active alarms per severity; configuration version. Metric labels use only bounded value sets taken from configuration; traffic from unknown sources is aggregated under a single label value; no subscriber identifier, Session-Id or network-supplied host name is ever a label. Metrics are exposed for Prometheus scraping. Packet capture: Diameter messages handled by the node can be written to a pcap file that Wireshark decodes natively, enabled per peer and time-limited; authentication material is always replaced by zero bytes of the same length; subscriber identifiers are masked unless an administrator explicitly enables unmasked capture for a limited time, which is audited; capture files have a retention period and are deleted automatically. Tracing: each request produces a trace covering edge-layer stages, routing decision and relay, proxy or backend handling; trace attributes contain no subscriber identifiers, and Session-Id appears only as a hash; trace identifiers appear in the related log events. Log events: capture started, capture stopped, capture deleted. Alarm: none new. Acceptance: no metric series is created from network-supplied values; a capture of an Authentication-Information exchange contains no authentication vector; traces contain no IMSI.
```

```
/speckit-plan Build on the telemetry events emitted since F3. Metrics with telemetry_metrics and a Prometheus exporter (PromEx or telemetry_metrics_prometheus_core) in the Elixir layer, with label values validated against the configuration snapshot. pcap export: capture raw Diameter binaries in the diameter callbacks, re-encode with sensitive AVPs redacted using dictionary information, and write records with synthetic IPv4 and SCTP or TCP headers so Wireshark's Diameter dissector applies; consider pcapng for per-packet comments. Tracing with OpenTelemetry (opentelemetry_api in the Erlang core, SDK and exporter configured in the release); add trace_id and span_id to the logger metadata. Label peer, backend and manager processes (proc_lib:set_label/1 in Erlang, read with Process.get_label/1 in Elixir 1.20) so observability tools identify them. Tests assert the absence of sensitive data in captures, traces and metrics. Privacy rules: docs/project-plan.md section 9.10.
```

### F18 — S13/S13' equipment identity check

The pre-spec refinement brief is [docs/increments/F18.md](increments/F18.md).
The specification is
[specs/018-s13-equipment-check/spec.md](../specs/018-s13-equipment-check/spec.md);
its requirements-quality checklist is
[specs/018-s13-equipment-check/checklists/requirements.md](../specs/018-s13-equipment-check/checklists/requirements.md).
Implementation and deployment acceptance have not started.

```
/speckit-specify Add the S13 and S13' interfaces of 3GPP TS 29.272 (MME or SGSN to the Equipment Identity Register, ME Identity Check with ECR/ECA) in relay, proxy and middleware roles, routed inside the home network with the routing model of F6. The IMEI and IMEISV carried in ECR are subscriber-sensitive data and are masked in logs, traces and captures. In the middleware role, an EIR backend answers with an Equipment-Status (whitelisted, blacklisted or greylisted). Log events and alarms follow the existing routing events. Acceptance: an ECR from a test MME reaches a test EIR through the node and the ECA returns to the MME; with the middleware role, a test EIR backend answers; no IMEI appears unmasked in logs or captures.
```

```
/speckit-plan Extend the TS 29.272 Release 19 dictionary of F3 with the S13 application (Application-Id 16777252, Vendor-Id 10415), using indirect_inherits where AVPs come through several dictionary levels. Declare Terminal-Information, IMEI and Software-Version with the subscriber-identifier sensitivity class. Test peers: MME, SGSN and EIR on OTP diameter, plus an in-node EIR backend for the middleware role.
```

### F19 — Cx (IMS CSCF to HSS)

The [F19 refinement brief](increments/F19.md) records the Cx-only scope, deployment boundaries and open questions. The [draft feature specification](../specs/019-cx-ims-interface/spec.md) and its [requirements checklist](../specs/019-cx-ims-interface/checklists/requirements.md) retain the outstanding verification items. Implementation and deployment acceptance have not started.

```
/speckit-specify Add the Cx interface of 3GPP TS 29.228 and TS 29.229 in relay, proxy and middleware roles, inside the home network, using the F6 routing model. Cx connects the I-CSCF and S-CSCF to the HSS (UAR/UAA, SAR/SAA, LIR/LIA, MAR/MAA, RTR/RTA, PPR/PPA); HSS-initiated requests (RTR, PPR) are routed to the authorized S-CSCF named in Destination-Host. Dx is out of F19 scope. Private and public user identities are subscriber identifiers; authentication material is never logged or captured in clear. Acceptance: registration, location query and HSS-initiated RTR/PPR flows pass between synthetic CSCFs and HSS through the node; a test middleware HSS backend answers; sensitive data is protected in logs and captures.
```

```
/speckit-plan Verify and pin the TS 29.229 Release 19 dictionary (Cx Application-Id 16777216, Vendor-Id 10415), including indirect_inherits for shared 3GPP AVPs where needed. Classify SIP-Auth-Data-Item, SIP-Authenticate, SIP-Authorization, Confidentiality-Key and Integrity-Key as authentication material; User-Name and Public-Identity as subscriber identifiers; and subscriber profiles and other sensitive AVPs. Test peers: I-CSCF, S-CSCF and HSS on OTP diameter, plus an in-node HSS backend for middleware. Verify Stage-2 flows against a pinned TS 23.228 version.
```

### F20 — Sh (application server to HSS)

The [F20 refinement brief](increments/F20.md) records the Sh-only scope,
accepted decisions, dependencies, and verification items. The
[specification](../specs/020-sh-ims-interface/spec.md), plan, and task list
are prepared. Synthetic relay, proxy, middleware and persisted-capture checks
have passed; implementation and full acceptance remain in progress.
Dh, SLF, and Ph functionality are out of F20 scope. F17's separate
privacy-safe capture acceptance remains an external prerequisite.

```
/speckit-specify Add the Sh interface of 3GPP TS 29.328 and TS 29.329 Release 19 in relay, proxy and middleware roles inside the home network. Support UDR/UDA, PUR/PUA, SNR/SNA and PNR/PNA. The HSS owns subscriber and subscription state; OpenDSC routes PNR to its mandatory Destination-Host, allowing only configured and authorized intermediate agents while preserving that destination. A configured in-node HSS backend answers UDR, PUR and SNR and can originate PNR through the existing F13 request API. Do not add node-owned Sh subscription state. Dh, SLF and Ph are out of scope. Use the reviewed core AVP set; defer optional extensions without silently stripping optional AVPs in relay/proxy. User-Data is never exposed in logs, traces, metrics or exports and is redacted in every node-managed capture mode; Public-Identity and MSISDN are masked in logs and traces and in default captures, with F17's explicit, time-limited, audited exception for unmasked identifier capture only. Authentication material is never exposed in clear. Reuse existing events and alarms. F20 depends on F19 and F17 for privacy-safe capture acceptance. Acceptance: all four procedures pass in relay, proxy and middleware roles between synthetic peers; backend-originated PNR returns PNA to the backend; no request reaches a forbidden application server; actual F17 captures prove User-Data redaction and identifier masking.
```

```
/speckit-plan Review and implement the TS 29.329 Release 19 Sh dictionary (Application-Id 16777217, Vendor-Id 10415; UDR/PUR/SNR/PNR command codes 306-309) against the pinned TS and OTP 29.1.2 compiler, using indirect_inherits for shared Cx AVPs only when verified. Declare User-Data as subscriber-profile content, Public-Identity and MSISDN as subscriber identifiers, and inventory nested/grouped AVPs before implementation. Use existing F6 routing, F10 configuration, F12 screening and F13 backend APIs; do not introduce Sh-specific configuration or node-owned subscription state. Verify HSS-originated PNR preserves mandatory Destination-Host through explicitly authorized intermediates. Reuse existing safe event/alarm contracts. Test each procedure in relay, proxy and middleware roles with synthetic application-server and HSS peers and an in-node test HSS backend. Require real F17 capture/trace evidence, fail-closed redaction tests, denied-target assertions, and the pinned Linux acceptance gates.
```

### F21 — SLg (GMLC to MME, location services)

Draft texts: refine this feature (section 5) before running them.

```
/speckit-specify Add the SLg interface of 3GPP TS 29.172 between the GMLC and the MME (Provide-Location PLR/PLA, Location-Report LRR/LRA) in relay, proxy and middleware roles. GMLC requests are routed to the MME named in Destination-Host; MME-initiated location reports are routed to the GMLC. Location estimates, velocity estimates and cell identities are location data: masked in logs, traces and captures. IMSI, MSISDN and IMEI are subscriber identifiers. Acceptance: a Provide-Location request from a test GMLC reaches a test MME and the answer with a location estimate returns; a Location-Report from the MME reaches the GMLC; no location estimate appears unmasked in logs or captures.
```

```
/speckit-plan Dictionary for TS 29.172 Release 19 (SLg Application-Id 16777255, Vendor-Id 10415), using indirect_inherits for shared 3GPP AVPs. Declare Location-Estimate, Velocity-Estimate, ECGI and other cell or area identities with the location sensitivity class. Test peers: GMLC and MME on OTP diameter, plus an in-node GMLC or MME backend for the middleware role. Stage-2 flows from TS 23.271.
```

### F22 — SLh (GMLC to HSS, location services routing)

Draft texts: refine this feature (section 5) before running them.

```
/speckit-specify Add the SLh interface of 3GPP TS 29.173 between the GMLC and the HSS (LCS-Routing-Info RIR/RIA), used by the GMLC to find the node currently serving a subscriber before sending SLg requests, in relay, proxy and middleware roles, inside the home network. IMSI and MSISDN are subscriber identifiers; the serving-node identities returned in RIA are internal topology and are never exposed beyond the home network. Acceptance: an LCS-Routing-Info request from a test GMLC reaches a test HSS and the answer naming the serving MME returns; the GMLC then reaches that MME over SLg (F21) through the node.
```

```
/speckit-plan Dictionary for TS 29.173 Release 19 (SLh Application-Id 16777291, Vendor-Id 10415), using indirect_inherits for shared 3GPP AVPs. Test peers: GMLC and HSS on OTP diameter, combined with the SLg test peers of F21 for an end-to-end location flow, plus an in-node HSS backend for the middleware role.
```

### F23 — Gy/Ro online charging

Draft texts from the earlier plan: refine this feature (section 5) before running them.

```
/speckit-specify Add online charging interfaces: Gy and Ro (3GPP TS 32.299 on top of the Diameter Credit-Control Application, RFC 8506) in relay, proxy and middleware roles. The node routes each credit-control session with affinity and honours Destination-Host: requests that name the OCS that answered the initial request go to that OCS. The node never moves a credit-control session to another OCS on its own initiative. Failover is the credit-control client's decision under RFC 8506: when the client retransmits to an alternate OCS, which it may do only when the server indicated CC-Session-Failover FAILOVER_SUPPORTED, the node routes the request as addressed and preserves the T flag. When a request carries no Destination-Host and the session's OCS is unavailable, the node selects an alternate OCS only if the session's answers indicated FAILOVER_SUPPORTED; otherwise it answers DIAMETER_UNABLE_TO_DELIVER so the client applies its Credit-Control-Failure-Handling. Whether a session can actually continue on an alternate OCS depends on that OCS having the session context, which is a property of the OCS deployment, not of the node; this is stated in the documentation. In the middleware role, OCS backends perform duplicate and out-of-sequence detection with CC-Request-Number, and the node's duplicate handling complements it. Log events: credit-control session routed, client failover routed, failover refused (FAILOVER_NOT_SUPPORTED). Alarm: none new beyond peer and realm alarms. Acceptance: initial, update and termination requests of a session reach the same OCS; a retransmission with the T flag addressed by the client to an alternate OCS is routed there; with FAILOVER_NOT_SUPPORTED and the OCS unavailable, the node answers DIAMETER_UNABLE_TO_DELIVER and never reroutes.
```

```
/speckit-plan Check whether OTP's bundled credit-control dictionary can be inherited and extended for RFC 8506 and TS 32.299 (with indirect_inherits where AVPs come through several levels), otherwise write the dictionary. This is the first stateful interface, so routing affinity is introduced here: affinity entries record the selected OCS and the CC-Session-Failover value learned from the answers, behind the storage behaviour, removed at session termination or timeout. Test peers: a local synthetic Gy client that implements RFC 8506 failover behavior, and two OCS fixtures; verify the required behavior with local synthetic tests. An independent implementation may provide optional external evidence.
```

### F24 — SWx/S6b/SWm/SWd (3GPP EPS AAA interfaces)

Draft texts from the earlier deferred entries: refine this feature (section 5) before running them.

```
/speckit-specify Add the SWx, S6b, SWm and SWd interfaces of 3GPP TS 29.273 between their respective peers, in relay, proxy and middleware roles. SWx carries authentication vectors; S6b and SWm include roaming cases via SWd; SWm carries EAP payloads; SWd is the roaming leg between the 3GPP AAA proxy and server and crosses the network border, so DEA screening and topology hiding apply. Authentication vectors and EAP payloads are authentication material. Log events and alarms follow the existing peer and routing events. Acceptance: SWx authentication-vector exchanges complete through the node, and no authentication vector appears in logs or captures; S6b PGW registration completes through the node, including the roaming variant; an untrusted Wi-Fi attach's SWm Diameter-EAP exchange completes through the node, including the roaming variant, and no EAP payload appears in logs or captures; a roaming variant of the untrusted Wi-Fi attach flow completes over SWd, with border screening and topology hiding applied.
```

```
/speckit-plan Refine the TS 29.273 dictionary requirements using the applicable shared AVPs from RFC 4072, RFC 7155, RFC 5779 and RFC 5778, and check which OTP bundled dictionaries can be inherited. Mark EAP-Payload and authentication-vector AVPs with the authentication-material sensitivity class. Refine SWd's border behavior and dictionary requirements. Synthetic test peers include an ePDG, PGW, 3GPP AAA server, AAA proxy and HSS.
```

### F25 — Gx/Rx/S9 with PCRF session binding

Draft texts from the earlier plan: refine this feature (section 5) before running them.

```
/speckit-specify Add policy interfaces and the proxy DRA function of 3GPP TS 29.213. Support Gx (TS 29.212), Rx (TS 29.214) and S9 (TS 29.215) in relay, proxy and middleware roles. Binding procedures are derived from TS 29.213 clause by clause, and the plan cites the clause for each case rather than assuming behaviour. Requirements known up front: the binding key includes the UE IPv4 address or IPv6 prefix together with the PDN (APN) because private IPv4 ranges overlap between PDNs, plus the IMSI when present; an Rx request carrying a full IPv6 address matches the bound IPv6 prefix; a binding is created when the PCRF accepts the Gx session establishment and removed when the Gx session terminates, when a session timeout expires, or when the PCRF aborts the session, with periodic cleanup of orphaned bindings; Rx sessions are routed to the PCRF of the matching binding; S9 bindings for roaming follow TS 29.213 and TS 29.215; the handling of requests for which no binding exists follows the specification. The redirect DRA is out of scope. Application sessions, routing affinity and bindings are kept separate as in the state model. S9 crosses the network border, so DEA screening and topology hiding apply to it. Log events: binding created, binding removed (with reason), binding not found, binding conflict, orphaned binding cleaned up. Alarm: binding store high watermark (warning, then major). Acceptance: a full sequence of Gx session establishment, Rx session for the same UE, Gx modification and termination is routed to the same PCRF, and the binding disappears after termination; two UEs with the same private IPv4 address in different APNs are bound to their own PCRFs.
```

```
/speckit-plan Before coding, produce a binding procedure table from TS 29.213 Release 19 (clause, trigger, binding action, routing decision, error handling) and review it as part of /speckit-clarify. Dictionaries for TS 29.212, 29.214 and 29.215, using the indirect_inherits option of diameter_make:codec/2 (diameter 2.6) for AVPs inherited through several dictionary levels. Gx sessions reuse the routing affinity mechanism introduced in F23. The binding store implements the storage behaviour (ETS) with indexes on {UE IPv4, APN}, IPv6 prefix with longest-prefix match, IMSI plus APN, and Gx Session-Id. Test peers: local synthetic PCEF, AF (P-CSCF) and two PCRF fixtures, so binding decisions are observable; verify required behavior with local tests. An independent PCRF may provide optional external evidence. PropEr properties: every message of a bound session reaches the same PCRF; bindings are removed exactly once; overlapping addresses in different APNs never share a binding. State model: docs/project-plan.md section 9.7.
```

### F26 — DOIC overload control

The pre-specification refinement brief is [docs/increments/F26.md](increments/F26.md).

```
/speckit-specify Add Diameter overload control per RFC 7683, including the agent overload extension and peer overload report of RFC 8581. The node advertises and negotiates overload control support, honours overload reports received from peers by reducing traffic toward them, and reports its own overload to peers when local admission thresholds are exceeded. Log events: overload report received, overload report sent, abatement applied, abatement ended. Alarms: peer overloaded (major), local overload (major), each cleared when the condition ends. Acceptance: an overload report from the test HSS reduces traffic toward it by the requested amount for its validity period, then traffic returns to normal.
```

```
/speckit-plan Use the DOIC dictionary shipped with OTP (diameter_gen_doic_rfc7683) through the avp_dictionaries service or transport option, which exists precisely so that DOIC AVPs can be piggybacked on any application's messages; no OC-* AVPs need to be written. Consider OTP 28 priority messages so overload control messages bypass traffic queues. Implement the loss abatement algorithm first; rate-based abatement (RFC 8582) and DRMP (RFC 7944) remain optional. Abatement state per peer in ETS; the routing stage consults it before selecting a peer.
```

### P1 — Multi-application layout and catalogue ownership

The pre-specification refinement brief is [docs/increments/P1.md](increments/P1.md).
The specification-order recovery and maintainer acceptance are recorded in the
increment; the reconciled design plan is recorded in
[specs/032-application-catalogue-split/plan.md](../specs/032-application-catalogue-split/plan.md).

```
/speckit-specify Let each application register its own log events and alarm types instead of keeping one mixed catalogue. Define nexgen_log_events (events/0) and nexgen_alarm_defs (alarms/0). Platform events (node.*, alarm.*) and alarm types (memory_high, disk_almost_full, configuration_persistence_failed, configuration_last_known_good) stay in the platform. Diameter events (diameter.*, backend.*, topology.*) and the ten Diameter alarm types move to Diameter modules. Event names, fields, levels, alarm types, severities and clear rules do not change. A duplicate registration is a startup error.
```

```
/speckit-plan Implement the application-owned event and alarm registrations defined in docs/increments/P1.md and specs/032-application-catalogue-split/spec.md. Define nexgen_log_events and nexgen_alarm_defs behaviors with definitions/0; load only fixed owner-local event_providers and alarm_providers application-environment lists, and submit plain data to platform table builders. Keep legacy merged accessors backed by a checked generated compatibility snapshot so they work before startup without platform-to-Diameter calls; runtime behavior uses validated registration tables. Fail startup before readiness for duplicate or missing registrations. Preserve all event fields, levels, names, sensitivities, alarm types, severities, identity rules and raise/clear semantics. Generate complete owner-identifiable catalogues and the compatibility snapshot. No protocol, logging, alarm-transition, product configuration, privacy, dependency or durable-format behavior changes. Version and migrate the alarm-store state with code_change/3; classify deployment as a rolling restart. Use focused tests plus the Build-phase fast checks.
```

## 9. Design reference

### 9.1 Configuration

| Data                                                                                         | Changes when           | Store                                                                       | Change class                                |
| -------------------------------------------------------------------------------------------- | ---------------------- | --------------------------------------------------------------------------- | ------------------------------------------- |
| Local identity, listen addresses, transports, certificate paths, API port, os_mon thresholds | Rarely                 | Release configuration (`sys.config` / `runtime.exs`), environment overrides | Cold (restart)                              |
| Peers                                                                                        | Operator action        | JSON file → config manager                                                  | Warm (`add_transport` / `remove_transport`) |
| Named Diameter timer profiles                                                               | Operator action        | JSON file → config manager                                                  | Warm for referencing peers; otherwise configuration-only |
| Realm routes, screening, topology hiding, backend bindings, log levels                       | Operator action        | JSON file → `persistent_term` snapshot                                      | Hot (snapshot swap)                         |
| Peer status, peer registry, abatement state                                                  | Network events         | ETS (`read_concurrency`)                                                    | —                                           |
| Session bindings, duplicate cache                                                            | Per session or request | ETS behind the storage behaviour                                            | —                                           |

Rules:

- JSON, not YAML: YAML 1.1 implicit typing turns `mnc: 001` into `1`.
- Change sequence: validate → prepare (compile snapshot, check resources) → apply (publish snapshot, warm actions, each recorded for compensation) → persist (temporary file, fsync, rename) → log `config.applied` with the version. A failed apply step compensates the completed ones and returns to the previous version; a failed persist keeps the change running, reports it as not persisted and raises an alarm.
- The last N versions and a last-known-good copy are kept; start-up falls back to last-known-good if the current file is invalid. Each release explicitly documents supported `schema_version` values and rejects unsupported or obsolete formats. The initial F10 deployment is fresh provisioning with schema 1; determine and document compatibility for optional timer-set fields and subsequent N/N-1 releases before implementation rather than assuming migration.
- F10 may define named `diameter_timer_sets` with optional Tc, Tw, Capx and outgoing-DPR DPA overrides; peers may select a set. Missing assignments or fields retain current bootstrap global timers and existing validation. A change to a referenced set is a warm fan-out to its peers: retire old transports under their old timers, start replacements with candidate timers, and report disruption/compensation outcomes without promising restoration of old sockets or in-flight requests. Capx selection is based on configured transport/endpoint before its deadline starts, not on peer identity learned after CER. Application request timers, incoming-DPR closure grace, and SCTP heartbeat/RTO are separate.
- F12 partner-screening default is allow-all only for a finite, nonempty, symmetric realm relationship; asymmetric, empty, missing/indeterminate or unbounded topology is default-deny. Configured policies and overrides remain partner/realm scoped. Application-Id and S6a/S6d command names are accepted alongside numeric and decimal-string forms; named commands resolve only within their application/dictionary context.
- For an empty partner-policy set, F12 infers partner-screening allow-all only when enabled inbound-origin realms equal the finite explicit destination-realm set with enabled outbound route candidates, using case-insensitive exact identity matching. Otherwise, including asymmetric, empty, missing/indeterminate or unbounded topology, the default is deny. A configured partner policy infers allow-all only from its own equal, nonempty realm sets; an explicit override is scoped to that partner/realm relationship.
- F10's shared Application-Id representation prefers documented case-insensitive names while retaining unsigned numeric values and decimal numeric strings. F12 accepts named S6a/S6d commands only in the configured Application-Id/dictionary context, while retaining numeric command-code compatibility (ULR=316, CLR=317, AIR=318, IDR=319, DSR=320, PUR=321, RSR=322, NOR=323).
- One `persistent_term` key, one immutable snapshot, so a request never sees a half-applied change. `persistent_term` updates trigger a global scan of processes, which is fine for operator-driven changes and wrong for network-driven state.

Example peer entry:

```json
{
  "peers": [
    {
      "id": "ipx-partner-a",
      "description": "Roaming partner A via IPX",
      "diameter_host": "dea01.epc.mnc001.mcc001.3gppnetwork.org",
      "realm": "epc.mnc001.mcc001.3gppnetwork.org",
      "transport": "sctp",
      "addresses": ["10.10.1.10", "10.10.2.10"],
      "port": 3868,
      "applications": [16777251],
      "topology_hiding": true
    }
  ]
}
```

### 9.2 Structured log schema

The implemented F4 envelope is one JSON object with `ts` (UTC RFC 3339 with
six fractional digits), `level`, `event`, `node`, `service`, and fixed nested
objects: `local`, `peer`, `transport`, `state`, `reason`, `connection`, `msg`,
`impact`, and `details`. Fields unavailable at the event boundary are explicit
`null`; unknown fields and arbitrary OTP report content are omitted. The
[generated catalogue](operations/log-events.md) is authoritative for every
field's nested JSON path, meaning and sensitivity class, plus each event's
trigger and level. The schema contains no trace/span identifiers before F17.

The F3 `msg.session_id_hash` remains lowercase SHA-256 of Session-Id bytes;
raw Session-Id and application payload are never logged. IMSI/MSISDN/IP values
follow the mandatory masking classes in section 9.10. Log output is atomically
migrated; no legacy flat-field or numeric-timestamp compatibility mode exists.

Example:

```json
{
  "ts": "2026-10-30T14:02:11.482913Z",
  "level": "warning",
  "event": "diameter.peer.down",
  "node": "opendsc@dea01",
  "service": "opendsc",
  "local": {
    "origin_host": "dea01.epc.mnc001.mcc001.3gppnetwork.org",
    "origin_realm": "epc.mnc001.mcc001.3gppnetwork.org"
  },
  "peer": {
    "id": "hss-home-1",
    "origin_host": "hss01.epc.mnc001.mcc001.3gppnetwork.org",
    "origin_realm": "epc.mnc001.mcc001.3gppnetwork.org",
    "identity_source": "cea",
    "vendor_id": 10415,
    "product_name": "TestHSS",
    "applications": [16777251],
    "role": "initiator"
  },
  "transport": {
    "protocol": "tcp",
    "local_address": "10.0.1.5",
    "local_port": 40312,
    "remote_address": "10.0.1.20",
    "remote_port": 3868
  },
  "state": { "from": "suspect", "to": "down" },
  "reason": { "category": "connection_closed", "detail": null },
  "connection": { "uptime_ms": 8231000, "reconnect_attempt": 0 },
  "msg": { "route_peer_id": null, "session_id_hash": null },
  "impact": { "realms_without_route": ["home.example.net"] },
  "details": {}
}
```

### 9.3 Alarms

Flow: core code → `opendsc_alarm` API → SASL `alarm_handler` → `opendsc_alarm_handler` (forwards only) → `opendsc_alarm` manager (ETS, history, hysteresis). `os_mon` alarms take the same path.

Model (ITU-T X.733 / 3GPP TS 32.111-2): identity = alarm type + managed object; perceived severity (critical, major, minor, warning, cleared); event type (communicationsAlarm, qualityOfServiceAlarm, processingErrorAlarm, equipmentAlarm, environmentalAlarm); probable cause; specific problem; first raised, last changed, cleared; acknowledgement state and operator.

Rules: alarms are conditions and logs are events; every transition is logged; raise and clear thresholds differ (hysteresis); severity escalates in place; acknowledgement never clears; start-up grace period for peer and realm alarms; alarms are derived from current state and not persisted; history is a bounded ring buffer.

| Alarm                                      | Managed object       | Severity                   | Event type         | Raised when                                                           | Cleared when                                   | Feature |
| ------------------------------------------ | -------------------- | -------------------------- | ------------------ | --------------------------------------------------------------------- | ---------------------------------------------- | ------- |
| Peer down                                  | Peer                 | Major                      | Communications     | Down longer than debounce time                                        | Up and stable                                  | F5      |
| Realm unreachable                          | Realm                | Critical                   | Communications     | No available peer for a configured realm                              | A peer for the realm is up                     | F5      |
| Duplicate peer connection                  | Peer                 | Minor                      | Communications     | F1 rejects a second connection from an already-connected inbound peer | Configurable quiet interval without rejection  | F5      |
| Capabilities exchange failed               | Peer                 | Major                      | Communications     | CER rejected or no common application                                 | Successful CER/CEA                             | F5      |
| Memory high, disk almost full              | Node or disk mount   | Major                      | Environmental      | Raised by `os_mon`                                                    | Fresh valid sample at or below clear threshold | F5      |
| SCTP path down                             | Peer and path        | Minor                      | Communications     | Path lost, association alive                                          | Path restored                                  | F8      |
| TLS certificate expiring                   | Certificate          | Warning → major → critical | Processing error   | 30 days, 7 days, expired                                              | Certificate replaced                           | F9      |
| Configuration persistence failed           | Node                 | Major                      | Processing error   | Snapshot cannot be written                                            | Next successful write                          | F10     |
| Running from last-known-good configuration | Node                 | Major                      | Processing error   | Current configuration file invalid at start-up                        | A valid configuration is applied and persisted | F10     |
| Backend failing                            | Backend              | Major                      | Processing error   | Timeout or crash rate above threshold                                 | Rate below clear threshold                     | F13     |
| Backend unreachable                        | REST backend binding | Major                      | Communications     | Health checks to all instances fail                                   | One instance healthy                           | F16     |
| Binding store high watermark               | Node                 | Warning → major            | Quality of service | Store size above threshold                                            | Below clear threshold                          | F25     |
| Pseudonym resolution failing               | Partner              | Major                      | Processing error   | Unresolvable pseudonyms above a configured rate                       | Rate below clear threshold                     | F14     |
| Peer overloaded                            | Peer                 | Major                      | Quality of service | DOIC overload report received                                         | Report expires or is withdrawn                 | F26     |
| Local overload                             | Node                 | Major                      | Quality of service | Admission threshold exceeded                                          | Below clear threshold                          | F26     |

API sketch:

```erlang
opendsc_alarm:raise(diameter_peer_down, {peer, <<"hss-home-1">>}, major,
                #{reason => watchdog_timeout}).
opendsc_alarm:clear(diameter_peer_down, {peer, <<"hss-home-1">>}).
opendsc_alarm:active() -> [alarm()].
opendsc_alarm:history(N) -> [transition()].
opendsc_alarm:ack(AlarmKey, Operator) -> ok.
```

### 9.4 Backend integration

#### In-node: `opendsc_backend` behaviour

```erlang
-module(opendsc_backend).

-type message() :: map().   % decoded with OTP diameter's map format
-type context() :: #{local_identity := binary(),  % Origin-Host this backend answers as
                     application    := atom(),    % s6a, gx, gy ...
                     peer           := map(),     % same peer context as in the logs
                     session_id     => binary(),
                     deadline       := integer()}.% monotonic ms

-callback handle_request(Command :: atom(), message(), context()) ->
      {answer, message()}
    | {result, ResultCode :: pos_integer()}
    | {experimental_result, VendorId :: pos_integer(), Code :: pos_integer()}.
```

Outbound requests from backends (CLR, IDR, RAR):

```erlang
opendsc:request(LocalIdentity, Application, Command, Message, Opts)
    -> {ok, Answer :: message()} | {error, Reason}.
```

The middleware fills Origin-Host, Origin-Realm and Session-Id, builds Result-Code or Experimental-Result answers (3GPP errors such as 5001 go in Experimental-Result with Vendor-Id 10415), enforces the deadline (answers 5012 or 3004 on failure or timeout) and handles duplicate detection. Elixir backends declare `@behaviour :opendsc_backend`.

#### External: REST interface (F16)

The REST adapter is itself a `opendsc_backend` implementation, so everything above applies unchanged to REST backends.

| Direction         | Call                                                                                       | Success response                                            | Failure handling                                                                  |
| ----------------- | ------------------------------------------------------------------------------------------ | ----------------------------------------------------------- | --------------------------------------------------------------------------------- |
| Network → backend | `POST {base_url}/v1/{application}/{command}` with `context` and `message`                  | `200` with `answer`, `result_code` or `experimental_result` | HTTP error, timeout or invalid JSON → backend failure → node answers 5012 or 3004 |
| Backend → network | `POST /v1/requests` on the node with `local_identity`, `application`, `command`, `message` | `200` with the Diameter `answer`                            | RFC 9457 problem details (for example 504 when no answer arrives in time)         |

JSON mapping rules:

| Diameter type                             | JSON                                                                                 |
| ----------------------------------------- | ------------------------------------------------------------------------------------ |
| AVP                                       | Key = dictionary name (for example `"Visited-PLMN-Id"`)                              |
| Grouped                                   | Nested object                                                                        |
| Repeated AVP                              | Array                                                                                |
| Integer32, Unsigned32, Float32, Float64   | Number                                                                               |
| Integer64, Unsigned64                     | String (JSON numbers lose precision above 2^53)                                      |
| Enumerated                                | Number (names as an optional future extension)                                       |
| OctetString                               | Base64 string                                                                        |
| UTF8String, DiameterIdentity, DiameterURI | String                                                                               |
| Address                                   | IP address as text                                                                   |
| Time                                      | RFC 3339 string                                                                      |
| Unknown AVP                               | Entry in a separate `unknown_avps` list: `code`, `vendor_id`, `flags`, base64 `data` |

Contract rules:

- Repeated AVPs are arrays in received order. An AVP that the dictionary allows once but that appears more than once is rejected before delivery with DIAMETER_AVP_OCCURS_TOO_MANY_TIMES (5009).
- JSON objects are unordered; the node places fixed-position AVPs (such as Session-Id) where the dictionary requires when encoding, and keeps the order of repeated AVPs.
- An unknown AVP with the M flag set is answered with DIAMETER_AVP_UNSUPPORTED (5001) before reaching the backend; unknown AVPs without the M flag are passed in `unknown_avps`.
- Every delivery carries `context.request_id` (Origin-Host + End-to-End Identifier) so a backend can recognise redelivery; redelivery to another instance happens only for applications configured as safe to retry.
- Backend-originated requests accept an `Idempotency-Key` header; the node sends at most one Diameter request per key within the configured window and replays the stored answer.
- Versioning: major version in the path (`/v1`); additive changes only within a major version; consumers ignore unknown fields; deprecations announced at least one minor release ahead; contract tests per supported version.
- Authentication material (for example in Authentication-Information answers) travels only over the authenticated TLS connections and is never logged.

Example request delivered to a REST HSS backend (IMSI 222010000000001; Visited-PLMN-Id 222/01; RAT-Type 1004 = EUTRAN; ULR-Flags 34 = S6a/S6d-Indicator + Initial-Attach-Indicator):

```json
{
  "context": {
    "request_id": "mme01.epc.mnc001.mcc001.3gppnetwork.org/2735410573",
    "local_identity": "hss01.epc.mnc001.mcc001.3gppnetwork.org",
    "application": "s6a",
    "session_id": "mme01.epc.mnc001.mcc001.3gppnetwork.org;1730370000;42",
    "peer": {
      "id": "mme-1",
      "origin_host": "mme01.epc.mnc001.mcc001.3gppnetwork.org"
    },
    "deadline_ms": 1800
  },
  "message": {
    "Session-Id": "mme01.epc.mnc001.mcc001.3gppnetwork.org;1730370000;42",
    "Auth-Session-State": 1,
    "Origin-Host": "mme01.epc.mnc001.mcc001.3gppnetwork.org",
    "Origin-Realm": "epc.mnc001.mcc001.3gppnetwork.org",
    "Destination-Realm": "epc.mnc001.mcc001.3gppnetwork.org",
    "User-Name": "222010000000001",
    "RAT-Type": 1004,
    "ULR-Flags": 34,
    "Visited-PLMN-Id": "IvIQ"
  }
}
```

Backend reply rejecting an unknown subscriber:

```json
{ "experimental_result": { "vendor_id": 10415, "code": 5001 } }
```

Example REST backend binding in the operational configuration:

```json
{
  "backends": [
    {
      "id": "hss-rest",
      "type": "rest",
      "local_identity": "hss01.epc.mnc001.mcc001.3gppnetwork.org",
      "applications": ["s6a"],
      "instances": [
        "https://hss-a.lab.local:8443",
        "https://hss-b.lab.local:8443"
      ],
      "auth": { "type": "mtls" },
      "deadline_ms": 1800,
      "health_check": { "path": "/health", "interval_ms": 5000 }
    }
  ]
}
```

### 9.5 Routing model

Request routing precedence (RFC 6733 section 6.1), evaluated in order; the first match decides:

| Step | Condition                                                              | Outcome                                                   |
| ---- | ---------------------------------------------------------------------- | --------------------------------------------------------- |
| 1    | Destination-Host equals a local identity (middleware role)             | Local processing by the bound backend                     |
| 2    | Destination-Host identifies a directly connected peer that is eligible | Forward to that peer                                      |
| 3    | Routing table entry for {Destination-Realm, Application-Id}            | Forward to an eligible peer chosen by priority and weight |
| 4    | Default route configured                                               | Apply the default route                                   |
| 5    | Realm not known                                                        | DIAMETER_REALM_NOT_SERVED (3003)                          |
| 6    | Realm known, no eligible peer                                          | DIAMETER_UNABLE_TO_DELIVER (3002)                         |

Loop detection (Route-Record contains the node's own identity) is checked before step 1 and answered with DIAMETER_LOOP_DETECTED (3005).

Peer eligibility: connection in the open state (watchdog okay), the peer advertised the application or the Relay Application-Id in CER/CEA, not excluded by overload abatement (F26), and authorized for the destination realm, application and command (F12).

From F12, an independent exact Destination-Realm/Application-Id mapping selects
relay or proxy for forwarded requests, including direct-host and default-route
outcomes; a missing mapping selects relay. This selection does not change
routing precedence. Screening applies in both roles.

Peer selection: highest priority among eligible peers; equal priorities share load by weight. Stateful applications (Gy in F23, Gx in F25) add routing affinity by Session-Id (section 9.7).

Failover (RFC 6733 section 5.5.4): when a connection fails with requests pending, they are retransmitted to an alternate eligible peer with the T flag set; without an alternate they are answered with 3002. Affinity and Destination-Host rules still apply (see F23 for credit control).

Peer admission: CER Origin-Host and Origin-Realm must match a configured peer and the source address must be allowed for it; otherwise DIAMETER_UNKNOWN_PEER (3010). With TLS the certificate identity must also match (F9).

Illustrative initial schema-1 routing, role, and partner-policy fragment
(peer definitions omitted):

<!-- example: illustrative; reason: peer definitions are omitted from this schema-1 fragment -->

```json
{
  "schema_version": 1,
  "routes": [
    {
      "realm": "epc.mnc010.mcc262.3gppnetwork.org",
      "application_id": 16777251,
      "action": "relay",
      "peers": [{ "peer_id": "ipx-a", "priority": 10, "weight": 50 }]
    }
  ],
  "roles": [
    {
      "realm": "epc.mnc010.mcc262.3gppnetwork.org",
      "application_id": 16777251,
      "role": "proxy"
    }
  ],
  "partners": [
    {
      "id": "partner-a",
      "peer_ids": ["ipx-a"],
      "inbound_origin_realms": ["partner.example"],
      "outbound_destination_realms": ["epc.mnc010.mcc262.3gppnetwork.org"],
      "applications": [16777251],
      "commands": [316],
      "on_reject": { "action": "answer", "result_code": 5003 },
      "remove_avps": [
        {
          "application_id": 16777251,
          "command_code": 316,
          "path": [{ "vendor_id": 0, "code": 301 }],
          "max_depth": 1
        }
      ]
    }
  ]
}
```

Schema 1 is the first supported F10/F12 format for fresh provisioning, as
required by Constitution VII. Unsupported pre-release document shapes are
rejected unchanged, not migrated.
The only proven removal profile is the root DRMP AVP
(vendor 0, code 301) for supported S6a/S6d request commands where Release 19
and the production dictionary mark it optional. Nested paths and all other
removal candidates are rejected; this is distinct from screening
answer/discard actions and does not implement F14 topology hiding.

### 9.6 Protocol behaviour by role

| Aspect                         | Relay                                                                         | Proxy                                                                                                                                                           | Middleware (server for hosted backends)                 |
| ------------------------------ | ----------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------- |
| Advertised in CER/CEA          | Relay Application-Id (0xFFFFFFFF)                                             | Applications it proxies                                                                                                                                         | Applications of the hosted backends                     |
| Decoding                       | Header and routing AVPs; S6a/S6d validation from F12                          | Full application dictionary                                                                                                                                     | Full application dictionary                             |
| Application validation         | F12 peer mode: `strict` rejects validator findings; `non_strict` logs and may pass safely decoded findings | Same as relay | Full validation; peer mode does not apply to local backend delivery |
| Route-Record                   | Added (identity of the peer the request came from)                            | Added                                                                                                                                                           | Not applicable (request terminates)                     |
| Hop-by-Hop Identifier          | Replaced on each hop, original restored in the answer                         | Same as relay                                                                                                                                                   | Answer carries the request's identifier                 |
| End-to-End Identifier          | Preserved                                                                     | Preserved                                                                                                                                                       | Copied into the answer                                  |
| Non-routing AVPs               | Never modified                                                                | F12: only policy-configured, proven-safe optional-AVP removals; screening answer/discard actions do not modify AVPs. F14: topology hiding. Log each AVP change. | Built by the backend                                    |
| Proxy-Info                     | Existing ones preserved                                                       | May add its own and removes it from the answer; existing ones preserved                                                                                         | Echoed in the answer as RFC 6733 requires               |
| T flag                         | Preserved; set on failover retransmission                                     | Same as relay                                                                                                                                                   | Input to duplicate handling                             |
| Answers the node may originate | 3002, 3003, 3005; 3010 at admission; screening and validation errors from F12 | Same as relay                                                                                                                                                   | All answers, including 5012 and 3004 on backend failure |
| Duplicate elimination          | No                                                                            | No                                                                                                                                                              | Yes (section 9.8)                                       |

### 9.7 State model

| State                            | Example                                                                   | Owner                                                          | Lifetime                                                        | Store                                               |
| -------------------------------- | ------------------------------------------------------------------------- | -------------------------------------------------------------- | --------------------------------------------------------------- | --------------------------------------------------- |
| Transaction                      | Pending request, Hop-by-Hop mapping, timers                               | OTP `diameter`                                                 | Until answer, timeout or failover                               | OTP internal                                        |
| Application session              | A Gx, Gy or Rx session identified by Session-Id                           | The Diameter endpoints; the node keeps only what routing needs | Initial to termination request, Session-Timeout or idle cleanup | Not stored by the node as such                      |
| Routing affinity                 | Session-Id → selected peer or backend instance, CC-Session-Failover value | Routing stage                                                  | Session lifetime                                                | ETS behind the storage behaviour                    |
| Binding                          | {UE IP or IPv6 prefix, APN, IMSI} → PCRF                                  | DRA (F25)                                                      | IP-CAN session                                                  | ETS behind the storage behaviour                    |
| Duplicate store                  | {Origin-Host, End-to-End Identifier} → in-flight callers or answer        | Middleware (F13)                                               | Duplicate window, at most 4 minutes                             | ETS behind the storage behaviour                    |
| Topology-hiding keys or mappings | Key id → key, or pseudonym → host                                         | Topology hiding (F14)                                          | Key retention period                                            | Key files or storage behaviour; included in backups |

S6a/S6d sessions are stateless (Auth-Session-State NO_STATE_MAINTAINED), so S6a needs no application session, affinity or binding state: only transaction state and, in the middleware role, duplicate handling. The same holds for S13/S13', Cx, Sh, SLg and SLh, so F1 to F22 need no session, affinity or binding state; routing affinity first arrives with Gy/Ro (F23) and PCRF binding with Gx/Rx/S9 (F25).

### 9.8 Duplicate handling (middleware role only)

- Correlation key: Origin-Host + End-to-End Identifier, whether or not the T flag is set. The T flag only signals a likely retransmission after failover. RFC 6733 requires End-to-End Identifiers to stay unique per Origin-Host for at least 4 minutes, which bounds the duplicate window.
- Concurrent duplicate: if the original is still in flight, the duplicate joins it and receives the same answer; the backend is called once.
- Completed duplicate: within the window, the stored answer is returned; after it, the request is new.
- Per-application policy in the backend binding: duplicate handling on or off, window length, and whether the backend also detects duplicates itself (credit control uses CC-Request-Number for duplicate and out-of-sequence detection).
- Bounded store with oldest-first eviction (logged). Not persisted: after a restart a retransmission reaches the backend again, which is documented.
- Relay and proxy roles never eliminate duplicates: elimination is the job of the final server; the node forwards and preserves the T flag.

### 9.9 Security model

| Area                | Rule                                                                                                                     | Feature |
| ------------------- | ------------------------------------------------------------------------------------------------------------------------ | ------- |
| Peer admission      | CER identity must match a configured inbound peer and its source address; otherwise 3010                                 | F1      |
| TLS identity        | Certificate SAN must match the configured Diameter identity and the CER Origin-Host (RFC 9525); TLS per RFC 9325         | F9      |
| Peer authorization  | Per partner: allowed origin realms, Application-Ids and commands; default deny                                           | F12     |
| Anti-spoofing       | Origin-Realm must belong to the partner of the connection                                                                | F12     |
| Malformed input     | Strict is the peer default; non-strict may pass safely decoded application-validator findings with a warning. Undecodable input is never forwarded; admission, screening and routing remain enforced. | F12 |
| Topology protection | No internal host name leaves the network toward partners                                                                 | F14     |
| Management          | Token authentication over TLS, roles viewer / operator / administrator, audit log                                        | F15     |
| Secrets             | Private keys, pseudonym keys and tokens never in logs, exports, captures or the repository; restrictive file permissions | All     |
| Supply chain        | Locked dependencies, audits, Dependabot, SBOM on releases                                                                | F2      |

Threat model (`docs/security/threat-model.md`), updated whenever the attack surface changes. Starting threats: location tracking and subscriber fraud through spoofed or unauthorized S6a requests from interconnect partners (GSMA FS.19 categories); Origin-Host or Origin-Realm spoofing; denial of service by message floods or reconnect storms; malformed messages targeting the codec; topology discovery through leaked host names; tampering with configuration through the management API; leakage of subscriber data or authentication material through logs, traces, captures or backups; theft of TLS or pseudonym keys.

### 9.10 Privacy and cardinality

| Data class              | Examples                                                                                      | Logs                | Traces       | Metrics                 | Packet captures                        |
| ----------------------- | --------------------------------------------------------------------------------------------- | ------------------- | ------------ | ----------------------- | -------------------------------------- |
| Authentication material | Authentication vectors (RAND, XRES, AUTN, KASME), keys, SIP-Auth-Data-Item (Cx), EAP payloads | Never               | Never        | Never                   | Replaced by zero bytes                 |
| Subscriber identifiers  | IMSI, MSISDN, IMEI, IMEISV, IMS private and public identities                                 | Masked              | Not included | Never                   | Masked unless audited unmasked capture |
| Subscriber profile data | Sh User-Data, subscription data in S6a ULA and IDR                                            | Never               | Not included | Never                   | Masked unless audited unmasked capture |
| UE network data         | UE IPv4 address, IPv6 prefix                                                                  | Masked              | Not included | Never                   | Masked unless audited unmasked capture |
| Location                | Cell or tracking-area identifiers in application AVPs, SLg location and velocity estimates    | Masked              | Not included | Never                   | Masked unless audited unmasked capture |
| Session identifiers     | Session-Id                                                                                    | Hash only (SHA-256) | Hash only    | Never                   | Kept                                   |
| Network identities      | Host names, realms                                                                            | Logged              | Logged       | Configured peer id only | Kept (hidden ones per F14)             |

Masking formats: IMSI keeps MCC and MNC (with the configured/private MNC
length); MSISDN keeps the country code (with its private length); IPv4 keeps
the first two octets; IPv6 keeps the /48. Missing or invalid prefix metadata
omits the subscriber/address value. Authentication material and subscriber
profile data are never logged; F4 has no unmasked logging mode.

Cardinality: metric labels come only from configuration (peer id, application,
command, result-code class `2xxx`/`3xxx`/`4xxx`/`5xxx`); anything else is
aggregated as `unknown`. F4 writes JSON to the existing stdout/journald stream.
Retention is controlled by host journald configuration; the application adds
no rotating-file sink, archive, timer, deletion policy or duration. Audit-log
retention is separate, and packet captures are handled by F17.

### 9.11 Operational lifecycle

Start-up: load bootstrap configuration → load operational configuration (fall back to last-known-good, migrate schema) → start alarm manager and grace period → start Diameter services and listeners → confirm the committed configuration and local dispatch readiness → notify systemd `READY=1`. Remote peer connectivity is not a readiness prerequisite.

Shutdown: notify `STOPPING=1` → refuse new connections and requests → drain in-flight requests until the drain deadline → answer remaining ones with 3002 → remove peer transports and send DPR (Disconnect-Cause DO_NOT_WANT_TO_TALK_TO_YOU, as in F1) to connected peers → wait within the bounded DPA and teardown budgets → stop. Drain before transport removal so an early DPA cannot close a peer connection before its in-flight answers complete.

The drain duration is the cold bootstrap setting `drain_timeout_ms` (default
30000 ms, range 1000..300000 ms), not mutable F10 operational JSON. A real
`Type=notify` systemd stop test covers peers both acknowledging and not
acknowledging DPA. Local synthetic peers verify shutdown/drain/DPR in addition to upgrade and
rollback; external F7 interoperability is optional.

Backup set: operational configuration with version history and last-known-good, bootstrap configuration, certificates and private keys, topology-hiding keys or mapping table. Not backed up: runtime session, affinity, binding and duplicate state.

Upgrade and rollback: releases installed side by side in versioned directories; upgrade = stop, switch version, migrate configuration schema, start; rollback = stop, switch back, restore the configuration backup taken before the upgrade, start. Both are tested with local synthetic peers; external interoperability is optional.

### 9.12 Governance and CI

| Item             | Decision                                                                                                                      |
| ---------------- | ----------------------------------------------------------------------------------------------------------------------------- |
| License          | OSI-approved; Apache-2.0 recommended (the license of Erlang/OTP, explicit patent grant); recorded as ADR-0001                 |
| Repository files | README, LICENSE, CONTRIBUTING, CODE_OF_CONDUCT, SECURITY, CHANGELOG                                                           |
| Contributions    | Pull requests only; protected main branch; green CI required; sign-off on commits                                             |
| Vulnerabilities  | GitHub private vulnerability reporting; SECURITY lists supported versions and response expectations                           |
| Dependencies     | Lock files committed; Dependabot; `mix deps.audit` and `mix hex.audit` for the Elixir layer; SBOM (CycloneDX) on release tags |

CI pipeline (every pull request and main branch):

| Stage                    | Command                                                                                                                                                                                                                  |
| ------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Format                   | `rebar3 fmt --check` (erlfmt), `mix format --check-formatted`                                                                                                                                                            |
| Build                    | `rebar3 compile` with `warnings_as_errors`, `mix compile --warnings-as-errors`                                                                                                                                           |
| Static analysis          | `rebar3 xref`, `rebar3 dialyzer`, `mix dialyzer` (dialyxir); Elixir 1.20 type checking runs as part of compilation                                                                                                       |
| Tests and coverage       | `rebar3 eunit --cover`, `rebar3 ct --cover`, `rebar3 cover --min_coverage=80`, `mix test --cover --warnings-as-errors`                                                                                                   |
| Documentation publishing | On merges to main: ExDoc output published to GitHub Pages                                                                                                                                                                |
| Documentation            | Deterministic `scripts/gen_catalogues.escript --check` (including missing/untracked output), README status check, native module/Markdown doctests and API/config completeness, strict ExDoc wrapper; `mix docs` from F15 |
| Interoperability         | Lab scenarios that run without root (F7)                                                                                                                                                                                 |
| Dependencies             | Complete runtime/build/docs/test/transitive inventory from native and supplemental locks; CycloneDX/OSV audit fails on findings or errors; Actions-only Dependabot plus scheduled reviewed Hex/tool/OTP updates          |

### 9.13 Increment specifications

The local synthetic/loopback acceptance policy in Constitution principle XVII
supersedes older feature prompts below that mention required independent
implementations or interoperability-lab runs. External results are optional
evidence only.

Increment specifications are kept in separate files, one per refined feature, and linked from the feature's entry in section 8.

| Feature                        | Specification                               | Status                                                                                                |
| ------------------------------ | ------------------------------------------- | ----------------------------------------------------------------------------------------------------- |
| F1 — Peer connectivity         | [docs/increments/F1.md](increments/F1.md)   | Implemented locally; local acceptance and external TCP F1 cases passed                                |
| F2 — Project governance and CI | [docs/increments/F2.md](increments/F2.md)   | In progress; acceptance gates open                                                                    |
| F3 — S6a/S6d relay routing     | [docs/increments/F3.md](increments/F3.md)   | Implemented locally; acceptance verified                                                              |
| F4 — Structured logging        | [docs/increments/F4.md](increments/F4.md)   | Implemented locally; local acceptance verified                                                        |
| F5 — Alarm management          | [docs/increments/F5.md](increments/F5.md)   | In progress; acceptance gates open                                                                    |
| F6 — Routing model             | [docs/increments/F6.md](increments/F6.md)   | Implemented locally; acceptance verified                                                              |
| F7 — Interoperability lab      | [docs/increments/F7.md](increments/F7.md)   | Local synthetic suites and F7 fixture contracts pass; repository inventory/audit gates block acceptance |
| F8 — SCTP transport            | [docs/increments/F8.md](increments/F8.md)   | Implemented locally; privileged validation passed; interop pending                                    |
| F9 — TLS identity              | [docs/increments/F9.md](increments/F9.md)   | Implementation deferred; T004 handoff blocker remains unresolved                                      |
| F10 — Runtime configuration    | [docs/increments/F10.md](increments/F10.md) | In progress; acceptance gates open                                                                    |
| F11 — Operational lifecycle    | [docs/increments/F11.md](increments/F11.md) | Implementation in progress; F10/F7 acceptance gates open                                              |
| F12 — S6a/S6d proxy screening  | [docs/increments/F12.md](increments/F12.md) | In progress; production dictionary and validation gates open                                          |
| F13 — Edge middleware          | [docs/increments/F13.md](increments/F13.md) | In progress; implementation and acceptance gates open                                                 |
| F14 — Topology hiding          | [docs/increments/F14.md](increments/F14.md) | Specification and plan complete; implementation not started                                           |
| F18 — S13/S13' equipment check | [docs/increments/F18.md](increments/F18.md) | In progress; dictionary, routing, synthetic EIR and privacy changes implemented; dependency/acceptance gates open |
| F19 — Cx IMS interface         | [docs/increments/F19.md](increments/F19.md) | Draft specification; implementation and deployment acceptance not started                              |
| F20 — Sh application server to HSS | [docs/increments/F20.md](increments/F20.md) | Implementation in progress; focused synthetic and capture checks pass; acceptance gates open |
| P1 — Multi-application layout and catalogue ownership | [docs/increments/P1.md](increments/P1.md) | Implemented and fast-checked locally; merge and release acceptance open |

## 10. Diameter interfaces

| Interface | Between                          | Crosses network border    | Agent role | Defining spec        | Feature       |
| --------- | -------------------------------- | ------------------------- | ---------- | -------------------- | ------------- |
| S6a       | MME ↔ HSS                        | Yes (roaming)             | DEA        | TS 29.272            | F3            |
| S6d       | SGSN ↔ HSS                       | Yes (roaming)             | DEA        | TS 29.272            | F3            |
| S13       | MME ↔ EIR                        | No                        | DRA        | TS 29.272            | F18           |
| S13'      | SGSN ↔ EIR                       | No                        | DRA        | TS 29.272            | F18           |
| Cx        | I-CSCF, S-CSCF ↔ HSS             | No                        | DRA        | TS 29.228, TS 29.229 | F19           |
| Dx        | I-CSCF, S-CSCF ↔ SLF             | No                        | DRA        | TS 29.228, TS 29.229 | Deferred      |
| Sh        | Application server ↔ HSS         | No                        | DRA        | TS 29.328, TS 29.329 | F20           |
| Dh        | Application server ↔ SLF         | No                        | DRA        | TS 29.328, TS 29.329 | Deferred      |
| SLg       | GMLC ↔ MME                       | No                        | DRA        | TS 29.172            | F21           |
| SLh       | GMLC ↔ HSS                       | No                        | DRA        | TS 29.173            | F22           |
| S9        | V-PCRF ↔ H-PCRF                  | Yes (roaming)             | DEA + DRA  | TS 29.215            | F25           |
| Gx        | PCEF (PGW) ↔ PCRF                | No                        | DRA        | TS 29.212            | F25           |
| Rx        | AF / P-CSCF ↔ PCRF               | No                        | DRA        | TS 29.214            | F25           |
| Gy        | PCEF (PGW) ↔ OCS                 | No                        | DRA        | TS 32.299, RFC 8506  | F23           |
| Ro        | IMS AS / CSCF ↔ OCS              | No                        | DRA        | TS 32.299, RFC 8506  | F23           |
| SWx       | 3GPP AAA server ↔ HSS            | No                        | DRA        | TS 29.273            | F24           |
| S6b       | PGW ↔ 3GPP AAA server            | No (via SWd when roaming) | DRA        | TS 29.273            | F24           |
| SWm       | ePDG ↔ 3GPP AAA server            | No (via SWd when roaming) | DRA        | TS 29.273            | F24           |
| SWd       | 3GPP AAA proxy ↔ 3GPP AAA server | Yes (roaming)             | DEA        | TS 29.273            | F24           |

## 11. Specifications baseline

3GPP specifications are pinned to Release 19, frozen in December 2025 (end date at TSG SA#110). 3GPP moves a specification to a new release only when a change request for that release is approved, so not every specification below necessarily has a Release 19 version: use the Release 19 version (v19.x.0) where it exists, otherwise the latest earlier release, and record the exact version downloaded for each document. Release 19 is a 5G-Advanced release, so most EPC Diameter specifications will contain only maintenance changes against Release 17; check each one's change history before upgrading a dictionary.

| Spec             | Title                                                                                       | What it is used for                                                                                                                | Type                           | Feature       |
| ---------------- | ------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------- | ------------------------------ | ------------- |
| IETF RFC 6733    | Diameter Base Protocol                                                                      | Peer state machine, CER/DWR/DPR, relay and proxy agent rules, routing, Route-Record, result codes; mostly provided by OTP diameter | Implement (via OTP)            | F1            |
| IETF RFC 3539    | AAA Transport Profile                                                                       | Watchdog algorithm referenced by RFC 6733 for DWR/DWA and failover                                                                 | Implement (via OTP)            | F1, F4        |
| IETF RFC 3588    | Diameter Base Protocol (obsolete)                                                           | Compatibility with peers still following RFC 3588-era behaviour                                                                    | Reference                      | F1            |
| 3GPP TS 29.230   | Diameter applications; 3GPP specific codes and identifiers                                  | Application-Ids, Vendor-Id 10415, shared 3GPP AVPs and result codes                                                                | Implement                      | F1            |
| 3GPP TS 23.003   | Numbering, addressing and identification                                                    | Realm and host naming (epc.mncXXX.mccYYY.3gppnetwork.org), IMSI structure for routing                                              | Implement                      | F1, F3        |
| 3GPP TS 29.272   | MME and SGSN related interfaces based on Diameter                                           | S6a/S6d commands and AVPs (ULR/ULA, AIR/AIA, CLR, IDR, DSR, PUR, RSR, NOR) and S13/S13\' (ECR/ECA)                                 | Implement                      | F3, F18       |
| 3GPP TS 23.401   | GPRS enhancements for E-UTRAN access                                                        | Stage-2 procedures (attach, TAU, roaming) that drive the S6a test flows                                                            | Reference                      | F3            |
| 3GPP TS 23.228   | IP Multimedia Subsystem (IMS); Stage 2                                                      | Stage-2 IMS registration and session flows that drive the Cx and Sh test flows                                                     | Reference                      | F19, F20      |
| 3GPP TS 29.228   | IMS Cx and Dx interfaces; Signalling flows and message contents                             | Cx procedures and information elements; Dx deferred                                                                                | Implement                      | F19           |
| 3GPP TS 29.229   | Cx and Dx interfaces based on the Diameter protocol; Protocol details                       | Cx commands and AVPs (UAR, SAR, LIR, MAR, RTR, PPR); Dx deferred                                                                   | Implement                      | F19           |
| 3GPP TS 29.328   | IMS Sh interface; Signalling flows and message contents                                     | Sh procedures and User-Data content; Dh deferred                                                                                   | Implement                      | F20           |
| 3GPP TS 29.329   | Sh interface based on the Diameter protocol; Protocol details                               | Sh commands and AVPs (UDR, PUR, SNR, PNR); Dh deferred                                                                             | Implement                      | F20           |
| 3GPP TS 33.203   | 3G security; Access security for IP-based services                                          | Context for the IMS authentication material carried on Cx                                                                          | Reference                      | F19           |
| 3GPP TS 23.271   | Functional stage 2 description of Location Services (LCS)                                   | Stage-2 location flows that drive the SLg and SLh test flows                                                                       | Reference                      | F21, F22      |
| 3GPP TS 29.172   | Location Services (LCS); EPC LCS Protocol (ELP) between the GMLC and the MME; SLg interface | SLg commands and AVPs (PLR, LRR)                                                                                                   | Implement                      | F21           |
| 3GPP TS 29.173   | Location Services (LCS); Diameter-based SLh interface for Control Plane LCS                 | SLh commands and AVPs (RIR)                                                                                                        | Implement                      | F22           |
| IETF RFC 3339    | Date and Time on the Internet: Timestamps                                                   | Timestamp format of structured log events                                                                                          | Implement                      | F4            |
| ITU-T X.733      | Alarm reporting function                                                                    | Alarm model: severity, event type, probable cause, specific problem                                                                | Implement                      | F5            |
| 3GPP TS 32.111-1 | Fault Management; 3G fault management requirements                                          | Fault management requirements behind the alarm model                                                                               | Reference                      | F5            |
| 3GPP TS 32.111-2 | Fault Management; Alarm Integration Reference Point: Information Service                    | Alarm attributes, acknowledgement and clearing as used by 3GPP network elements                                                    | Implement                      | F5            |
| IETF RFC 9260    | Stream Control Transmission Protocol                                                        | SCTP behaviour and multihoming (obsoletes RFC 4960)                                                                                | Implement (via OTP)            | F8            |
| IETF RFC 8446    | TLS 1.3                                                                                     | TLS over TCP via OTP ssl and diameter_tcp                                                                                          | Implement (via OTP)            | F9            |
| IETF RFC 5246    | TLS 1.2                                                                                     | TLS over TCP via OTP ssl and diameter_tcp                                                                                          | Implement (via OTP)            | F9            |
| IETF RFC 9325    | Recommendations for Secure Use of TLS and DTLS                                              | Protocol versions and cipher suites                                                                                                | Implement                      | F9            |
| IETF RFC 9525    | Service Identity in TLS                                                                     | Matching the certificate identity to the Diameter identity                                                                         | Implement                      | F9            |
| 3GPP TS 33.210   | Network Domain Security; IP network layer security                                          | How interconnect links are secured in practice (IPsec); informs the DTLS decision                                                  | Reference                      | F9            |
| IETF RFC 8259    | The JavaScript Object Notation (JSON) Data Interchange Format                               | Operational configuration file and REST message contract                                                                           | Implement                      | F10, F16      |
| GSMA IR.88       | LTE and EPC Roaming Guidelines                                                              | DEA role, topology hiding, routing to and from the IPX, interconnect requirements                                                  | Implement                      | F12, F14      |
| GSMA IR.34       | Guidelines for IPX Provider Networks                                                        | IPX transport and interconnect model the DEA connects to                                                                           | Reference                      | F12           |
| GSMA FS.19       | Diameter Interconnect Security                                                              | Message screening categories and filtering rules per interface; basis for screening                                                | Implement                      | F12           |
| IETF RFC 9110    | HTTP Semantics                                                                              | REST backend interface and management API                                                                                          | Implement                      | F15, F16      |
| IETF RFC 9113    | HTTP/2                                                                                      | Multiplexed connections to REST backends                                                                                           | Implement (via Finch / Bandit) | F16           |
| IETF RFC 9457    | Problem Details for HTTP APIs                                                               | Error responses of the node's REST endpoints                                                                                       | Implement                      | F15, F16      |
| OpenAPI 3.1      | OpenAPI Specification                                                                       | Description of the management API and the REST backend contract                                                                    | Implement                      | F15, F16      |
| 3GPP TS 23.203   | Policy and charging control architecture                                                    | Stage-2 description of the DRA and PCRF binding                                                                                    | Reference                      | F25           |
| 3GPP TS 29.213   | PCC signalling flows and QoS parameter mapping                                              | DRA definition (proxy and redirect DRA, binding rules, session handling); main source for binding                                  | Implement                      | F25           |
| 3GPP TS 29.212   | Policy and Charging Control (PCC); Reference points                                         | Gx commands and AVPs (CCR/CCA, RAR/RAA) and binding keys (UE IP, IMSI, APN)                                                        | Implement                      | F25           |
| 3GPP TS 29.214   | Policy and Charging Control over Rx reference point                                         | Rx commands and AVPs (AAR/AAA, STR/STA, ASR/ASA)                                                                                   | Implement                      | F25           |
| 3GPP TS 29.215   | PCC over S9 reference point                                                                 | S9 roaming PCC between H-PCRF and V-PCRF; the inter-PLMN leg of policy                                                             | Implement                      | F25           |
| IETF RFC 8506    | Diameter Credit-Control Application                                                         | Base credit-control application (CCR/CCA, session state, failover); obsoletes RFC 4006                                             | Implement                      | F23           |
| 3GPP TS 32.299   | Charging management; Diameter charging applications                                         | 3GPP Gy/Ro AVPs and extensions on top of RFC 8506                                                                                  | Implement                      | F23           |
| 3GPP TS 32.251   | Packet Switched domain charging                                                             | How Gy is used for PS/EPC online charging                                                                                          | Reference                      | F23           |
| 3GPP TS 29.273   | 3GPP EPS AAA interfaces                                                                     | SWx, S6b, SWm, STa and SWd (roaming leg between AAA proxy and server)                                                              | Implement                      | F24           |
| 3GPP TS 23.402   | Architecture enhancements for non-3GPP accesses                                             | Stage-2 flows for untrusted and trusted Wi-Fi access                                                                               | Reference                      | F24           |
| IETF RFC 4072    | Diameter Extensible Authentication Protocol (EAP) Application                               | DER/DEA used on SWm and STa                                                                                                        | Implement                      | F24           |
| IETF RFC 7155    | Diameter Network Access Server Application                                                  | NASREQ AVPs reused by SWm and S6b                                                                                                  | Implement                      | F24           |
| IETF RFC 5779    | Diameter Proxy Mobile IPv6                                                                  | AVPs used on S6b for PMIPv6                                                                                                        | Implement                      | F24           |
| IETF RFC 5778    | Diameter Mobile IPv6: Home Agent to Diameter Server Interaction                             | AVPs used on S6b for DSMIPv6                                                                                                       | Implement                      | F24           |
| GSMA IR.61       | WLAN Roaming Guidelines                                                                     | Roaming context for Wi-Fi interworking                                                                                             | Reference                      | F24           |
| IETF RFC 7683    | Diameter Overload Indication Conveyance (DOIC)                                              | Overload reports (OC-\* AVPs) and abatement; implemented in-house                                                                  | Implement                      | F26           |
| IETF RFC 8581    | Diameter Agent Overload and the Peer Overload Report                                        | Agent-specific overload handling; the DOIC part most relevant to a DRA/DEA                                                         | Implement                      | F26           |
| IETF RFC 8582    | Diameter Overload Rate Control                                                              | Rate-based abatement algorithm                                                                                                     | Optional                       | F26           |
| IETF RFC 7944    | Diameter Routing Message Priority (DRMP)                                                    | Message prioritisation during overload; supported by 3GPP interfaces                                                               | Optional                       | F26           |
| IETF RFC 5297    | Synthetic Initialization Vector (SIV) Authenticated Encryption                              | Candidate deterministic encryption for topology-hiding pseudonyms                                                                  | Optional                       | F14           |
| IETF RFC 6083    | DTLS for SCTP                                                                               | Secured SCTP; needs a custom diameter_transport module                                                                             | Stretch                        | —             |
| IETF RFC 7075    | Realm-Based Redirection in Diameter                                                         | Excluded: redirect agent role dropped                                                                                              | Out of scope                   | —             |
| IETF RFC 6408    | Diameter S-NAPTR Usage                                                                      | Excluded: peers are statically configured                                                                                          | Out of scope                   | —             |
| GSMA IR.67       | DNS Guidelines for Service Providers and GRX/IPX Providers                                  | Excluded with dynamic discovery (DNS conventions)                                                                                  | Out of scope                   | —             |
| IETF RFC 6737    | Diameter Capabilities Update Application                                                    | Excluded                                                                                                                           | Out of scope                   | —             |
| IETF RFC 8583    | Diameter Load Information Conveyance                                                        | Excluded for now; natural extension if load balancing is added                                                                     | Out of scope                   | —             |

Scoping observation: on the current roadmap, S6a/S6d and S9 cross the network border, so DEA screening and topology hiding mostly matter for them. S13/S13', Cx, Sh, SLg, SLh, Gy/Ro, Gx and Rx stay inside the home network and are DRA concerns. SWd (F24) is another border interface; DEA screening and topology hiding apply.

## 12. Review checklist

Apply to every feature before merging:

**Current protocol-test policy:** Constitution principle XVII supersedes
older roadmap prompts that call for independent-stack verification.
Local synthetic/loopback tests are required; external interoperability is
optional evidence and must not be inferred from synthetic results.

- [ ] Every `.dia` dictionary checked against its TS: AVP codes, V and M flags, Vendor-Id 10415, data types, grouped AVP structure.
- [ ] Every use of the `diameter`, `diameter_tcp`, `diameter_sctp`, `logger` and `alarm_handler` APIs checked against the OTP documentation (Copilot tends to guess option names and return tuples).
- [ ] Wireshark check of a captured test run: CER/CEA advertised applications, Route-Record, Hop-by-Hop rewritten per hop, End-to-End preserved, result codes, no leaked internal host names when topology hiding is on.
- [ ] Every log event and alarm listed in the spec is emitted and asserted by a test.
- [ ] Local synthetic/loopback Diameter tests cover required protocol behavior; optional external interoperability evidence is clearly labeled in `docs/interop/` (from F7).
- [ ] Forwarded messages contain only the modifications allowed for the role (section 9.6).
- [ ] No unmasked subscriber identifier and no authentication material in logs, traces, metrics or captures produced by the tests; no metric label taken from network input.
- [ ] Threat model updated if the attack surface changed; secrets absent from logs, exports and the repository.
- [ ] CI green on the pinned OTP 29 and Elixir 1.20 patch releases: format, warnings as errors, xref (including unsafe and undocumented calls), Dialyzer, tests, ct_doctest, coverage, documentation, dependency audit.
- [ ] `rebar3 cover --min_coverage=80` passes on the combined EUnit and Common Test data; any new `cover_excl_mods` entry is justified; the uncovered lines in the report were reviewed for untested failure paths.
- [ ] README.md updated: status table, capabilities and limitations, requirements, quick start and configuration example reflect the merged feature.
- [ ] Documentation complete: `-moduledoc`/`-doc` on every public module, a Configuration section in the `-moduledoc` of every module that reads configuration (or an explicit statement that it reads none), passing the configuration documentation test, `rebar3 ex_doc` (and `mix docs`) without warnings, catalogues regenerated and the staleness test passing, configuration reference, OpenAPI documents, ADRs and CHANGELOG updated.
- [ ] Constitution compliance confirmed by `/speckit-analyze`; constitution amended if the feature revealed a missing principle.
- [ ] The feature was refined into `docs/increments/Fn.md` meeting the definition of ready before `/speckit-specify`, or the missed ordering was recovered and accepted under constitution Principle XIII; if it was split, the roadmap and README were updated in the same change.
- [ ] Roadmap status updated and the release tagged.

## 13. Open decisions

- Project name: OpenDSC chosen; application `opendsc` and module prefix `opendsc_` decided and used from F1. Still to do: confirm availability (GitHub, hex.pm, a search for "OpenDSC" Diameter projects).
- F1 open items ([docs/increments/F1.md](increments/F1.md)): duplicate-connection rejection method, uniqueness of `origin_host`, logging of 3002 answers, OTP behaviour to verify.
- SLF function for Dx/Dh: Dx and Dh are deferred and outside F19 and F20 respectively. A local redirect-agent role remains out of scope.
- Topology hiding pseudonyms: partner-scoped HMAC-SHA-256 with durable mappings, as selected in [ADR-0016](adr/0016-f14-topology-hiding-pseudonyms.md); retain keys and mappings longer than the partner-declared host-retention period (F14 plan).
- License: Apache-2.0 recommended (decided in F2, ADR-0001).
- Duplicate window default (at most 4 minutes) and which applications are safe to retry toward REST backends (F13, F16).
- REST JSON contract: Enumerated values as numbers only, or numbers plus names (decided in the F16 plan).
- Optional external implementations for interoperability evidence may include freeDiameter, an open-source core's HSS/PCRF, and a scriptable client library for negative cases (F7); they are not acceptance prerequisites.
- Elixir version decided: Elixir 1.20.x, pinned patch release (1.20.2 as of October 2026), recorded in ADR-0002 with the OTP baseline.
- OTP baseline decided: OTP 29, pinned patch release (ADR-0002 in F2); fallback to the OTP 28.5 patch line only if a blocking incompatibility appears.
- DTLS over SCTP versus relying on IPsec underneath.
- High availability approach when revisited: Mnesia or Khepri for configuration and session state.

## 14. Design rationale

This section records why each decision was taken, so later changes can be weighed against the original reasons.

### 14.1 Language: Erlang core, Elixir ops layer

- Erlang and Elixir run on the same VM and share OTP, so the choice is about developer experience, not capability. Both compile to BEAM modules and can live in one release.
- OTP `diameter` is designed around Erlang: callback modules, `.dia` dictionary files compiled to Erlang modules and records. Using it from Elixir means bridging records and Erlang conventions everywhere. The protocol core is therefore Erlang, which is also the language already known.
- A REST management API, metrics and tracing glue are smoother in Elixir (Plug and Bandit, PromEx, `telemetry_metrics`). In Erlang the same would be written more by hand with Cowboy. The ops layer is a bounded, low-risk place to learn Elixir.
- Build: `.dia` dictionaries need a compile step. Keep the core as a rebar3 project and pull it into Mix as a path dependency (or add a custom Mix compiler).

### 14.2 What OTP `diameter` provides, and the gaps

| Provided by OTP                                                                                                                   | Not provided, built in this project                                                                                                      |
| --------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------- |
| RFC 6733 peer state machine, CER/CEA, DWR/DWA, DPR/DPA                                                                            | 3GPP dictionaries (S6a, Gx, Rx, S9, Gy, SWx...) — check which bundled dictionaries can be inherited                                      |
| Transports: `diameter_tcp` (with TLS), `diameter_sctp`                                                                            | DTLS over SCTP (RFC 6083): Erlang `ssl` only does DTLS over UDP, so this needs a custom `diameter_transport` module, or IPsec underneath |
| Dictionary compiler for `.dia` files, including `indirect_inherits` (diameter 2.6)                                                | DOIC overload behaviour (abatement logic; the OC-\* AVPs come from the bundled `diameter_gen_doic_rfc7683` dictionary)                   |
| Failover retransmission with the T flag set (`prepare_retransmit/3`)                                                              | Routing table, priority and weight selection, affinity                                                                                   |
| Peer admission hooks (`capabilities_cb`, `accept`), DPR control (`disconnect_cb`), hardening (`incoming_maxlen`, `string_decode`) | Peer table, admission policy, shutdown sequence                                                                                          |
| Decode error reporting per message (basis for validation answers)                                                                 | Routing policy, screening, topology hiding, session binding, middleware                                                                  |
| Service events (`diameter:subscribe/1`)                                                                                           | Structured logging, alarms, runtime configuration                                                                                        |

### 14.3 Agent roles and state

- Relay is stateless: realm-based routing without changing the message.
- Proxy and PCRF session binding (F25) make the node stateful: sessions are tracked (Gx, Rx and S9 sessions mapped to UE IP, IMSI and APN). This drives the storage behaviour and, later, the HA design.
- Topology hiding must be reversible. Answers are easy (hop-by-hop state), but server-initiated requests such as CLR or IDR from a partner's HSS toward a hidden MME must resolve the pseudonym back to the real host, even after a restart, because the HSS can keep the MME host name for days.

### 14.4 Interface build order

S6a/S6d → S13/S13' → Cx → Sh → SLg → SLh → Gy/Ro → SWx/S6b/SWm/SWd → Gx/Rx/S9.

- S6a/S6d first: pure realm-based relay and proxy routing toward the HSS.
- S13/S13' reuses the same specification (TS 29.272) and dictionary base with a single command pair, so it is the cheapest second interface.
- Cx and Sh extend the node into the IMS toward the same HSS and add HSS-initiated requests routed by Destination-Host. Dx and Dh are deferred.
- SLg and SLh add location services: SLg between GMLC and MME, SLh for the GMLC to find the serving node through the HSS. They introduce location data as a sensitive class.
- All of these are stateless at the Diameter level (Auth-Session-State NO_STATE_MAINTAINED), so F1 to F22 need no session, affinity or binding state.
- Gy/Ro then introduces the first stateful sessions and routing affinity, with the RFC 8506 failover rules; Gx/Rx/S9 builds on that affinity and adds PCRF session binding, the most complex state in the project.

SWx, S6b, SWm and SWd are planned together in F24; their feature text is in section 8.

### 14.5 Testing approach

- The project's own Erlang/Elixir test peers are the main test tool. Risk: peers written by the same person share the same reading of the specifications, so mistakes on both sides cancel out.
- Mitigations: Focused local synthetic/loopback tests, standards-backed assertions and fuzzing, with optional Wireshark and external interoperability checks (see section 12 and principle 17).
- Fuzzing of decoding and validation paths, because a DEA faces untrusted input from interconnect partners.
- Coverage gate: see principle 11 and section 4.

### 14.6 Transports and security

- IPX interconnect conventionally uses SCTP. OTP supports TCP and SCTP, and TLS over TCP; TLS is established at connection start as RFC 6733 recommends.
- DTLS over SCTP is a stretch goal (see 14.2); interconnect links are commonly secured with IPsec (3GPP TS 33.210).
- SCTP multihoming works without fuss on plain Linux hosts: load the `sctp` kernel module and give each VM several interfaces. On loopback, multihoming can use 127.0.0.1 and 127.0.0.2, but path failure can only be simulated with two network namespaces joined by two veth pairs (root required, run on demand).

### 14.7 High availability readiness

HA is not built now, but one rule applies from day one: session, binding and mapping state lives behind a single storage interface, never inside per-peer or per-request processes. ETS comes first; Mnesia or a Raft-based store (Khepri, Ra) can replace it later without touching routing logic. The configuration snapshot design carries over too: replicate the configuration between nodes, and each node rebuilds its local `persistent_term` snapshot on change. Erlang distribution between VMs needs no service-discovery layer.

### 14.8 Configuration file format

| Format                                       | Strengths                                                                                            | Weaknesses                                                                                                                                                                       | Use here                      |
| -------------------------------------------- | ---------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------- |
| JSON                                         | Same format as the REST API; built-in `json` (OTP 27) and `JSON` (Elixir 1.18); strings stay strings | No comments (use `description` fields)                                                                                                                                           | Operational data              |
| Release config (`sys.config`, `runtime.exs`) | Native, comments, no parser, environment overrides                                                   | Not shared with the API                                                                                                                                                          | Bootstrap settings            |
| YAML                                         | Readable, comments                                                                                   | Implicit typing under YAML 1.1 (used by `yamerl`): `mnc: 001` becomes `1`, `on`/`off`/`no` become booleans; third-party library; comments lost when the API writes the file back | Not used                      |
| TOML                                         | Comments, explicit types, arrays of tables suit peer lists                                           | Libraries (`tomerl`, `toml`) with poor write support                                                                                                                             | Not used                      |
| Erlang terms (`file:consult/1`)              | Comments, atoms and tuples, no dependency                                                            | Awkward for the Elixir layer and external tools                                                                                                                                  | Not used for API-managed data |

The running state is the source of truth after start-up: load the file at boot, change the running state through the API, then write the snapshot back atomically (temporary file, then rename), so a restart never undoes API changes.

### 14.9 Runtime configuration with `persistent_term`

- Reads are as fast as anything on the BEAM: constant time, and the term is not copied into the reading process. That suits the request path, which consults routes and screening rules on every message.
- Writes are expensive: every `put` or `erase` makes the runtime scan all processes for references to the old value, and processes holding one get a major garbage collection. OTP `diameter` spawns a process per request by default, so updates driven by network events (a flapping peer) would trigger repeated system-wide scans. Operator-driven changes, a few times an hour, are harmless.
- The main benefit is atomic consistency: one immutable snapshot swapped in one `put`, so a request sees either the old or the new configuration, never a mix (with per-key ETS updates, a request could see a new route to a peer not yet added).

```erlang
%% Writer: only the config manager process calls this
publish(Config, Version) ->
    Snapshot = #{version   => Version,
                 routes    => compile_routes(Config),     % realm -> [peer_id]
                 screening => compile_screening(Config)}, % partner -> rules
    persistent_term:put({opendsc, config}, Snapshot).

%% Reader: any request process, no copy, no message passing
config() ->
    persistent_term:get({opendsc, config}).
```

The routing lookup combines both stores: candidate peers from the snapshot, current availability from the ETS status table.

### 14.10 Structured logging

- Logging is a project-wide rule (constitution), not part of the observability feature, because every feature emits events.
- By the time a down event arrives, the connection is gone: the socket cannot be queried for addresses and the CEA is no longer available. A peer registry in ETS records the full context at connecting and up time; before a CEA confirms the identity, the configured identity is used with `identity_source: "configuration"`.
- The `impact` field makes a peer-down event actionable: losing one HSS out of two is a warning, losing the last peer for a realm deserves an error, which is why realm-unreachable is a separate event.
- Making each spec list its own log events means later features (SCTP path events, topology-hiding mappings) define their logging up front.

### 14.11 Alarms and SASL

- SASL's `alarm_handler` is a `gen_event` manager; OTP's `os_mon` already raises memory and disk alarms through it, so it is the natural common entry point.
- The default handler only keeps `{Id, Description}` pairs: no severity, timestamps, acknowledgement or history. The SASL documentation expects it to be replaced.
- The replacement handler only forwards to the `opendsc_alarm` manager. A handler that crashes inside a `gen_event` manager is silently removed, which would lose alarms without trace; a forward-only handler cannot realistically crash, and the logic lives in a supervised process.
- Alarms are states, logs are events: a watchdog going to suspect is a log event; a peer down for longer than the debounce time is an alarm.
- SASL also provides supervisor, crash and progress reports through Logger (domain `[otp, sasl]`, included in the JSON stream) and `release_handler` for hot code upgrades. Upgrading without dropping SCTP associations is a stretch goal; `sasl` is in the release from the start so it stays possible.

### 14.12 Edge middleware

- RFC 6733 routing already distinguishes forwarding from local processing, so local delivery is a third routing outcome next to relay and proxy. Backends get every edge function for free and only see validated messages.
- New responsibilities introduced by the role:
  - Identity and capabilities: the node advertises real applications in CER/CEA (for example S6a, 16777251), not only the Relay Application-Id; each hosted backend has its own Diameter identity, one OTP `diameter` service per hosted identity.
  - Both directions: backends originate requests too (HSS: CLR, IDR; PCRF: RAR), through the same routing and edge layer.
  - Protection from slow backends: the node answers 5012 or 3004 before the peer's own timer fires, and handles duplicates as described in section 9.8 (correlation by Origin-Host and End-to-End Identifier, concurrent duplicates, bounded window).
  - Session affinity: all messages of a stateful session (Gy/Ro in F23, Gx in F25) reach the same backend instance, reusing the session store.
  - A stable message model: maps for in-node backends, the JSON contract for REST backends.
- The F3 test HSS becomes the first backend in F13, which proves the API with known flows; rewriting it in Elixir later is a bounded way to practise the language against a self-defined contract.

### 14.13 Backend integration: in-node and REST

| Aspect         | In-node (`opendsc_backend`)          | REST adapter                                                   |
| -------------- | ------------------------------------ | -------------------------------------------------------------- |
| Languages      | Erlang, Elixir                       | Any                                                            |
| Latency        | Function call in a monitored process | HTTP/2 round trip                                              |
| Failure domain | Same release, supervised             | Separate service; health checks and backend-unreachable alarm  |
| Contract       | Erlang behaviour, map messages       | Versioned JSON contract, OpenAPI document                      |
| Core changes   | —                                    | None: the adapter is itself a `opendsc_backend` implementation |

The 3GPP error convention is handled by the node for both: errors such as DIAMETER_ERROR_USER_UNKNOWN (5001) go in Experimental-Result with Vendor-Id 10415, not in Result-Code, so backend authors do not need to remember it.

### 14.14 Deployment

Linux bare metal or VMs with a release built on Linux for the server's architecture, managed by a systemd unit. Logs go to standard output and are captured by journald. The release includes `sasl` and `os_mon`. The Windows development environment is for authoring and local validation, not for producing deployable Linux release artifacts.

### 14.15 Documentation with every step

- Documentation written at the end of a project describes what the author remembers, not what the code does. Writing it in the same step as the code keeps it accurate and makes it part of the definition of done.
- Spec Kit artifacts (`spec.md`, `plan.md`, `tasks.md`) record intent per feature; the documents in `docs/` describe the system as it is now. Both are kept.
- The log event and alarm catalogues are generated from registry modules in code, with a test that fails when they are stale. They are the documents operators rely on most, and hand-written versions drift first.
- Configuration parameters are documented in the module that reads them, because that is where a developer changing the behaviour looks, and where a reviewer can see a new parameter arrive with its code. The schema records which module owns which parameter, so a test can keep the module documentation, the schema and `docs/installation.md` in agreement.
- ExDoc is used for both languages: OTP 27's `-moduledoc` and `-doc` attributes give Erlang modules the same documentation experience as Elixir, in one consistent format.
- The OpenAPI documents use JSON, in line with the no-YAML rule.
- Three areas keep each audience's documentation separate: operators read `docs/`, contributors read `docs/development/`, and everyone gets the generated API reference, which can never drift from the code because it is built from it.
- Publishing to GitHub Pages on every merge to main means the online documentation always describes the released code, without a manual step.
- `since` metadata on public functions records when each part of the API appeared, which matters once backends and the Elixir layer depend on it.

### 14.16 External review findings and corrections

An external review of the plan identified the following gaps; each is now addressed.

| Area                | Finding                               | Addressed in                                        |
| ------------------- | ------------------------------------- | --------------------------------------------------- |
| Diameter routing    | Routing rules insufficiently detailed | Principle 4; F6; section 9.5                        |
| Relay vs proxy      | Overlapping responsibilities          | Principle 4; F12; section 9.6                       |
| Security            | Incomplete security model             | Principle 15; F6, F9, F12, F15; section 9.9         |
| Duplicate detection | Approach too simplistic               | Principle 5; F13; section 9.8                       |
| Topology hiding     | AVP coverage incomplete               | F14 (AVP rules, key management, rotation, recovery) |
| Session management  | Binding model unclear                 | Principle 6; section 9.7                            |
| Gx/Rx/S9            | Binding assumptions                   | F25 (procedure table derived from TS 29.213)        |
| Gy/Ro               | Failover requirements incorrect       | F23                                                 |
| Configuration       | Atomicity did not cover all failures  | Principle 7; F10; section 9.1                       |
| REST backend        | JSON contract incomplete              | F16; section 9.4 contract rules                     |
| Observability       | Privacy and cardinality missing       | Principle 16; F4, F17; section 9.10                 |
| Operations          | Lifecycle requirements incomplete     | Principle 18; F11; section 9.11                     |
| Testing             | Too dependent on internal peers       | Principle 17; F7                                    |
| Governance          | Development requirements missing      | Principle 19; F2; section 9.12                      |

Two corrections in detail:

- Duplicate handling. The T flag only signals a likely retransmission; it is not an instruction to answer from a cache. Duplicates are correlated by Origin-Host and End-to-End Identifier regardless of the T flag, concurrent duplicates join the in-flight request, the window is bounded by the four-minute uniqueness period of RFC 6733, and application semantics decide (credit control relies on CC-Request-Number). Duplicate elimination applies only where the node is the final server (middleware role); relay and proxy roles forward duplicates and preserve the T flag.
- Gy/Ro failover. The earlier plan let the node move an ongoing credit-control session to an alternate OCS. Under RFC 8506, failover is the client's decision and is allowed only when CC-Session-Failover is FAILOVER_SUPPORTED; continuing on another OCS also requires that OCS to hold the session context and to protect against duplicate and out-of-sequence requests. The node therefore honours Destination-Host, routes client retransmissions as addressed with the T flag preserved, never reroutes a session on its own, and without Destination-Host selects an alternate only for sessions marked FAILOVER_SUPPORTED.

### 14.17 Erlang/OTP 28 and 29 findings

The project baseline moves from OTP 27 to OTP 29 (29.1.2 as of October 2026). Full analysis: [Erlang/OTP 28 and 29 — relevance for OpenDSC](https://claude.ai/artifact/R6peNSmXUWUaabhqwsoNos).

| Release  | Finding                                                                                                                                   | Used in                                    |
| -------- | ----------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------ |
| OTP 29   | `-unsafe` attributes; compiler warns on calls to unsafe OTP functions; `xref` finds unsafe and undocumented function calls                | Principles 12, 19; F2                      |
| OTP 29   | `ct_doctest` tests examples in module docs and documentation files                                                                        | Principle 12; F2                           |
| OTP 29   | `xref` applies `ignore_xref` itself instead of the build tool                                                                             | F2                                         |
| OTP 29   | New default warnings (deprecated `catch`, exported subexpression variables, `and`/`or`, alias matches); obsolete guards removed in OTP 30 | F2 cleanup                                 |
| OTP 29   | x25519mlkem768 is the most preferred TLS key exchange group by default                                                                    | F9                                         |
| OTP 29   | `is_integer/3` guard for range checks                                                                                                     | F12                                        |
| OTP 29   | Native records, experimental                                                                                                              | Not used (principle 14)                    |
| OTP 28   | Priority messages (EEP 76)                                                                                                                | F11, F26 (optional)                        |
| OTP 28   | Nominal types (EEP-69), Dialyzer opaque rework                                                                                            | F2                                         |
| OTP 28   | SSL optimised; `public_key` ASN.1 modules modernised, API compatible                                                                      | F9                                         |
| OTP 28   | Source SBOM (SPDX 2.2) for OTP itself                                                                                                     | F2 supply chain                            |
| diameter | Bundled DOIC dictionary `diameter_gen_doic_rfc7683` via `avp_dictionaries`                                                                | F26                                        |
| diameter | T flag set in `prepare_retransmit/3` on failover                                                                                          | F6                                         |
| diameter | `proxy` and `resend` options of `handle_request/3` (documented in 2.5.2)                                                                  | F12                                        |
| diameter | `indirect_inherits` for `diameter_make:codec/2` (2.6)                                                                                     | F18–F26 dictionaries                       |
| diameter | `capabilities_cb`, `accept`, `disconnect_cb`, `incoming_maxlen`, `string_decode`, SCTP `unordered`                                        | F1, F8, F11, F12                           |
| Security | diameter 2.7.2 fixes a loop and a crash in `diameter_dist:route_session/2` on zero-length AVPs                                            | F13 (if `diameter_dist` is used)           |
| Security | SCTP ERROR/ABORT chunk parsing buffer overflow fixed (OTP 28.5.0.2, OTP 29 patch line)                                                    | F8                                         |

Caveats: pin the exact OTP patch release and track new ones. Elixir support for OTP 29 is confirmed from Elixir 1.20 (section 14.18).

Sources: [OTP 29.0 announcement](https://www.erlang.org/news/188), [OTP 29 downloads](https://www.erlang.org/downloads/29), [OTP 28 highlights](https://www.erlang.org/blog/highlights-otp-28/), [OTP 28 downloads](https://www.erlang.org/downloads/28), [diameter release notes](https://www.erlang.org/doc/apps/diameter/notes.md), [OTP 28.5.0.2 patch notes](https://www.erlang.org/patches/OTP-28.5.0.2), [OTP 29.1.2 release](https://github.com/erlang/otp/releases/tag/OTP-29.1.2).

### 14.18 Elixir 1.19 and 1.20 findings

The Elixir layer uses Elixir 1.20.x (1.20.2 as of October 2026): it requires OTP 27+ and is compatible with OTP 29, while Elixir 1.19 states support for OTP 28.1 and later. Full analysis: [Elixir 1.19 and 1.20 — relevance for OpenDSC](https://claude.ai/artifact/JHZ7xjHU63DXp6nngXcK84).

| Release | Finding                                                                                                                               | Used in                      |
| ------- | ------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------- |
| 1.20    | Gradual type checking of every program without annotations; reports verified bugs and dead code with a very low false-positive rate   | Principle 19; F2, F15, F16   |
| 1.20    | Map typing: keys tracked across all key types; `Map.fetch!` propagates required keys; missing keys caught at compile time             | F16 JSON codec               |
| 1.20    | Type inference of guards, function bodies and across clauses; occurrence typing for `case`, `cond`, `with`; redundant-clause warnings | F15, F16                     |
| 1.20    | No user-written type signatures yet                                                                                                   | Dialyzer kept (principle 19) |
| 1.20    | Logger backends deprecated in favour of handlers                                                                                      | Principle 8; F4, F15         |
| 1.20    | `ExUnit.CaptureLog` `:formatter` option                                                                                               | F15, F16 log assertions      |
| 1.20    | `Process.get_label/1`; `mix test --dry-run`; Software Bill of Materials guide                                                         | F17, F2                      |
| 1.20    | Raw CR line endings disallowed in source for security                                                                                 | No impact on new code        |
| 1.19    | Type checking of protocol dispatch and implementations                                                                                | F16 JSON encoding            |
| 1.19    | Type inference and checking of anonymous functions and captures                                                                       | F15, F16                     |
| 1.19    | OptionParser errors list the available options                                                                                        | F15 CLI                      |
| 1.19    | OpenChain compliance; source SBoM in CycloneDX 1.6+ and SPDX 2.3+                                                                     | F2 supply chain              |
| 1.19    | Up to 4x faster compilation; `MIX_OS_DEPS_COMPILE_PARTITION_COUNT`                                                                    | CI build times               |

Sources: [Elixir v1.20 announcement](https://elixir-lang.org/blog/2026/06/03/elixir-v1-20-0-released/), [Elixir v1.20.0 release notes](https://elixirforum.com/t/elixir-v1-20-0-released/75566), [Elixir v1.19 announcement](https://elixir-lang.org/blog/2025/10/16/elixir-v1-19-0-released/), [Elixir releases](https://github.com/elixir-lang/elixir/releases).

### 14.19 Refinement before Spec Kit

The original F1 combined peer connectivity, routing and configuration in one feature and proved too large to implement. Refining it one question at a time exposed decisions that a single `/speckit-specify` prompt had left implicit: connection direction, admission rules, timers, CER content, how to answer requests nothing can route yet, and conflicts with the constitution. The result was a smaller F1 and a new F3.

- Refinement and `/speckit-clarify` are complementary: refinement decides what the increment is; clarify checks the spec Spec Kit generated from it.
- The definition of ready makes "refined" checkable, and principle 13 lets `/speckit-analyze` flag a feature that skipped it.
- Separate files in `docs/increments/` keep the plan readable as the number of refined increments grows; the plan keeps only the roadmap, the shared reference and the Spec Kit texts.
- Refining one increment ahead, rather than all 21 at once, keeps specifications grounded in what the previous increment taught.

## 15. Name candidates considered

| Round                            | Name                 | Idea                                                                                    |
| -------------------------------- | -------------------- | --------------------------------------------------------------------------------------- |
| Geometry and borders             | Perimeter            | The edge agent lives on the network perimeter; circle geometry like Diameter and RADIUS |
|                                  | Tangent              | Touches a circle at one point: the single controlled contact with a partner network     |
|                                  | Isthmus              | A narrow strip joining two lands, like the agent joining a home network to the IPX      |
|                                  | Sagitta              | Height of an arc in geometry; Latin for arrow, for routing messages                     |
|                                  | Valico               | Italian for mountain pass or border crossing, where traffic is checked                  |
| Names containing "dra"           | erldra               | Erlang + DRA; follows OTP naming conventions as-is                                      |
|                                  | dradea               | DRA + DEA in one word                                                                   |
|                                  | dradiam              | DRA + Diameter                                                                          |
|                                  | Exedra               | Semicircular architectural recess, bounded by a diameter; "Ex" nods to Elixir           |
|                                  | Dragoman             | Historical interpreter between parties speaking different languages                     |
| Updated scope (edge and hosting) | Limen                | Latin for threshold, the line every request crosses                                     |
|                                  | Portico              | Covered entrance where visitors are received and directed                               |
|                                  | Dogana               | Italian for customs house: inspect, screen, let through or turn back                    |
|                                  | Atrium               | Roman central hall from which every room opened, like hosted backends                   |
|                                  | Diaulos              | Greek out-and-back race: request out, answer back                                       |
| Technical                        | **OpenDSC** (chosen) | Open Diameter Signaling Controller; recognised industry category, collision risk        |
|                                  | DEMA                 | Diameter Edge and Middleware Agent; clean module prefix                                 |
|                                  | diamedge             | Diameter + edge; self-explanatory, slightly long as a prefix                            |
|                                  | DXG                  | Diameter eXchange Gateway; shortest prefix, harder to search                            |
|                                  | erldsc               | Erlang Diameter Signaling Controller; names the platform                                |
