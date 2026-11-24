# F22 Quickstart Validation

This guide describes the implemented F22 synthetic validation scenarios.
Focused checks pass; separate F21/F10/F12/F13/F17 acceptance gates remain open.

## Prerequisites

- Erlang/OTP 29.1.2
- rebar3 3.28.0
- Linux environment
- Synthetic GMLC, HSS and MME OTP Diameter peers
- F21 synthetic SLg implementation and peers
- An in-node HSS test backend
- Real F17 capture support for privacy evidence

## Scenario 1: RIR/RIA relay and proxy

1. Configure SLh Application-Id `16777291`.
2. Send RIR from the synthetic GMLC to the synthetic HSS.
3. Verify the HSS receives RIR and the correlated RIA reaches the GMLC.
4. Repeat for denied, malformed and unroutable RIR/RIA traffic.
5. Assert no forbidden HSS receives RIR.

## Scenario 2: End-to-end RIA to F21 PLR/PLA

1. Return an authorized MME serving-node identity in RIA.
2. Have the GMLC send a separate valid F21 PLR to that MME.
3. Verify the MME receives PLR and returns correlated PLA.
4. Exercise unknown, unauthorized, unreachable and non-MME RIA results.
5. Verify no substitute MME or SGSN receives the subsequent PLR.

## Scenario 3: Middleware HSS backend

1. Bind a synthetic HSS backend to the local SLh application.
2. Verify authorized RIR reaches the backend and valid RIA returns.
3. Exercise backend crash, timeout and invalid RIA; verify no fabricated
   success or topology value.
4. Verify F22 retains no RIA or subscriber routing state.

## Scenario 4: Privacy

1. Inject synthetic IMSI, MSISDN, MME-Name and MME-Realm markers.
2. Inspect logs, traces, metrics and exports.
3. Persist captures in default and audited modes.
4. Verify subscriber identifiers are masked and MME/topology values remain
   absent in every capture mode.

## Validation commands

```sh
rebar3 fmt --check
rebar3 compile
rebar3 xref
rebar3 eunit --module=opendsc_slh_dictionary_tests,opendsc_slh_validation_tests,opendsc_slh_validation_prop_tests
rebar3 eunit --module=opendsc_capture_pcapng_tests,opendsc_capture_tests,opendsc_slh_privacy_tests
rebar3 ct --suite=test/diameter/opendsc_slh_SUITE,test/diameter/opendsc_slh_backend_SUITE,test/diameter/opendsc_slh_privacy_SUITE
```

Recorded evidence:

- 15 SLh dictionary/validation EUnit tests pass.
- 16 F17 pcapng/capture plus SLh privacy EUnit tests pass.
- 24 SLh relay/proxy/backend/privacy Common Test cases pass.
- 64 F21 routing/SLg Common Test cases pass.
- Platform CT passes; peer and diameter full groups have isolated legacy
  timeouts, while the failing peer `application_request` case passes alone.
