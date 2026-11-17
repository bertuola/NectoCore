# F13 Backend Configuration Contract

## Schema and migration

F13 owns operational schema version 4. `backends` is a strict array. Schemas
1-3 migrate to schema 4 with `backends: []`; unsupported schema versions,
unknown fields, duplicate identity/application ownership and unresolved
backend modules reject the whole candidate. All imports, rollback and
last-known-good recovery use the same validator.

Illustrative shape (field names are contract names to be confirmed in
implementation; no secrets or payloads are accepted here):

```json
{
  "schema_version": 4,
  "backends": [
    {
      "id": "test-hss",
      "module": "opendsc_test_hss",
      "local_identity": "hss.example.net",
      "applications": [16777251],
      "answer_timeout_ms": 1000,
      "duplicate_handling": true,
      "duplicate_window_ms": 240000,
      "application_duplicate_detection": false,
      "alarm_raise_count": 5,
      "alarm_clear_count": 2,
      "alarm_window_ms": 60000
    }
  ]
}
```

## Validation and change class

The cold bootstrap setting `application_modules` maps each Application-Id to
its OTP application alias and dictionary module. S6a defaults to
`#{16777251 => #{alias => s6a, dictionary => opendsc_s6a_r19}}`. Additional
applications require an explicit map entry whose dictionary module is already
available in the release and exports `msg_header/1` and `msg_name/2`. Aliases
are unique; a backend binding cannot name an unmapped Application-Id.

| Setting | Default and valid values | Change class |
|---|---|---|
| Backend ID | Unique nonempty configured identifier, max 128 bytes | Cold |
| Module | Module in a separate OTP application included in the release; existing atom and implements `opendsc_backend`; never atomized from JSON | Cold |
| Local identity | Valid Diameter identity, unique service identity | Cold |
| Applications | Nonempty unique unsigned 32-bit Application-Ids; no conflicting backend owner for an identity/application pair | Cold |
| Peer local identity | Existing primary or hosted identity; old schemas default to primary identity | Adding/removing a peer on an existing identity is warm; changing an existing peer's identity is cold |
| Answer deadline | Default 1000 ms, 100..5000 ms | Hot |
| Duplicate handling | Default true; boolean | Hot |
| Duplicate window | Default 240000 ms, 1..240000 ms | Hot |
| Application duplicate detection | Default false; boolean | Hot |
| Duplicate-store capacity | Default/maximum 10000 global records; integer 1..10000, counting in-flight and completed | Hot |
| Alarm raise/clear | `alarm_raise_count` default 5; `alarm_clear_count` default 2; `alarm_window_ms` default 60000; positive counts, clear below raise | Hot |

Hosted identity, module, application and service changes require a restart.
Hot setting updates publish as one F10 snapshot. Runtime edits that would
require service reconfiguration are rejected with `restart_required`; no
partial service start/stop is allowed.

At startup, each configured module is resolved without creating atoms and
checked for the required behavior callback. Failure prevents the associated
hosted service from starting; it is not silently skipped.
