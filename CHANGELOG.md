# Changelog

All notable changes to OpenDSC will be documented here.

This project follows [Keep a Changelog] and [Semantic Versioning]. The first
planned release covering F1 and F2 is `v0.1.0`; it has not yet been published.
While the project remains in the 0.x series, each subsequent released
increment is planned to increase the minor version.

## [Unreleased]

### Added

- F8 SCTP transport (in progress): single-homed and multihomed associations through
  `diameter_sctp`, SCTP listeners, per-peer device/VRF binding, SCTP parameter
  sets, path-state polling with `sctp_path_down` and `sctp_parameters_inconsistent`
  alarms. **Breaking:** every peer must now define a local address (`local_address`
  or `local_addresses`) as well as its remote address.
- F1 peer connectivity implementation and its local validation evidence.
- F2 governance, inventory, audit, CI, and documentation work in progress.
- F3 realm-relay implementation locally accepted: startup-only single-peer
  realm routes, minimum relay-envelope validation and own/visited-loop exclusions.
  The approved public Diameter call adapter preserves opaque AVPs and ordered
  Proxy-Info while OTP owns encoding, transactions and the 5000ms answer timeout.
- Safe F3 routing/configuration events, SHA-256 Session-Id correlation and
  bounded telemetry 1.4.2 send-intent metadata; no exporter or packet capture.
- F4 structured logging locally accepted on Windows: full EUnit 124/124, CT
  120/120, and combined handwritten-core coverage 89.28% (1049/1175); Linux,
  hosted, main-integration and release acceptance remain separate.
- F5 alarm management implemented locally with bounded persistent history,
  filtered history queries, privacy-safe transition logging, Linux startup
  gating and explicit Windows disablement; persistent-service/reboot,
  slow-storage, full-suite and feature acceptance remain open.
- Test-only S6a/S6d ULR/AIR dictionary and routing verification fixtures.
  F3 local acceptance is verified; Windows evidence does not establish Linux
  runtime acceptance. F1 T051 has since passed local Linux validation; F2
  integration/release gates remain open.
- F6 runtime integration with focused OTP 29.1.2 tests: Destination-Host
  precedence, ordered dictionary-typed AVP rules for exact Application-Id
  routes, wildcard/default routing, priority/weighted pools and distinct-peer
  T-flag retries. Connection failure always permits retry; per-route timeout
  and E-bit/exact-base-Result-Code retries are opt-in. No production 3GPP
  dictionaries, new alarms, transaction store or runtime reload are added.
  Selection/failover events and diagnostics never include AVP values or
  predicate literals. Full feature and repository acceptance remain pending.

### Changed

- Deployment support and acceptance are Linux-only. Windows deployment,
  release assets and feature parity are no longer required; existing
  compatibility behavior and historical Windows validation are retained.
  Linux feature, service/reboot, interoperability and release gates remain open.
- F6 route timeouts default to 1000 ms per peer attempt (100..5000 ms),
  including legacy F3 single-peer routes, replacing their 5000 ms default.
  There is no separate total request deadline. Result-Code retry exhaustion
  preserves the first triggering error answer; initial connection/timeout
  exhaustion returns 3002.

### Planned

- First release `v0.1.0` after F1 and F2 acceptance; no release or tag is
  claimed here.

[Keep a Changelog]: https://keepachangelog.com/en/1.1.0/
[Semantic Versioning]: https://semver.org/spec/v2.0.0.html
