# ADR 0025: Reusable platform logging

Status: Accepted

Date: 2026-12-13

## Context

[ADR 0024](0024-catalogue-registration.md) coordinates application-owned
event and alarm registration. Reusable logging must not depend on OpenDSC,
Diameter or the alarm implementation, and extraction must preserve existing
logging and privacy behavior.

## Decision

The `plat_log` OTP application provides owner-neutral catalogue compilation,
allowlisting, masking and JSON mechanics. Trusted application composition
selects policy code; event input cannot choose callbacks. OpenDSC retains
identity, trace context, validation and sensitivity policy, normalization
trust, the safety filter and runtime-report handling. Existing `opendsc_log`
and `opendsc_json_formatter` interfaces remain compatibility facades.

OpenDSC composition owns event/alarm coordination. Startup and replacement
build both tables from the same sealed handoff and publish one atomic
snapshot; failed replacement retains the previous snapshot. The legacy
`publish_table/2` path preserves its supplied sealed event table unchanged
and derives alarms from staging, even if the two inputs differ.
`plat_log` does not publish or depend on the combined alarm snapshot.

## Consequences

Existing event formats and privacy rules remain unchanged. Other owners may
supply their own definitions and trusted policy without loading OpenDSC or
Diameter. No operator setting, protocol behavior or durable format is added.
The application packaging change requires a **rolling restart**.
