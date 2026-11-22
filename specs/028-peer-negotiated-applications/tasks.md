# Tasks: Negotiated Application-Ids in the Peer View

**Input**: [spec.md](spec.md) (light lane)

- [X] T001 Assert `negotiated_applications` for outbound (`proxy_capabilities`), inbound (`inbound_proxy_capabilities`) and inbound Relay (`management_peer_views`) peers, and assert it is absent when disconnected, in `test/peer/opendsc_peer_SUITE.erl`.
- [X] T002 Add a REST projection test (valid lists projected; disconnected, extra key, out-of-range, non-list or missing key rejected) in `management/test/configuration_resources_test.exs`.
- [X] T003 Record the local Application-Ids next to the remote ones in the `peer_up` connection metadata in `src/diameter/opendsc_diameter_cb.erl`.
- [X] T004 Build `negotiated_applications` for connected views that have capability metadata in `src/peer/opendsc_registry.erl`, and update the doc/spec of `peer_snapshot` and `opendsc:peers/0`.
- [X] T005 Validate and project the field in `management/lib/opendsc_management/resources/peers.ex`.
- [X] T006 Add `PeerView.negotiated_applications` to `docs/api/management.openapi.json`, and keep `management/openapi.json` and the spec-015 contract byte-identical with it.
- [X] T007 Update `docs/configuration.md` and add a CHANGELOG entry.
- [X] T008 Run fmt, compile, xref, the affected EUnit/CT suites, and the management format/compile/test.
