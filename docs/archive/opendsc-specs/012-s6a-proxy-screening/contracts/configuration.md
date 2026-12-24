# F12 Configuration and Runtime Contract

## Authority and supported formats

The existing local `opendsc_config` API remains the only configuration
authority. `apply(ExpectedVersion, Document)` replaces the whole operational
document and checks the active version; `rollback(ExpectedVersion, Version)`
revalidates and publishes old contents as a new version. Policy and role
edits are hot; peer changes retain F10's existing classification, including
the warm classification of `validation_mode` changes. Validation,
compilation and proof precede publication, and rejection leaves the prior
generation unchanged. No F12 CLI, REST endpoint or alternative writer exists.
FR-013 does define input normalization and presentation in native exports;
the existing F15 configuration-version REST/CLI reads consume that
representation without adding an endpoint or writer. F15 retains ownership
of those interfaces and their access-control and audit behavior.

F12 adds `partners` and `roles` arrays to the initial supported schema 1 for
fresh provisioning, as required by Constitution VII. Unsupported pre-release
documents are rejected unchanged rather than migrated. Within schema 1, absent
role and partner policies follow FR-012's
finite symmetric-topology default; this does not imply authorization for
unsupported documents. Storage, history, LKG, backup/restore, canonical
encoding, digests and recovery follow F10's existing rules for supported
documents. F10 startup and fatal-compensation semantics remain unchanged.

## Document shape

The following is illustrative rather than a deployable complete peers file;
all referenced peers must exist in the same valid document:

<!-- example: illustrative; reason: fragment omits the required peer and route definitions -->
```json
{
  "schema_version": 1,
  "roles": [
    {"realm": "visited.example", "application_id": 16777251, "role": "proxy"}
  ],
  "partners": [
    {
      "id": "partner-a",
      "peer_ids": ["peer-a"],
      "inbound_origin_realms": ["partner.example"],
      "outbound_destination_realms": ["visited.example"],
      "applications": [16777251],
      "commands": [316],
      "on_reject": {"action": "answer", "result_code": 5003},
      "remove_avps": []
    }
  ]
}
```

`roles` and `partners` default to empty. Partner association is unique per
peer. Realm sets and role keys use exact case-insensitive Diameter identity
comparison. Duplicate normalized keys, references to absent peers, unsupported
proxy applications, invalid error actions, unsigned-width violations and
unprovable removal rules reject the full document. Each allowlist is
required to match when enforcement applies; absent or empty then means deny.
`on_reject` is
required for a configured policy and is either `discard` or `answer` with an
allowed error code. Missing authorization yields 5003 if an answer can be
formed. Inbound policy checks Origin-Realm; outgoing candidate eligibility
checks the separate Destination-Realm list; both check application and
command unless a scoped allow-all mode applies. All checks use the request's
captured generation and the existing current-authority/revision guards.

Each peer may set `validation_mode` to `strict` or `non_strict`; omission
means `strict` in a supported document.
The field is scoped to S6a/S6d messages received from that peer and is compiled
into the same F10 snapshot as the peer and partner policy. `strict` rejects
application-validator failures. `non_strict` still runs validation, but logs
and permits safely decoded S6a/S6d requests and correlated answers to continue
despite those findings. It does not relax Diameter decoding, transaction
correlation, peer admission, partner screening, route eligibility or loop
protection; it does not affect other applications or local backend delivery.
The setting is a deliberate interoperability exception, not evidence that the
forwarded message is standards-compliant. Invalid values reject the complete
configuration candidate. Updates and rollback use F10's existing atomic
publication and captured-generation rules.

An operator selects the exception only on peers that require it:

<!-- example: illustrative; reason: fragment shows the peer-level validation mode -->
```json
{
  "id": "mme",
  "direction": "inbound",
  "validation_mode": "non_strict"
}
```

This is a peer fragment, not a complete deployable configuration. Omitting
`validation_mode` is equivalent to `"strict"`.

### Screening defaults

An optional partner `screening_mode` accepts exactly `enforce` or `allow_all`.
Omission infers allow-all only when that partner's nonempty normalized origin
and destination realm sets are equal; otherwise it enforces the lists.
Explicit `enforce` retains restrictions even on a symmetric partner.
Explicit `allow_all` requires nonempty realm scopes and bypasses only the
application/command lists, never realm matching or association. Invalid modes
and empty scopes for explicit allow-all reject the candidate. No partner's
default grants access to another partner or an unassociated peer.

If `partners` is empty, compare enabled configured inbound peer realms with
explicit route realms containing at least one referenced enabled peer.
Both sets must be nonempty and equal under exact case-insensitive matching;
any configured default route disables this inference. Route targets qualify
regardless of `direction`: inbound/outbound describe who opens the connection,
not who can send requests on it. Disabled/missing/unreferenced targets do not
establish destination scope. Only requests within both inferred realm scopes
can pass; live peer/capability/loop checks still apply. No live connection
state is stored in the immutable topology default.

T084-T086 implement these bounded defaults; their focused evidence does not
close the remaining conditional audit or full acceptance.

### Application and command names

Application-Id fields, including routes/roles/removal rules and application
lists, accept unsigned numbers, decimal strings or case-insensitive registered
aliases. Command codes accept unsigned numbers, decimal strings or
case-insensitive dictionary request/answer names; `ULR` and `ulr` both resolve
to 316. Inputs are bounded to 1024 bytes. Unknown and ambiguous names reject.
An unqualified command name resolves uniquely in the partner's application
list and becomes an application-scoped permission. An explicit scope uses
`{"application_id":"s6a","command_code":"ULR"}` inside `commands`.
Removal rules resolve their command in their explicit application context.

CLI/REST reads and native exports present unambiguous registered aliases and canonical
request names, including scoped objects. Internal snapshots, signed history
and backups retain numeric identities; publication metadata/digests are not
changed for presentation. Legacy unscoped numeric commands stay numeric,
preserving their code-only meaning. Unknown numeric IDs/codes stay numeric.
Case-insensitively colliding aliases are presented numerically so the
export remains importable; ambiguous name input is rejected.
This is a rolling-restart upgrade: older cores reject scoped command objects.

An optional partner `origin_node_types` array maps exact Origin-Host values
to `mme`, `sgsn`, or `combined` node types for node-specific validation.
Duplicate case-insensitive hosts and conflicts with a directly connected
peer's configured `s6a_node_type` are rejected. This mapping is scoped to the
admitted peer's partner, does not authenticate Origin-Host, and does not
authorize traffic. Unmapped origins retain unknown node type.

An optional AVP removal names an exact S6a/S6d command and an ordered
vendor-ID/code path to the target, with an explicit bounded maximum depth.
It removes all occurrences of the target at that path, only on proxied
requests for the associated partner. Compilation rejects unknown paths,
protected protocol fields, required occurrences and rules or rule
combinations not proven safe across every supported conditional context in
scope. Unsupported proof cases reject rather than silently skipping the rule.
Revalidate after removal; an invalid result is never forwarded or retried.

The current proof profile intentionally supports only the root `DRMP` AVP:

<!-- example: illustrative; reason: fragment is a removal rule for one partner -->
```json
{
  "application_id": 16777251,
  "command_code": 316,
  "path": [{"vendor_id": 0, "code": 301}],
  "max_depth": 1
}
```

`application_id` and `command_code` must also appear in the partner's
allowlists. TS 29.272 Release 19 command definitions (§§7.2.3-7.2.18) place
DRMP in an optional root position for each supported S6a/S6d request, and the
production dictionary confirms its optional cardinality. The profile rejects
every other AVP and every nested path rather than treating dictionary
optionality as a general semantic proof. Repeated application/command/path
scopes are rejected even when their `max_depth` values differ.

An exact realm/Application-Id role mapping is looked up independently from
direct-host, route-pool or default-route selection. No matching mapping means
relay, not bypass of screening. Incoming peer identity is matched to the
admitted, revision-bound connection; candidate peer authorization is evaluated
before every attempt and failover. Conflicting role mappings and duplicate
peer associations reject before publication.

`incoming_maxlen` is a cold bootstrap integer measured in complete Diameter
message bytes. The proposed default is 4194304 (4 MiB), with a valid range
20..16777215; startup rejects out-of-range values. This default is an
operator-adjustable planning assumption, not a standard limit. `string_decode`
is a service integration setting, not partner policy. Placement and transport
behavior must follow the compatibility gate in `research.md`. Oversized input
must not reach routing or a peer.
