# Implementation Plan: REST Backend Interface

**Feature**: `016-rest-backend-interface` | **Date**: 2026-11-18 | **Spec**: [spec.md](./spec.md)

## Summary

Implement a separate optional Elixir OTP application for remote backend
delivery and origination. Use Finch HTTP/2 outbound and a separate
Plug/Bandit HTTPS inbound listener. Preserve F13 edge behavior, F10
configuration authority and the public `opendsc:request/5` boundary.
The user approved narrow, backward-compatible core integration changes
for configuration, callback metadata/outcomes and catalogues, not a
Diameter routing or codec rewrite.

## Technical Context

| Area | Decision |
|---|---|
| Language/version | Elixir 1.20.5 on Erlang/OTP 29.1.2; rebar3 3.28.0 for the core |
| Dependencies | Finch HTTP/2 (0.25.0 research baseline), repository-aligned Plug 1.20.4, Bandit 1.15.0, OTP SSL and JSON, StreamData 1.4.0 for properties; exact compatible pins and locks at implementation |
| Storage | Bounded local durable provider behind `opendsc_state_store`; independent replay and affinity namespaces, encrypted sensitive outcomes and exclusive ownership |
| Testing | ExUnit/StreamData plus EUnit and Common Test with standalone synthetic HTTPS HSS and loopback Diameter peers |
| Platform | Pinned Linux OTP release/systemd; Windows authoring checks are not Linux alarm or durable-state acceptance |
| Performance | No throughput target. HTTP work fits the original monotonic deadline less a 25 ms margin; per-instance bounded pools and bounded body, nesting and concurrency |
| Scope | Existing hosted applications; S6a and synthetic dictionary for required acceptance. One node; no shared application state or automatic cross-node replay/failover |

## Constitution Check

**Pre-research: pass with the approved integration boundary.** Core
remains independent of Elixir; OTP Diameter owns wire processing and
transaction correlation. F10 owns operational changes and rollback, F13
owns core deadline, duplicate and failure semantics, and F15 remains a
separate management plane. No exception is required.

**Post-design: pass.** The state provider separates affinity, replay and
transactions; recovery fails closed. Authenticated TLS and credential-free
diagnostics preserve privacy. Use the existing log allowlist and alarm
catalogue and regenerate both. Acceptance includes synthetic peers, malformed
inputs, property tests, 80% handwritten core and Elixir gates, pinned
tooling, strict ExDoc and dependency audits. Deliver configuration
documentation, the canonical OpenAPI JSON, threat model, significant ADRs,
release integration and README/CHANGELOG updates with implementation.

## Project Structure

- `rest_backend/`: separate Mix OTP app, callback, dictionary JSON
  contract, Finch delivery, Plug/Bandit ingress, supervised state and
  instance health, tests and fixture launch entry point.
- `src/config/`, `src/diameter/`, `src/logging/`, `src/alarms/`:
  narrow Erlang integration; current module bindings and relay/proxy paths
  keep their behavior. Resolve adapter module names from trusted release
  configuration without atom creation from untrusted input.
- `test/diameter/`: wire parity and edge rejection; use existing F13
  fixtures and the standalone test-only service.
- `docs/api/backends.openapi.json`: canonical v1 OpenAPI 3.1 contract
  after implementation, not a live contract in this phase.
- This directory: [research](./research.md), [data model](./data-model.md),
  [REST contract](./contracts/rest-backend-v1.md), [quickstart](./quickstart.md).

## Design and verification order

1. Prove the pinned OTP dictionary boundary with test-generated dictionaries
   and wire cases; prove the pinned Bandit mTLS evidence and Finch no-hidden-
   retry cancellation path. Reject unsupported cases explicitly rather
   than silently dropping data. Lock and audit dependencies.
2. Introduce the compatible F10 binding variant and pass its validated
   snapshot to the adapter. Keep trust and listener bootstrap cold; keep
   safe-redelivery changes hot and pin in-flight delivery policy. Keep
   the adapter quiescent until bootstrap, config and protected state are ready.
3. Implement codec and authenticated HTTPS endpoints, use the public
   origination call only for network requests, and test exact contract
   success/error shapes. Initial request/response cap is 1 MiB per body
   with at most 32 nested containers; bound streams and request concurrency
   separately. Authorize before replay lookup, and bound parsing without
   treating type inference as validation.
4. Prove durable replay and affinity transitions before enabling retries.
   Atomically reserve before origination, reject when protected capacity
   is exhausted, and exercise fault/restart paths. Match and commit an
   alternate response under the original deadline and session epoch.
   Enforce bounded shutdown independently of F15.
5. Add registered events/alarms, run all parity and negative scenarios,
   then verify release packaging, catalogue generation and governance
   gates. A draft contract or successful mock is not feature acceptance.

No tasks or implementation are produced by this planning phase.
