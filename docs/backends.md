# Backends

**Status:** Backend delivery is not implemented. F13 completes in-node backend
behavior and development guidance; F16 completes the REST adapter.

## Current F1 behavior

F1 establishes peer connectivity but does not forward application requests or
deliver them to a backend. An otherwise valid application request receives
`DIAMETER_UNABLE_TO_DELIVER` (3002). No backend behavior, REST endpoint, or
application-specific service is available.

## Deferred work

F13 introduces an in-node backend behavior that uses the core request API.
F16 introduces a REST adapter that implements that behavior. Both remain behind
the protocol edge and must preserve the core's deadlines, duplicate handling,
and error-answer policy. See the [API placeholders](api/README.md); they are
reserved paths, not implemented contracts.
