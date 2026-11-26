# F3 proposed operational-file contract

**Status:** For approval; no shipped configuration change in this draft.

## Shape and ownership

The existing bootstrap `diameter_file` continues to name one JSON file with
required `peers` array. The optional sibling `routes` array defaults to `[]`.
Existing root-extension behavior is preserved; do not introduce new
whole-root unknown-field rejection. Each route entry accepts exactly:

| Parameter | Type/default | Validation | Change | Reader/consumer |
| --- | --- | --- | --- | --- |
| routes | Array / `[]` | Non-array is whole-file `invalid_structure` | cold | `opendsc_config`; startup `opendsc_app` |
| routes[].realm | String / required | Same identity validator as peer realm; first valid canonical duplicate wins | cold | `opendsc_config`; `opendsc_service` callback state; routing helper |
| routes[].peer_id | String / required | Same peer-id validator; exact reference to a retained valid peer | cold | `opendsc_config`; service/routing and registry association boundary |

Invalid object type, missing/unknown fields, invalid identity/id, unknown
peer reference and duplicate canonical realm skip only that entry. Validate
all peers before routes, regardless of textual key order. A reference to a
skipped peer is invalid. No automatic route is inferred from peer realm.
An inbound or outbound peer may be a target. Multiple realms can reference
the same peer.

<!-- example: illustrative; reason: proposed operational shape, not shipped configuration -->
```json
{
  "schema_version": 6,
  "peers": [
    {
      "id": "test-hss",
      "diameter_host": "hss.example.net",
      "diameter_realm": "example.net",
      "direction": "outbound",
      "address": "127.0.0.1",
      "port": 13869
    }
  ],
  "roles": [],
  "partners": [],
  "backends": [],
  "routes": [
    {"realm": "home.example.net", "peer_id": "test-hss"}
  ]
}
```

The actual inbound-only `config/diameter.json` MUST NOT be replaced with this
example or edited by tests. Runtime and test configuration remain separate.

## File failure and diagnostic policy

Preserve F1: missing file warns and starts with no peers and no routes;
unreadable file, malformed JSON, missing/non-array peers or non-array routes
fails startup. A bad individual entry does not fail the whole file.
No routes are published before successful whole-file validation.

Extend `opendsc_config:schema/0` and exact module Configuration tables with
the three new entries and every actual reader. Introduce extended
decode/read entrypoints returning one operational object and diagnostics;
keep existing peer-only entrypoints/result shapes as wrappers. Tests must
prove consistent error policy between both entrypoints and startup.

| Event | Level / trigger | Specific fields |
| --- | --- | --- |
| config.route_invalid | warning / skipped route | path, one-based index, field, reason |
| config.routes_loaded | info / successful file processing | path, loaded, skipped |

Reasons are bounded categories: `invalid_entry`, `missing_field`,
`unknown_field`, `invalid_identity`, `invalid_peer_id`, `unknown_peer`,
`duplicate_realm`. The event contains no raw entry, unvalidated field name,
bad value or arbitrary exception term. Map unknown field names to a safe
category, not the attacker-controlled JSON key.
Re-use existing whole-file events rather than renaming their stable F1
names. A missing file emits its existing warning, not a fake successful
routes-loaded event. Loaded/skipped counts are route-entry counts, not
peer diagnostic counts.
