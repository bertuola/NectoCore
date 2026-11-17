# ADR-0011: F10 dedicated inbound listener endpoints

## Status

Accepted design, 2026-11-10, with explicit user approval of endpoint migration.
The topology proof and focused production-path tests pass; complete F10
implementation verification and deployment acceptance remain outstanding.

## Context

F10 requires warm peer removal with bounded cause-2 DPR/DPA (RFC 6733
sections 5.4.2-5.4.5) without disconnecting unaffected peers. Public
`diameter:remove_transport/2` selects a configured transport Ref, not one
accepted connection. The current shared TCP/SCTP listen Ref therefore cannot
provide selective removal. `disconnect_cb=ignore` does not preserve a peer.

A physical accept broker with per-connection logical refs was investigated.
Stock Diameter transports expose no documented accepted-socket/association
handoff suitable for both TCP and SCTP. Undocumented socket hooks, private
peer messages or reimplementing framing/base protocol are not acceptable.

## Decision

Normalize existing bootstrap listeners into a cold catalogue of identified
transport/local-address-set/port/device endpoints. Each operational inbound
peer references one compatible endpoint using `listener_id`; an endpoint
serves at most one configured peer. Its dedicated listen Ref can be removed
through the public API without touching another configured peer's Ref.
OTP retains framing, CER/DWR/DPR and peer FSM ownership.

Bootstrap may declare spare endpoints. Unassigned endpoints have no installed
listen Ref and are not OS port reservations. Adding/removing/reassigning a
peer on declared endpoints is warm; expanding or changing the catalogue is
cold. Confirm actual local startup and complete removal, not merely API
returns. Keep generation-aware candidate admission and inverse-action gates.
Same-source-IP peers remain valid on different destination endpoints.

Existing shared-endpoint deployments require coordinated cold migration and
remote destination changes where necessary. Legacy import uses explicit
endpoint mappings unless assignment is uniquely compatible and exclusive;
never silently choose an endpoint, drop peers or keep shared-ref semantics.
Schema-2 output stores resolved references. Identities and routes are preserved.

The [peer transition contract](https://github.com/bertuola/OpenDSC/blob/main/specs/010-runtime-configuration/contracts/peer-transitions.md)
defines catalogue IDs, exclusive assignment, migration and inverse actions.
The [F10 plan](https://github.com/bertuola/OpenDSC/blob/main/specs/010-runtime-configuration/plan.md) retains the
single writer and commit-after-warm snapshot policy.

## Evidence and consequences

On exact OTP 29.1.2 / Diameter 2.7.2, the standalone
`opendsc_config_lifecycle_spike_SUITE` passes eight TCP/SCTP cases with real
loopback connections. It characterizes shared-ref removal, then proves
dedicated cause-2 DPR/DPA and no-DPA deadline, unchanged Ref/application
responses, endpoint reuse with a fresh Ref and wrong-endpoint identity
rejection. This isolated proof uses no private OTP transport API.

This resolves the topology-level public-API blocker, not full F10 acceptance.
The cost is explicit per-peer inbound endpoint capacity and cold migration.
After startup recovery changes, the warm selection passed 15/15 cases,
including 100 generated steps and same-ID retry. Six SCTP cases passed 6/6,
including runtime multihoming, parameter isolation, bind failure and
unaffected-peer traffic. Actual startup-resource fallback, negative controls
and full ordered local acceptance remain open; independent-stack
interoperability is optional. See the
[F10 evidence](https://github.com/bertuola/OpenDSC/blob/main/specs/010-runtime-configuration/quickstart.md).
F9 TLS remains independently blocked.

Dynamic configured peer add/edit/remove belongs to F10's core Erlang API.
F15 supplies later management interfaces; automatic unknown-peer discovery
or admission is not introduced by this decision.
