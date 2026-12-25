# Implementation Plan: Sh IMS Application-Server Interface

**Branch**: `020-sh-ims-interface` (planning identifier; current checkout is
`main`) | **Date**: 2026-11-19 | **Spec**: [spec.md](./spec.md)

**Input**: The Sh feature specification and planning input in
`docs/project-plan.md` section 8.

**Status**: Phase 0 research and Phase 1 design complete. This plan is not
implementation or acceptance evidence.

## Summary

Add Sh UDR/UDA, PUR/PUA, SNR/SNA, and PNR/PNA support in relay, proxy, and
middleware roles. Use the reviewed TS 29.329 Release 19 dictionary, reusing
compatible Cx AVP definitions through OTP's `indirect_inherits`. Continue to
use F6 routing, F10 configuration, F12 screening, F13 backend handling, and
F17 privacy controls. The HSS owns subscriber and subscription state; OpenDSC
adds no Sh-specific configuration, subscription state, event, or alarm.

## Technical Context

**Language/Version**: Erlang/OTP 29.1.2 and rebar3 3.28.0.

**Primary Dependencies**: OTP `diameter` 2.7.2; TS 29.328 V19.2.0,
TS 29.329 V19.1.0, TS 29.229 V19.1.0, and TS 29.336 V19.1.0 for the
referenced Cx and identity AVPs; existing F6 routing, F10 configuration,
F12 screening, F13 middleware, F17 capture/trace policy, and F19 Cx
dictionary work.

**Storage**: No Sh-specific storage. The HSS or configured in-node HSS backend
remains authoritative for subscriber data and subscription state. Existing
F10 configuration and F13 volatile request handling remain the only node
configuration/state boundaries used.

**Testing**: EUnit for dictionary, validation, and privacy behavior; Common
Test with OTP `diameter` loopback application-server and HSS peers. Middleware
tests additionally use an in-node test HSS backend implementing the F13
behavior. Cover all four procedures in all three roles, PNR target exclusion,
backend-originated PNR/PNA correlation, protocol failures, and actual F17
capture evidence.

**Target Platform**: Supported Linux release on pinned OTP 29.1.2. Windows
development results are not required acceptance evidence.

**Project Type**: Existing single Erlang/OTP Diameter controller.

**Performance Goals**: No new throughput or latency target; performance is
not a project goal.

**Constraints**: OTP `diameter` owns peer state, codec, transaction
correlation, and per-attempt timers. Sh uses Application-Id `16777217` and
Vendor-Id `10415`. Use `indirect_inherits` only for compatible AVPs shared
with Cx. Cx `User-Data` (AVP 606) must not shadow Sh `User-Data` (AVP 702).
User-Data is always redacted from node-managed captures and never emitted in
logs, traces, metrics, or exports. Subscriber identifiers follow the existing
F17 masking exception; authentication material is never clear. Preserve
Destination-Host for PNR and never route it to a different application
server. No Sh-specific configuration or node-owned subscription state.

**Scale/Scope**: One Sh application (Application-Id `16777217`), four
request/answer command pairs (codes 306-309), and the three roles already
modeled by the node. TS 29.329 Sh-ee event commands and other command groups
are outside F20's four-pair scope. Dh, SLF, Ph, production HSS
storage/provisioning, and external REST backends are excluded.

## Constitution Check

### Pre-research gate

**PASS**: The design follows the constitution without an exception.

| Principles | Design evidence |
|---|---|
| I, II | Pin the Release 19 specifications; review command/AVP metadata against them; retain OTP `diameter` ownership and compile the generated dictionary with OTP 29.1.2. |
| III, IV, V | Extend the existing Erlang core and common edge/routing path; reuse the F13 backend API; preserve role-specific forwarding and local delivery. |
| VI, VII | Keep transaction state with OTP, subscriber/subscription state with the HSS, and configuration with F10; add no Sh session or subscription store. |
| VIII, IX, X, XVI | Reuse existing allowlisted diagnostics; classify User-Data as subscriber-profile content and Public-Identity/MSISDN/External-Identifier as subscriber identifiers; never expose authentication material. |
| XI, XII, XVII | Use test-first EUnit and synthetic OTP peers; inspect persisted F17 artifacts; maintain documentation, catalogue, coverage, and ordered acceptance gates. |
| XIII, XIV, XVIII, XIX | Use the refined F20 scope, pinned toolchain and supported Linux release; preserve current supervision, lifecycle, and CI constraints. |

### Post-design gate

**PASS with prerequisite gates**: The plan introduces no constitution
deviation. F19, F13, F12, F10, and F17 acceptance remain independent
prerequisites where required by the specification; F20 must not claim their
acceptance on their behalf. The checked-in Sh dictionary remains a comparison
draft until the implementation's generated dictionary passes the traceability
and runtime tests in [research.md](./research.md).

## Project Structure

### Documentation (this feature)

```text
specs/020-sh-ims-interface/
├── spec.md
├── plan.md
├── research.md
├── data-model.md
├── contracts/
│   └── sh-diameter.md
├── quickstart.md
└── tasks.md                 # Created by /speckit-tasks, not this plan
```

### Source and tests (repository root)

```text
dia/
└── ts29329_sh.dia                    # Reviewed Sh dictionary source
scripts/
└── gen_sh_dictionary.escript         # OTP dictionary generation/check
generated/
└── sh_r19/                           # Generated OTP dictionary module
src/
├── diameter/                         # Application-aware Sh validation/routing
├── logging/                          # Extend existing sensitivity class mapping
└── routing/                          # Existing F6 selection and PNR target policy
test/
├── diameter/                         # Sh unit and loopback Common Test coverage
├── fixtures/                         # Safe synthetic subscriber/profile markers
└── support/                          # OTP Diameter AS/HSS peer helpers
```

**Structure Decision**: Extend existing owners and test roots. The Sh
dictionary is generated from `dia/` into a dedicated generated directory and
compiled with the existing application. Reuse F13's test backend boundary;
do not add a production HSS, a second routing/validation pipeline, or new
configuration authority. Register any new test directory individually in
`rebar.config`; do not add overlapping test roots.

## Design Decisions

1. **Pin the normative baseline.** Use TS 29.328 V19.2.0 and TS 29.329
   V19.1.0. Trace procedures and message/AVP metadata to the clauses listed
   in [research.md](./research.md), then review the complete supported
   dictionary before implementation.
2. **Inherit only compatible Cx AVPs.** Use OTP `indirect_inherits` and an
   explicit import list for definitions shared with Cx. Do not inherit the
   Cx `User-Data` definition (AVP 606); define the Sh `User-Data` (AVP 702)
   from TS 29.329. Keep MSISDN in the Sh definition because Cx does not
   define it. A compile/metadata
   assertion must fail if duplicate names or an incorrect code/vendor/type
   enter the generated Sh dictionary.
3. **Keep the Sh profile opaque to the node.** The node routes and validates
   protocol structure, but does not parse, persist, log, or emit User-Data.
   The separate privacy inventory assigns `subscriber_profile` sensitivity
   to User-Data and `subscriber_identifier` sensitivity to Public-Identity,
   MSISDN, and External-Identifier when present.
4. **Reuse F13 for local HSS behavior.** The local backend answers UDR, PUR,
   and SNR and originates PNR through the documented request API. It owns
   subscriber/subscription decisions. OTP `diameter` correlates the
   backend-originated PNA; OpenDSC keeps no Sh recipient/subscription state.
5. **Use the shared routing/security path.** Apply existing admission,
   authorization, screening, validation, and F6 routing before forwarding or
   local delivery. PNR retains its mandatory Destination-Host through any
   configured and authorized intermediate. No alternate application server
   is eligible.
6. **Keep observability unchanged in scope.** Reuse existing event/alarm
   contracts and F17 capture/trace infrastructure. Add the generic
   `subscriber_identifier` class to the existing sensitivity mapping if
   absent; do not add events or alarms. User-Data remains
   redacted even in audited identifier-unmasking captures; only
   subscriber identifiers may use the existing bounded exception.

## Phase 0: Research

See [research.md](./research.md). The selected standard editions, command
codes, OTP inheritance behavior, conflicting Cx/Sh `User-Data` definitions,
existing application-dictionary configuration, F13 API, and F17 privacy
boundary are recorded there. Remaining conformance work is an implementation
gate, not an unresolved product decision.

## Phase 1: Data Model and Contracts

- [data-model.md](./data-model.md) defines the four procedure pairs, HSS
  ownership, routing destination, backend-originated transaction, and AVP
  sensitivity classes.
- [contracts/sh-diameter.md](./contracts/sh-diameter.md) records the wire
  identifiers, directions, command codes, role behavior, routing/privacy
  boundaries, and conformance evidence required.
- [quickstart.md](./quickstart.md) defines the runnable synthetic-peer
  scenarios and focused/full validation commands.
- `tasks.md` is produced by `/speckit-tasks`; no implementation is included
  in this planning phase.

## Complexity Tracking

No constitution violations or exceptions are proposed.
