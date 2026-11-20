# F21 Quickstart Validation

This guide describes validation scenarios only. It does not claim the feature
is implemented or accepted.

## Prerequisites

- Erlang/OTP 29.1.2
- rebar3 3.28.0
- A Linux environment for supported acceptance
- Synthetic GMLC and MME OTP Diameter peers
- An in-node GMLC/MME test backend
- Existing F17 capture support for persisted-artifact checks

## Scenario 1: PLR/PLA relay and proxy

1. Configure SLg Application-Id `16777255` and a route to the synthetic MME.
2. Send a valid PLR from the synthetic GMLC.
3. Verify the MME receives PLR and the correlated PLA reaches the GMLC.
4. Repeat with denied, malformed and unroutable PLR inputs.
5. Verify no forbidden MME receives a request.

## Scenario 2: LRR/LRA reverse direction

1. Send a valid LRR from the synthetic MME to the named GMLC.
2. Verify the named GMLC receives it and the correlated LRA returns.
3. Remove the direct eligible path and verify no intermediate or differently
   addressed GMLC receives the request.

## Scenario 3: Middleware

1. Bind a GMLC/MME test backend to the local SLg application.
2. Deliver valid PLR and LRR requests to the backend and verify valid answers.
3. Have the backend originate PLR and LRR and verify answer correlation.
4. Exercise backend crash, timeout and invalid answer paths.
5. Verify no fabricated success answer is returned.

## Scenario 4: Privacy

1. Inject synthetic location-estimate, velocity, ECGI, IMSI, MSISDN and IMEI
   markers.
2. Inspect logs, traces, metrics and exports.
3. Persist captures in default and audited modes.
4. Verify location markers are absent or redacted in every mode and synthetic
   subscriber identifiers are masked except where the identifier-only
   audited exception explicitly permits them.

## Existing validation commands

```sh
rebar3 fmt --check
rebar3 compile
rebar3 xref
rebar3 eunit --module=opendsc_slg_tests
rebar3 ct --suite=test/diameter/opendsc_slg_SUITE
```

Run the repository's pinned fast-tier sequence only after implementation
lands. The exact suite/module names are implementation choices recorded in
`tasks.md`, not planning assumptions.
