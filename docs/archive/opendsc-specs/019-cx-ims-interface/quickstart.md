# F19 Validation Quickstart

F19 is not accepted. The selectors below describe the required checks as
their fixtures are implemented; a missing suite, SCTP path, capture,
collector or decoder is a blocker, not a pass. Use only synthetic identities,
profiles, authentication markers and loopback peers.

## Prerequisites

- Linux with working SCTP; OTP 29.1.2 and rebar3 3.28.0 from
  `.tool-versions`; `tshark` for independent capture decoding.
- The source-comparison matrix, reviewed production dictionary, F6 routing,
  F10 configuration, F12 screening, F13 backend and F17 capture/trace
  facilities. Record dependency acceptance separately from local test results.
- Synthetic OTP I-CSCF, S-CSCF and HSS peers and the separate test-only
  HSS backend. They are fixtures, not independent interoperability evidence.
- A protected capture directory, finite quota and a real local trace
  collector. Use the existing authorized, time-limited and audited unmask
  path for the alternate capture mode.

## Foundation and regression checks

From the repository root, after the corresponding tasks create the tests:

1. Run `rebar3 eunit --module=opendsc_cx_dictionary_tests,opendsc_cx_validation_tests`
   and the existing S6a/S13 dictionary and validation regressions.
2. Run the focused Cx routing, edge, backend, configuration, privacy and
   capture modules named in [tasks.md](tasks.md). Run the corresponding
   F6/F10/F12/F13 and legacy capture regressions in the same test profile.
3. Run `rebar3 eunit --dir=test/cx_property` separately after T009 registers
   that non-overlapping source directory. PropEr and malformed-input
   results are nightly/report-only in the Build phase; record failures
   rather than treating an unavailable runner as clean.
4. Run each created SCTP suite with `rebar3 ct --suite=` and its exact path
   under `test/diameter/`: Cx relay/proxy, push, backend, privacy and
   configuration. Keep EUnit and CT in the same `REBAR_BASE_DIR` and do
   not mix OTP versions.

## Recent capture/privacy evidence

On OTP 29.1.2, the focused capture EUnit command
`rebar3 eunit --module=opendsc_cx_capture_tests,opendsc_capture_tests,opendsc_capture_redactor_tests,opendsc_capture_pcapng_tests`
passed 30 tests. `rebar3 ct --suite=test/diameter/opendsc_cx_privacy_SUITE`
passed 2 live SCTP cases; `rebar3 ct --suite=test/observability/opendsc_capture_SUITE`
passed 11 provider cases; and `rebar3 ct --suite=test/diameter/opendsc_s13_privacy_SUITE`
passed 3 legacy privacy cases. The report-only
`rebar3 eunit --module=opendsc_cx_capture_fuzz_tests` passed 1 property test.
The management resource test `cd management && mix test test/capture_resources_test.exs`
passed 8 cases, including administrator admission, denial, audit-unavailable
prevention of provider start, and live management-router calls to the actual F17
capture provider.

The Cx privacy suite inspects decoded persisted pcapng, live synthetic
MAR/MAA and SAR/SAA values, log bytes, exported spans, bounded metric labels,
audit ordering and expiry for both masking modes. The management Router test
starts and stops the live F17 provider, but uses the test audit writer. The
production durable audit owner has not yet been exercised end-to-end with live
Cx traffic and remains an open T038 acceptance item.

## Requirement-to-evidence reconciliation

| Requirement / success criteria | Synthetic evidence | Status and remaining gate |
|---|---|---|
| FR-001–FR-002 / SC-001 | `opendsc_cx_SUITE` exercises all six pairs in relay/proxy, correlated replies and the connected UAR/MAR/UAR/SAR sequence. | SCTP synthetic flows pass; independent interoperability is not claimed. The registration acceptance is the Cx exchange modeled on TS 29.228 Figure A.4.1.1, not a complete SIP session procedure. |
| FR-003–FR-006 / SC-002, SC-007 | `opendsc_cx_push_SUITE`, `opendsc_cx_config_SUITE` and `opendsc_cx_SUITE` cover named-host routing, transit authorization/revocation, retry/T-bit outcomes, malformed answers, screening, route misses and denied-target counters. | Focused SCTP cases pass; no forbidden target received a tested request. |
| FR-007–FR-008 / SC-003 | `opendsc_cx_SUITE` covers the four local backend answers, backend-originated RTR/PPR, invalid/crash/deadline outcomes, duplicate handling and store saturation. | Synthetic backend cases pass; no production HSS or subscriber store is included. |
| FR-009–FR-011 / SC-004–SC-005 | `opendsc_cx_privacy_SUITE`, capture EUnit, `opendsc_capture_SUITE` and Cx capture properties inspect decoded persisted bytes, logs, traces, metrics and failure paths in both modes. | Focused tests pass. Production durable-audit management-to-provider integration for live unmasking remains open under T038. |
| FR-012–FR-013 / SC-006, SC-008 | `opendsc_cx_config_SUITE` covers warm publication, rollback, retry revocation, route/screening/backend diagnostics and backend alarm transitions. | Focused tests pass; no Cx-specific alarm definition is needed. |
| FR-014, FR-016 / SC-009 | Dictionary/validation tests and SCTP relay, proxy, push, middleware and capture suites cover the selected profile, session-state and forbidden-AVP rules. | Production dictionary sign-off and packaged release smoke evidence remain acceptance gates. Full Stage-2 registration beyond the scoped Cx sequence and independent peer interoperability are not asserted. |
| FR-015 | The application binding and tests keep Cx-only role selection; no Dx or SLF capability is added. | Scope boundary; no Dx/SLF success claim. |

F12 screening, F13 backend and F17 capture/trace capabilities are exercised
by their existing focused regressions; those results do not constitute
independent acceptance of the dependencies. The pinned fast tier has been
attempted but is not green. The Linux release assembled successfully at
`_build/default/rel/opendsc`, but a packaged release smoke test remains
pending. Do not mark F19 accepted or enable it for real traffic on the basis
of these synthetic results.

## Acceptance scenarios

1. In relay and proxy roles, exchange all four CSCF-originated pairs with
   correlated answers. Exercise the connected UAR/MAR/UAR/SAR synthetic
   registration and a location query, alongside malformed, denied and
   no-route cases. Forbidden HSS counters must remain zero.
2. Send RTR and PPR from the HSS through each applicable role to the
   named S-CSCF. Check one matching RTA Session-Id, unchanged destination,
   hostless and duplicate-host errors, current authorization on retries,
   transport versus answer-triggered T-bit behavior and zero deliveries to
   different S-CSCFs or unauthorized intermediates.
3. Use the in-node test HSS to answer all four request pairs and originate
   RTR/PPR. Inject invalid answers, crashes, deadlines, duplicate joins and
   full in-flight storage. Assert base 5012 versus named-host E-bit 3004
   as specified, no invented success and at most one completion.
4. Inspect actual decoded pcapng, logs, metrics and exported traces in both
   capture modes. Verify same-length authentication zeroing, masked profile
   data, authorized subscriber unmasking only where permitted, unchanged
   live traffic, and no persistence of malformed or unclassifiable records.
   Include nested, vendor-collision, Failed-AVP and deferred-field cases.
5. Apply an invalid configuration, a warm transit designation change and a
   rollback; verify atomicity, revision retirement and reauthorization
   during an in-flight retry. Inspect payload-free events and alarm behavior.
6. Build a Linux release with `rebar3 release` on the pinned toolchain and
   record the artifact and applicable smoke-test evidence. Do not equate a
   successful build or TCP-only tests with Cx SCTP acceptance.

## Build-phase gate

Run the current `.github/workflows/fast.yml` core and management commands:
`rebar3 fmt --check`, `rebar3 compile`, `rebar3 xref`, the workflow's
product EUnit and CT selectors, and, in `management`, `mix format
--check-formatted`, `mix compile --warnings-as-errors` and `mix test
--warnings-as-errors`. Use the locked validator when required. Record exact
commands, versions, outcomes and unavailable facilities here or in the PR.
The ordered full pipeline in `docs/development/testing.md` is nightly and
report-only during Build; it does not replace the fast tier.

## Pinned Build-tier run evidence

Run on OTP 29.1.2 and rebar3 3.28.0. `bash scripts/prepare_validator.sh`,
`rebar3 fmt --check`, `rebar3 compile` and `rebar3 xref` passed. The product
EUnit selector from `fast.yml`,
`rebar3 eunit --dir=test/alarms/core,test/alarms/disk,test/alarms/history,test/config,test/diameter,test/lifecycle,test/logging,test/observability,test/peer,test/routing,test/support,test/transport`,
ran 1167 tests and failed `opendsc_catalogue_tests:roadmap_coverage_test/0`:
the assertion expects F1–F25 while the current README status includes F26.
This unrelated governance/test mismatch was not changed.

All three fast Common Test selectors passed: `rebar3 ct --dir=test/peer`
(81 passed, 1 Windows-only skip), `rebar3 ct --dir=test/diameter` (165
passed), and
`rebar3 ct --dir=test/config,test/lifecycle,test/observability,test/routing,test/transport`
(208 passed, 2 host/package audit acceptance skips).

In `management`, `mix deps.get --check-locked`, `mix format
--check-formatted`, and `mix compile --warnings-as-errors` passed. The full
`mix test --warnings-as-errors` ran 409 tests (408 passed) and failed only the OpenAPI
schema test because `openapi_spec_validator` is unavailable in this
environment; the workflow provisions it from
`tools/openapi-validation/requirements.lock`. The focused capture resource
selector `mix test test/capture_resources_test.exs --warnings-as-errors`
passed all 8 tests, including the live Router-to-F17-provider case.

The fast tier therefore remains failing, not accepted. T038 remains open for
production durable-audit-owner integration with live Cx traffic; T052 remains
blocked on feature-specific acceptance. The release artifact was assembled,
but no packaged release smoke test was performed.
