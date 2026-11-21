# Implementation Plan: EPS AAA Interfaces

**Branch**: `024-eps-aaa-interfaces` | **Date**: 2026-11-22
**Spec**: [spec.md](./spec.md)

**Status**: Phase 0 research and Phase 1 design may proceed. Implementation
remains blocked until the standards and dependency gates in this plan pass.

## Summary

Add TS 29.273 SWx MAR/MAA, S6b PMIPv6/GTPv2 AAR/AAA and SWm DER/DEA support
in relay, proxy and middleware roles. Add SWd-specific border behavior between
a 3GPP AAA proxy and AAA server. Reuse OTP `diameter` dictionaries and existing
routing, backend, screening, topology-hiding and privacy ownership.

## Technical Context

**Language/Version**: Erlang/OTP 29.1.2 and rebar3 3.28.0.

**Primary Dependencies**: TS 29.273 V19.2.0; RFC 6733, RFC 4072,
RFC 7155, RFC 5779 and RFC 5778; OTP `diameter`; existing F6 routing,
F10 configuration, F12 screening, F13 middleware, F14 topology hiding and
F17 captures.

**Storage**: SWm redirect routes use bounded, versioned per-node ETS state
with live-entry and reservation accounting. No application payload or
authentication material is stored outside request-local state.

**Testing**: EUnit and Common Test with synthetic HSS, 3GPP AAA server,
existing 3GPP AAA proxy, PGW, ePDG and middleware backend peers.

**Target Platform**: Linux; pinned Erlang/OTP 29.1.2.

**Project Type**: Erlang/OTP application plus existing Elixir management
bindings.

**Performance Goals**: No throughput target; redirect-cache capacity is
bounded from 1 through 1000000 entries plus reservations.

**Constraints**: OTP owns peer FSM, codec and transaction state. No general
EAP server affinity is introduced. Protected SWd routes fail closed and do
not bypass role/AVP rules. Authentication material is always redacted.

**Scale/Scope**: Three selected applications, two S6b mobility modes, one
multi-round EAP profile, protected SWd border policies and middleware originations.

## Constitution Check

**PASS for planning**: The feature reuses OTP `diameter`, the existing edge
and backend ownership boundaries, and the privacy and audit principles.

Implementation gates:

| Principle | Gate |
|---|---|
| I-II | Dictionary and role behavior traceable to pinned standards |
| IV-VII | No state owner or role bypass outside the documented plan |
| XII | Public modules, configuration, catalogue and documentation updates |
| XIII | Reconciliation and maintainer acceptance recorded |
| XV-XVI | Authorization, masking and authentication-material redaction |
| XVIII-XXI | State versioning, upgrade class and audited management actions |

## Dictionary Design

Generate separate reviewed dictionaries for:

| Profile | Application-Id | Commands | Shared inputs |
|---|---:|---|---|
| SWx | `16777265` | MAR/MAA `303` | 3GPP vendor AVPs plus reviewed shared AVPs |
| SWm | `16777264` | DER/DEA `268` | RFC 4072 EAP and RFC 4005 NAS inputs |
| S6b | `16777272` | AAR/AAA `265` | Reviewed RFC 7155/NAS and TS 29.273 AVPs |

Inheritance shall be explicit and allowlisted. The repository's
`rfc4072_eap.dia` already inherits `diameter_gen_base_rfc6733` and
`rfc4005_nas`; F24 shall verify it against TS 29.273 SWm grammar rather than
assuming the RFC profile is complete. RFC 7155 shared definitions shall be
checked against the pinned OTP dictionary inventory. RFC 5779 and RFC 5778
shall contribute only selected shared AVPs or profile rules, with no separate
application or command code.

Authentication-material sensitivity SHALL cover
`EAP-Payload`, `EAP-Reissued-Payload`, `EAP-Master-Session-Key`,
`EAP-Key-Name`, SWx vector/authentication-data AVPs and nested occurrences.
Unknown grouped content shall fail closed for capture.

## SWd Border Design

SWd has no separate application ID; its SWm and S6b traffic uses the
underlying procedure. The synthetic topology is HSS ↔ 3GPP AAA server ↔
OpenDSC ↔ 3GPP AAA proxy, with ePDG or PGW peers as applicable.

Protected paths shall be unavailable unless role-compatible screening and
hiding evidence exists before traffic. In relay mode, preserve
`Origin-Host` and avoid AVP-M-bit-only rejections. In proxy mode, enumerate
only standards-permitted proxy transformations. Middleware delivery shall
preserve common edge authorization and fail closed on incompatible border
policy. Rejection covers unsafe or uncheckable `Session-Id`, unsafe newly
appended `Route-Record` identity and recognized infrastructure addresses.

## Project Structure

```text
specs/024-eps-aaa-interfaces/
├── spec.md
├── plan.md
├── research.md
├── data-model.md
├── contracts/
├── quickstart.md
└── tasks.md

src/
├── diameter/
├── routing/
├── capture/
└── peer/

test/
├── diameter/
├── routing/
└── observability/

dia/
├── ts29273_swx_r19.dia
├── ts29273_swm_r19.dia
└── ts29273_s6b_r19.dia
```
