# F23 Quickstart Validation

This guide describes future implementation validation; F23 is not yet
implemented or accepted. The proposed selectors below become runnable after
the corresponding test modules are created.

## Prerequisites

- Supported Linux host with OTP 29.1.2 and rebar3 3.28.0.
- Synthetic Gy/Ro client, two OCS peers and an in-node OCS backend.
- Existing F6 routing, F10 configuration, F12 screening, F13 backend and
  F17 persisted capture facilities.
- Reviewed application-4 dictionary and role/configuration fixtures described
  in the [protocol contract](contracts/protocol-and-operations.md).

## Scenarios

1. In proxy and middleware, send initial, update and termination requests for
   Gy and Ro. Verify each session reaches the same OCS and successful
   termination removes affinity. Verify expiry, restart, immediate identity
   reuse, capacity and reordered answers against the
   [data model](data-model.md).
2. With two OCS peers, verify supported client-addressed T-marked failover
   reaches the named alternate and preserves T. With failover unsupported and
   the original unavailable, assert 3002 and zero alternate deliveries.
   Verify destination-less selection, alternate failure, and same-number
   send-intent ordering. Inject owner failure and timeout at encoded
   send-intent; assert a visible payload-free failure, zero transmission,
   no alternate retry and correct cleanup of late registrations.
3. In transparent relay, assert generic routing, unchanged application AVPs,
   no charging-affinity entry and no charging-specific failover enforcement.
   Test edge policy and reject incompatible charging-specific route matches.
4. Return a synthetic successful CCA with an invalid failover indication.
   Verify proxy produces 5012, removes the invalid AVP, includes
   Error-Reporting-Host and sends the selected STR; inject STR routing,
   timeout and error-answer failures and inspect payload-free diagnostics.
   Verify Destination-Host and Destination-Realm identify the selected OCS
   when binding is absent and when an applicable valid STR bit is clear.
   For an applicable set bit, verify Destination-Host is absent and only an
   authorized route for the validated OCS is selected. For malformed or
   indeterminate binding, verify a host-addressed STR is attempted instead
   of suppressed. Exercise prior and current binding, route failure and
   forbidden alternate delivery. These tests verify the selected policy,
   not the unresolved standards interpretation.
   Check that a received failure Result-Code is unchanged and that middleware
   handles invalid backend answers without fabricating success.
5. Exercise one-time events and server-originated re-authorization in every
   role, middleware duplicate replay and backend CC-Request-Number handling.
   Assert forbidden peers receive no requests.
6. Exercise named and established OCS routes through intermediaries, including
   a dedicated downstream route, mismatched declaration, hot changes and
   rollback. Verify old schemas normalize without declarations, schema-6
   primary, LKG and history remain usable by both releases during mixed rollout, and
   schema-7 activation is deferred until all nodes support it. Before
   downgrade restore the full compatible authority, accounting for changes
   since backup; assert no old node boots against schema 7.
7. Persist captures and inspect logs, traces, metrics and exports in both
   capture modes. Assert synthetic session, subscriber, usage, charging and
   authentication markers never appear in clear, including nested and
   unclassifiable AVPs.

## Commands after implementation

<!-- example: shell -->
```sh
rebar3 fmt --check
rebar3 compile
rebar3 xref
rebar3 eunit --module=opendsc_charging_tests
rebar3 ct --suite=test/diameter/opendsc_charging_SUITE
```

The final selectors must match the implemented test modules. Run the
remaining product and management fast-tier checks in
`.github/workflows/fast.yml`. Local synthetic results do not prove that a
real OCS accepts an STR, releases credit or transfers session context.
