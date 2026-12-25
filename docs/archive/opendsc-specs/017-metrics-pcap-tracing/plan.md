# Implementation Plan: Metrics, Packet Capture, and Tracing

**Branch**: `main` | **Date**: 2026-11-18 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification in `specs/017-metrics-pcap-tracing/spec.md`

## Summary

Add low-cardinality Prometheus metrics and OpenTelemetry tracing in the Elixir
management/observability layer, fed by privacy-safe telemetry and trace
instrumentation in the Erlang core. Keep the scrape endpoint on the existing
authenticated HTTPS management listener. Add a supervised Erlang capture
writer whose only durable output is redacted pcapng: Diameter bytes are
decoded with the active configured dictionary, sensitive AVPs are redacted,
and sanitized messages are wrapped in synthetic IPv4/TCP or IPv4/SCTP records.
Capture lifecycle and retention remain provider-owned and enforce the single
active capture, finite quota, and fail-closed rules in the specification.

## Technical Context

**Language/Version**: Erlang/OTP 29.1.2; Elixir 1.20.5; rebar3 3.28.0.

**Primary Dependencies**: Existing `telemetry` 1.4.2; add
`telemetry_metrics` 1.2.0 and `telemetry_metrics_prometheus_core` 1.2.1 in the
Elixir application; add `opentelemetry_api` 1.5.0 to the Erlang core and
`opentelemetry` 1.7.0 plus the documented `opentelemetry_exporter` 1.10.0 to
the release, configured and started before the core. Exact versions and
checksums must be recorded in the existing lock files. Do not introduce
PromEx, a second HTTP listener, or an Erlang metrics exporter.

**Storage**: Redacted pcapng files and protected sidecar lifecycle metadata in
a configured local directory. The finite total quota includes all capture
artifacts, including active and temporary files. No database or application
managed log file.

**Testing**: EUnit for dictionary-aware redaction and metric normalization;
Common Test with synthetic loopback Diameter peers for callback capture,
TCP/SCTP pcapng decoding, request/answer metrics, trace propagation and
failure isolation; ExUnit for the authenticated scrape and management capture
provider. Run under the pinned OTP/Elixir toolchain and existing coverage
gates.

**Target Platform**: Linux OTP release, while preserving compile/test
compatibility with the repository's existing development environment.

**Project Type**: Hybrid Erlang/OTP protocol core plus Elixir management and
observability application.

**Performance Goals**: No new latency target. Metrics/tracing export and
capture I/O must not wait on a remote destination or change Diameter
decisions. Capture callback handoff is bounded and non-blocking; queue or
writer failure stops the capture visibly before unredacted or over-quota data
can be written.

**Constraints**: `warnings_as_errors`, exact tool/dependency pins, privacy
classification in project-plan section 9.10, one authoritative F10
configuration snapshot, authenticated HTTPS viewer scrape, no raw subscriber
or payload data in telemetry/traces, strict capture fail-closed behavior, and
documentation/catalogue generation rules.

**Scale/Scope**: One node-local capture at a time; finite operator-configured
storage quota; bounded metric dimensions from the active configuration; one
trace for every handled request with export failure isolated from protocol
handling.

## Constitution Check

### Pre-design gate

- **Principles II and III - OTP and hybrid ownership: PASS.** OTP Diameter
  remains responsible for protocol framing and transactions. Erlang owns
  callback instrumentation and capture files; Elixir owns metrics collection,
  Prometheus exposition and management integration. The core does not depend
  on the Elixir application.
- **Principles IV and VII - edge processing and configuration: PASS.**
  Instrumentation observes existing edge/routing/backend stages without
  changing them. Label sets and capture settings use validated configuration;
  no independent mutable configuration path is added.
- **Principles VIII, IX and XVI - logs, alarms and privacy: PASS.** Extend the
  existing log allowlist for trace correlation and capture lifecycle events.
  Add no alarm. Keep authentication material out of all observability
  channels and keep metric/trace attributes bounded and payload-free.
- **Principles XI, XII and XVII - tests and documentation: PASS.** Add
  sensitive-marker assertions, synthetic/loopback acceptance tests, module
  documentation, generated catalogue updates, monitoring/security/config
  documentation and release/README updates.
- **Principles XIV, XV and XVIII - runtime/security/lifecycle: PASS.** Keep
  exporter access on authenticated TLS, protect capture files with restrictive
  ownership and permissions, enforce absolute capture expiry and retention
  through restart, and do not weaken bounded shutdown.

No constitution deviation or complexity exception is required.

### Post-design gate

- Erlang core contains no dependency on Elixir or Prometheus libraries.
- Exporter and telemetry failures cannot block or change Diameter processing.
- A capture-service failure does not restart the Diameter service under the
  existing `rest_for_one` supervisor.
- The only durable packet data is redacted before write; unknown, malformed or
  unclassifiable messages stop capture and are never written.
- Metrics are authenticated, config-validated and projected against the
  current snapshot so retired label values are absent from later scrapes.
- Capture is unavailable without a valid finite quota and uses an existing
  audited provider boundary.

**Result: PASS.** No principle is waived.

## Design Decisions

1. **Metrics endpoint and labels.** Serve `GET /v1/metrics` from the existing
   HTTPS management listener and its viewer authentication boundary. Use
   `telemetry_metrics` with `telemetry_metrics_prometheus_core`, and define a
   small explicit metric inventory in the Elixir application. Validate every
   configured tag against the same committed configuration version used to
   render a scrape. Normalize unknown peer/application/command/result classes
   to `unknown`; never use network host names, Session-Id, payload or
   configuration version as a label. Project or clear retired tag values on
   configuration commit so later scrapes cannot emit retired series. Register
   the fixed viewer operation `getMetrics` in the existing management policy
   and document its plaintext Prometheus response in the F15 OpenAPI contract.
2. **Metrics source events.** Extend the F3 telemetry instrumentation with
   normalized request, answer and latency observations. Emit only configured
   peer ID, configured application alias, known dictionary command name,
   fixed result-code class, and numeric monotonic duration. Request counts do
   not require a result class; answer counts and latency use one of `2xxx`,
   `3xxx`, `4xxx`, `5xxx` or `unknown`. Peer state comes from the public
   `opendsc:peers/0` snapshot, active alarm counts from `opendsc_alarm:active/0`,
   and configuration version from `opendsc_config:snapshot/0`. If a required
   snapshot is unavailable, the scrape returns an explicit service error
   rather than success-shaped default metrics.
3. **Capture placement and wire format.** Add a core-owned capture service
   supervised after the Diameter service and audit child as the final child
   in the `rest_for_one` supervisor. Configuration or registry restarts still
   restart the capture service, but a capture-service failure cannot restart
   Diameter processing.
   The callbacks hand off only messages belonging to the active configured
   peer. Keep raw packet bytes transient in the callback; decode and classify
   with the active application dictionary (base RFC 6733 dictionary for base
   commands), redact recursively, then re-encode. Never persist an original
   packet as a fallback. Emit pcapng Enhanced Packet Blocks with synthetic
   RFC 5737 IPv4 addresses and synthetic client/server ports 40000/3868,
   choosing TCP or SCTP framing from the configured transport. For SCTP, use
   RFC 6733 cleartext PPID 46, stream zero, unordered DATA chunks and valid
   CRC32c. Include only bounded packet comments (sequence, direction,
   configured peer ID and redaction outcome).
   Preserve the message as seen on that peer's wire; apply F14 topology
   hiding before recording egress messages. Verify native Wireshark
   dissection for both transports in Common Test/tool-assisted acceptance.
4. **Capture redaction and errors.** Use a reviewed dictionary/path
   classification table derived from project-plan section 9.10. Zero
   authentication AVP values in place without changing their encoded length;
   by default redact subscriber identifiers, profile, UE-network and
   location values while preserving AVP/message lengths. Recurse through
   grouped AVPs. Session-Id remains intact in captures as allowed by section
   9.10. Unknown AVPs, unsupported dictionaries, malformed packets, missing
   sensitivity metadata or encode failures are not copied; stop the capture
   with an explicit failure and retain only already-sanitized records. An
   unmasked mode relaxes only subscriber-identifier redaction; all other
   classes, especially authentication material, remain protected.
5. **Capture lifecycle and quota.** Keep start/stop in the existing F15
   provider operation boundary. The trusted actor, peer, masking mode and
   duration are established server-side; unmasked start requires administrator
   authorization and a successful audit admission before any file is opened.
   Store files and sidecars in a protected local directory (directory mode
   `0700`, files `0600`, service-account ownership). Require a finite positive
   `capture_storage_quota_bytes` before enabling capture; there is no implicit
   quota default. Track exact on-disk bytes, including pcapng framing and
   sidecars, before each write. Reject starts when quota is exhausted, never
   delete unexpired artifacts to make room, and stop before a write would
   cross the quota. Run expiry cleanup at startup and on a supervised timer.
   The total quota is also the maximum artifact size; do not add a separate
   per-file size setting. Persist absolute expiry/completion/retention
   deadlines so restart cannot extend capture duration or retention. A capture
   found active after restart is failed and its incomplete artifact is removed
   rather than resumed or presented as complete; deletion failure stays
   visible and continues to count against quota.
6. **Tracing and process labels.** Use the OpenTelemetry API in Erlang
   callbacks and include the SDK/exporter as release applications started
   before `opendsc`; configure the SDK application as `temporary` so an
   exporter/SDK crash does not take down the node. Create an always-sampled
   request root span and child spans for validation, route decision, each
   relay attempt and backend handling, with explicit context attach/detach
   across spawned call/backend workers. Manually allowlist span attributes:
   configured peer ID, configured application/command, bounded outcome and
   SHA-256 Session-Id only. Do not enable automatic HTTP/BEAM instrumentation
   that could add paths, host names or payloads. Use an asynchronous bounded
   OTLP/HTTP exporter over authenticated TLS; exporter/collector failure is
   reported and bounded without changing Diameter outcomes. Put validated
   `trace_id` and `span_id` into the existing structured logger metadata
   allowlist. Label peer callback processes with configured peer IDs, backend
   workers with configured binding IDs, and manager processes with fixed role
   labels via `proc_lib:set_label/1`. Internal Elixir diagnostics may read
   these labels with `Process.get_label/1`; keep them out of metric labels and
   never use a network-supplied host name as a label.

## Configuration Plan

All additions are validated through the active F10 configuration authority;
no direct read of request-supplied settings or independent application
environment is allowed.

| Setting | Source | Default / validation | Change class |
| --- | --- | --- | --- |
| `capture_directory` | protected bootstrap configuration | Required, absolute local path with verified owner/type/permissions; capture disabled on validation failure | cold |
| `capture_storage_quota_bytes` | protected bootstrap configuration | Required finite positive integer; no default; capture disabled if absent, invalid or storage usage cannot be established | cold |
| `capture_retention_ms` | protected bootstrap configuration | 86,400,000 ms default; 1..604,800,000 ms | cold |
| Masked capture duration | management request, validated by provider | 60,000 ms default; 1..300,000 ms | per capture |
| Unmasked capture duration | management request, validated by provider | Explicit 1,000..300,000 ms; administrator only | per capture |
| OTLP endpoint and resource metadata | protected release/bootstrap configuration | HTTPS endpoint required for production export; validated URI, no payload attributes | cold |
| OTLP authorization secret | deployment secret reference | Loaded from protected runtime secret source; never stored in JSON, logs, traces or exported metrics | cold |
| Sampling | fixed F17 policy | Always on; no request-based sampling that drops traces | fixed |

The scrape route requires no separate listener or credential. It uses current
F15 viewer credentials over HTTPS. The deployment secret reference is
configuration metadata; its resolved value is never included in the F10
snapshot or an export.

## Project Structure

### Documentation (this feature)

```text
specs/017-metrics-pcap-tracing/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
└── contracts/
    ├── capture.md
    ├── metrics.md
    └── tracing.md
```

### Source Code (planned)

```text
src/
├── diameter/opendsc_diameter_cb.erl       # request/answer instrumentation and capture handoff
├── opendsc.erl                            # documented capture facade and existing snapshots
├── opendsc_sup.erl                        # capture service last, after Diameter/audit
├── capture/opendsc_capture.erl            # capture lifecycle, quota, retention and pcapng writer
├── capture/opendsc_capture_redactor.erl   # dictionary-aware recursive redaction
├── capture/opendsc_capture_pcapng.erl      # synthetic IPv4/TCP/SCTP record encoding
└── opendsc_log_events.erl                 # capture events and trace correlation allowlist

management/
├── lib/opendsc_management/
│   ├── application.ex                     # metrics services in supervision tree
│   ├── router.ex                          # authenticated GET /v1/metrics
│   └── observability/                     # bounded metrics definitions and scrape adapter
└── test/                                  # auth, cardinality, exporter failure and redaction regressions

test/
└── observability/                         # synthetic TCP/SCTP and end-to-end Common Test suites
```

**Structure Decision**: Extend existing Erlang core and Elixir management
application along their established ownership boundary. Add an individually
listed `test/observability` directory to the test profile; do not list it
together with a parent test directory.

## Constitution / Implementation Gates

1. Update tests first for bounded labels, answer classes, stale-series
   retirement, request/answer latency, redaction, quota/retention, trace
   propagation and destination failure isolation.
2. Verify Authentication-Information/AIA marker bytes are zeroed with
   unchanged length in a native-decodable pcapng, and IMSI/profile/location
   markers do not survive a masked capture.
3. Verify no unknown network value creates a metric series, no unmasked
   Session-Id or IMSI appears in spans/log metadata, and configuration version
   remains a gauge value. Verify process labels contain only fixed roles or
   configured IDs, never network-provided host names.
4. Exercise one-active-capture races, quota exhaustion, stop-at-expiry,
   restart cleanup, restrictive permissions, failed audit, redaction failure,
   storage failure and deletion failure. No failure may be reported as a
   successful capture.
5. Verify the protocol path and answer are unchanged when metrics, OTel
   exporter or capture writer fails. Run synthetic TCP and SCTP peers; inspect
   exported pcapng with Wireshark/tshark where available.
6. Update dependency locks/tooling audit, public module docs, F15 OpenAPI
   capture success schemas, event definitions/catalogue, monitoring,
   configuration, security threat model, architecture docs, README,
   changelog, and the F17 increment record. Run existing core and Elixir
   format, compile, tests, coverage, docs and dependency checks.

## Complexity Tracking

No constitution violations. The extra capture writer/redactor/pcapng modules
are required to keep packet transformation, file lifecycle and protocol
callbacks independently testable; the metrics and tracing integrations stay
in the existing Elixir observability/management application.
