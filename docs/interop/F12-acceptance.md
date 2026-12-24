# F12 Acceptance Evidence

**Status:** Partial; F12 acceptance is not complete. Results below were
collected on the working tree at revision `0da6f73` on `main`; the worktree
contained uncommitted changes. Additional focused checks below were run later
on the same worktree, still based on `0da6f73`. Runtime was OTP 29.1.2 with
rebar3 3.28.0
(`rebar3 --version` reported Erlang/OTP 29, ERTS 17.1.1).

## Latest acceptance update

### 2026-11-25 T082 fresh nightly report: partial, blocked

Checkpoint `F12-20261125-build-nightly-partial`; report captured at
2026-11-25T00:56:59Z by the local Copilot CLI runner on Linux. HEAD was
`5942df2e6862` on `main`; the worktree was dirty (82 status entries), with
fingerprint
`e8e64f99a32e0dcd6032cac061d8df5840494b7c0e588f56d4814c6ed7d22229`.
The pinned runtime check reported OTP 29.1.2; `rebar3 --version` reported
rebar3 3.28.0 on Erlang/OTP 29, ERTS 17.1.1. `tshark` was available at
`/usr/bin/tshark`.

The fresh shared test base was
`/tmp/opendsc-f12-nightly-20261125-000825`; the coverage marker was started
there before EUnit and CT. Ordered results:

- `escript scripts/check_otp.escript`, `rebar3 fmt --check`,
  `rebar3 compile` and `rebar3 xref`: **pass**.
- `rebar3 dialyzer --base-plt-location
  /tmp/opendsc-f12-nightly-20261125-000825/isolated-plt`: **fail**, 25
  warnings.
- `escript scripts/check_coverage.escript begin`: **pass**.
- `rebar3 eunit --cover --dir test/alarms/core,test/alarms/disk,test/alarms/history,test/config,test/diameter,test/governance,test/lifecycle,test/logging,test/peer,test/routing,test/support,test/transport`:
  **fail**, 1,376 tests, 26 failures and 4 cancelled in 930.461 seconds.
  Failure output includes `test_sampler_not_ready` from the alarm-disk test
  support.
- `rebar3 ct --cover`: **interrupted after 30 Common Test failures**, all in
  `opendsc_config_SUITE`, each reporting `test_sampler_not_ready` while
  waiting for the sampler socket. Failed cases were `bootstrap_template`,
  `bootstrap_clean_stop`, `bootstrap_failed_start_no_lkg`,
  `bootstrap_missing_state`, `bootstrap_invalid_state`,
  `schema1_fresh_restart`, `peer_validation_mode_apply_rollback`,
  `schema1_recovery_preserves_artifacts`,
  `schema1_distinct_version_recovery`, `schema1_rejects_old_inputs`,
  `schema1_seed_does_not_replace_existing_state`,
  `schema1_mutations_require_audit`, `seeded_administrator_authenticates`,
  `audit_owner_does_not_authorize_direct_mutation`,
  `local_apply_requires_synchronized_audit`,
  `local_credential_change_preserves_final_administrator`,
  `local_invalid_credential_is_audited`, `local_failed_intent_has_no_effect`,
  `local_failed_outcome_is_uncertain`,
  `schema1_service_replacement_preserves_relay`,
  `schema1_audited_endpoint_replacement`, `schema1_audited_endpoint_swap`,
  `schema1_audited_endpoint_rollback`,
  `schema1_audited_occupied_endpoint`,
  `schema1_audited_candidate_fenced`,
  `schema1_audited_inverse_failure`, `warm_step_failures`,
  `candidate_before_peer_up`, `same_id_replacement` and
  `pending_and_duplicate_join`. The run was stopped after this repeated
  setup failure to limit load on the shared environment; no result is claimed
  for remaining CT suites.

The coverage marker check and 80% threshold were **not reached**, so there is
no combined numerator/denominator or coverage pass. Release assembly,
dependency default/test inventory checks and audits, catalogue/README checks
and strict ExDoc were **not reached**; no release path, digest or inventory is
claimed. T082 remains incomplete, and this partial run is not an ordered
acceptance pass.

### 2026-11-24 T090-T095 peer validation-mode focused evidence

On pinned OTP 29.1.2/rebar3 3.28.0, after the operator documentation updates:

- `rebar3 eunit --module=opendsc_log_tests,opendsc_events_tests,opendsc_config_schema_tests,opendsc_config_snapshot_tests,opendsc_s6a_validation_tests`: **179 tests, 0 failures**.
- `rebar3 ct --suite=test/routing/opendsc_routing_SUITE --case=malformed_s6a_live_inputs,malformed_s6a_answer_no_retry,validation_mode_non_strict_request,validation_mode_non_strict_answer`: **4/4 passed**.
- `rebar3 ct --suite=test/config/opendsc_config_SUITE --case=schema1_fresh_restart,peer_validation_mode_apply_rollback`: **2/2 passed**.
- `rebar3 fmt --check`, `escript scripts/gen_catalogues.escript --check`,
  `escript scripts/check_readme.escript --check`, and `git diff --check`: pass.

These focused results cover schema, S6a/S6d validation, strict/non-strict
request and answer routing, malformed-input denial/no-retry, logging/event
safety, persistence, warm apply/rollback and restart. They do not establish
full F12 acceptance: the production dictionary, broader standards-validation
gates and final pinned Build fast tier remain open.

### 2026-11-24 FR-013 native name-presentation regressions

Pinned OTP 29.1.2/rebar3 3.28.0 verified:

- `rebar3 eunit --module=opendsc_config_snapshot_tests`: **21 tests, 0 failures**.
- `cd apps/nf/opendsc_management && mix test test/native_configuration_resources_test.exs --only named_configuration`: **2 passed**.
- `cd apps/nf/opendsc_management && mix format --check-formatted test/native_configuration_resources_test.exs`: pass.

The native export, REST version view and `config view VERSION` CLI path present
unambiguous aliases and scoped command names. Tests retain unknown numeric IDs,
legacy unscoped numeric commands and colliding aliases as numbers, and verify
presentation does not change stored version bytes or history digests. This is
focused FR-013 evidence only; it does not close F12 acceptance.

### 2026-11-23 local synthetic S6a/S6d convergence evidence

Pinned OTP 29.1.2/rebar3 3.28.0 ran nine focused routing cases with the
synthetic loopback peer harness:

- `s6a_forwarding`
- `s6a_command_pair_forwarding`
- `malformed_s6a_live_inputs`
- `screening_spoofed_origin`
- `screening_denies_egress_peer`
- `role_mapping_wire_audit`
- `s6a_air_node_type`
- `proxy_optional_drmp_removal`
- `same_id_retry`

All nine passed. This evidence exercises authorized forwarding, screening
rejection and malformed/live validation with prohibited targets unchanged.
It supplements, rather than replaces, the ordered full acceptance gate.

### 2026-11-23 remaining convergence blockers

The S6a/S6d validator suite passed 58/58 and the routing suite passed 52/52
on pinned OTP 29.1.2/rebar3 3.28.0. Compile and xref pass after deterministic
dictionary regeneration. Strict ExDoc passes.

The ordered full acceptance sequence remains blocked:

- T052 is verified: `opendsc_config_tests` passed 152/152 on pinned OTP
  29.1.2; dependent snapshot/guard/S13 suites passed 39/39.

- the full `opendsc_config_tests` module passed 152/152 after SCTP,
  known-version, guard, and caller-timeout fixture reconciliation;
- dependent snapshot, guard, and S13 config suites passed 39/39;
- the final fresh EUnit run reported 24 failures, including stale config
  fixtures and SCTP/known-version cases;
- a dependency/audit clean-worktree gate rejects this checkout's unrelated
  dirty/untracked work;
- the 80% combined fresh EUnit/CT coverage gate has not completed successfully;
- remaining standards-conditional tasks identify explicit open questions in
  `specs/012-s6a-proxy-screening/research.md` (for example immediate-use intent,
  unmapped sender node context and other RAT/context-dependent predicates).

These are recorded as blockers, not passes. No external interoperability
result is claimed.

### 2026-11-23 T082 implementation check

Pinned OTP 29.1.2/rebar3 3.28.0 verification showed:

- `escript scripts/check_otp.escript`: pass.
- `rebar3 fmt --check`: pass.
- `rebar3 compile`: pass.
- `rebar3 xref`: pass.
- `rebar3 dialyzer`: blocked by 24 warnings, including unrelated generated
  SLg/SLh dictionary warnings and stale F10 schema-3 migration type branches.
- `rebar3 release`: pass.
- T082 remains open; dependency inventory/audit and clean-worktree acceptance
  require resolution of the reported blockers without cleaning or rewriting
  unrelated dirty/untracked work.

### 2026-11-23 T080 synthetic-routing regression attempt

The complete `test/routing/opendsc_routing_SUITE` run on pinned OTP 29.1.2
passed 24 TCP synthetic cases and skipped 25 SCTP cases; 3 TCP cases failed:

| Case | Outcome | Evidence |
|---|---|---|
| `restart_routes` | Fail | Runtime mutation returned `audit_unavailable` at the direct `opendsc_config:apply/2` fixture path. |
| `same_id_retry` | Fail | Host process exit status was not different from `normal` in this run. |
| `avp_selection` | Fail | Candidate route AVP matches were rejected as `invalid_avp_match` during snapshot preparation. |

SCTP availability was not established for the skipped group, so no SCTP pass
is claimed. This run does not establish T080 synthetic proxy, screening,
and validation acceptance. It is recorded because it demonstrates the
remaining T052/T055/T059 fixture and suite blockers explicitly.

On 2026-11-23, the `restart_routes` and `avp_selection` routing fixtures
were repaired and rerun independently on pinned OTP 29.1.2:

- `restart_routes` passed with the seeded audited `opendsc_config:command/2`
  route mutation path.
- `avp_selection` passed with invalid individual routes removed from the
  live whole-document fixture; invalid-match coverage remains in dedicated
  route compiler/schema tests.
- The focused `opendsc_s6a_validation_tests` suite passed 58/58 on pinned
  OTP 29.1.2.

The remaining `same_id_retry` failure is a disposable child-node primary
fixture failure (`invalid_primary` / `enoent`), not a routed transaction
result. T080 remains open until that child fixture and synthetic replay
evidence pass completely.
The private `diameter_file` override attempt did not resolve the disposable
child's `enoent`; the override was reverted and no unrelated fixture behavior
was changed. The remaining blocker is fixture startup, not retry semantics.

### 2026-11-23 T081 trusted-context validation

The callback supplies trusted ingress node context from the admitted peer's
configured `s6a_node_type` or partner-scoped origin-node mapping.
`opendsc_s6a_validation_tests` passed 58/58 on pinned OTP 29.1.2, including
AIR grouped-exclusivity and RAT-Type membership context checks. This closes
T081 implementation evidence; broader standards applicability remains bounded
by the recorded research and live-wire cases.

On 2026-11-16, the pinned full acceptance test run passed **964 EUnit tests**
and **330 Common Tests** (one Windows-only skip) in the same isolated
`REBAR_BASE_DIR`. The coverage freshness checker reported **81.58%**
(8,668/10,625 handwritten executable lines), and
`rebar3 cover --min_coverage=80` passed. The admission classification found
by the full CT run was corrected: an outbound-only identity rejected by a
configuration-managed dedicated endpoint now reports `identity_mismatch`,
while the legacy shared-listener path retains `wrong_direction`.
OTP, formatting, compile, xref, Dialyzer, release assembly, generated
catalogues, README validation, and strict ExDoc passed. Dependency inventory
checks and audits remain blocked because the dependency script requires a
clean source worktree; this checkout contains pre-existing unrelated changes,
which were preserved. T082 and overall F12 acceptance remain open.

On 2026-11-16, screening-answer verification passed 86 focused schema and
validator EUnit tests, all 50 routing Common Tests, IPv4 and IPv6 SCTP
`incoming_maxlen` boundary cases. `rebar3 fmt --check`, `rebar3 xref`, and
`rebar3 dialyzer` passed on OTP 29.1.2. The live rejection checks validate
3002 with E-bit set and 5003 with E-bit clear, including the required S6a
Auth-Session-State. IPv6 SCTP
rejects 516-byte messages and accepts 512-byte messages; TLS remains
unsupported by the production service. This does not complete the ordered acceptance gate: remaining conditional
validation and dependency/audit failures remain outstanding. Independent-peer
testing is optional evidence and is not an F12 acceptance requirement. The repository-wide
`git diff --check` also reports pre-existing trailing whitespace in the
unrelated dirty `dia/ts29272_s6a_s13_r19.dia`; scoped checks of the changed
files pass.

On 2026-11-16, Service-Selection syntax validation passed 60 validator and
dictionary EUnit tests, a live malformed-request no-forward case, formatting,
xref and Dialyzer on OTP 29.1.2. T024 and F12 acceptance remain open.

On 2026-11-16, case-insensitive APN uniqueness validation passed 59 validator
and dictionary EUnit tests, the live malformed-request no-forward case,
formatting, xref and Dialyzer on OTP 29.1.2. T024 and F12 acceptance remain
open.

On 2026-11-16, wildcard APN conditions passed 59 validator and dictionary
EUnit tests, the live malformed-request no-forward case, formatting, xref and
Dialyzer on OTP 29.1.2. T024 and F12 acceptance remain open.

On 2026-11-16, CSG-Id padding validation passed 58 validator and dictionary
EUnit tests, live malformed-request no-forward and valid forwarding cases,
formatting, xref and Dialyzer on OTP 29.1.2. T024 remains open.

On 2026-11-16, APN static address validation began rejecting duplicate IP
families while preserving valid IPv4/IPv6 pairs. The 57 validator and
dictionary EUnit tests, live malformed-request no-forward case, formatting,
xref and Dialyzer passed on OTP 29.1.2. T024 remains open.

On 2026-11-16, shared MDT validation added logged-job interval/duration
and immediate-job M1 reporting conditions without inferring the radio-access
type. The 56 validator and dictionary EUnit tests, live malformed-request
no-forward case, formatting, xref and Dialyzer passed on OTP 29.1.2.
T024 and RAT-specific MDT conditions remain open.

On 2026-11-16, immediate NR MDT validation added RRM-period, M1
reporting-trigger and A2 threshold conditions and NR threshold ranges.
The 55 validator and dictionary EUnit tests, live malformed-request
no-forward case, formatting, xref and Dialyzer passed on OTP 29.1.2.
Other conditional validation and T024 remain open.

On 2026-11-16, IDA monitoring-status correlation was extended to distinguish
SCEF identities and count distinct event pairs while allowing anonymous
statuses. The 53 validator and dictionary EUnit tests, existing live
malformed-answer no-retry case, formatting, xref and Dialyzer passed on
OTP 29.1.2. Anonymous statuses cannot prove SCEF attribution, and T024 remains
open.

On 2026-11-16, successful IDAs were checked for statuses matching requested
monitoring references, including extended and deletion IDs. The 52 validator
and dictionary EUnit tests, live partial-answer no-retry case, formatting,
xref and Dialyzer passed on OTP 29.1.2. SCEF identity and multiplicity
correlation and broader T024 work remain open.

On 2026-11-16, Monitoring-Event-Configuration validation began requiring
at least one normal or deletion reference ID, including extended IDs.
The 51 validator and dictionary EUnit tests, live malformed-request
no-forward case, formatting, xref and Dialyzer passed on OTP 29.1.2.
T024 remains open.

On 2026-11-16, successful IDAs to monitoring-configuration requests were
checked for a Monitoring-Event-Config-Status AVP, including raw relay
requests. The 51 validator and dictionary EUnit tests, live malformed-answer
no-retry case, formatting, xref and Dialyzer passed on OTP 29.1.2. Matching
all statuses to requested events and the broader T024 work remain open.

On 2026-11-16, a successful IDA to an IDR requesting current location without
the required location-information flag was rejected. The 50 validator and
dictionary EUnit tests, live malformed-answer no-retry case, formatting,
xref and Dialyzer passed on OTP 29.1.2. T024 remains open.

On 2026-11-16, the IDR dictionary grammar was corrected to admit IDR-Flags,
and successful IDAs were checked for requested EPS user-state and location
information. The 50 validator and dictionary EUnit tests, live
malformed-answer no-retry case, formatting, xref and Dialyzer passed on OTP
29.1.2. T024 and F12 acceptance remain open.

On 2026-11-16, predecoded application answers with duplicate Result-Code or
Experimental-Result AVPs were changed to return 5009 and identify the second
offending AVP rather than crash or accept the duplicate. The 49 validator and
dictionary EUnit tests, live malformed-answer no-retry case, formatting, xref
and Dialyzer passed on OTP 29.1.2. T024 remains open.

On 2026-11-16, generic-answer top-level known extensions gained
dictionary-aware validation while unknown extensions remain preserved.
The 48 validator and dictionary EUnit tests, live forwarding and
malformed-answer no-retry cases, formatting, xref and Dialyzer passed on OTP
29.1.2. T024 remains open.

On 2026-11-16, known grouped S6a extensions in generic-answer Proxy-Info
were checked with the application dictionary and existing semantic rules.
The 48 validator and dictionary EUnit tests, live forwarding and
malformed-answer no-retry cases, formatting, xref and Dialyzer passed on OTP
29.1.2. T024 remains open.

On 2026-11-16, generic answer validation was corrected to preserve known
mandatory scalar S6a extensions within Proxy-Info, without masking unknown or
malformed extensions. The 48 validator and dictionary EUnit tests, live
forwarding and malformed-answer no-retry cases, formatting, xref and Dialyzer
passed on OTP 29.1.2. Grouped extensions and broader T024 validation remain
open.

On 2026-11-16, Ext-PDP-Type validation was restricted to the IPv4v6 value
required by TS 29.272 §7.3.75A and TS 29.060 §7.7.27. The 48 validator and
dictionary EUnit tests and live malformed-request no-forward case passed;
formatting, xref and Dialyzer passed on OTP 29.1.2. T024 remains open.

On 2026-11-16, validation of a base-AVP projection of generic E-bit answers
detected malformed Experimental-Result and Proxy-Info groups while retaining
S6a extensions in the original packet. The 48 validator and dictionary EUnit
tests and the live malformed-answer no-retry case passed; formatting, xref and
Dialyzer passed on OTP 29.1.2. This is partial T024 evidence, not F12
acceptance.

On 2026-11-16, generic E-bit answer validation was corrected to require
Result-Code and origin identifiers while permitting the optional
Experimental-Result under RFC 6733 §7.2. Known S6a vendor extensions remain
accepted. The 48 validator and dictionary EUnit tests, a focused
malformed-answer no-retry routing case, formatting, xref and Dialyzer passed
on OTP 29.1.2. Complete generic error-answer validation remains open; this is
partial T024 evidence, not F12 acceptance.

On 2026-11-16, Battery-Indicator flag validation passed 48 validator and
dictionary EUnit tests and a live IDR no-forward case. Formatting, xref and
Dialyzer passed on OTP 29.1.2. T024 remains open.

On 2026-11-16, report Monitoring-Type, PDN status and traffic profile
value checks, and predecoded missing Service-Selection handling passed 47
validator and dictionary EUnit tests. A focused live routing case rejected
invalid monitoring values without forwarding. Formatting, xref and Dialyzer
passed on OTP 29.1.2. T024 remains open.

On 2026-11-16, PDN report IP address and dual-stack conditions passed 44
validator and dictionary EUnit tests, formatting, xref and Dialyzer on OTP
29.1.2. IPv6 address and prefix cannot be distinguished by the Address AVP;
prefix-specific lower-bit validation remains open. T024 remains open.

On 2026-11-16, selected PDN status-report type and Non-IP dependencies
passed 43 validator and dictionary EUnit tests and two focused live routing
cases. An optional NOR extension with an invalid PDN type was not forwarded.
Formatting, xref and Dialyzer passed on OTP 29.1.2. T024 remains open.

On 2026-11-16, monitoring-report reachability and PDN status conditions passed
42 validator and dictionary EUnit tests and two focused live routing cases.
Malformed optional NOR extensions were not forwarded, and a malformed IDA was
discarded without retry. Formatting, xref and Dialyzer passed on OTP 29.1.2;
T024 and F12 acceptance remain open.

On 2026-11-16, location-reporting type and accuracy validation passed 41
validator and dictionary EUnit tests and the focused live malformed-input
routing case. Invalid values were rejected without forwarding. Formatting,
xref and Dialyzer passed on OTP 29.1.2. T024 remains open.

On 2026-11-16, communication-pattern timing dependencies and the defined
domains of the seven corrected monitoring AVPs and active Monitoring-Type
passed 40 validator and
dictionary EUnit tests and the focused live malformed-input routing case.
Live IDRs reject an on-demand pattern with a duration and an undefined periodic
indicator and an undefined active Monitoring-Type without forwarding.
Deletion-only Monitoring-Type remains ignored. Formatting, xref and Dialyzer
passed on OTP 29.1.2. T024 remains open.

On 2026-11-16, the seven monitoring AVP dictionary type corrections and
Node-Type domain validation passed 39 dictionary and validator EUnit tests,
including decoded-wire unsigned representation checks. `rebar3 fmt --check`, `rebar3 xref` and
`rebar3 dialyzer` passed on OTP 29.1.2. Monitoring value-domain validation,
T024 and F12 acceptance remain open.

On 2026-11-16, DSR External-Identifier withdrawal and RSR reset/subscription
group conditions passed 33 validator EUnit tests and the focused live malformed
input routing case on OTP 29.1.2. The live cases reject invalid DSR and RSR
requests without forwarding. `rebar3 fmt --check`, `rebar3 xref` and
`rebar3 dialyzer` passed. This is partial T024 evidence, not F12 acceptance.

On 2026-11-16, exact duplicate APN service selection and monitoring-event
checks passed 36 validator/dictionary EUnit tests and two focused routing
cases on OTP 29.1.2. Live IDR cases reject malformed data without forwarding.
Formatting, xref and Dialyzer passed; these are partial T024 evidence, not F12
acceptance.

On 2026-11-16, APN context checks passed 30 validator EUnit tests and two
focused routing cases on OTP 29.1.2. An invalid IDR is not forwarded and an
invalid ULA is discarded without retry; partial IDR updates remain supported.
Formatting, xref and Dialyzer passed. This is partial T024 evidence, not F12
acceptance.

On 2026-11-16, Subscriber-Status barring dependencies passed 29 validator
EUnit tests and two focused routing cases on OTP 29.1.2. The live cases
reject an invalid IDR without forwarding and discard an invalid ULA without
retry. Formatting, xref and Dialyzer passed. These are partial T024 evidence,
not F12 acceptance.

On 2026-11-16, partner-scoped Origin-Host node-type mapping passed 72
schema, screening, snapshot and validator EUnit tests and two focused routing
cases on OTP 29.1.2. The tests cover configuration rejection and round-trip,
snapshot publication, partner isolation and live no-forward behavior.
Formatting, xref and Dialyzer passed. Unmapped origins and immediate-use
intent remain unvalidated; T024 and F12 acceptance remain open.

On 2026-11-16, 28 validator EUnit tests and two routing cases passed on
OTP 29.1.2. The added cases cover direct-origin ULR and PUR node-type flag
restrictions, Item-Number in multiple authentication vectors, and malformed
multi-vector answer containment without retry in relay and proxy modes.
`rebar3 fmt --check`, `rebar3 xref` and `rebar3 dialyzer` passed. T024
and full F12 acceptance remain open.

On 2026-11-16, direct-origin AIR node-type checks passed 53 schema/validator
EUnit tests and three focused routing cases, including no-forward rejection
and a relayed-origin case. `rebar3 fmt --check`, `rebar3 xref` and
`rebar3 dialyzer` passed. This is partial T024/T069 evidence: node-type
conditions for unknown or relayed origins and immediate-use intent remain
unvalidated.

On 2026-11-16, session-lifetime AVP validation was tested on OTP 29.1.2:
the focused validator, dictionary and optional-AVP EUnit modules passed 27
tests; the malformed live request and answer routing cases passed two tests;
and `rebar3 fmt --check` passed. The cases cover prohibited base
Authorization-Lifetime and Session-Timeout AVPs on the command matrix,
generic protocol-error answers, live request rejection and no forwarding, and
malformed correlated answer rejection without retry. This is partial T024/T062
evidence, not full conditional-validation or acceptance evidence.

Further focused testing passed 29 validator, dictionary and optional-AVP
EUnit tests and the same two live routing cases after adding the TS 32.422
Trace-Depth enum and Collection-Period-M7-NR range checks. `rebar3 fmt
--check`, `rebar3 xref` and `rebar3 dialyzer` also passed on the pinned
runtime. These checks do not close the remaining standards-validation gates.

After adding immediate-MDT NR measurement-list and M6/M7 collection-period
conditions, the same focused EUnit modules passed 30 tests and the two live
routing cases passed; `rebar3 fmt --check`, `rebar3 xref` and `rebar3
dialyzer` passed. Live IDR cases verify a missing conditional M6 or M7 period
receives 5005 and is not forwarded. Other conditional requirements remain
open.

Focused PDP-context checks passed 31 EUnit tests and the two live malformed
request/answer routing cases. The new IDR case rejects an extended PDP
address without its base address using 5008 and does not forward it.
Formatting, xref and Dialyzer passed; other PDP semantics remain open.

On 2026-11-16, focused conditional-validation work passed on OTP 29.1.2:
`rebar3 eunit --module=opendsc_s6a_validation_tests,opendsc_s6a_dictionary_tests,opendsc_s6a_optional_avps_tests`
passed 26 tests; `rebar3 ct --suite=test/routing/opendsc_routing_SUITE
--case=malformed_s6a_live_inputs,malformed_s6a_answer_no_retry` passed two
cases; `rebar3 fmt --check`, `rebar3 xref` and `rebar3 dialyzer` passed.
These checks cover decoded AIR group conflicts, missing ULA Subscriber-Status,
specified AMBR, QoS and APN configuration dependencies in ULA and IDR,
ULA-Flags and PUA-Flags result-code constraints, and no-state session values
across the command matrix, request-dependent ULA subscription data, and
specified DSR monitoring-deletion and withdrawal-flag conditions.
Live malformed IDR, ULR and DSR cases confirm protocol errors and no forwarding.
The live missing-subscription ULA case is discarded without retry and ends the
original request locally; a matching valid ULA is delivered.
Six additional routing cases, nine TCP configuration cases and all 28 OTP
proxy-spike cases pass with the corrected synthetic session-state fixtures.
The previously failing TCP `restart_routes`, `hot_apply_routes` and
`realm_unreachable` cases also pass in a focused rerun.
They also cover the complete TS 29.212 Release 19 RAT-Type domain and live
forwarding of three newly supported values.
They do not establish the remaining conditional requirements or full acceptance.

The later pinned-toolchain run supersedes the older full-suite snapshots below
for current status. `rebar3 compile`, `rebar3 xref`, `rebar3 dialyzer`, and
`rebar3 fmt --check` passed. The focused `opendsc_config_SUITE` and
`opendsc_routing_SUITE` runs passed 42 and 44 cases, respectively, and
`opendsc_s6a_validation_tests` passed 7 cases.

The full `rebar3 eunit --cover` run executed 901 tests and had 7 failures.
The full `rebar3 ct --cover` run had 305 passes, 15 failures, and 1 skip.
The EUnit failures included dependency/tool inventory checks; the Common Test
failures included the missing `opendsc_proxy_SUITE` referenced by the OTP
spike suite, legacy peer expectations that conflict with F12 behavior, and
SCTP timeouts/failures. These complete suites therefore remain failed.

A fresh combined coverage report was 80.83% (7952/9838); the minimum-coverage
command reported 80%. This metric does not turn the failed full suites into a
passing acceptance run. The dependency/tool audit and remaining ordered
acceptance commands are still not cleanly complete.

## Focused evidence

| Check | Result |
|---|---|
| `escript scripts/check_otp.escript` | Pass: strict OTP 29.1.2 |
| `rebar3 fmt --check` | Pass |
| `rebar3 compile` | Pass |
| `rebar3 xref` | Pass |
| `rebar3 dialyzer` | Pass after keeping generated dictionary dispatch dynamic for excluded dictionary modules |
| `rebar3 eunit --module=opendsc_s6a_validation_tests,opendsc_s6a_dictionary_tests` | 9 tests, 0 failures |
| `rebar3 eunit --module=opendsc_config_tests,opendsc_examples_tests` | 155 tests, 0 failures |
| Focused routing Common Test cases for malformed answers, validation precedence, and drain deadline | 4 passed; the pre-deadline drain case passed separately |
| `rebar3 ct --suite=test/governance/opendsc_fuzz_SUITE --case=malformed_s6a_inputs` | 1 passed |
| `rebar3 ct --suite=test/routing/opendsc_routing_SUITE --case=malformed_s6a_live_inputs` | 1 passed; generated missing-AVP/invalid-enum, malformed AVP-length and unsupported-version inputs, plus an E-bit-on-request header, received protocol-required 5005/5004/5014/5011/3008 replies, were not forwarded, and left the service alive |
| `rebar3 eunit --module=opendsc_s6a_validation_tests` | 6 tests, 0 failures; includes generic E-bit protocol-error answer validation |
| Focused routing cases `forwarding`, `timeout_failover`, `result_code_failover`, `drain_deadline_answers_pending_with_3002`, and `drain_preserves_answer_before_deadline` | 5 passed; exercises the explicit `diameter:call/4` path, configured F6 retry decisions, generic error-answer preservation, and F11 deadline handling |
| `rebar3 ct --suite=test/routing/opendsc_routing_SUITE` | Latest run: 15 passed, 1 failed, 28 skipped. `same_id_retry` remains failing in the delegated runtime-configuration case; see T047. |
| `rebar3 ct --suite=test/governance/opendsc_docs_SUITE` | 9 tests, 0 failures; documentation metadata now distinguishes bootstrap settings from same-named AVP/context fields |
| `rebar3 xref` and `rebar3 dialyzer` | Pass after the error-answer validation change |
| `rebar3 eunit --module=opendsc_config_schema_tests,opendsc_config_snapshot_tests,opendsc_s6a_dictionary_tests,opendsc_s6a_validation_tests` | 41 tests, 0 failures |
| `rebar3 ct --suite=test/routing/opendsc_routing_SUITE --case=proxy_optional_drmp_removal` | 1 passed |
| `rebar3 ct --suite=test/config/opendsc_config_SUITE --case=same_id_retry` | 1 passed; the synthetic inbound CER now advertises S6a and the test supplies explicit partner screening policies, exercising retry against the replaced peer revision |
| `rebar3 ct --suite=test/routing/opendsc_routing_SUITE --group=sctp` | 17 passed on the SCTP-capable host |
| `rebar3 fmt --check` | Pass after the latest test updates |

These are focused results, not full acceptance.

The latest full `opendsc_config_SUITE` attempt reported 36 failures and 6
passes. The failures include F10 test fixtures that still start from schema-2
documents without partner policies; F12 correctly fails those S6a requests
closed as `missing_policy`. The focused `same_id_retry` case was isolated and
now supplies the schema-3 policies it needs. This suite is not yet a clean
acceptance gate.

The latest full `opendsc_routing_SUITE` attempt reported 41 passed and 3
skipped, with a nonzero command exit. `restart_routes`, `hot_apply_routes`,
and `realm_unreachable` could not start the configuration manager from their
schema-3 external seed (`invalid_primary`) in that attempt; all three pass in
the later focused rerun above. The SCTP group was then run independently and
all 17 cases passed.

## Ordered acceptance attempt

The static portion passed after generated dictionary modules were excluded
from Dialyzer: OTP check, formatting, compile, xref and Dialyzer. The first
full `rebar3 eunit --cover` attempt ran 896 tests and reported 14 failures.
Seven failures were feature-coupled schema-3 expectations and generated
dictionary inventory handling; those were corrected and the affected
configuration/documentation tests then passed (155/155). The full EUnit suite
was not rerun afterward.

The remaining full-suite failures involved dependency/tool inventory checks.
An isolated run of
`REBAR_BASE_DIR=_build/f12-acceptance rebar3 eunit --module=opendsc_dependency_tests,opendsc_tooling_tests,opendsc_tool_inventory_tests`
reported 28 tests and 15 failures. It could not read the required
`cyclonedx-linux-x64` tool and found incomplete resolved package/tool
inventories. A follow-up attempt to build the locked validator failed during
archive extraction when the filesystem reached 100% usage; the exact partial
archive/build artifacts from that attempt were removed, recovering about
626 MB. The scanner remains unavailable, so these failures are not a clean
audit.

`rebar3 ct --cover` and later ordered acceptance commands were not reached in
the `set -e` sequence after EUnit failed. The coverage checker reported
34.03% (3303/9706 executable lines), below the 80% threshold; the run did not
provide a valid full-suite EUnit/CT coverage result. Release, dependency
checks/audits, catalogue and README checks, and strict ExDoc acceptance are
not claimed as passed.

## Remaining gates

- The focused S6a/S6d validation EUnit module passes 57 tests on OTP 29.1.2.
  It covers every standardized and operator-specific QCI from TS 29.212
  V19.1.0 §5.3.17, reserved/spare and out-of-range values, malformed wire
  decode-error translation to 5014 with Failed-AVP, and recursive required /
  duplicate singleton checks for predecoded grouped AVPs. The existing
  missing-Service-Selection case still identifies AVP 493. `rebar3 fmt --check`
  passes. The explicit T024 validator-core task is complete; broader T039/T051
  conditional-validation scope remains open.
- Broader Release 19 conditional AVP semantics and full F12 acceptance remain
  open under T039/T044 and later convergence tasks. RAT-Type and
  QoS-Class-Identifier domains are verified under T045; DRMP values 0-15 are
  included from RFC 7944. No overall F12 acceptance claim is made.
- TS 32.422 V19.7.0 §5.10.4 has RAT-specific Reporting-Trigger exclusions
  that are deferred until the validator has reliable RAT context; the current
  shared MDT group does not supply it.
- T029-T033 now cover a deliberately narrow removal profile: root DRMP
  (vendor ID 0/code 301) for supported S6a/S6d request commands whose
  production grammar marks it optional. Schema tests reject required,
  protected, unknown, nested, duplicate-scope and jointly unsafe rules.
  Loopback evidence covers the audit event, in-flight policy change and
  fail-closed post-removal validation with no forwarding or retry. This is
  not a general AVP-removal proof engine; all other paths remain rejected.
- The optional external T037 evidence was not collected because no
  independent S6a/S6d peer was available. This does not block F12 acceptance;
  local loopback tests are the required synthetic protocol evidence and are
  not proof of independent interoperability.
- T038 remains open until the full ordered suite, fresh coverage threshold,
  dependency checks/audits, and documentation/release gates pass.
- T049 remains open: the complete F10 configuration suite and routing-suite
  setup failures above must be resolved and the pinned-OTP acceptance sequence
  must pass before the 80% coverage gate can be claimed.
- Local synthetic F7/F10 regression requirements and the remaining F12
  validation/ordered gates remain open; external interoperability is optional.

The local interop environment file was present, but `OPENDSC_INTEROP_PEER`
was not configured and no independent peer was connected to the local Diameter
listener. If optional T037 external evidence is later collected, it requires
an independently implemented MME/HSS or S6a/S6d peer configured to connect to
that listener; record the implementation/version, supported transport and
synthetic test identities. This external setup is not an F12 acceptance
prerequisite.

No subscriber or production identifiers were used.

## 2026-11-24 fresh checkpoint

- Pinned core format, compile, xref and the S6a validator baseline passed.
  `rebar3 eunit --module=opendsc_s6a_validation_tests,opendsc_config_schema_tests,opendsc_routing_tests`
  passed 141 tests, and
  `rebar3 ct --suite=test/routing/opendsc_routing_SUITE` passed 52/52.
- Sequential regeneration of the S6a/S13, Sh/Cx and SLh dictionaries passed,
  and `rebar3 fmt --check`, `rebar3 compile`, and `rebar3 xref` passed.
- `rebar3 dialyzer --base-plt-location "_build/isolated-plt"` was blocked by
  24 warnings, including generated SLg/SLh dictionaries and stale F10 migration
  branches.
- A fresh coverage run began with `check_coverage.escript begin`, but the
  product EUnit process remained active and did not reach a usable result.
  It was stopped and no 80% coverage pass or complete ordered acceptance is
  claimed. Re-run the complete ordered gate only after stale helper processes
  and suite blockers are resolved.
- An isolated `_build/t082-autopilot` coverage-base retry compiled the project
  and started the product EUnit suite, but remained stalled and was stopped.
  Stale alarm-disk helper BEAM processes from prior acceptance runs were
  present outside that isolated base; terminating them was permission-blocked.

## Requirements-review checkpoint, 2026-11-24

**ID:** `F12-20261124-requirements-review`.
**Baseline:** `5942df2` plus the scoped documentation review diff.
**Reviewer:** Copilot requirements review; the maintainer confirmed route-target
connection-direction semantics in the session. No new runtime test or full
acceptance result is claimed by this checkpoint.

The 40 custom `open-tasks.md` requirements-quality criteria are reviewed against
the reconciled spec, plan, data model, contracts, quickstart, research register
and task closure map. Their checked status means the requirements and closure
criteria are explicit, not that the open implementation tasks are complete.
The implementation still needs symmetric-default support, scoped modes/name
normalization and remaining contextual semantic work.

This checkpoint supersedes earlier phase-independent “full acceptance gate”
wording: Constitution Part B's Build fast tier blocks completion; Dialyzer,
80% coverage, audits and strict documentation are separately reported nightly
checks, while release verification/inventories remain release-tag checks.
Earlier failed/stalled/skipped runs remain recorded as such. Neither historical
81.58% coverage nor a focused suite pass closes a current full-run task.

Subsequent implementation/standards/acceptance checkpoints use
`F12-YYYYMMDD-<phase>-<scope>` and record UTC time, runner/reviewer, source
revision plus scoped dirty-diff identity, tool/runtime versions, commands and
selectors, release artifact identity when applicable, platform/prerequisites,
case counts and requirement/task links. Outcomes are `pass`, `fail`, `blocked`,
`not_run`, `not_supported` or `optional_absent`; list commands not reached and
the exact missing prerequisite. Never label unavailable audits clean.

Coverage records one fresh base and marker, EUnit and CT export freshness,
executable numerator/denominator, threshold result and generated-dictionary
exclusions with their existing justification. Clean-source dependency checks
use a reviewed isolated candidate or remain blocked, without deleting unrelated
dirty/untracked work. Unsupported production Diameter TLS and absent optional
external peers are not passes or substitutes for required local TCP/SCTP proof.

Evidence publishes case names, source clauses, safe codes and sanitized outcomes,
not captured AVP values, authentication vectors/keys or subscriber data.
Remaining contextual questions have explicit inputs/closure tests under
research V001-V010 and T088; an unresolved standards question is not converted
to conformance by this review.

**Documentation validation:** `git diff --check` passed. The existing
`rebar3 ct --suite=test/governance/opendsc_docs_SUITE` run on pinned OTP
29.1.2 passed 5 cases and failed 4. Failures concern untouched source/fixture
metadata: undocumented `opendsc_config:test_warm_plan/3` and
`test_effective_timer_values/3`, `opendsc_config_schema` configuration-table
mismatch, the `tc_ms` reader inventory, and a missing doctest exemption for
`fixed_destination/2`. They were not repaired by this requirements-only change.
No passing documentation-suite or implementation acceptance claim is made.

## Build checkpoint: symmetric screening default, 2026-11-24

**ID:** `F12-20261124-build-symmetric-default`.
**UTC:** 2026-11-24T16:33:55Z. **Runner/author:** Copilot.
**Baseline:** `5942df2` plus the scoped runtime, test, reader-inventory and
OpenAPI changes. Their `git diff` SHA-256 is
`9dcdc293b8bacdffe45ae2c73c4f1703e3b1e58861b6f7b8814c8ea2b0604b96`
(four changed core modules; screening/property/snapshot/schema/routing tests;
Cx/Sh/S13 restrictive fixtures; governance reader inventory/control; three
OpenAPI copies and the management core-services integration test).
**Platform/toolchain:** Linux, OTP 29.1.2 / ERTS 17.1.1, rebar3 3.28.0,
Elixir 1.20.5. Required local TCP and SCTP cases ran; no independent external
stack or production Diameter TLS support is claimed.

T084-T086 implement finite empty-partner topology inference, optional scoped
`screening_mode`, generation-coherent policy compilation and validation, and
current ingress/egress/revision reauthorization for every generation-bound
attempt, not only Cx/Sh push paths. Equal nonempty realm scopes infer
allow-all; explicit `enforce` remains restrictive. Empty-partner inference
denies when a default route exists, either scope is empty, the scopes differ,
or no enabled configured target establishes the destination scope. Nonempty
partners never enable a global fallback for unassociated peers.
No live-connectivity inference, routing/capability/loop bypass, payload logging
or generalized message rewriting is added.

**Upgrade class: rolling restart.** Durable schema 1 and gen_server/ETS state
keys are unchanged; compiled policies are rebuilt from the restored operational
generation. No live conversion of in-flight compiled permissions is promised.
Older cores reject the new optional mode field. Restrictive symmetric
configurations must stage `enforce` with the new core's startup configuration.

| Command / selectors | Outcome and scope |
|---|---|
| `rebar3 fmt --check`, `rebar3 compile`, `rebar3 xref` | pass, including the final reader-metadata and property changes |
| `rebar3 eunit --module=opendsc_screening_tests,opendsc_screening_prop_tests,opendsc_config_snapshot_tests,opendsc_config_schema_tests` | 96 passed / 97; only `shipped_peer_file_uses_current_schema_test` fails on the preserved malformed `config/diameter.json`. The property runs 1,000 generated checks across all three modes. |
| `rebar3 ct --suite=test/routing/opendsc_routing_SUITE --case=screening_symmetric_topology,screening_symmetric_guards,screening_symmetric_retry` | 3/3 pass: AIR/ULR and reverse CLR relay on inbound-connected targets; forbidden realm, malformed input, missing authority, unsupported capability and loop no-forward checks; allowed retry and denied retry after authority/generation change |
| Product CT routing suite within the full run | 58/58 pass, including those three new cases over both TCP and SCTP |
| `rebar3 ct --spec=<session-files>/f12-screening-regressions.spec` | 14/14 pass after shared restrictive fixtures explicitly select `enforce`; includes ingress/egress denial and warm revocation before retry. The spec uses compiled `_build/test/lib/opendsc/test/diameter` suites. |
| `cd apps/nf/opendsc_management && mix test test/core_services_integration_test.exs test/openapi_test.exs --warnings-as-errors` | 52/52 pass; explicit mode persisted/read through native, REST and HTTPS CLI; synchronized OpenAPI copies validate |
| `cd apps/nf/opendsc_management && mix format --check-formatted && mix compile --warnings-as-errors` | pass |
| `cd apps/nf/opendsc_management && mix test --warnings-as-errors` | initial parallel run 423/424; `ProblemTest` captured multiple concurrent log records and failed JSON decoding. Isolated `mix test test/problem_test.exs --warnings-as-errors` passes all 9 cases. |
| `cd apps/nf/opendsc_management && mix test --warnings-as-errors --max-cases 1` | 424/424 pass: 26 properties and 398 tests. This serial diagnostic does not erase the parallel-run failure. |
| `rebar3 ct --suite=test/governance/opendsc_docs_SUITE` | 5/9 pass; the same four pre-existing API/table/reader/doctest failures remain. Feature reader metadata and the new compiler's doctest inventory are updated; no full documentation pass is claimed. |

The case-spec selectors are Cx `denied_request_not_forwarded` and
`middleware_rejects_before_invocation`; Cx configuration
`cx_route_and_screening_events_are_payload_free`; Cx push
`push_transit_unauthorized`, `push_transit_authorization_revoked`,
`push_retry_authorization_revoked`, `push_ingress_authorization_revoked`;
S13 backend `screening_precedes_backend_invocation`; Sh notifications
`notification_forbidden`, `notification_transit_unauthorized`,
`notification_transit_authorization_revoked`; and Sh requests
`denied_ingress`, `denied_hss`, `denied_hss_proxy`. An earlier spec attempt
incorrectly selected source directories with `auto_compile=false` and found
no suites; it is not passing evidence. The corrected compiled-directory run
passes all fourteen cases.

The full Build product EUnit command, with the directories in `fast.yml`,
completed 1,297 tests with two initial failures: malformed shipped JSON and
the old screening property assuming symmetric policies always enforce lists.
The property was updated and passes the final focused run. The complete CT
command (`rebar3 ct --dir=test/peer,test/diameter,test/config,test/lifecycle,test/observability,test/routing,test/transport`)
completed with 506 passes, 19 failures and 3 skips. Fourteen failures were
restrictive symmetric fixtures now resolved by the passing case-spec rerun.
The other five are `opendsc_config_SUITE` bootstrap template/stop/failure/state
cases, all failing before the scenario on the same malformed user JSON.
Three opt-in audit host/packaged-release acceptance cases lacked their explicit
prerequisites and remain skips. No fresh passing full-run aggregate is claimed.

**Disposition:** the requested symmetric-default implementation is verified;
Build acceptance T089 remains blocked by the preserved lab JSON and recorded
parallel logging flakiness. Wider F12 names/conditional semantics T087/T088,
nightly T082, coverage/Dialyzer/audits and release verification remain separate
open work. No coverage run, new release artifact or deployment was performed,
and no unrelated service or user edit was changed. Extension hooks were absent.
