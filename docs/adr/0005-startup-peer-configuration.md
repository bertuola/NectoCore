# ADR-0005: Startup-only peer configuration

- Status: Accepted
- Date: 2026-11-02

## Context

F1 needs a small operator-controlled peer list without introducing a runtime
management API or configuration-reload subsystem. Future changes to routing
and configuration are separate increments.

## Decision

Read peers from an unversioned JSON file at application startup only. Do not
add a schema-version field or runtime reload. Invalid individual entries are
skipped and logged under the F1 policy; a missing file starts with no peers and
a warning. Malformed whole-file JSON/structure and other read failures fail
startup.

F10 owns the decision on any schema migration and runtime configuration
management. Until then, changes require an application restart.

## Consequences

F1 has a narrow configuration surface and deterministic startup behavior.
Operators must restart after editing peers. Any F10 schema conversion must
preserve the documented F1 inputs and decide explicitly how to handle
skip-and-log behavior. See the [configuration reference](../installation.md#configuration-reference)
and [F1 increment](https://github.com/bertuola/OpenDSC/blob/main/docs/increments/F1.md).
