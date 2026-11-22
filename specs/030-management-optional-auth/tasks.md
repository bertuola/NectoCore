# Tasks: Optional Management Authentication

**Input**: [spec.md](spec.md) (light lane)

- [X] T001 Add bootstrap, runtime-override, operations, application and CLI client tests for the `none` default and explicit `token` in `management/test/`.
- [X] T002 Add and validate `auth` in `management/lib/opendsc_management/bootstrap.ex` and `management/config/runtime.exs` (`OPENDSC_MANAGEMENT_AUTH`); pass it through `endpoint.ex`.
- [X] T003 Run tokenless viewer operations as the anonymous viewer in `operations.ex`, enabled from `router.ex` when `auth` is `"none"`.
- [X] T004 Tolerate missing provisioning and audit at startup and readiness in `runtime.ex` when `auth` is `"none"`.
- [X] T005 Send no Authorization header without a token source in `client.ex`.
- [X] T006 Amend the constitution (Principles XV and XXI, 7.0.0) and update `docs/configuration.md`, `docs/deployment.md`, `docs/getting-started.md`, `docs/security/threat-model.md`, the OpenAPI `BearerToken` description and CHANGELOG.
- [X] T007 Run management format, compile and the full test suite, and the documentation suite.
