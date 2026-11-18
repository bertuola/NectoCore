# F17 Validation Quickstart

This guide is the acceptance sequence for the F17 implementation. It assumes
the exact repository toolchain from `.tool-versions` and a Linux test host for
the full OTP release and pcap file-permission checks.

## Prerequisites

- OTP 29.1.2, rebar3 3.28.0 and Elixir 1.20.5.
- Test dependencies installed from the checked-in rebar/Mix locks.
- A synthetic loopback peer and a reviewed test dictionary containing
  Authentication-Information AVPs, subscriber markers and grouped AVPs.
- For native packet decoding, Wireshark/tshark available on the test host.
- For full release tracing tests, an authenticated TLS OTLP test collector.

## Run focused tests

From the repository root, after the F17 test modules have been added:

```sh
rebar3 eunit --module=opendsc_capture_redactor_tests,opendsc_observability_tests
rebar3 ct --suite=test/observability/opendsc_observability_SUITE
cd management
mix test --cover test/observability
```

Expected results: every core and management test passes under the pinned
runtime; the tests fail if a raw packet, unknown label value, IMSI or
authentication marker is emitted or persisted.

## End-to-end acceptance

1. Start the node with a finite capture quota, protected capture directory,
   configured peer and test OTLP endpoint. Confirm startup rejects invalid
   directory/quota settings and reports capture unavailable when quota is
   absent.
2. Send synthetic configured and unknown traffic through TCP and SCTP peers.
   Scrape `GET /v1/metrics` using a viewer bearer token over HTTPS. Confirm
   counters, latency, peer state, active alarms and configuration version;
   unauthenticated access fails and unknown traffic yields only `unknown`
   labels.
3. Retire a peer/application/command in a new committed configuration and
   scrape again. Confirm no series with the retired values is exposed.
4. Start a masked capture through the authenticated provider, exchange an
   Authentication-Information request/answer with distinctive synthetic
   RAND, XRES, AUTN, IMSI, profile and location bytes, then stop the capture.
   Confirm the API returns a successful capture only after its pcapng is
   finalized, all authentication bytes are same-length zeroes, masked
   sensitive markers are absent, and the live Diameter response is unchanged.
5. Decode the generated file with Wireshark/tshark. Confirm native Diameter
   dissection for both TCP and SCTP synthetic headers; comments contain no
   packet payload or actual network endpoint.
6. Attempt an unmasked start as an operator and with audit unavailable; both
   fail without creating an artifact. Start as an administrator with explicit
   bounded duration; verify the audit record precedes the capture and the
   capture stops at expiry while authentication material remains zeroed.
7. Exercise concurrent start, quota exhaustion, writer queue overflow,
   redaction failure, file permission failure, restart during capture,
   retention expiry and deletion failure. Confirm no unexpired file is
   removed to make room, no write crosses quota, and every failure is
   visible.
8. Inspect exported traces and related JSON logs. Confirm one trace per
   request, all applicable stage spans, matching trace/span IDs, no IMSI or
   payload, and only the Session-Id hash. Stop the test collector and verify
   Diameter answers and routing remain unchanged while exporter diagnostics
   are bounded.

## Release and repository checks

Run the ordered acceptance sequence in `docs/development/testing.md`, keeping
EUnit and Common Test in the same `REBAR_BASE_DIR`. Include both core and
management formatter, compiler, test, coverage, documentation and dependency
audit commands. Run the F17 docs/catalogue checks after updating generated
event documentation. Missing required tools are reported as validation
failures, not as clean results.

See [metrics](./contracts/metrics.md), [capture](./contracts/capture.md),
[tracing](./contracts/tracing.md) and [data model](./data-model.md) for the
contract details.
