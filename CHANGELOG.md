# Changelog

All notable changes to OpenDSC will be documented here.

This project follows [Keep a Changelog] and [Semantic Versioning]. The first
planned release covering F1 and F2 is `v0.1.0`; it has not yet been published.
While the project remains in the 0.x series, each subsequent released
increment is planned to increase the minor version.

## [Unreleased]

### Added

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
  runtime acceptance. F1 T051 remains waived, and F2 integration/release gates remain open.

### Planned

- First release `v0.1.0` after F1 and F2 acceptance; no release or tag is
  claimed here.

[Keep a Changelog]: https://keepachangelog.com/en/1.1.0/
[Semantic Versioning]: https://semver.org/spec/v2.0.0.html
