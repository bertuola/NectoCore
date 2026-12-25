# Trace and Log Correlation Contract

## Trace coverage

Create one always-sampled root span for each Diameter request handled or
originated by the node. Child spans cover the applicable edge validation,
screening, route decision, each relay attempt, proxy processing and in-node
backend execution. Propagate context explicitly across Erlang worker
processes and future external backend boundaries.

## Attributes

Only manually allowlisted values are recorded:

- configured peer ID, application alias and dictionary command name;
- fixed result-code class and bounded stage/outcome;
- SHA-256 Session-Id hash where available.

Never attach subscriber identifiers, raw Session-Id, AVP values, application
payload, network-supplied host names, endpoint addresses, credentials or
capture bytes. Do not enable automatic instrumentation that adds those values.
The hash is correlation data, not anonymization.

## Export and failure

The release exports OTLP/HTTP to a deployment-configured authenticated TLS
collector. The batch queue is bounded and runs outside the Diameter request
path. Collector/exporter failures are surfaced through bounded diagnostics
and may lose exported spans; they must never block or alter Diameter routing,
answers or peer state. No endpoint or exporter secret is written to
configuration exports, logs, spans or metrics.

## Log correlation

Each structured log event associated with an active span carries the
canonical lowercase hexadecimal `trace_id` and current `span_id` in
allowlisted logger metadata. IDs are omitted when there is no valid span;
they are never derived from packet contents. Existing event field sensitivity
and payload filters remain in force. Span IDs are not metric labels.
