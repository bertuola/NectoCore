# Feature Specification: Optional Management Authentication

**Feature Branch**: `030-management-optional-auth` (light lane)
**Status**: Implemented

## Summary

Token authentication of the management REST API (F15) is optional and off by
default. The new `auth` release setting (`OPENDSC_MANAGEMENT_AUTH`) is `"none"`
by default or `"token"`. With `"none"`, a request without an `Authorization`
header runs viewer operations as a fixed anonymous viewer, and startup does not
require provisioned management users or the audit journal. Privileged
operations keep authentication, RBAC and audit. Constitution 7.0.0
(Principles XV and XXI) records the change.

## Requirements

- **FR-001**: `auth` defaults to `"none"` and accepts only `"none"` or `"token"`.
- **FR-002**: With `"none"` and no `Authorization` header, viewer operations run as
  `%{user_id: "anonymous", token_id: "anonymous", role: :viewer}` without audit.
- **FR-003**: With `"none"`, tokenless privileged (operator/administrator) and unknown
  operations take the existing authentication-failure path (audited `unauthenticated`).
- **FR-004**: A presented token is always verified; an invalid token is rejected even
  with `"none"`.
- **FR-005**: With `"none"`, `management_not_provisioned` and
  `management_audit_unavailable` do not block startup or readiness; other prerequisite
  failures still do. With `"token"`, startup and readiness are unchanged.
- **FR-006**: The CLI sends no `Authorization` header when no token source is set and
  still rejects conflicting or invalid sources.
- **FR-007**: Documentation states that `"none"` exposes viewer resources to any client
  that reaches the listener.

## Success Criteria

- Enabling management with defaults and no provisioned users starts the listener, and
  `GET /v1/peers` without a token reaches the core instead of returning 401/audit errors.
- Existing token-mode behaviour and tests pass with `auth: "token"`.

## Upgrade class

Management restart (cold listener setting; `Runtime` state gains `auth` and reads
earlier state shapes as `"token"`).
