# M1: removing platform-to-Diameter calls — proposal

Status: proposal for review (the M1 gate). Baseline: OpenDSC `19c65ec`, as
imported into NectoCore by M0. No code has changed yet.

## Summary

The five static calls listed in the start plan exist, but they are symptoms.
The configuration subsystem as a whole is shaped around Diameter: its
operational document has peers and routes as fixed top-level keys, its schema
validates Diameter roles, partners and SCTP parameter sets, and its store
persists the DOIC sequence ledger. Separating platform configuration from
Diameter configuration cannot be done without changing behaviour; it is
exactly what C2 (one deployment document with schemas contributed through
manifests) does.

Proposal: keep M1 a pure move by doing only what a registration can do
without changing results, and record the configuration coupling as named,
temporary exceptions that C2 removes.

1. **Backup to pseudonyms:** replaced by a backup-item registration (done in M1).
2. **Configuration to roles, SCTP parameters and the DOIC ledger:** recorded as
   three named exceptions in the layer check, removed by C2.
3. **The configuration subsystem moves as one unit** to `apps/core/necto_core`
   in M2, as "legacy configuration", until C2 replaces it.
4. **The supervision tree stays as it is** until C1.

## Findings

### The five calls

| Caller | Callee | What the call does |
| --- | --- | --- |
| `opendsc_config_schema` | `opendsc_roles` | `compile/1` validates the configured Diameter roles; `proxy_applications/0` checks advertised Application-Ids (RFC 6733 section 2.4) |
| `opendsc_config_schema` | `opendsc_sctp_params` | `default/0`, `validate/1` and the `params()` type for SCTP parameter sets on peers |
| `opendsc_config_store` | `opendsc_doic_sequence_store` | Encode, decode, reserve and recover the DOIC sequence ledger kept beside the configuration (about 370 lines of `*_doic_*` functions in the store) |
| `opendsc_backup` | `opendsc_pseudonym_keys` | `validate_key/2` on each configured pseudonym key file when collecting backup sources |
| `opendsc_backup` | `opendsc_pseudonym` | `valid_identity/1` when validating restored pseudonym mappings |

### The wider coupling

- `opendsc_config` (the configuration manager, at the source root, so the
  folder-based count missed it) calls `opendsc_config_schema` 49 times and
  `opendsc_config_store` 44 times.
- `opendsc_config_store:document/2` requires `peers` and `routes` as
  top-level keys of the operational document.
- Platform modules that depend on the schema or the store:
  `opendsc_config_migration` (schema 7, store 13), `opendsc_lifecycle`
  (schema 2), `opendsc_log_policy` (schema 1), `opendsc_audit` (store 2),
  `opendsc_backup` (store 9), `opendsc_app` (both).
- Diameter modules that depend on them (the allowed direction):
  `opendsc_doic`, `opendsc_doic_evidence`, `opendsc_doic_sequence_store`,
  `opendsc_doic_tls`, `opendsc_doic_reservation`, `opendsc_doic_startup`,
  `opendsc_service`, `opendsc_registry`.

### Startup order

One `rest_for_one` supervisor, `opendsc_sup`, starts platform and Diameter
children interleaved: `lifecycle`, `config_guard`, `config`, `state_store`,
`pseudonym_keys`, `backend_store`, `registry`, `service`, then `alarm`,
`backend_health`, `runtime` (audit and service) and `capture`.
`opendsc_app:start/2` commits the boot configuration after the supervisor
starts (`opendsc_config:commit_boot/0`).

Because the tree is `rest_for_one`, a crash of `config` restarts everything
after it, Diameter children included. Splitting the tree changes that failure
propagation, which an operator can observe; it is not a move.

## Options considered

| Option | What it does | Why not, or why |
| --- | --- | --- |
| A. Reduced M1, named exceptions (proposed) | Fix backup with a registration; record three configuration exceptions; move configuration to Core as a unit in M2 | Stays a pure move; the exceptions are visible, few and tied to C2 |
| B. Move configuration to the DRA | Put the whole configuration subsystem in `apps/nf/necto_dra` | Lifecycle, logging, audit, backup and migration would then call the DRA from Core: more exceptions, not fewer |
| C. Do C2 first | Build the deployment document and schema contributions before M2 | A behaviour change that delays every move; C2 is easier once the code sits in its final layout |
| D. Schema-contribution registration in M1 | Diameter registers schema sections into the existing schema | The schema's validation order, error fields and rejection codes are interleaved with Diameter rules; splitting them risks changing error results, which operators see |

## Proposal in detail

### 1. Backup items (implemented in M1)

A behaviour owned by the platform side, `opendsc_backup_item`:

```erlang
-callback item() -> atom().
%% Files this item contributes to a backup, from the backup settings.
-callback sources(Settings :: map()) ->
    {ok, [#{path := file:filename_all(), relative_path := binary()}]} | {error, term()}.
%% Validation of a restored record that belongs to this item.
-callback validate_restored(Record :: map()) -> ok | {error, term()}.
```

- The pseudonym-specific code in `opendsc_backup` (key-file sources,
  including the legacy `external/f14-pseudonym-key.bin` name, and
  `validate_pseudonym_mapping/3`) moves unchanged into a new module
  `opendsc_pseudonym_backup` under `apps/opendsc/src/diameter/`, which
  implements the behaviour.
- **Registration is static, not at runtime:** `opendsc_backup` reads the list
  of item modules from its own application environment, key `backup_items`,
  default `[opendsc_pseudonym_backup]`, set in `opendsc.app.src`. It is not an
  operator setting and does not appear in `sys.config`.
- **Why results stay identical:** the same functions run on the same inputs in
  the same order; only the module that holds them changes. The error terms
  stay exactly as they are (`invalid_pseudonym_key_settings`,
  `{pseudonym_key_unavailable, Reason}`, `invalid_pseudonym_mapping_backup`),
  so logs, audit outcomes and REST errors do not change.
- **Why startup order does not matter:** the list is read when a backup or
  restore runs, from the application environment, which is loaded before any
  process starts. No process has to register first. `validate_key/2` reads the
  key file directly and does not depend on the `pseudonym_keys` process.
- **Check before implementing:** if any backup test calls the pseudonym
  functions inside `opendsc_backup` directly (not through its public API), the
  move would need a test change. In that case, stop and report: that test
  then belongs to the DRA side and moves with it in M2.

### 2. Named exceptions in the layer check (implemented in M1)

`scripts/check_layers.escript` gets a short allow-list of module-level edges
that cross the layer rule on purpose, each with the increment that removes it:

| From | To | Removed by |
| --- | --- | --- |
| `opendsc_config_schema` | `opendsc_roles` | C2 |
| `opendsc_config_schema` | `opendsc_sctp_params` | C2 |
| `opendsc_config_store` | `opendsc_doic_sequence_store` | C2 |

Rules: no other exception is added without a ledger line and an entry here;
C2's spec must list these three as edges to remove; the check prints the
exceptions it allowed on every run, so they stay visible. Module names follow
the M2 renames through `docs/rename-map.tsv`.

Until M2 creates the `apps/{core,stacks,nf}` layout, the layer check has
nothing to enforce; the exception list is added now so M2 can rely on it.

### 3. M2 adjustment

In M2, the configuration subsystem (`opendsc_config`, `opendsc_config_schema`,
`opendsc_config_migration`, `opendsc_config_store`, `opendsc_config_guard`,
`opendsc_config_credentials` and the rest of `config/`) moves to
`apps/core/necto_core` as one step, documented as legacy configuration.
`opendsc_roles`, `opendsc_sctp_params` and `opendsc_doic_sequence_store` go
with the Diameter stack or the DRA, as the M2 inventory decides; the three
exceptions cover the calls back.

### 4. Supervision (no change)

The single `rest_for_one` tree stays until C1, which introduces the
application runtime and per-application supervisors as a behaviour change with
its own spec.

## Done when

- `opendsc_backup` calls no `opendsc_pseudonym*` module:

  ```sh
  grep -n -E "opendsc_pseudonym(_keys)?:" apps/opendsc/src/lifecycle/opendsc_backup.erl
  ```

  prints nothing.
- `git diff main --stat -- test/` prints nothing.
- `scripts/check.sh` passes, and CI is green.
- The three configuration exceptions are in `scripts/check_layers.escript` and
  in the ledger, each marked "removed by C2".

## Decision requested

Approve option A: a reduced M1 (backup-item registration plus three named
exceptions), configuration moved to Core as a unit in M2, and the separation
of platform and Diameter configuration left to C2.
