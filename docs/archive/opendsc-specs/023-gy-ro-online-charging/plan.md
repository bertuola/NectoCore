# Implementation Plan: Gy/Ro Online Charging

**Status**: Draft; constitution and protocol gates remain open. Phase 1
artifacts are provisional and this is not an approved implementation plan.
A [draft task list](tasks.md) has been prepared; implementation remains blocked
by the post-design gate.

**Feature directory**: `023-gy-ro-online-charging` | **Git branch**: `main`
| **Spec**: [spec.md](./spec.md)

## Summary

Plan Gy/Ro credit-control routing in transparent relay, proxy and middleware
roles. Proxy and middleware use bounded storage-backed session affinity,
client-directed failover and the specified destination-less exception.
All roles require privacy-safe observability and local synthetic client,
two-OCS and middleware-backend verification.
OTP `diameter` retains protocol, peer and transaction ownership.

## Technical Context

- **Language and tools**: Erlang/OTP 29.1.2, rebar3 3.28.0 and OTP `diameter`.
- **Platform**: Linux; Windows is not the supported acceptance target.
- **Protocol**: RFC 6733, RFC 8506 and 3GPP TS 32.299 V19.0.0. The latter
  cites RFC 4006, not RFC 8506; profile compatibility needs explicit review.
- **Storage**: existing `opendsc_state_store` behavior, with an affinity
  owner serializing capacity, lifecycle and ordering changes; volatile state.
- **Tests**: EUnit and Common Test with synthetic clients, two OCS peers and
  an in-node OCS backend; PropEr routing and validation properties and
  generated malformed-input tests. Independent interoperability is optional.
- **Limits**: the specification proposes a 24-hour default idle timeout and
  100,000 session limit; both are cold, validated bootstrap settings.
- **Lane**: Full, because this increment introduces a state owner and changes
  charging and privacy behavior.
- **Upgrade class**: rolling restart is the conservative proposed class for
  the new state and configuration; confirm against the final design.

## Constitution Check

**Pre-research gate: remediation accepted; protocol verification remains.**
The F23 brief was created after
`/speckit-specify`; the historical ordering cannot be corrected retroactively.
Constitution version 5.0.0 adds a recovery process; the amendment was merged
in [PR #13](https://github.com/bertuola/OpenDSC/pull/13)
without a recorded formal GitHub review. F23's readiness remediation has
explicit maintainer acceptance. See the
[remediation record](../../docs/increments/F23.md#refinement-ordering-remediation).
Capacity and malformed-answer policy choices are recorded in
[research.md](./research.md); their role-specific answer construction and STR
behavior still need design and verification. RFC 8506's normal
credit-control termination and its example STR target do not establish OCS
handling of the selected agent-generated STR.
Research identified a role conflict with RFC 6733 section 2.8.1. The
maintainer selected transparent relay and proxy/middleware-only charging
affinity and accepted the reconciled remediation. Role-boundary verification
remains open. See [research.md](./research.md#protocol-baseline).

Other design obligations include OTP ownership (II), common edge and role
behavior (IV), middleware duplicate semantics (V), versioned storage-backed
state with a separate owner (VI and XVIII), schema-validated settings (VII),
payload-free events and privacy (VIII and XVI), local synthetic testing (XVII),
and documentation and an ADR for the new architectural element (XII).

**Post-design gate: NOT PASSED.** A pinned-OTP loopback probe supports the
send-intent failure approach, and the schema-6 coexistence and rollback
design addresses Principle XVIII; neither is evidence of implemented F23.
The user withdrew the no-STR exception and selected RFC 6733 section 6.2.2's
requirement to issue an STR on success-to-error conversion. This removes that
explicit conflict, but the applicability of Session-Binding and STR
destination handling remain unresolved under Principle I. The user has
selected provisional hostless set-bit and host-addressed indeterminate
policies, not an authoritative standards interpretation; the role contract
cannot yet be verified against Principle IV. Privacy, complete dictionary
review, synthetic peer and ADR obligations remain implementation and
verification work. FR-023's refused-alternate 3002 result also remains
subject to standards verification; it must not be assumed merely because
the STR question is resolved.

## Candidate Design Direction

1. Reuse compatible reviewed AVP definitions from the available RFC 4006
   inputs and define the Gy/Ro commands and missing or incompatible AVPs in
   a profile dictionary. Exercise inherited groups, `indirect_inherits` and
   final vendor IDs on the pinned compiler; do not depend on OTP example
   files being present at runtime.
2. Introduce a supervised serialized affinity owner over the shared storage
   behavior. Separate provisional from established associations, use
   generation and attempt ordering to reject stale answers, and serialize
   capacity and expiry with state transitions.
3. Keep edge authorization and screening before delivery. Add the selected
   per-candidate final-OCS declaration; a destination-less intermediary route
   relies on the operator's dedicated downstream route and adds no
   Destination-Host. Preserve existing Destination-Host and T flag.
   Transparent relay uses generic routing and does not apply the
   charging-specific affinity or malformed-answer policy.
4. Constrain retries to the specified affinity and failover decisions;
   preserve middleware duplicate ownership and do not invent OCS state.
5. Add application-specific, fail-closed redaction including Session-Id and
   charging values, even in otherwise-unmasked capture modes.
6. Design and test the selected 5012 outcomes, unchanged received failure
   results, removal of an invalid failover AVP from converted success
   answers, and the Error-Reporting-Host and STR obligations, including
   visible STR delivery failures. Do not synthesize a termination CCR or
   claim OCS state or credit cleanup. Validate all roles and denied targets
   with synthetic traffic and persisted privacy artifacts. Real OCS behavior
   remains unverified. Resolve remaining standards and governance gates.

These are design directions, not completed contracts. Owner restart ordering,
final-target route schema evolution and malformed-answer wire construction are
proposed in [data-model.md](./data-model.md) and
[contracts/](./contracts/), with unresolved gates described in
[research.md](./research.md). The full dictionary profile remains to be
reviewed.

## Build-Phase Verification

Plan the existing fast tier: formatting, compile with warnings as errors,
xref, product EUnit and Common Test with synthetic peers, and management
format/compile/test. Record pinned Linux execution evidence. Nightly
report-only checks do not become new Build-phase blocking gates.

## Remaining Work

Resolve Session-Binding applicability and the standards interpretation of the
selected provisional STR destination handling without suppressing the
required STR. Verify FR-023's refused-alternate result against the relevant
standards and profile. Re-evaluate the constitution before declaring the plan
complete. Implementation must test failure-safe send-intent and bidirectional
schema compatibility, including F10 publication and downgrade; planning
evidence is not a substitute.
The draft task list is not an implementation-ready or approved plan.
