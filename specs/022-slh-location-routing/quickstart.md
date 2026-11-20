# F22 Quickstart Validation

This guide describes validation scenarios only. It does not claim F22 is
implemented or accepted.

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
rebar3 eunit --module=opendsc_slh_tests
rebar3 ct --suite=test/diameter/opendsc_slh_SUITE
```

Exact implementation selectors are task/planning choices; run them only after
F22 implementation exists and keep F21/F17 acceptance evidence separate.
