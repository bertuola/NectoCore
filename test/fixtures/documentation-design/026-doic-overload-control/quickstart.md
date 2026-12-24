# F26 DOIC Verification Quickstart

## Prerequisites

- Run on the supported Linux test platform with Erlang/OTP 29.1.2 and
  rebar3 3.28.0 from the repository root.
- Use the same `REBAR_BASE_DIR` for EUnit and Common Test.
- The F12 peer-authorization/screening dependency must be available for the
  transaction's realm, application and command, including current peer and
  revision checks at report receipt; tests must not bypass it. F26 acceptance
  remains blocked until that boundary and full F12 acceptance are complete.
- Provide the plan's compliant independently operated authority and verified
  writer fencing; a mock supports tests but is not deployment evidence.
- Apply the dictionary Vendor-Id clarification recorded in `research.md`;
  RFC 8581 requires the V bit unset for the supplemental AVPs.
- Use project-owned synthetic loopback client, HSS and alternate-peer
  fixtures. External-stack interoperability is optional evidence only.

## Focused verification

After implementation adds the named test modules and suite, run:

<!-- example: shell; reason: focused DOIC unit and synthetic-peer verification commands -->
```sh
rebar3 eunit --module=opendsc_doic_dictionary_tests,opendsc_doic_tests,\
opendsc_doic_registry_tests,opendsc_doic_sequence_store_tests,\
opendsc_doic_config_tests,opendsc_lifecycle_doic_tests,\
opendsc_doic_routing_tests,opendsc_doic_events_tests,\
opendsc_doic_alarm_tests
rebar3 ct --suite=test/routing/opendsc_doic_SUITE
rebar3 ct --suite=test/lifecycle/opendsc_doic_startup_SUITE
rebar3 fmt --check
rebar3 compile
rebar3 xref
```

The focused suite must cover:

1. **Capability and dictionary integration:** Verify the shipped RFC 7683
   dictionary plus the RFC 8581 supplement on S6a and a second synthetic
   application dictionary. Verify loss/Peer-Report negotiation, SourceID
   rewriting/stripping at agent boundaries, per-transaction eligibility
   gating, local OLR capability fields and unchanged opaque application AVPs.
   For relayed answers, verify downstream `SourceID` and Peer OLR removal,
   followed by OpenDSC's capability identity, Peer-Report bit and algorithm
   for a supporting upstream peer; test unsupported and mismatched peers.
   With no `OC-Supported-Features` in the original upstream request, verify
   an authorized downstream Host or Realm report affects subsequent routing
   locally, but the relayed answer contains no recognized DOIC AVPs and
   retains unrelated application AVPs and its result. Check locally generated
   backend and error answers too. Separately verify that a base-DOIC upstream
   peer without Peer-Report support retains permitted base capability and
   Host/Realm reports, but receives no local Peer OLR.
2. **Loss acceptance:** Establish a baseline with a synthetic HSS, then
   activate a 25% Host OLR and send 20,000 otherwise-equivalent requests.
   The reporting HSS must receive 23%-27% fewer matching requests during the
   active validity period. Selected requests use only an authorized eligible
   alternate, or receive the RFC 7683 overload error; none reaches a
   forbidden target.
3. **Expiry and withdrawal:** Verify normal routing resumes after an OLR
   below 100% expires or an OLR is withdrawn, with no stale exclusion or
   active alarm. For expired 100% Host and Peer reports, use a controlled
   clock and deterministic sampling to verify 1%, 50.5% and 100% allowed at
   0, 15 and 30 seconds, respectively. Test authorized diversion and error
   handling, overlapping reports, newer-report supersession, stale reports,
   peer cleanup and restart; the expired report and alarm are not active
   during recovery.
4. **Peer reports:** Verify SourceID validation, peer-specific abatement,
   per-transaction capability gating, multiple OLRs and RFC 8581 ordering
   when Host/Realm and Peer reports overlap. Verify expiry/withdrawal ends
   the reported condition but a delayed stale report cannot reactivate an
   inactive sequence tombstone on the same association.
5. **Local overload:** Drive the node-wide in-flight count across the 80%
   high and 60% clear default thresholds, and test non-default settings.
   Verify reports appear only in answers to
   supporting peers and no hard admission cap is introduced. Sustain pressure
   beyond a validity period with staggered peers: show that duplicate
   retransmissions do not extend expiry, and that each peer receiving a
   newer-sequence refresh before expiry continues abatement. Verify durable
   commit before refresh emission and that commit failure prevents it.
   Advertise reports to multiple peers at staggered times and
   verify each eligible answer carries the withdrawal until the latest
   advertised expiry. Include local backend and eligible error answers,
   preserving their result/error.
6. **State and failure paths:** Cover stale/duplicate and rollover sequence
   numbers, malformed/unsupported reports, zero and maximum percentages,
   received validity absent, zero, 86,400 and 86,401 seconds (30, withdrawal,
   86,400 and 30 seconds respectively), peer lifecycle cleanup, no alternate
   route, and sequence-ledger read/write failure. Verify active state clears on restart
   while durable sequence high-water marks do not regress. With a controlled
   clock, verify inactive withdrawals are reconstructed for 86,400 seconds
   on each restart and a higher sequence is committed before emission;
   verify write failure prevents emission. With capacity unset, verify no new
   active report is generated but retained and reconstructed withdrawals
   still reach eligible peers. At the Unsigned64 maximum, verify a required
   increment fails visibly without wrap or reuse and Diameter application
   admission stops, while connected peers can complete bounded DPR/DPA
   shutdown.
7. **Observability/privacy:** Assert all four structured events and both
   major alarm lifecycles. Verify full peer context, including identities and
   sources, transport, addresses, ports and role; prove no raw OC-* values,
   sequence numbers, subscriber data or application payload are logged.
8. **Generated validation:** Exercise generated malformed DOIC inputs and
   ledger, bootstrap and provisioning-evidence decoding and validation, plus
   PropEr validation and routing properties through
   `test/fuzz/opendsc_fuzz_SUITE.erl`,
   `test/fuzz/opendsc_doic_validation_properties_SUITE.erl` and
   `test/fuzz/opendsc_doic_properties_SUITE.erl`, and the DOIC bootstrap,
   ledger and evidence fuzz suites in the existing CT runner.
   The Build-phase fuzz/PropEr tier remains nightly and report-only.
9. **Audited provisioning and startup:** Test an absent, invalid or
   syntactically valid but stale ledger with no Diameter traffic and an
   explicit not-ready reason. In the management Mix integration test, verify
   the real HTTPS provisioning operation, authentication, authorization,
   synchronized audit and core startup work together, with live authority
   fresh-install or non-regressing recovery evidence. Test denial,
   unavailable audit or evidence authority, untrusted or stale evidence,
   persistence failure, interrupted commit and reconciliation, uncertain
   outcomes, successful revalidation and restart without sequence
   regression. Run the related management tests with `mix test --warnings-as-errors` from
   `management/`. F26 acceptance is blocked until the independent evidence
   authority, fencing and startup integration in the plan are established.

## Build-phase acceptance

Run the fast CI tier after the focused tests. At minimum, the implementation
must pass formatting, compile with warnings as errors, xref, product EUnit
and Common Test with synthetic peers. Record exact commands and results in
the implementation PR. Do not claim independent interoperability from
project-owned synthetic peers.
