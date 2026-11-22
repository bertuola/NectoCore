# Tasks: Management REST API Plain HTTP Default

**Input**: [spec.md](spec.md) (light lane)

- [X] T001 Add bootstrap, runtime-override, application, listener, router and CLI client tests for the `http` default and explicit `https` in `management/test/`.
- [X] T002 Add and validate `scheme` in `management/lib/opendsc_management/bootstrap.ex` and `management/config/runtime.exs` (`OPENDSC_MANAGEMENT_SCHEME`).
- [X] T003 Start a plain HTTP or TLS Bandit listener in `management/lib/opendsc_management/application.ex`, and pass `scheme` through `endpoint.ex` to the router scheme check.
- [X] T004 Support `http://` base URLs in `management/lib/opendsc_management/client.ex` and the CLI help.
- [X] T005 Amend the constitution (Principle XV, 6.0.0) and update `docs/configuration.md`, `docs/deployment.md`, `docs/getting-started.md`, `docs/security/threat-model.md` and CHANGELOG.
- [X] T006 Run management format, compile and the full test suite.
