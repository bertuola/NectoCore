# F21 Quickstart Validation

This guide provides the focused F21 synthetic test selectors. Passing these
tests does not mean F10/F12/F13/F17 or F21 deployment acceptance is complete.

## Prerequisites

- Erlang/OTP 29.1.2
- rebar3 3.28.0
- A Linux environment for supported acceptance
- Synthetic GMLC and MME OTP Diameter peers
- An in-node GMLC/MME test backend
- Existing F17 capture support for persisted-artifact checks

## Setup

The default cold application mapping already binds Application-Id `16777255`
to `opendsc_slg_r19`. Configure the existing F6 route, F12 peer authorization
and, when testing local middleware, an F13 backend binding that includes the
application ID. To override the mapping explicitly:

<!-- example: illustrative; reason: sys.config application environment fragment -->
```erlang
{opendsc, [{application_modules, #{16777255 => #{alias => slg, dictionary => opendsc_slg_r19}}}]}.
```

No SLg-specific route, authorization or backend setting is introduced.
PLR/LRR destinations are required to be directly eligible named peers; the
controller does not route them through an intermediate peer or select a
differently named destination.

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

## Focused validation commands

<!-- example: manual; reason: runs contributor-operated focused F21 synthetic and provider-backed suites -->
```sh
rebar3 fmt --check
rebar3 eunit --module=opendsc_slg_dictionary_tests,opendsc_slg_validation_tests,opendsc_slg_validation_prop_tests,opendsc_slg_backend_tests,opendsc_slg_privacy_tests,opendsc_slg_routing_tests
rebar3 ct --suite=test/diameter/opendsc_slg_SUITE
rebar3 ct --suite=test/diameter/opendsc_slg_backend_SUITE
rebar3 ct --suite=test/diameter/opendsc_slg_privacy_SUITE
```

The privacy CT suite uses the F17 provider and checks persisted pcapng bytes,
logs, traces, metrics and exports. Run it with the other focused tests on the
pinned OTP 29.1.2 environment. These checks do not replace the repository's
supported Linux fast-tier sequence or the separate dependency acceptance
gates.
