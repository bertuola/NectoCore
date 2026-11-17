# Backend development

**Status:** The in-node `opendsc_backend` contract and synchronous request API
are implemented in part under F13. The feature's acceptance gates remain open.

## Implementing a backend

Package the backend as a separate OTP application in the release and declare
the `opendsc_backend` behavior. Export `handle_request/3`, which receives the
dictionary command atom, an OTP map-format Diameter message, and a context
map. A map-format message is `[MessageName | AvpMap]`; grouped AVPs use the
same representation. Do not retain or expose peer-private state from the
context.

Return one of `{answer, AnswerMessage}`, `{result, ResultCode}`, or
`{experimental_result, VendorId, Code}`. A complete answer must use the
corresponding answer command and match the request Session-Id, local
Origin-Host and Origin-Realm. Dictionary and protocol validation happen in the
core. Use Experimental-Result for vendor-specific errors; 3GPP error 5001 is
`{experimental_result, 10415, 5001}`.

Use `opendsc:request/5` for synchronous network-originated requests. Select a
hosted identity, the configured application alias and command, supply the
request message, and pass only supported options. The API applies configured
route precedence, screening, peer eligibility and retry rules. It returns an
explicit error for invalid input, no route, peer failure or timeout; it has no
detached-completion mode.

The core runs inbound callbacks in monitored workers and enforces the binding's
answer deadline. A callback crash or invalid result produces 5012; a deadline
produces 3004. Do not implement Diameter framing, transaction correlation or
per-attempt timers in a backend.

## Duplicate and privacy policy

Bindings can enable middleware duplicate handling independently of the
backend's own application-level duplicate detection. Middleware keys are
normalized Origin-Host plus End-to-End Identifier and do not depend on the T
flag. In-flight duplicates join the original request; completed answers are
cached for the configured window. The store is volatile, bounded to 10,000
global records, and cleared on restart. Relay and proxy traffic does not use
this store.

Backend events and alarms must not contain messages, AVP values, subscriber
identifiers, or authentication material. Use only bounded backend identifiers
and outcome categories. The synthetic test HSS is not a production HSS and
contains no real subscriber or authentication data.

See the [backend API and status](../backends.md), the F13 behavior contract at
`specs/013-edge-middleware/contracts/backend-behaviour.md`, and the F13 tasks
at `specs/013-edge-middleware/tasks.md`.
