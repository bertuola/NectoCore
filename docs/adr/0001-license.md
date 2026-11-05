# ADR-0001: Project license

- Status: Accepted
- Date: 2026-11-02

## Context

OpenDSC needs a clear license for its source, documentation, and distributions.
The project is an open-source learning project and does not require per-file
license headers.

## Decision

Adopt Apache License 2.0 for the project. Keep the complete license text in the
repository-root `LICENSE` file, identify `Apache-2.0` in the README and Erlang
application metadata, and do not require per-file SPDX headers.

## Consequences

Contributors and users have one project-wide license reference. Redistribution
must preserve the license and applicable notices; the patent provisions and
conditions of Apache-2.0 apply. See [LICENSE](../../LICENSE).

## References

- [F2 specification, FR-001](https://github.com/bertuola/OpenDSC/blob/main/specs/002-governance-ci/spec.md#functional-requirements)
