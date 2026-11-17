# Behaviours

## `opendsc_backend`

**Status:** Implemented in part under F13; feature acceptance remains in
progress.

Backend implementations are separate OTP applications in the release and
must export `handle_request/3`. The core resolves configured module names
without creating atoms and validates the behavior before starting its hosted
service. This keeps backend applications out of the core's compile-time
dependencies.

The callback receives the dictionary command atom, a decoded Diameter message
in OTP map format (`[MessageName | AvpMap]`), and a context map containing the
selected local identity, application, deadline and bounded request metadata.
Grouped AVPs use the same message representation. A backend may return a
complete answer message, `{result, ResultCode}`, or
`{experimental_result, VendorId, Code}`. Complete answers are checked for
command, Session-Id, local Origin-Host/Realm and dictionary validity before
they are sent.

`opendsc:request/5` is the synchronous outbound API for any hosted application
alias configured through `application_modules`. It applies the existing route
and screening path and returns an explicit error if validation, routing, peer
selection or the deadline fails. Backend callback failures and timeouts are
centrally mapped to Diameter error answers; they are not converted into
successful fallback results.

The current duplicate policy is binding-specific. When enabled, requests are
coalesced by normalized Origin-Host and End-to-End Identifier regardless of
the T flag. Completed answers are held in a volatile global store with a
10,000-record limit and a maximum four-minute window. Relay and proxy
forwarding do not use that store. Restart clears duplicate state.

See the [backend integration guide](../backends.md), the behavior contract at
`specs/013-edge-middleware/contracts/backend-behaviour.md` and the F13
acceptance checklist at `specs/013-edge-middleware/tasks.md`.
