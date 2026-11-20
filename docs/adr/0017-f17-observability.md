# ADR 0017: F17 observability boundaries

## Status

Accepted as the F17 design direction; implementation and acceptance remain in
progress.

## Context

F17 adds Prometheus metrics, protected packet capture and distributed tracing
without moving protocol ownership out of OTP Diameter or adding a second
management listener. Observability must not affect routing, expose subscriber
data, or create unbounded cardinality. F10 is the authority for protected
bootstrap settings, while F15 owns management authentication, roles and audit.

## Decisions

1. Keep metrics and trace instrumentation in the Erlang core. Serve Prometheus
   exposition through the existing authenticated F15 HTTPS management service;
   viewer authorization is required and the response is plaintext Prometheus
   text, not JSON.
2. Keep capture ownership, redaction, expiry, quota and local file protection
   in `opendsc_capture`. F15 delegates start/stop using authenticated actor
   identity and audit admission. Capture artifacts remain host-managed; no
   HTTP/CLI download endpoint is added.
3. Use manually allowlisted trace attributes and explicit OpenTelemetry context
   attach/detach across Erlang workers. Session-Id may be represented only as
   SHA-256 correlation data. Trace/span IDs are added to related structured
   logs, never metric labels.
4. Configure OTLP/HTTP only with a validated HTTPS endpoint and a protected
   environment-variable secret reference. Use a bounded asynchronous batch
   queue. Missing credentials, collector failures or lost spans must not block
   a request or alter Diameter answers, routing or peer state.
5. Disable automatic application instrumentation that could add paths, host
   names or payload values. Exporter configuration and secret values are not
   included in configuration exports or diagnostics.

## Consequences

- Capture requires a finite configured storage quota and a service-owned
  private directory. Active captures do not resume after restart.
- The dedicated tracing provider and exporter are optional to traffic
  processing; export is disabled without protected settings.
- Native TCP/SCTP decoding, end-to-end collector tests, privacy inspection,
  release checks and full F17 acceptance remain required before the increment
  can be declared complete.
- The Session-Id hash is sensitive correlation data, not anonymization.
