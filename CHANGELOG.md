# Changelog

All notable changes to OpenDSC will be documented here.

This project follows [Keep a Changelog] and [Semantic Versioning]. The
requested `v1.0.0` parity baseline has not yet been published or tagged;
acceptance and the existing release gates remain open.

## [Unreleased]

### Added

- C1a application manifests and build validation: static provider, redundancy,
  observable-contract and store-ownership metadata for every application,
  manifest-based layer classification, and compatibility fallbacks for legacy
  application-environment provider keys.
- P2 extracts reusable `plat_log` mechanisms while preserving OpenDSC logging
  and privacy behavior; full acceptance remains open. Upgrade class: rolling restart.
- P1 splits event and alarm definitions between platform and Diameter providers,
  validates their registrations before readiness, and retains legacy catalogue
  views. Upgrade class: rolling restart; release validation remains open.
- Platform parity baseline tooling and ADR 0023 establish the revision-bound
  `v1.0.0` evidence format and the platform/Diameter dependency boundary.
  The local parity report does not establish release readiness.
- Application and relx release metadata aligned to `1.0.0` for the requested
  parity baseline; this does not establish release readiness. Upgrade class:
  rolling restart.
- F14 topology-hiding implementation in progress: partner-scoped
  HMAC-SHA-256 pseudonyms, durable mapping scaffolding, protected key-ring
  primitives, payload-safe events and resolution-failure alarm health.
  Focused EUnit/Common Test suites pass; callback and backup acceptance remain
  open.
- F22 SLh location-routing implementation in progress: reviewed RIR/RIA
  dictionary generation, relay/proxy and in-node HSS backend validation,
  MME-only serving-node enforcement, separate F21 follow-up routing, and
  subscriber/topology privacy redaction. Focused EUnit and Common Test suites
  pass; dependency and Linux/release acceptance gates remain open.
- F12 finite symmetric-topology screening defaults and explicit `enforce` /
  `allow_all` modes. Application IDs and command codes accept unsigned
  numbers, decimal strings and case-insensitive registered names; named
  commands remain application-scoped. Native exports and CLI/REST
  configuration reads present names while durable identities stay numeric.
  Every generation-bound attempt rechecks current ingress/egress policy.
  Per-peer S6a/S6d validation modes also default to `strict`; `non_strict`
  logs and permits only safely decoded application-validator findings from
  that peer, while preserving protocol and routing guards. Mode changes use
  warm peer revisions and existing apply/rollback. Upgrade class: rolling
  restart; broader F12 conditional audit and acceptance remain open.
- Optional management authentication (spec 030): new `auth` setting /
  `OPENDSC_MANAGEMENT_AUTH`, default `none`. Tokenless requests run viewer
  reads as an anonymous viewer without audit, and startup no longer requires
  provisioned users or the audit journal; privileged operations still require
  a token. `token` restores mandatory bearer authentication. The CLI sends no
  Authorization header when no token source is set. Upgrade class: management
  restart.
- Management REST API plain HTTP default (spec 029): the listener uses plain
  HTTP unless `scheme` / `OPENDSC_MANAGEMENT_SCHEME` is `https`, which keeps the
  TLS 1.3 certificate requirements. The CLI accepts `http://` base URLs.
  Upgrade class: management restart.
- Per-peer `advertised_applications` (spec 027): a peer can be served as a
  proxy for Cx, Sh, S6a/S6d and S13/S13'; its CER/CEA advertise exactly the
  listed Auth-Application-Ids instead of the Relay Application-Id. Unbound
  applications fail startup or the warm apply. Upgrade class: rolling restart.
- Negotiated Application-Ids in the peer view (spec 028): `opendsc:peers/0`,
  REST `GET /v1/peers` and CLI `peers list` report `negotiated_applications`
  (`local`, `remote`, `common`) for connected peers. Upgrade class: rolling
  restart (core callback metadata and management projection).
- F20 Sh application-server interface work in progress: generated Sh
  dictionary and validation dispatch, Sh proxy role and application binding,
  named-destination PNR filtering, the generic `transit_agent` designation,
  and synthetic Sh peer/backend fixtures. Focused relay/proxy/middleware and
  persisted-capture checks pass; ordered and independent prerequisite
  acceptance remain open. F20 is not accepted or deployable.
- F21 SLg location-services implementation in progress: reviewed Release 19
  dictionary, PLR/PLA and LRR/LRA relay/proxy and middleware paths, direct
  named-destination enforcement, and location/subscriber privacy redaction.
  Focused synthetic peer, backend, and persisted-capture checks pass;
  prerequisite and supported-Linux acceptance gates remain open. F21 is not
  accepted or deployable.
- F18 S13/S13' equipment-check work in progress: separate S13 dictionary,
  relay/proxy paths, synthetic in-node EIR backend and mandatory ECR capture
  redaction in masked and generally-unmasked modes. Focused synthetic privacy
  checks pass; F10/F12/F13/F17 readiness, configuration scenarios and ordered
  acceptance remain open. F18 is not accepted or deployable.
- F17 observability foundations: bounded Prometheus metrics on the authenticated
  management listener, protected time-limited capture lifecycle and provider-
  backed management operations, plus OpenTelemetry span/context propagation
  work. Native TCP/SCTP decoding and full F17 acceptance remain open.
- F13 in-node backend implementation in progress: schema-4 backend bindings,
  hosted identity services, monitored callback dispatch, bounded volatile
  middleware duplicate handling, and synchronous `opendsc:request/5`. Focused
  backend tests pass; backend health/events, remaining duplicate and hosted
  service coverage, and ordered local acceptance remain open. Optional
  independent-stack interoperability was not run and does not gate F13.
  F13 is not accepted.
- F12 screening and role-selection work in progress: schema-3 partner policies,
  callback screening, independent realm/Application-Id role selection and
  peer-scoped strict/non-strict S6a/S6d validation disposition are implemented
  locally. The production S6a/S6d dictionary remains unregistered pending
  decode and standards-value gates; broader proxy validation and acceptance
  are incomplete.
- F11 operational lifecycle implementation in progress: local liveness and
  readiness API, `Type=notify` systemd unit, bounded request draining,
  protected backup/restore CLI, and operator-driven release upgrade/rollback.
  Real systemd-host, independent F7 interoperability, F10 snapshot, and final
  acceptance gates remain open. See the
  [lifecycle guide](docs/operations/lifecycle.md); F11 acceptance is not claimed.
- F10 runtime configuration work in progress: a serialized, version-checked
  local Erlang API, immutable request snapshots, schema-1 peer-local endpoints,
  protected history and startup recovery. Authenticated audited apply/update/
  rollback commands, warm reconciliation, persistence retry and management
  peer-local projections have focused passing regressions. Optional named
  Diameter timer profiles and per-peer assignments are implemented in schema 1;
  omitted values inherit authoritative `global` timers in `config/diameter.json`,
  selected by `diameter_file`, not `sys.config`. Global identity/listener/vendor/
  timer changes require disabled peers and verified quiescence, recreate services
  transactionally and update independent fatal-stop budgets. Configuration events
  retain trusted local identities; retries pin routes/generations while current
  authorization can only deny. Named Application-Ids and application-scoped,
  case-insensitive command names remain supported.
  Constitution 8.0.0 permits explicit offline preparation of verified schema-1
  state missing globals: existing administrator authentication, native audit
  admission under maintenance `opendsc.service`, exact source/history/LKG-byte
  preservation and a new private version/tree, without activation or administrator
  provisioning. Only existing audit state advances; uncertain outcomes require
  reconciliation, not automatic replay. Full Build-tier acceptance is recorded
  separately; no timer-profile N/N-1 or downgrade compatibility is claimed.
  Future releases must test compatibility against the preserved
  baseline. The intended release artifact and pending identifier are recorded
  in the F10 validation guide. Upgrade class: rolling restart.
- F7 placeholder-only canonical report, reusable report template, fail-closed
  evidence foundations, local lifecycle, and six mandatory subset scenario
  paths. Synthetic checks are not independent acceptance. The full scenario
  matrix, trusted rootless CI, commercial MME/HSS pass, and sign-off remain
  pending; single-homed SCTP verification awaits F8 validation.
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
  dictionaries, new alarms, transaction store or runtime reload were added
  by F6; the later F10 runtime API remains in progress.
  Selection/failover events and diagnostics never include AVP values or
  predicate literals. Full feature and repository acceptance remain pending.

### Changed

- The primary identity now advertises only Relay Auth-Application-Id
  4294967295 in CER/CEA (RFC 6733 section 2.4, F1 FR-6) instead of also
  listing the installed S6a, Sh and S13 applications.
- Governance: constitution 4.0.0 (2026-11-20). Quality gates are scoped to an explicit
  project phase (Build); CI runs as a fast blocking tier, a nightly report-only tier and
  a release tier; the Spec Kit `phase-build` preset adds the phase gate check to plans
  and task lists. Adds upgrade classes with N/N-1 compatibility and upgrade-safe coding
  rules (ADR 0018, ADR 0019), an audit principle covering every interface, and the
  platform and operations roadmap track, including networking management.
- Deployment support and acceptance are Linux-only. Windows deployment,
  release assets and feature parity are no longer required; existing
  compatibility behavior and historical Windows validation are retained.
  Linux feature, service/reboot, interoperability and release gates remain open.
- F10 uses dedicated inbound listener endpoints and whole-document validation.
  Old development configurations are unsupported and are not migrated;
  invalid entries are not silently dropped.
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
