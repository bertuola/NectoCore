# Implementation Plan: F6 Routing Model

**Branch**: `main` | **Date**: 2026-11-08 | **Spec**: [spec.md](spec.md)

## Summary

Extend F3 routing to Destination-Host, realm/Application-Id and generic
dictionary-decoded AVP predicates, including nested groups. Add bounded
priority/weight peer pools, per-route timeouts and optional timeout/error
failover while leaving request lifecycle ownership with OTP Diameter.
Preserve existing behavior except for the explicitly selected 1000 ms
per-attempt timeout default.

## Technical Context

Erlang/OTP 29.1.2 and rebar3 3.28.0 are pinned. The installation at
`/home/opendsc/otp/29.1.2/bin` supplies the required runtime. Focused loopback
verification now exercises real callbacks and public calls; full-suite
verification remains a hard gate rather than a result inferred from pure tests.

The repository currently configures only base Diameter dictionaries. F6
builds the generic AVP rule engine and tests it with a synthetic application
dictionary; new 3GPP application dictionaries are deferred to later deployment
features. Until a supported dictionary is available for an Application-Id,
AVP-conditioned routes for it fail startup validation.

No new runtime process, ETS table, dependency, custom codec or transaction
store is intended. Routes and compiled match expressions remain immutable
startup data. Registry and OTP state provide live eligibility. OTP owns
request correlation, retransmission and per-attempt timer behavior.

## Constitution Check

Preserve RFC 6733 routing order, F3 opaque-AVP and error contracts, F4 privacy,
and F5 multi-candidate realm availability. AVP predicates require typed
dictionary values and bounded evaluation. Route logs must never expose AVP
values or configured predicate literals. Add tests for route parsing, nested
predicate evaluation, failover response handling and actual pinned-OTP
callback behavior. Update schema, reader classifications, module tables,
catalogues and operator documentation before acceptance.

## Design and Risks

1. Normalize realms case-insensitively; peer IDs remain exact. Omitted
   Application-Id means wildcard for routes without AVP predicates. AVP
   predicates require an explicit Application-Id.
2. Select eligible direct Destination-Host peers first. If unavailable before
   send, proceed to exact, wildcard and optional default routes. Within an
   Application-Id key, evaluate route entries in configuration order; first
   matching AVP expression wins. A matched route with no eligible peer stops
   with 3002.
3. Keep AVP expression trees to nested `all`/`any`, at most 32 nodes and eight
   path segments. Infer value types from the Application-Id dictionary.
   Resolve names case-insensitively and reject ambiguity at startup.
4. Compile regexes at startup and bound pattern length, input length,
   backtracking work and recursion. Request-time limit hits become
   non-matches with bounded diagnostics. Never serialize predicate values.
5. Apply random weighted selection only among eligible candidates at the
   highest priority. Named routes have at most four candidates; the default
   route remains uncapped as explicitly requested.
6. Always permit failover on connection failure. Timeout and exact Result-Code
   triggers are route-configurable. Retry each distinct candidate once, set
   T, preserve the original request, and keep retries within the matched
   route pool (with the specified direct-host connection-failure exception).
7. Verify callback state propagation, timeouts, error-answer retry behavior
   and T-flag semantics against pinned OTP before wiring claims are accepted.

## Project Structure

- `src/opendsc_config.erl`: operational parsing, type inference boundary and
  authoritative schema.
- `src/routing/opendsc_routing.erl`: immutable route compilation, precedence,
  nested AVP expression evaluation and weighted selection.
- `src/diameter/opendsc_diameter_cb.erl`: callback eligibility, relay,
  per-attempt timeout and failover.
- `src/peer/opendsc_registry.erl` and `src/alarms/`: peer ownership and
  candidate-aware F5 realm availability.
- `test/routing/`, `test/governance/`, `test/alarms/`: synthetic dictionary,
  unit/property, Common Test and governance coverage.
- `docs/operations/routing.md`, configuration, event catalogue, README and
  changelog: operator contract.

## Validation Strategy

Run synthetic dictionary parser/evaluator tests, configuration and routing
unit/property tests, F5 multi-peer alarm tests, event/privacy tests, and
pinned-OTP loopback routing/failover tests. Then run catalogue check,
formatting, compile with warnings as errors, xref, Dialyzer, governance docs
checks and repository-required full test/coverage gates. Record commands and
results in [quickstart.md](quickstart.md). Do not mark F6 accepted while the
pinned OTP integration gates are blocked.
