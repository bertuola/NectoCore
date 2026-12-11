# OpenDSC Constitution

## Purpose and Roles

OpenDSC (Open Diameter Signaling Controller) is an open-source learning project: a Diameter
node built on the BEAM, following IETF RFC 6733 and GSMA IR.88.

The node operates in three roles, selectable per Diameter application and realm: relay agent,
proxy agent (DRA/DEA), and edge middleware that terminates Diameter on behalf of backend
applications (for example HSS, PCRF or OCS logic). The redirect agent role, including the
redirect DRA of 3GPP TS 29.213, is out of scope.

## Part A — Invariant Principles

Part A applies in every phase. How much evidence a feature needs before it is done, and
which checks block a merge, come from Part B for the active phase.

Principles apply from F1 unless they name the feature from which they take effect; features
before that point are back-filled or re-verified as the principle states. F1 follows its
increment specification (docs/increments/F1.md), which is consistent with these principles.

### I. Correctness and Standards Traceability First

Every protocol behaviour references the defining clause of RFC 6733, the relevant 3GPP
technical specification (Release 19, or the latest earlier release for a specification that
has no Release 19 version), GSMA IR.88 or GSMA FS.19. Behaviour that is not yet understood
from the specifications is recorded as an open question in the plan, never assumed.
Performance is not a goal.

### II. Reuse Erlang/OTP's diameter Application

Erlang/OTP's diameter application is reused for the base protocol (peer state machine,
CER/DWR/DPR, codec, transport, failover retransmission). It is never reimplemented.
Generated dictionaries are verified line by line against the defining specification
(AVP codes, flags and any applicable Vendor-Id). Use Vendor-Id 10415 where the defining
specification assigns it; do not encode a Vendor-Id where the specification requires the
V flag to be unset.

### III. Hybrid Architecture

The protocol core is an Erlang OTP application built with rebar3 and exposes a documented
Erlang API. The management API, CLI, REST adapter and observability glue are written in
Elixir. The core never depends on the Elixir layer.

### IV. One Edge Layer and an Explicit Protocol Model

Peer and transport management, admission, screening, topology hiding, validation, overload
control, structured logging and alarms apply to every request, each from the feature that
introduces it: peer management, admission and lifecycle logging in F1, alarms in F5,
screening and validation in F12, topology hiding in F14, overload control in F26. F1
forwards nothing and answers every application request with DIAMETER_UNABLE_TO_DELIVER
(3002); routing starts in F3. Request routing follows RFC 6733 section 6.1 with a documented
precedence (local identity, Destination-Host of a connected peer, realm and Application-Id
routing table, default route), peer eligibility, peer selection and failover. Relay, proxy
and middleware behaviour, including exactly which identifiers and AVPs each role may add,
change or remove, follow RFC 6733 and are documented in one table. Local delivery to a
backend is a routing outcome alongside relay and proxy, never a path that bypasses the edge
layer.

### V. Backend Integration

Backends integrate in-node, by implementing the opendsc_backend behaviour and calling the
core's public request API, or externally over REST, through a REST adapter that itself
implements opendsc_backend. Both support answering and originating requests. The core never
depends on backend modules or on the REST adapter at compile time. The middleware, not the
backend, enforces answer deadlines, construction of error answers, and duplicate handling as
defined in the design reference (correlation by Origin-Host and End-to-End Identifier,
concurrent duplicates, bounded duplicate window, per-application semantics). In relay and
proxy roles the node does not eliminate duplicates; it forwards them and preserves the T
flag. The JSON representation of Diameter messages used by the REST interface is a versioned
public contract described by an OpenAPI document.

### VI. OTP Design Principles and Explicit State

Supervision trees and let-it-crash. Transaction state, application session state, routing
affinity, bindings and duplicate caches are distinct concepts with separate owners and
lifetimes, documented in one state model. No session state inside per-peer or per-request
processes. All session, affinity, binding and mapping state lives behind a single storage
behaviour (ETS first, replaceable later for high availability).

### VII. Configuration

Node bootstrap settings live in the release configuration. Operational data (peers, routes,
policies, backends) is JSON with a schema version, validated against one schema, owned by a
single config manager and published to the request path as one immutable persistent_term
snapshot. Network-driven state lives in ETS, never in persistent_term. Changes are
classified hot (snapshot swap), warm (transport add/remove) or cold (restart required).
Applying a change is all-or-nothing: if any step fails, completed steps are compensated and
the node returns to the previous configuration. The node keeps the last N versions and a
last-known-good copy for start-up recovery, and supports explicit rollback. The
configuration manager, the persistent_term snapshot, change classes, all-or-nothing
application, version history, last-known-good recovery and the schema version apply from
F10. Until then (F1 to F9), operational data is read once at start-up from the JSON file:
invalid entries are skipped and logged, a missing file starts the node with no peers and a
warning, and the file carries no schema version. The first supported F10 release starts
from a freshly provisioned, explicitly versioned schema 1; it rejects unversioned inputs
and does not migrate pre-release configurations except for the narrowly scoped offline
Diameter-global preparation below. No YAML.

An operator MAY explicitly prepare a migration of verified schema-1 configuration that
lacks the F10 Diameter `global` object, solely to add operator-supplied JSON globals and
update the associated bootstrap references in a new private configuration tree. The
source node MUST be stopped. The command MUST reject unversioned or unsupported schemas,
MUST NOT infer globals from legacy bootstrap values, and MUST leave the source
configuration, retained versions and last-known-good files byte-for-byte unchanged.
It MUST preserve existing version/digest identities and audit sequence continuity, assign
a new verified configuration version, and MUST NOT activate the prepared tree.
Authentication and durable audit admission through the single management command path
MUST precede output-tree writes, as required by Principles XV and XXI; unavailable audit
MUST prevent preparation. This exception MUST NOT provision administrators or enable
automatic or general-purpose legacy migration. Outside this exception, the fresh schema-1
baseline and rejection of pre-release migration remain unchanged.

### VIII. Structured Logging

Every log entry is one JSON object with a stable event name and a defined field set;
free-text messages alone are not allowed. Every event concerning a Diameter peer carries the
full peer context: local identity, peer Origin-Host and Origin-Realm with their source
(CER/CEA or configuration), configured peer id, transport, local and remote addresses and
ports, and connection role. Both languages log through OTP logger handlers with one shared
JSON formatter configuration; Elixir Logger backends (deprecated since Elixir 1.20) are not
used. Sensitive data is handled as Principle XVI requires.

### IX. Alarm Management

The release includes SASL and os_mon. All alarms flow through SASL's alarm_handler into a
supervised alarm manager using an ITU-T X.733 / 3GPP TS 32.111 model: alarm type plus
managed object as identity, perceived severity, event type, probable cause, specific
problem, timestamps and acknowledgement. Alarms represent conditions, logs represent events;
every alarm transition is also logged. Alarm management applies from F5. Until then,
conditions that will become alarms (for example a rejected duplicate connection in F1) are
logged as events only, and F5 adds the corresponding alarms.

### X. Feature Specification Content

Every feature specification lists the log events, alarms (raise condition, clear condition,
severity), configuration items and security and privacy considerations it introduces, and
their acceptance tests.

### XI. Test-First

EUnit for units, Common Test for integration with real Diameter peers over loopback, PropEr
for routing, screening and validation properties, and generated malformed input (fuzzing)
for every decoding and validation path. Error answers, timeouts and failure paths are
covered by explicit tests, and tests assert log events and alarms. Coverage of the Erlang
core is collected with rebar3 cover across both EUnit and Common Test runs, and of the
Elixir layer with mix test --cover; generated dictionary modules are excluded with
cover_excl_mods, and every exclusion is justified by a comment in rebar.config. Coverage
thresholds, and whether Dialyzer, fuzzing and coverage block a merge, come from Part B for
the active phase. A feature is done when the gates marked blocking for the active phase
pass.

### XII. Documentation with the Code

In every phase each feature delivers, alongside its code: module and function
documentation for every public module (Erlang -moduledoc and -doc attributes, Elixir
@moduledoc and @doc), where every module that reads configuration has a Configuration
section; updates to the configuration reference for every new bootstrap or operational
setting; the OpenAPI document for any REST change; an architecture decision record for
every new architectural element; an update of the README feature status; and a CHANGELOG
entry. The log event and alarm catalogues are generated from the definitions in code and
never edited by hand. Warning-fatal ExDoc and mix docs builds, executed documentation
examples, catalogue staleness checks, OpenAPI validation and threat-model updates follow
Part B.

### XIII. Small Increments, Refined Before They Are Built

Every feature is first refined into an increment specification (docs/increments/Fn.md) that
meets the definition of ready in the project plan; only then does it normally go to
/speckit-specify. If this ordering was missed, before planning or implementation proceeds:

1. Record the missed ordering and the affected artifacts in the increment specification.
2. Refine the increment specification to meet the definition of ready, reconcile the
   feature specification with it, and record unresolved items and corrective changes.
3. Record an explicit project maintainer acceptance of the remediation in the increment
   specification. The acceptance must identify the reviewer and the reviewed artifacts.

The record must not describe the original ordering as compliant. This recovery applies
only to the ordering of refinement and specification; it does not waive the definition
of ready, other principles, or phase gates.

A feature too large to refine in one session is split, and the roadmap is updated in the
same change. Every feature leaves the system buildable and runnable, and is tagged when
merged.

Two lanes apply. The Light lane is for a feature that follows an established pattern and
adds no new state owner, supervision child, external contract or trust boundary: it needs
only a one-page spec.md and tasks.md, without research, data-model, contracts or
quickstart artifacts. Every other feature takes the Full lane. The plan states the lane
and why.

### XIV. Runtime

The system is delivered as OTP releases run under systemd on bare metal or virtual machines;
systemd integration applies from F11, and earlier features run with rebar3 shell or as a
plain rebar3 release. The platform baseline is Erlang/OTP 29, pinned to an exact patch
release in CI and in releases; new OTP patch releases are tracked and adopted promptly,
because they carry security fixes for diameter, SCTP and TLS. The Elixir layer uses Elixir
1.20.x, also pinned to an exact patch release. Experimental language features (such as
native records in OTP 29) are not used.

Only the pinned runtime counts as required evidence; the run on the latest OTP 29 patch
release is report-only until the Operate phase. Production runs on virtual machines or
bare metal under systemd; container images serve the lab and packaging, because hot code
upgrades (Principle XVIII) need a mutable release.

### XV. Security by Default

Each peer is configured with exactly one connection direction. An inbound connection is
admitted only if the Origin-Host, Origin-Realm and source IP address in its CER all match
one configured inbound peer; otherwise the CER is answered with DIAMETER_UNKNOWN_PEER and
the connection closed, including when the source address matches no peer or matches a peer
configured as outbound. A second connection from an already-connected inbound peer is
rejected and the existing one kept. For outbound peers, the Origin-Host and Origin-Realm in
the CEA must match the configuration. With TLS, the peer certificate identity must match the
peer's Diameter identity. From F12, each peer is authorized for specific realms,
applications and commands, and everything else is denied; before that, F1 answers every
application request with an error and F3 and F6 relay only along configured routes.
Management changes and privileged reads require authentication and role-based
authorization, and every change is recorded in the audit trail defined by Principle XXI.
Authentication of viewer reads is optional and off by default: when the management `auth`
setting is `none`, a request without credentials runs only viewer operations as a fixed
anonymous viewer; setting `auth` to `token` requires a bearer token for every request. The management REST
API and its REST-backed CLI use plain HTTP by default and HTTPS (TLS 1.3) when configured;
plain HTTP carries bearer tokens unencrypted and MUST stay on loopback or a protected
network. Secrets
(private keys, pseudonym keys, tokens) never appear in
logs, configuration exports, captures or the repository. A threat model covering GSMA FS.19
interconnect threats and the node's own attack surface is maintained in the documentation
from F2, which back-fills it for F1.

### XVI. Privacy

Subscriber and security-sensitive data is classified: authentication material
(authentication vectors and keys) is never logged, traced, exported or captured in clear;
subscriber identifiers (IMSI, MSISDN, IMEI and IMEISV), UE IP addresses and location
information are masked by default in logs, traces and packet captures, and unmasked capture
requires an explicit, time-limited and audited administrator action. Metric labels use only
bounded value sets taken from configuration (peer id, application, command, result-code
class), never values received from the network. Logs and captures have a defined retention.
Journald is the sole log destination. F4 documents the applicable host-managed journald
retention policy and MUST NOT add an application-managed rotating-file sink. Host-managed
retention keeps log storage policy consistent with the deployment environment. Capture
retention is defined in F17. F1 decodes no application messages, so its logs cannot contain
subscriber data.

### XVII. Synthetic Protocol Verification

Every feature that adds or changes Diameter application, transport or routing behaviour is
verified with local synthetic or loopback Diameter peers and focused regression tests; these
tests are the required acceptance basis. Independently implemented Diameter stacks are
optional interoperability evidence only. Their absence does not block feature acceptance,
and results from project-owned synthetic peers MUST NOT be described as proof of independent
interoperability. F7 provides local synthetic test coverage and may retain external results
as optional or historical evidence.

### XVIII. Operational Lifecycle

On stop, the node sends DPR with Disconnect-Cause DO_NOT_WANT_TO_TALK_TO_YOU to every
connected peer and waits a bounded time for each DPA (from F1). From F11 it also reports
readiness to systemd only when configuration and services are up, drains in-flight requests
within a bound before disconnecting, has documented and tested backup and restore of
configuration and keys, and supports upgrades with a tested rollback path, including
configuration schema migration.

Every release states its upgrade class:

- Hot patch: code-only changes in the Erlang core and platform applications, applied with
  release_handler (relup) while connections and in-flight transactions are kept; state is
  converted by code_change.
- Management restart: changes confined to the Elixir management and web applications,
  applied by restarting only those applications; Diameter service is not affected.
- Rolling restart: a new OTP, ERTS or Elixir version, a dependency change, or an
  incompatible state, storage or schema change. Each node of a pair is drained, sends DPR
  and is restarted in turn.

The nodes of a pair run versions N and N-1 side by side during an upgrade: replication
messages, persisted formats and configuration schemas are versioned so that both
directions work, and downgrade is tested like upgrade. Code stays upgrade-safe from the
Build phase: process state and records stored in ETS carry a version; every change to
their shape comes with its code_change/3 conversion; functions are never stored in ETS,
persistent_term or a replicated store, and callbacks are referenced as {Module, Function,
Args}. Hot upgrades are verified by an upgrade and downgrade test under synthetic traffic,
whose gate comes from Part B.

### XIX. Governance

The project has an OSI-approved license, contribution guidelines, a code of conduct and a
security policy with private vulnerability reporting. Dependencies are pinned with lock
files and monitored for vulnerabilities. CI runs in three tiers: a fast tier on every push
and pull request that blocks merging and stays under about ten minutes; a nightly tier
that runs the full pipeline and reports; and a release tier on tags. Which check runs in
which tier, and whether pull requests and a protected main branch are required, come from
Part B for the active phase.

### XX. Phase Discipline

The project is always in exactly one phase, Build, Harden or Operate, named in Part B.
Gates only tighten when moving forward; loosening a gate requires an amendment that states
the rationale. Changing the active phase is an amendment that states which entry criteria
are met. Harden entry: an MVP scope frozen, a first external user or deployment target
identified, and the threat model reviewed. Operate entry: a production deployment planned,
upgrade and rollback tested, and an owner for operations and runbooks. No enforcement
ahead of phase: scripts, CI jobs and tests that enforce gates of a later phase are not
added, and no test has as its subject the content of CI workflow files, tool pins or
documentation line numbers.

### XXI. Audit

Every security-relevant action is recorded in an audit trail kept apart from operational
logs: authentication success and failure, authorization denials, configuration changes
(draft, commit, confirmed-commit expiry and rollback), alarm acknowledgement and clearing,
unmasking of subscriber data and capture or trace activation, upgrades and downgrades,
backup and restore, key and certificate changes, user and role changes, and interactive
access to the running node. This applies to every interface, REST, CLI, the web UI and any
northbound interface, which share one management command path. Each record carries the
authenticated actor and role used; authentication failures without an established identity
use an explicit unknown actor and no authenticated role, never a claimed identity. Each
record also carries the action, target object, outcome, observed source address (or an
explicit local-origin marker when no network address exists) and a timestamp from a
synchronized clock. A source address is not proof of a user's identity. Unauthenticated
viewer reads permitted by Principle XV's optional authentication are not security-relevant
actions and are not audited. Records never
contain secrets or unmasked subscriber data. Records go to the dedicated opendsc-audit
journald namespace with its own
retention, are sequence-numbered so that gaps are detectable, and can be exported to an
external collector. An action whose audit record cannot be written is refused.

## Part B — Phase-Scoped Quality Gates

Active phase: Build

Blocking: fails the fast tier and prevents merging. Nightly report: runs in the nightly
tier; failures are reviewed but do not block. At release tag: runs in the release tier and
blocks the tag.

At release publication (Build only): a tag may be created and pushed to initiate release
verification, but the tag is an unverified candidate, not an accepted release. The existing
release workflow's verification job and the required dependency inventories and CycloneDX
SBOM must succeed for the exact tag and commit before the workflow's publication job
creates a release draft or publishes artifacts. The publication job's own verification
checks also apply. A failed, incomplete or unavailable check blocks publication.
Tags must not be moved or overwritten; a correction uses a new revision and appropriate
new tag. This Build-only rule does not relax gates marked at release tag in later phases.

| Gate | Build | Harden | Operate |
|---|---|---|---|
| fmt, compile with warnings as errors, xref | blocking | blocking | blocking |
| EUnit and Common Test with synthetic peers, failure paths | blocking | blocking | blocking |
| Management: format, compile, mix test | blocking | blocking | blocking |
| Dialyzer (Erlang and Elixir) | nightly report | blocking | blocking |
| Fuzz and PropEr suites | nightly report | blocking | blocking |
| Coverage (rebar3 cover, mix test --cover) | nightly report | blocking, at least 70% | blocking, at least 80% |
| ExDoc and mix docs with warnings fatal; doctests | nightly report | blocking | blocking |
| Log-event and alarm catalogue staleness | nightly report | blocking | blocking |
| README and roadmap consistency check | nightly report | nightly report | blocking |
| Dependency audits (OSV, Hex) | nightly report | blocking | blocking |
| Dependency inventories and CycloneDX SBOM | at release publication | at release tag | blocking |
| Release verification workflow | at release publication | at release tag | at release tag |
| Hot-upgrade test, N to N+1 and back under synthetic traffic | not required | at release tag | blocking |
| Pull requests and protected main | optional | required | required, with review |
| Threat-model update when the attack surface changes | at phase exit | per feature | per feature |

## Governance

This constitution supersedes all other project practices. Where a feature specification,
plan, task list or implementation conflicts with a principle, the principle wins, and the
conflicting artifact is corrected before the feature is considered done.

Amendments are made by pull request that modifies this document, states the rationale, and
updates the version line according to semantic versioning: MAJOR for backward-incompatible
removals or redefinitions of principles, MINOR for new principles or materially expanded
guidance, PATCH for clarifications and wording fixes that do not change meaning. Every
amendment updates the Last Amended date and reviews dependent artifacts (increment
specifications, templates, plans) for consistency in the same change.

Compliance is reviewed at every gate: each increment specification (Principle XIII) and each
/speckit-plan constitution check verifies the feature against these principles before
implementation starts, and every pull request review verifies that the change respects them.
Deviations are not merged; if a principle proves wrong or impractical, it is amended first.

Compliance is checked against Part A and against the gates of the active phase in Part B
only.

Amendment rationale (2026-11-16): replace mandatory independent-stack
verification with reproducible local synthetic-peer testing as the required
acceptance basis; retain external interoperability only as optional evidence.

Amendment rationale (2026-11-20): scope quality gates to an explicit project phase (Part B,
active phase Build) so that production-grade evidence no longer blocks early development;
add the Light lane, the upgrade classes with N/N-1 compatibility and upgrade-safe code
rules, and an audit principle covering every interface.

Amendment rationale (2026-11-21): provide a transparent, reviewed recovery when
pre-specification refinement ordering was missed, without claiming that the original
sequence was compliant or waiving substantive readiness and phase gates.

Amendment rationale (2026-11-22): clarify that generated dictionary Vendor-Ids follow the
defining specification, including IETF AVPs for which the V flag must be unset.

Amendment rationale (2026-11-22): define F10's fresh schema baseline without migration,
require TLS-only management transport, and strengthen the authenticated audit boundary.

Amendment rationale (2026-11-22): make plain HTTP the default management transport with
HTTPS optional (spec 029), superseding the TLS-only requirement; authentication, RBAC and
audit are unchanged.

Amendment rationale (2026-11-22): make management authentication optional with no token
by default (spec 030); tokenless requests are limited to unaudited viewer reads, and
privileged operations keep authentication, RBAC and audit.

Amendment rationale (2026-11-25), approved by Stefano Bertuola: permit only explicit offline
preparation of verified schema-1 configuration to add operator-supplied Diameter globals.
The exception preserves source configuration/history/recovery bytes, version identities
and audit sequence continuity, requires authentication and audit before output writes,
and does not activate output, infer legacy values or provision administrators. This
changes the prior migration prohibition without loosening the Build-phase gates.

Amendment rationale (2026-12-11): in Build, the release workflow requires an existing
remote tag to verify the exact revision, so making that workflow block tag creation is
circular. Move the Build-phase tag-creation gate to release publication while keeping
verification, inventory and SBOM failures blocking publication; a tag alone is not
release acceptance. Harden and Operate gate timing is unchanged.

**Version**: 9.0.0 | **Ratified**: 2026-11-01 | **Last Amended**: 2026-12-11
