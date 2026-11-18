# F17 Research

**Status**: Decisions for the implementation plan, checked 2026-11-18.

## Metrics library and scrape boundary

**Decision**: Use `telemetry_metrics` 1.2.0 and
`telemetry_metrics_prometheus_core` 1.2.1 directly in the Elixir management
application. Expose metrics through the existing authenticated HTTPS
management listener and viewer role; do not create an unauthenticated
Prometheus port.

**Rationale**: The repository already has a single Elixir application with
Plug/Bandit and an existing token/role boundary. The reporter exposes a
Prometheus text format from `Telemetry.Metrics` definitions and requires a
small dependency set. This leaves authentication, TLS and request limits
under the existing adapter instead of adding a second listener. Metric
definitions and tag projection are kept explicit so network values cannot
create series.

**Alternatives considered**:

- **PromEx**: not selected. Its BEAM plugin is useful, but a full installation
  adds a broader dependency set (including Finch/Peep and optional dashboard
  functionality) that this feature does not need; its Plug endpoint also
  requires separate authentication wiring.
- **OpenTelemetry metrics**: not selected for Prometheus counters/histograms.
  The Erlang/Elixir OTel documentation classifies metrics as development
  status, while the project needs stable cardinality behavior.
- **Custom Prometheus serializer**: not selected because the existing
  telemetry-metrics reporter already provides Prometheus exposition and
  unit/bucket conventions.

**Compatibility note**: Hex metadata declares `telemetry_metrics` 1.2.0 for
Elixir `~> 1.14`, and the Prometheus reporter 1.2.1 depends on
`telemetry_metrics` and Telemetry. Elixir 1.20 officially supports OTP 27-29.
Neither package declares a specific Elixir 1.20/OTP 29 CI matrix in the
reviewed sources, so F17 must compile and test them on the repository's exact
pinned runtime rather than inferring compatibility from a broad version
constraint.

## OpenTelemetry tracing

**Decision**: Use the Erlang `opentelemetry_api` 1.5.0 in the core and the
`opentelemetry` 1.7.0 SDK plus documented `opentelemetry_exporter` 1.10.0 in
the release. Export with OTLP/HTTP over authenticated TLS to a configured
collector. Use always-on request spans with bounded asynchronous export.

**Rationale**: The Erlang API allows callback instrumentation without making
the Erlang core depend on the Elixir layer. The SDK/exporter starts with the
release and exports from the Elixir observability application. Version
constraints for exporter 1.10.0 align with SDK 1.7.0 and API 1.5.0. The newest
exporter release observed during research (1.11.0) had no published HexDocs;
1.10.0 is selected because its release metadata and documentation are
available and its dependency constraints can be reviewed.

**Alternatives considered**:

- **Telemetry spans only**: not selected because the requirement includes
  distributed trace IDs, spans and collector export.
- **PromEx for tracing**: not selected; PromEx addresses metrics/reporting,
  not the core's trace propagation requirement.
- **Sampling requests**: not selected because the spec requires a trace for
  every handled request. Export buffering remains bounded; collector failure
  may lose exported records but cannot block or change Diameter behavior.

**Compatibility note**: The OTel Erlang repository has CI evidence for OTP
29; the library's broad support statements do not certify every combined
Elixir/OTP/dependency version. Validate all exact pins on OTP 29.1.2 and
Elixir 1.20.5. The exporter 1.10.0 release metadata requires
`opentelemetry ~> 1.7.0` and `opentelemetry_api ~> 1.5.0`.

## Diameter message capture and pcapng

**Decision**: Capture at the Erlang callback boundary, before/after the
applicable transform as required to represent each peer's handled message.
Decode with the active configured dictionary, redact recursively, re-encode,
and pass only the sanitized binary to a bounded local writer. Store pcapng
with synthetic IPv4 plus TCP or SCTP framing selected from the configured
peer transport. Use RFC 5737 documentation addresses and no live endpoint
addresses; use synthetic client/server ports 40000/3868.

**Rationale**: OTP Diameter owns network transport and framing, but the
callbacks already receive decoded Diameter packet records and route context.
The capture feature must not modify the live request. A pcapng record allows
different synthetic interface link types for TCP and SCTP and per-packet
comments without putting AVP content into comments. Diameter runs over TCP or
SCTP per RFC 6733 sections 2.1.1 and 2.1.2; the generated packet file
therefore includes transport framing that Wireshark can dissect natively.
Synthetic cleartext SCTP DATA uses the RFC 6733 PPID 46, stream zero,
unordered delivery and a valid CRC32c checksum.

**Alternatives considered**:

- **Persist callback's original raw bytes**: rejected because authentication
  and subscriber values could be persisted before redaction.
- **Only classic pcap**: rejected because pcapng supports per-packet comments
  and multiple interface/link types needed for synthetic TCP and SCTP
  records.
- **Capture actual transport addresses**: rejected because they are not
  necessary for Diameter dissection and would disclose network topology.
- **Best-effort copy of unknown AVPs**: rejected. Unknown/malformed or
  unclassifiable data fails closed; the offending packet is never written.

**Verification required**: The capture implementation must verify whether the
specific OTP callback packet's `bin` field is present and how it relates to
the decoded AVPs in the pinned OTP build. Regardless, only a redacted and
re-encoded packet may reach persistent storage. Common Test must create and
inspect a native-decodable file for each configured transport. Failure to
decode/redact/re-encode terminates the capture visibly rather than falling
back to original bytes.

## Repository integration and privacy evidence

**Decision**: Reuse the current public/configuration/diagnostic contracts:

- Request and route observations build on the F3 `telemetry` event
  `[opendsc, routing, forwarded]`; add normalized request, answer and duration
  events without copying the Diameter packet into telemetry metadata.
- Peer state uses `opendsc:peers/0`; alarms use
  `opendsc_alarm:active/0`; configuration version uses
  `opendsc_config:snapshot/0`.
- Capture lifecycle remains behind F15's `startCapture` / `stopCapture`
  audited operations. The core exposes a documented provider API; request
  fields do not establish owner or unmasked permission.
- Extend `opendsc_log_events` and its generated catalogue for trace IDs and
  capture lifecycle events; do not introduce a new alarm or logger sink.
- Redaction classes follow `docs/project-plan.md` section 9.10. Session-Id is
  retained in captures as that table permits, but traces contain only the
  existing SHA-256 hash and metrics never use it.

**Rationale**: These paths reuse existing ownership boundaries and avoid
private registry ETS reads, a new credential system, or drift from the F15
audit boundary. F13 backend work is instrumented in-process; a future F16
external backend propagates OTel context at its own HTTP boundary.

## Sources

- [Hex package metadata: telemetry_metrics 1.2.0](https://hex.pm/api/packages/telemetry_metrics)
- [Hex package metadata: telemetry_metrics_prometheus_core 1.2.1](https://hex.pm/api/packages/telemetry_metrics_prometheus_core)
- [TelemetryMetricsPrometheus.Core 1.2.1 docs](https://telemetry-metrics-prometheus-core.hexdocs.pm/TelemetryMetricsPrometheus.Core.html)
- [OpenTelemetry Erlang API package metadata](https://hex.pm/api/packages/opentelemetry_api)
- [OpenTelemetry Erlang SDK package metadata](https://hex.pm/api/packages/opentelemetry)
- [OpenTelemetry exporter 1.10.0 release metadata](https://hex.pm/api/packages/opentelemetry_exporter/releases/1.10.0)
- [Elixir 1.20 compatibility and OTP matrix](https://hexdocs.pm/elixir/compatibility-and-deprecations.html)
- [RFC 6733](https://www.rfc-editor.org/rfc/rfc6733), sections 2.1.1-2.1.2
  and 2.1.2's SCTP mapping/PPID rules
- [RFC 5737](https://www.rfc-editor.org/rfc/rfc5737), documentation IPv4 blocks
- Repository references: `docs/development/event-processing.md`,
  `docs/project-plan.md` section 9.10, `src/opendsc.erl`,
  `src/peer/opendsc_registry.erl`, `src/diameter/opendsc_diameter_cb.erl`,
  `management/lib/opendsc_management/router.ex` and
  `management/lib/opendsc_management/operations.ex`.
