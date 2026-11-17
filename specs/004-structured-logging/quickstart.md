# F4 Validation Quickstart

F4 is isolated local work; it does not close F1/F2, Linux deployment, hosted
governance, or release acceptance. Do not run full EUnit, CT or coverage in
parallel with one another.

## Focused checks

Run from the repository root with the pinned OTP/rebar toolchain:

```powershell
$env:ERL_FLAGS = "+S 1:1 +A 0"
rebar3 compile
rebar3 eunit --module=opendsc_log_tests,opendsc_events_tests,opendsc_registry_tests
rebar3 ct --suite=test\opendsc_routing_SUITE.erl --case=realm_unreachable
rebar3 ct --suite=test\opendsc_routing_SUITE.erl
rebar3 ct --suite=test\opendsc_docs_SUITE.erl
escript scripts\gen_catalogues.escript --check
escript scripts\check_readme.escript --check
```

Stop on a failure and correct it before proceeding. The route-outage case
must observe peer-down plus exactly one realm-unreachable event, suppress a
duplicate terminal observation, reconnect the route and observe a new event
on the next outage.

## Privacy/schema observations

Unit tests use synthetic values only and verify:

- nested schema objects and explicit nulls, with no top-level legacy context
  keys or numeric `timestamp`;
- six fractional digits and a trailing UTC `Z` in `ts`;
- masking of IMSI (both 2- and 3-digit MNC), MSISDN given country-code
  length, IPv4 and IPv6; invalid private prefix metadata fails closed;
- no synthetic authentication/profile/raw-Session-Id/payload markers in logs;
- safe `runtime.sasl`, `runtime.os_mon`, and generic report classification;
- catalogue completeness and sensitivity metadata.

## Full local acceptance

After focused checks pass, run the repository's normal serial verification:
compile, xref, Dialyzer, full EUnit, full Common Test, fresh combined
handwritten-core coverage >=80%, strict documentation and catalogue/README
checks. A fresh coverage marker must precede the full EUnit run; run full CT
and the combined coverage check only after EUnit succeeds. See
`docs/development/testing.md` for exact current commands.

Record each actual command and result below; do not infer passing evidence from
older F3 runs.

## Evidence

### Implementation evidence (2026-11-06)

The local implementation is present; F4 acceptance remains incomplete.

- `rebar3 compile`, `rebar3 xref`, and `rebar3 dialyzer` passed.
- Focused EUnit passed: logger/events/registry **38/38** and catalogue
  contract **8/8**.
- Focused Common Test passed: route outage **1/1**, routing suite **7/7**,
  and documentation suite **9/9**.
- `escript scripts\gen_catalogues.escript --check`,
  `escript scripts\check_readme.escript --check`, and strict ExDoc passed.
- An earlier full `rebar3 eunit --cover` attempt ended with **106 tests,
  1 failure, 3 cancelled**. The stale F3 status assertion was corrected.
  A subsequent fresh-marker coverage run was initially cancelled after a
  nested dependency-tool process exceeded its 60-second deadline; isolated
  tooling tests and a later full run passed. No timeout or dependency
  acceptance requirement was weakened.

### Final local acceptance (2026-11-07)

- After aligning the ExDoc inventory fixture with the F4 page, the targeted
  `rebar3 eunit --module=opendsc_examples_tests` check passed **3/3**.
- A complete `rebar3 eunit` run passed **124/124** in 3214.351 seconds. This
  run did not export coverage and does not satisfy T023.
- Diagnosis: the earlier failure originated from `opendsc_tool_inventory_tests`
  waiting for a nested `dependencies.escript` process until its 60-second
  deadline. The standalone tool command completed in about 9 seconds;
  under EUnit coverage the isolated inventory generator passed in about
  32 seconds, and all 12 tests in the module passed. Because the nested calls
  commonly took 30–45 seconds, the prior timeout was intermittent slowness,
  not a reproducible hang. No unrelated timeout was increased.
- A fresh marker was started with `escript scripts\check_coverage.escript begin`.
  Full `rebar3 eunit --cover` passed **124/124** in 3277.899 seconds.
- The first full CT attempt exposed four stale flat-schema test assertions.
  They were updated to read config maps directly and event `details` through
  the nested-schema helper; targeted `startup_policy`, `peer_file`, and
  `configuration_snapshot` cases passed.
- The subsequent full `rebar3 ct --cover` passed **120/120**.
- `escript scripts\check_coverage.escript check` passed with **89.28%**
  combined handwritten-core coverage (**1049/1175 executable lines**);
  `rebar3 cover --min_coverage=80` passed at **89%** total.
- The repository-wide `rebar3 fmt --check` remains non-green across 17 Erlang
  files, including untouched files and files containing existing staged and
  unstaged work. No sweeping formatter rewrite was applied to avoid changing
  unrelated user/F1/F3 edits; the modified Common Test cases were compiled and
  passed in the full CT run.
- F4 task status: **24/24 complete**; T023 is verified. This is local Windows
  acceptance only, not Linux, hosted, main-integration, or release acceptance.

No F1, F2 or F3 acceptance gate was changed. At this 2026-11-07 F4 acceptance,
F1 remained 57/58 with T051 explicitly waived; F2 remained 58/76; F3 remained
locally accepted at 20/20, EUnit 118/118, CT 119/119 and 89.52% coverage
(829/926). Linux runtime, hosted, main-integration and release acceptance
remain separate.

### Refinement baseline (2026-11-06)

The user explicitly authorized isolated F4 work while F2 remains 58/76;
F2 gates remain unchanged. F3 is locally accepted at 20/20 tasks with
compile/xref/Dialyzer passing, EUnit 118/118, CT 119/119, and fresh combined
coverage 89.52% (829/926). At this 2026-11-06 baseline, F1 remained 57/58
with T051 explicitly waived. No Linux, hosted, main-integration, or release
acceptance is inferred.
The existing application already uses OTP Logger, `json`, the event registry,
private peer registry, Common Test capture handler, and catalogue generator.
No dependency, runtime setting, new sink, or ignore rule is needed.
`pix cache update` could not run because `pix` is unavailable; no local
`org/elixir/app-nf/openapi` convention files were found.

### Current F1 status reconciliation (2026-11-09)

F1 T051 subsequently passed local Linux validation with OTP 29.1.2, as
recorded in the F1 quickstart. This does not establish production deployment
acceptance; the dated F4 baseline and final local acceptance evidence above
are preserved as historical records.

Checkout at refinement start: `main`, revision `3d576c6`. Existing uncommitted
F3 and earlier user changes were present and preserved. No checkout branch
switch, fetch, commit, push, or F4 PR was made.

### Focused Linux validation (2026-11-09)

Environment: Linux, OTP 29.1.2, rebar3 3.28.0,
`ERL_FLAGS='+S 1:1 +A 0'`.

| Command | Result |
| --- | --- |
| `rebar3 compile` | Exit 0 |
| `rebar3 eunit --module=opendsc_log_tests,opendsc_events_tests,opendsc_registry_tests` | Exit 0; 46 tests, zero failures |
| `rebar3 ct --suite=test/routing/opendsc_routing_SUITE.erl --case=realm_unreachable` | Exit 0; one test passed |
| `rebar3 ct --suite=test/routing/opendsc_routing_SUITE.erl` | Exit 0; 11 tests passed |
| `rebar3 ct --suite=test/governance/opendsc_docs_SUITE.erl` | Exit 0; 9 tests passed |
| `escript scripts/gen_catalogues.escript --check` | Exit 0 |
| `escript scripts/check_readme.escript --check` | Exit 0 |

The documentation suite exposed stale README code-block line coordinates in
`test/fixtures/documentation-inventory.config`; the fixture was updated to
match the current README and all nine documentation tests then passed. This
refresh did not run full Linux EUnit/CT, xref, Dialyzer, or combined coverage.
The full local run above was on Windows and is historical, non-target evidence;
it does not establish Linux acceptance. Linux deployment, hosted,
main-integration, and release acceptance are not claimed.
