# ADR-0003: Diameter Vendor-Id

- Status: Accepted
- Date: 2026-11-02

## Context

Diameter capabilities exchange requires a Vendor-Id. OpenDSC implements the
GSMA Diameter application profile and must use the assigned organization
identifier consistently.

## Decision

Use Vendor-Id `10415` (3GPP) as the default OpenDSC Vendor-Id and include
`10415` in Supported-Vendor-Id. Do not invent a project-specific or
operator-specific vendor number.

## Consequences

CER/CEA capabilities remain interoperable with the 3GPP ecosystem. Any future
change requires an authoritative allocation and an explicit compatibility
review. See the [F1 increment requirements](https://github.com/bertuola/OpenDSC/blob/main/docs/increments/F1.md).
