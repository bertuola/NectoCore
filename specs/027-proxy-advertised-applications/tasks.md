# Tasks: Proxy Advertised Applications

**Input**: [spec.md](spec.md) (light lane)

- [X] T001 Add peer-file validation tests for `advertised_applications` (absent, valid, empty, duplicate, non-integer, non-proxy) in `test/config/opendsc_config_schema_tests.erl`.
- [X] T002 Update CER capability assertions to Relay-only and add a proxy peer case asserting the configured set in `test/peer/opendsc_peer_SUITE.erl`; update the primary spec expectation in `test/diameter/opendsc_backend_tests.erl`.
- [X] T003 Expose the proxy-capable application set from `src/routing/opendsc_roles.erl` and reuse it for role compilation.
- [X] T004 Validate and normalize `peers[].advertised_applications` in `src/config/opendsc_config_schema.erl` (field allowlist, type, schema row, safe field).
- [X] T005 In `src/diameter/opendsc_service.erl`, advertise only Relay for the primary identity, reject unbound advertised IDs in the transport plan, and pass a per-transport `capabilities` override for peers with a list.
- [X] T006 Report the field in the registry peer view in `src/peer/opendsc_registry.erl`.
- [X] T007 Update configuration tables and prose in `docs/configuration.md`, module docs, and the documentation schema expectation in `test/governance/opendsc_docs_SUITE.erl`; add a CHANGELOG entry.
- [X] T008 Run fmt, compile, xref and the affected EUnit/CT suites.
