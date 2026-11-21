# F20 Quickstart Validation

This guide describes the available local checks and remaining F20
acceptance scenarios. It does not claim that F20 is complete.

## Prerequisites

- Supported Linux environment with Erlang/OTP 29.1.2 and rebar3 3.28.0.
- F19 Cx dictionary work and the required F10/F12/F13 integration available
  in the same checkout.
- F17 capture/trace support with persisted artifacts enabled for the test
  profile.
- Synthetic Application Server and HSS peers implemented with OTP
  `diameter`, plus a test in-node HSS backend implementing the existing F13
  backend behavior.
- Configuration maps Sh Application-Id `16777217` to the generated Sh
  dictionary and configures authorized routes and peers for the selected
  test role. An intermediate agent requires the generic `transit_agent` peer
  designation and separate authorization; no Sh-specific setting is introduced.

## Focused tests

From the repository root, run the implemented foundation and capture checks:

```sh
escript scripts/gen_sh_dictionary.escript
rebar3 eunit --module=opendsc_sh_dictionary_tests
rebar3 eunit --module=opendsc_sh_validation_tests
rebar3 eunit --module=opendsc_sh_peer_tests
rebar3 eunit --module=opendsc_role_tests
rebar3 eunit --module=opendsc_routing_tests
rebar3 eunit --module=opendsc_config_schema_tests
rebar3 eunit --module=opendsc_sh_telemetry_tests
rebar3 ct --suite=test/diameter/opendsc_sh_requests_SUITE
rebar3 ct --suite=test/diameter/opendsc_sh_notifications_SUITE
rebar3 ct --suite=test/diameter/opendsc_sh_middleware_SUITE
rebar3 ct --suite=test/diameter/opendsc_sh_privacy_SUITE
rebar3 ct --suite=test/observability/opendsc_capture_SUITE --case=sh_capture_protects_profile_and_identifiers,sh_unclassifiable_capture_fails_closed,sh_malformed_capture_fails_closed
(cd management && mix test test/capture_resources_test.exs --warnings-as-errors)
```

Run EUnit and Common Test with the same `REBAR_BASE_DIR`. The notification
suite exercises a synthetic intermediate that forwards to the named server,
including relay, proxy, denial and live designation/authorization revocation.
The middleware suite uses
the test HSS backend and originates PNR via the existing backend request API.
The privacy suite inspects live logs, exported spans, metrics and persisted
captures in both modes, including fail-closed handling of an unclassified
authentication marker. The management test exercises audited administrator
admission and an actual Sh packet with the live capture provider. These checks
do not replace the remaining standards review or F17 acceptance.

## End-to-end scenarios

1. **Relay and proxy requests**: Run UDR/UDA, PUR/PUA, and SNR/SNA between
   the OTP Application Server peer and OTP HSS peer through each role.
   Verify each answer returns to the requester and denied/unconfigured HSS
   peers receive no request.
2. **HSS-originated notification**: Send PNR from the OTP HSS peer to the
   named OTP Application Server, receive PNA, and verify an unauthorized or
   differently addressed application server receives nothing. Repeat with
   an authorized configured intermediate and confirm Destination-Host is
   unchanged.
3. **Middleware**: Send UDR, PUR, and SNR through the node to the in-node
   test HSS backend and verify the corresponding answers. Have that backend
   originate PNR through the F13 request API; verify PNA returns to that
   backend transaction.
4. **Role matrix**: Complete all four procedure flows in relay, proxy, and
   middleware, covering all 12 procedure-role combinations in the feature
   specification.
5. **Failure paths**: Exercise missing/malformed PNR destination,
   unauthorized peers, unroutable or unavailable named application servers,
   malformed answers, backend timeout/failure, and unsupported mandatory
   AVPs. Verify protocol-defined failures and zero success-shaped fallback
   responses.
6. **Privacy**: Use unique synthetic Public-Identity, MSISDN,
   External-Identifier (where the selected profile carries it), User-Data,
   and authentication markers. Inspect actual logs, traces, metric labels,
   exports, and persisted F17 captures. Confirm User-Data is never exposed
   in clear and is redacted in every capture mode; identifiers are masked by
   default and only unmasked under the audited, time-limited exception; no
   authentication material is clear. Confirm capture fails closed for
   malformed or unclassifiable content.

Synthetic loopback peers provide the required protocol evidence. They are
not independent interoperability evidence.

## Dictionary and full acceptance checks

The generated dictionary checks must verify `16777217`, Vendor-Id `10415`,
the four command pairs, exact TS 29.329 AVP metadata, compatible Cx
inheritance, and the distinction between Cx User-Data 606 and Sh User-Data
702.

After focused tests pass, run the ordered acceptance sequence in
[`docs/development/testing.md`](../../docs/development/testing.md), including
formatting, compilation with warnings as errors, xref, Dialyzer, EUnit and
Common Test, combined coverage, dependency checks/audits, generated
catalogues, README validation, strict ExDoc, and Linux release checks. Keep
EUnit and CT in the same build base directory and use only the pinned OTP
29.1.2 run as required evidence.
