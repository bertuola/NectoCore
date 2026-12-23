# Research: Alarm Project Roots

## Project marker

- **Decision**: Require a regular `rebar.config` and an `apps/core` directory.
- **Rationale**: These requested project-wide markers do not depend on the
  location of a particular network function.
- **Alternative**: Keep checking the DRA manifest; rejected because it
  couples core to a network-function layout.

## Unverified roots

- **Decision**: Retain the existing ancestor traversal and fail-closed error.
- **Rationale**: Preserves the existing safety boundary and nearest match.
- **Alternative**: Fall back to an arbitrary ancestor; rejected as unsafe.
