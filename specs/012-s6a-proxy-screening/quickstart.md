# F12 Validation Quickstart

This is the intended validation procedure, not evidence that F12 is
implemented or accepted. Use OTP 29.1.2 and rebar3 3.28.0. F10 acceptance
is not implied; affected F10 regressions remain required. F7 external-peer
evidence is optional. The implementation must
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
rebar3 ct --suite=test/diameter/opendsc_otp_proxy_spike_SUITE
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
   policy isolation across partners. Cover empty-partner symmetric topology,
   inbound-connected route targets, unequal/empty sets, disabled candidates,
   default-route denial, scoped allow-all and explicit enforcement.
   An unauthorized egress candidate remains
   ineligible during initial routing and failover. Non-S6a/S6d relay
   requests are screened too.
3. With the default or explicit `strict` peer mode, missing and invalid AVPs
   produce the standards-required error and Failed-AVP when appropriate; no
   validator-rejected request reaches a peer. Fuzz malformed Diameter headers,
   encodings and oversized streams in both modes; the node stays alive and
   messages that cannot be safely decoded are never forwarded.
4. In strict mode, a malformed correlated answer produces a local error for
   the original request, never retries and never generates an answer to an
   answer. In `non_strict` mode, a safely decoded correlated answer rejected
   by the application validator is forwarded once, without retry, and emits
   the tolerated-validation warning. Uncorrelated/late answers are discarded
   in both modes without changing unrelated transactions; races with answers,
   timeout and F11 drain complete exactly once.
5. Proven optional-AVP removals are audited against the original wire message.
   Required, protected, unknown or jointly unsafe removal policies fail the
   whole configuration update. Inject an invalid post-removal result and
   verify local failure, no retry and no forwarding.
6. Apply and roll back schema-1 policies while requests and retries are
   active. Each request uses one configuration generation. Reject unsupported
   pre-release document shapes without changing them; for supported
   documents, apply only FR-012's finite symmetric default and verify retained
   history, restart, LKG, F11 backup/restore and failed/stale updates without
   partial state.
7. Oversized traffic is rejected at the configured incoming boundary. Verify
   supported TCP and SCTP behavior, binary string values and peer admission;
   below/at/above-limit tests include IPv4 and IPv6 where supported.
8. Events include the appropriate configured partner, rule/action and safe
   error identifiers with peer context. Inject sensitive markers into
   payloads, malformed AVPs, configured values and exception paths; none
   appear in events or crash diagnostics. The exact alarm catalogue is
   unchanged.
9. Exercise peer `validation_mode` in schema, snapshot and loopback tests:
   omission and `strict` are equivalent; `non_strict` applies only to
   S6a/S6d messages received from that peer. Verify request and answer
   directions, isolation from other peers, atomic apply/rollback and
   in-flight generation pinning. Screening, admission, route eligibility,
   loop protection and non-S6a/S6d traffic remain unaffected. The warning
   distinguishes tolerated forwarding from strict rejection and contains no
   AVP values or application payload.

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

## Build completion and nightly report

For Build completion run the fast tier in
[testing.md](../../docs/development/testing.md), including management checks
and required local synthetic regressions. Run the complete ordered nightly sequence in
[testing.md](../../docs/development/testing.md), including strict format,
compile, xref and Dialyzer, a fresh shared-base EUnit/Common Test coverage
marker and 80% handwritten-core threshold, release, dependency inventory and
audit, generated catalogues, README and strict ExDoc. Document any unavailable tool, scanner or F10 gate as a blocker, never as a
pass in the nightly report; those report failures do not block Build merging.
Missing external peers are not an acceptance blocker.
Record exact commands, versions and results using the checkpoint contract in
plan.md. Historical subset runs cannot close current full-run tasks.
