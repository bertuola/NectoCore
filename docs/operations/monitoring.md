# Monitoring

**Status:** Metrics, tracing, and packet-capture export are not implemented.
F17 completes this page.

## Current behavior

F1 provides structured lifecycle and configuration logs. It does not expose a
metrics endpoint, distributed tracing, or packet-capture export. Logs are not
a peer-state query or a substitute for those deferred observability features.

## Deferred to F17

F17 will define supported metrics, bounded labels, tracing, capture controls,
privacy protections, and retention. Do not infer subscriber-level monitoring
or production observability from the current log events.
