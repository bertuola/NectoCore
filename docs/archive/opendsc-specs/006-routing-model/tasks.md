# Tasks: F6 Routing Model

**Input:** [specification](spec.md), [plan](plan.md), [research](research.md),
and [F6 increment](../../docs/increments/F6.md).

**Implementation gate:** The revised runtime integration and focused tests
are present, and F6 documentation/governance synchronization is verified.
See [quickstart.md](quickstart.md) for exact evidence and remaining gates;
unchecked tasks are not implicitly accepted. The pinned Erlang/OTP 29.1.2 and
rebar3 3.28.0 installations are available at `/home/opendsc/otp/29.1.2`.

## Phase 1: Setup and contracts

- [x] T001 Review F6 roadmap contract and existing F3/F5 behavior.
- [x] T002 Create the numbered F6 specification, plan, contracts, data model,
  tasks, checklist, research and verification guide.
- [x] T003 Verify pinned OTP callback, dictionary decode, `diameter:call/4`,
  retry and retransmitted-header semantics.
- [x] T004 Reconcile and obtain approval of the user-reviewed F6 contracts
  before resuming implementation.

## Phase 2: Configuration and AVP rule engine

- [x] T005 Add route timeout and nested failover configuration, including
  strict validation, ranges/defaults, Result-Code rules and legacy-route
  compatibility.
- [x] T006 Add AVP expression parsing, typed dictionary validation, name/code
  resolution, nested-path traversal, route ordering and bounded regex support.
- [x] T007 Add synthetic-dictionary tests for AVP equality, membership,
  ranges, prefix/suffix, regex, presence/absence, nested all/any, repeats,
  missing/decode-failure paths, limits and privacy.
- [x] T008 Extend `opendsc_config:schema/0`, reader classifications, all
  affected module Configuration tables, configuration reference and governance
  tests for the full F6 route shape.
- [x] T009 Add route parser edge tests for four-candidate cap, default-route
  policy, duplicate candidates, duplicate AVP expressions, conditional-route
  order, unconditional catch-all order and invalid AVP dictionaries.

## Phase 3: Routing and failover

- [x] T010 Implement direct-host, exact, AVP-conditioned, wildcard and default
  routing precedence with the specified 3002/3003/3005 outcomes.
- [x] T011 Implement eligibility filtering, priority selection and weighted
  random peer selection; preserve F5 multi-candidate realm availability.
- [x] T012 Implement per-route per-attempt timeout and connection/timeout/
  configured-Result-Code failover, answer-exhaustion rules, one-attempt-per-
  peer tracking and T-flag behavior.
- [x] T013 Add unit and property tests for route precedence, AVP rule ordering,
  eligibility, weights and failover exhaustion.
- [x] T014 Add pinned-OTP loopback scenarios proving synthetic AVP routing and
  actual connection/timeout/Result-Code failover behavior.
- [x] T015 Prove existing F3 single-peer routing, error behavior, opaque AVPs,
  ordering, answer identifiers and privacy remain compatible, accounting for
  the explicitly changed 1000 ms timeout default.

## Phase 4: Events and documentation

- [x] T016 Add selected/failover event fields and levels; test that AVP values
  and configured predicate literals never enter events or diagnostics.
- [x] T017 Regenerate/check event catalogues and update operations,
  configuration, architecture, threat model, troubleshooting, README,
  changelog and increment documents.

## Phase 5: Verification and acceptance

- [x] T018 Run focused EUnit and Common Test suites on pinned OTP.
- [x] T019 Run formatting, compilation, xref, Dialyzer and governance checks.
- [x] T020 Run repository-required full tests and coverage gate; record exact
  results in quickstart.md.
- [x] T021 Close roadmap acceptance only after all callback, dictionary,
  failover, privacy and documentation gates pass.

## Dependencies and execution

T001-T004 establish and approve the requirements. T005-T009 form the
configuration foundation. T003 gates T010, T012 and T014 because the runtime
owns callback and retransmission semantics. T005-T009 precede routing
integration; T010-T012 precede the matching tests. T016-T017 follow behavior
and event changes. T018-T020 run after implementation and documentation,
serially where build artifacts are shared. T021 depends on every preceding
gate.
