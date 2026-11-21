# F19 Data Model

This design adds no subscriber database, session owner or durable Cx cache.
The [source-comparison matrix](cx-avp-traceability.csv) and
[research](research.md) retain source discrepancies and open verification.

## Application and peer configuration

The Cx application binding associates Application-Id `16777216`,
Vendor-Id `10415`, an application alias and the reviewed dictionary through
the existing `application_modules` and Diameter service configuration.
Adding a capability or dictionary binding is a cold change. Dx and SLF
are not implemented; shared wire identifiers do not provide a discriminator.
Cx validation and capture policy must be selected by the configured Cx
application context, not applied as a new generic Diameter classifier.

Each configured peer gains `cx_transit`, a Boolean defaulting to `false`
when absent in older documents. Non-Boolean values reject the configuration.
The field says only that a peer may be considered as an intermediate for
Cx RTR/PPR; it does not grant admission, partner authorization, an onward
route, an active connection or a capability. The peer definition is
published and rolled back through F10 as a warm change. A changed definition
gets a new peer revision; an old or retired revision must not become eligible
merely because its earlier designation was true.

F10 remains the single configuration authority. Security-relevant changes
continue through the management command path and must be audited before
application. Invalid changes leave the active snapshot unchanged.

## Request and answer

The request holds the selected immutable F10 configuration generation,
application binding, role, original Diameter header and transaction
identifiers, destination and F6 candidate plan. The generation fixes the
request's route policy; before each attempt the registry and edge controls
must separately recheck current admission, connection/revision eligibility
and authorization. For RTR/PPR, a candidate is eligible only when it is
the named S-CSCF, or a designated transit agent with a configured onward
route to that unchanged destination. OTP owns peer state, correlation,
per-attempt timers and `diameter:call/4`; this request context is not a new
subscriber or session store.

An application answer uses the matching command, application and
transaction/session correlation. It carries exactly one base or 3GPP
result according to the applicable Cx procedure. A generic E-bit answer
instead uses RFC 6733 §7.2. A malformed correlated answer is not forwarded
or retried; complete the original request once with base 5012 if a valid
answer can be formed. Ignore unmatched or late answers. RTA echoes exactly
one RTR Session-Id under the documented F19 resolution.

## Local backend and completion

The existing F13 binding selects a separate OTP application implementing
`opendsc_backend:handle_request/3`, using OTP map-format messages
`[Command | AvpMap]`. The backend owns HSS decisions and returns an answer,
base result or vendor-specific result; the core validates the response and
correlation before sending it. A backend may originate RTR/PPR through
`opendsc:request/5`, subject to the same named-host, authorization and
screening rules.

F13 owns bounded in-flight duplicate claim, join and replay, and completes
each request at most once. Invalid answers and backend crashes map to base
5012 if a valid answer is possible. Only deadline and full in-flight-store
outcomes depend on address form: a named local server gets E-bit 3004;
realm-only gets base 5012, where permitted. Do not evict in-flight entries
or return a success-shaped fallback.

## Privacy and upgrade

User-Name, Public-Identity and Line-Identifier are subscriber identifiers.
User-Data and restoration or subscription details are protected profiles.
SIP authentication groups, digest material and keys are authentication
material. Classify by application, command, effective vendor/code, type
and enclosing path; an authentication or Failed-AVP ancestor takes
precedence over an unmask exception. Deferred or unclassifiable contents
cause capture omission. Logs, metric labels and traces contain no payload,
subscriber identity, profile or authentication material.

Any new process state or ETS record carries a version. If an existing
process state or ETS-record shape changes, its same-change `code_change/3`
conversion and focused upgrade tests are mandatory; persistent stores must
not contain funs. Introducing the Cx application capability and dictionary
requires a **rolling restart**. Subsequent peer-designation changes use
F10's warm publication; live revision and authorization checks still apply.
