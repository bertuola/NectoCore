# F12 Validation Quickstart

This is the intended validation procedure, not evidence that F12 is
implemented or accepted. Use OTP 29.1.2 and rebar3 3.28.0. F10 acceptance
remains a separate gate; F7 external-peer evidence is optional. The implementation must
provide the named F12 test modules and register any new test directory in
`rebar.config` before these focused commands are runnable.

## Focused automated checks

From the repository root, after implementing the planned modules:

<!-- example: manual; reason: planned F12 suites are created during implementation -->
```sh
escript scripts/check_otp.escript
rebar3 fmt --check
rebar3 compile
rebar3 eunit --module=opendsc_screening_tests,opendsc_screening_prop_tests,opendsc_config_schema_tests,opendsc_config_snapshot_tests,opendsc_routing_tests
rebar3 ct --suite=test/diameter/opendsc_proxy_SUITE
rebar3 ct --suite=test/routing/opendsc_routing_SUITE
rebar3 eunit --module=opendsc_alarm_defs_tests
```

Expected: checks pass on the pinned runtime; the F12 tests include the
following scenarios and assert that rejected or malformed messages never
reach a forbidden target:

1. An authorized ULR and every supported S6a/S6d command pass with permitted
   request/answer changes only; pre-existing Proxy-Info and End-to-End
   identifiers survive. Cover both relay and proxy, direct-host and default
   routing, unknown permitted extensions and retransmission/T behavior.
2. Cross-product property tests exercise allowed and disallowed inbound
   realms, outbound destination realms, applications and command codes,
   missing policy, both answer/discard actions, mixed-case identities and
   policy isolation across partners. An unauthorized egress candidate remains
   ineligible during initial routing and failover. Non-S6a/S6d relay
   requests are screened too.
3. Missing and invalid mandatory AVPs produce the standards-required error
   and Failed-AVP when appropriate. Fuzz malformed request and answer headers,
   grouped/unknown/oversized AVPs and byte streams in both roles; the node
   stays alive and never forwards malformed traffic.
4. A malformed correlated answer produces a local error for the original
   request, never retries, and never generates an answer to an answer.
   Uncorrelated/late answers do not change unrelated transactions; races with
   answers, timeout and F11 drain complete exactly once.
5. Proven optional-AVP removals are audited against the original wire message.
   Required, protected, unknown or jointly unsafe removal policies fail the
   whole configuration update. Inject an invalid post-removal result and
   verify local failure, no retry and no forwarding.
6. Apply and roll back schema-3 policies while requests and retries are
   active. Each request uses one configuration generation. Migrate version-1/2
   documents to deny-by-default policies; verify retained history, restart,
   LKG, F11 backup/restore and failed/stale updates without partial state.
7. Oversized traffic is rejected at the configured incoming boundary. Verify
   supported TCP and SCTP behavior, binary string values and peer admission;
   below/at/above-limit tests include IPv4 and IPv6 where supported.
8. Events include the appropriate configured partner, rule/action and safe
   error identifiers with peer context. Inject sensitive markers into
   payloads, malformed AVPs, configured values and exception paths; none
   appear in events or crash diagnostics. The exact alarm catalogue is
   unchanged.

## Optional external interoperability

Local synthetic S6a/S6d peers are the required acceptance basis. If an
external run is performed, use the optional F7 profile with an
S6a/S6d-capable Diameter implementation,
record its name/version, toolchain, configuration, commands and result in an
F12 report under `docs/interop/`, and register the report as a documentation
extra. Run authorized ULR and at least one other supported command, inbound
authorization and spoofing rejection, malformed mandatory AVP handling, and
answer validation. Capture only synthetic data under the project's privacy
policy; do not capture authentication material or unmasked subscriber data.
External results supplement but do not replace or gate the per-command local
acceptance matrix.

## Full acceptance

Run the complete ordered sequence in
[testing.md](../../docs/development/testing.md), including strict format,
compile, xref and Dialyzer, a fresh shared-base EUnit/Common Test coverage
marker and 80% handwritten-core threshold, release, dependency inventory and
audit, generated catalogues, README and strict ExDoc. Document any unavailable tool, scanner or F10 gate as a blocker, never as a
pass. Missing external peers are not an acceptance blocker.
Record exact commands, versions and results with the F12 evidence.
