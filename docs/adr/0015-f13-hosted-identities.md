# ADR-0015: F13 hosted identities and backend applications

## Status

Accepted implementation direction; F13 implementation and acceptance remain
in progress.

## Context

An in-node application backend must terminate Diameter requests as a distinct
local Diameter identity, advertise its supported Application-Ids, and
originate requests through the same route and eligibility controls used by
relayed traffic. Backend code must not become a compile-time dependency of the
core, and an unavailable or invalid implementation must not produce partial
service advertisement.

## Decision

- Run one OTP Diameter service per hosted local identity. Keep listener and
  peer ownership identity-qualified so that connections and capabilities
  cannot be attributed to the wrong service.
- Ship backend implementations as separate OTP applications in the release.
  Resolve configured module names only to existing atoms, load the module,
  and check the `opendsc_backend` callback before starting its hosted service.
  Fail that service visibly if validation or setup fails.
- Route inbound backend delivery through the common admission, screening and
  validation path. Route backend-originated requests through public
  `diameter:call/4`, the existing route planner, outbound screening and peer
  eligibility checks.
- Keep duplicate state volatile and behind the shared storage behavior.
  Duplicate handling is limited to middleware bindings; relay and proxy
  forwarding remains unchanged.

## Alternatives considered

- **One Diameter service for all identities:** rejected because capability
  advertisement, outbound request identity and peer ownership would be
  ambiguous across hosted backends.
- **Compile backend modules into the core:** rejected because it couples
  release composition to backend implementations and prevents independent OTP
  applications.
- **Distribute backend callbacks across nodes:** deferred. The selected
  in-release process boundary avoids adding a distributed request protocol or
  a remote completion lifecycle to F13.
- **Use OTP's route_session API:** not selected. F13 invokes a
  backend in a monitored local worker and preserves the configured runtime
  baseline; any later use must retain Diameter 2.7.2 or later.

## Consequences

Each hosted identity has an explicit service and transport inventory. Startup
must validate module availability and application ownership before publishing
that service. Backend releases can evolve without a core compile dependency.
F13's local synthetic/loopback verification, alarm/event privacy and ordered
acceptance evidence remain release gates; independent-stack interoperability
is optional. See the F13 plan at `specs/013-edge-middleware/plan.md` and the
backend contract at `specs/013-edge-middleware/contracts/backend-behaviour.md`.
