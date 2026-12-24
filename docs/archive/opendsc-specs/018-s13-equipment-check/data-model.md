# F18 Data Model

No entity below implies a new persistent store. Diameter field rules and
inherited definitions must be traced to TS 29.272 V19.6.0 before enablement;
see [research](research.md) and the [contract](contracts/protocol-and-operations.md).

## Peer and route policy

An authorized MME or SGSN originates ECRs; an eligible EIR receives relayed
or proxied ECRs. A committed F10 snapshot associates configured peer,
identity, realm, application 16777252, command 324, role and F6 route.
Peer admission and F12 policy are separate checks. Configuration identity
and Application-Id determine a local EIR backend binding when routing selects
middleware. An update publishes atomically; an in-flight exchange uses a
consistent committed policy.

## Equipment check and terminal information

An ECR/ECA pair has application 16777252, command 324, Session-Id and OTP
transaction correlation. The mandatory Terminal-Information group contains
IMEI as required by the S13 procedure and may include Software-Version;
generic inherited group optionality is not itself procedural validation.
User-Name, when present, is subscriber-sensitive. Treat even invalid or
unexpected MEID and unknown nested members safely in capture handling.
The identifiers are request data, not metric labels, event fields, database
keys or application affinity.

## Equipment decision and backend result

The EIR returns Equipment-Status `PERMITTEDLISTED` (0), `PROHIBITEDLISTED`
(1), or `TRACKINGLISTED` (2) with a successful result. Unknown equipment is
an explicit vendor-specific error, not a fourth status. The in-node backend
returns the existing F13 answer/result form; the core checks answer
correlation, dictionary structure and S13 result/status conditions.
Invalid answers and crashes yield 5012; deadlines yield 3004, when an answer
can be formed. No success-shaped fallback is allowed.

## Transaction lifecycle

`received -> admitted/validated -> routed or locally delivered -> answered`
or `rejected/failed`. OTP owns transport and correlation. Relay/proxy retain
existing bounded candidate failover and do not deduplicate; F13 owns
middleware duplicate claim, join and replay, with one completion. ECR/ECA
use implicitly terminated sessions and add no persistent decision or
application-affinity state. A malformed correlated ECA is discarded and
resolved as a valid failure when possible, without retry.

## Sensitivity

Terminal-Information, IMEI and Software-Version have the
subscriber-identifier class; MEID and subscriber identifiers are protected
too. F18 adds a stronger per-ECR rule: no original value in persisted capture
even when the general subscriber unmask option is active. Original values
are absent from events and trace attributes; logs are masked or omit them.
Classification and redaction failure stop capture without writing raw data.
