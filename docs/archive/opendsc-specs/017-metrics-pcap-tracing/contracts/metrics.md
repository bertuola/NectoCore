# Metrics Scrape Contract

## Endpoint and access

- `GET /v1/metrics`
- Served only by the existing management HTTPS listener.
- Requires an authenticated F15 viewer bearer token. No new credential type
  or unauthenticated listener.
- Registered as the fixed `getMetrics` viewer operation and added to the F15
  OpenAPI document.
- Response content type: `text/plain; version=0.0.4; charset=utf-8`.
- Successful response uses Prometheus text exposition with `HELP`, `TYPE` and
  samples. Do not wrap it in JSON.
- Authentication/authorization failures use the management API's existing
  problem-details response. If the current configuration, peer or alarm
  snapshot cannot be read, return an explicit service error; do not fabricate
  zero-valued state.

## Metric inventory

| Name | Type | Labels / meaning |
| --- | --- | --- |
| `opendsc_diameter_requests_total` | counter | `peer_id`, `application`, `command`; request observations |
| `opendsc_diameter_answers_total` | counter | `peer_id`, `application`, `command`, `result_code_class`; answer observations |
| `opendsc_diameter_answer_latency_seconds` | histogram | Same labels as answers; monotonic request-to-answer duration, seconds |
| `opendsc_peer_state` | gauge | `peer_id`, fixed `state`; exactly one current state sample per configured peer |
| `opendsc_alarms_active` | gauge | fixed `severity`; active alarm count by severity |
| `opendsc_configuration_version` | gauge | No labels; current version as the value |

Result classes are `2xxx`, `3xxx`, `4xxx`, `5xxx` and `unknown`. Peer state
and severity are fixed enums. Requests without a result class do not have a
result label. The active configuration version is a value and MUST NOT be a
label.

## Cardinality and privacy

All tag values are normalized against the committed configuration snapshot
before metric aggregation and checked again when a scrape is rendered.
Unknown, missing or malformed peer/application/command values become the
single fixed value `unknown`. An arbitrary host name, numeric Application-Id
or command code from an incoming packet MUST NOT become a label. Subscriber
identifiers, Session-Id, payloads, and authentication material MUST NOT be
present in metric names, labels, exemplars or scrape output.

Configuration commit retires old metric tag values from later scrapes; stale
series are not exposed even if an internal reporter has not yet reclaimed its
memory. Metric event handlers receive normalized metadata only, never the
packet or AVP map.

## Consistency

The configuration version, configured peer values and peer states in one
scrape are bound to a single committed snapshot. Active alarm counts are read
from the public alarm API. Any required source failure makes the scrape fail
explicitly and is logged without including metric values or request payloads.
Scrape work is bounded and independent of Diameter request processing.
