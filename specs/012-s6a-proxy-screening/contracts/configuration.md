# F12 Configuration and Runtime Contract

## Authority and migration

The existing local `opendsc_config` API remains the only configuration
authority. `apply(ExpectedVersion, Document)` replaces the whole operational
document and checks the active version; `rollback(ExpectedVersion, Version)`
revalidates and publishes old contents as a new version. Policy and role
edits are hot; peer changes retain F10's existing classification. Validation,
compilation and proof precede publication, and rejection leaves the prior
generation unchanged. No F12 CLI, REST endpoint or alternative writer exists.

Schema 3 adds `partners` and `roles` arrays. Versions 1 and 2 migrate to
empty arrays, so existing peers and routes remain present but all application
requests are denied until explicitly authorized. Storage, history, LKG,
backup/restore, canonical encoding, digests and recovery must all understand
the new version; older retained documents retain their original bytes/digests
and are upgraded only when read into a candidate. F10 startup and fatal
compensation semantics remain unchanged.

## Document shape

The following is illustrative rather than a deployable complete peers file;
all referenced peers must exist in the same valid document:

<!-- example: illustrative; reason: fragment omits the required peer and route definitions -->
```json
{
  "schema_version": 3,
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
independently required to match; absent or empty means deny. `on_reject` is
required for a configured policy and is either `discard` or `answer` with an
allowed error code. Missing usable policy yields 5003 if an answer can be
formed. Inbound policy checks Origin-Realm; outgoing candidate eligibility
checks the separate Destination-Realm list; both check application and
command. All checks use the request's captured generation.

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
