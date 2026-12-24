# Feature Specification: Management REST API Plain HTTP Default

**Feature Branch**: `029-management-plain-http` (light lane)
**Status**: Implemented

## Summary

The management REST API listener (F15) uses plain HTTP by default. HTTPS
(TLS 1.3, certificate and key required) is selected with the `scheme` release
setting or `OPENDSC_MANAGEMENT_SCHEME=https`. The REST-backed CLI accepts both
`http://` and `https://` base URLs. Authentication, RBAC, audit and request
limits are unchanged. Constitution 6.0.0 (Principle XV) records the change.

## Requirements

- **FR-001**: `scheme` defaults to `"http"` and accepts only `"http"` or `"https"`.
- **FR-002**: With `"https"`, `certfile` and `keyfile` are required when enabled; with
  `"http"` they are rejected so TLS material is never silently ignored.
- **FR-003**: The router accepts only requests that match the configured listener scheme.
- **FR-004**: The CLI connects with plain TCP for `http://` and rejects `--ca-cert` with it;
  `https://` keeps certificate and hostname verification.
- **FR-005**: Documentation states that plain HTTP carries bearer tokens unencrypted and
  must stay on loopback or a protected network.

## Success Criteria

- Enabling management without TLS material starts a plain HTTP listener that answers
  `GET /v1/peers` (503 `audit_unavailable` when audit is unavailable).
- Existing HTTPS behaviour and tests pass with `scheme: "https"`.

## Upgrade class

Management restart (cold listener setting).
