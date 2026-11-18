# F18 Validation Quickstart

This is a future acceptance guide, not evidence that F18 or its dependencies
are implemented. Run from the repository root on Linux after implementation.
Use only synthetic device/subscriber markers and local loopback peers.

## Prerequisites

- OTP 29.1.2 and rebar3 3.28.0 from `.tool-versions`; Elixir 1.20.5 for
  F17 management checks where applicable.
- Reviewed TS 29.272 V19.6.0 S13 dictionary traceability; generated S13
  codec; accepted F6/F10/F12/F13 integration.
- F17 capture and trace provider implemented with protected test directory,
  finite quota and an authorized local test collector. Capture is a release
  gate, not a skipped success if F17 is missing.
- Synthetic OTP MME, SGSN and EIR peers and a separate in-node test EIR
  backend. These are project-owned fixtures, not independent interop evidence.

## Focused validation

After adding the named modules/suite during implementation, run:

```sh
rebar3 eunit --module=opendsc_s13_dictionary_tests,opendsc_s13_validation_tests
rebar3 ct --suite=test/diameter/opendsc_s13_SUITE
```

The selectors are planned deliverables and will not work until implemented.
Run the S6a dictionary and existing routing/backend regression suites as
well. All targeted tests must pass on the pinned toolchain.

## End-to-end matrix

1. Configure separate synthetic MME and SGSN ingress peers, an EIR egress
   peer, application 16777252 and command 324 authorization. In both relay
   and proxy roles send an ECR from each ingress. Assert the intended EIR
   alone receives it and the correlated ECA reaches its origin; compare live
   terminal values and permitted role changes.
2. Select middleware and the test in-node EIR binding. Exercise all three
   statuses and vendor unknown-equipment result; assert exact answers.
   Inject invalid status/answer, backend crash and deadline and assert 5012
   or 3004 as specified, no invented success, existing safe events and alarm
   threshold/clear behavior.
3. Exercise missing IMEI, malformed grouped AVPs, invalid ECA, denied peers,
   missing route, ineligible targets, candidate failover and duplicate
   requests. Assert forbidden targets and backend receive zero requests,
   errors are protocol-valid where possible, and requests complete at most
   once. Test S13 command Vendor-Specific-Application-Id handling separately
   from capabilities advertisement.
4. Generate distinct synthetic IMEI, software-version, MEID and subscriber
   markers in valid and malformed cases. Inspect logs, exported traces,
   metric labels and actual persisted pcapng in both normal and authorized
   generally-unmasked modes. No original protected marker may appear. Prove
   unclassifiable or failed redaction prevents writing the offending packet.
5. Apply invalid and concurrent configuration changes, exercise a request
   spanning a commit, and verify atomic rejection and a consistent snapshot.
   Confirm the operator can identify the selected route or backend and
   bounded outcome without identity values.

## Full acceptance

Run the ordered sequence in
[`docs/development/testing.md`](../../docs/development/testing.md), including
format, compile, xref, Dialyzer, EUnit and CT in the same `REBAR_BASE_DIR`,
combined 80% coverage, catalogue and README checks, strict docs and dependency
audit. Report missing tools, unfinished dependencies and unexecuted tests as
failures or blockers, not as clean evidence.
