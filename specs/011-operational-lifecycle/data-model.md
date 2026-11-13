# F11 Data Model

F11 adds lifecycle state and backup/release artifacts around the existing OTP
application. It does not persist live Diameter sessions, peer connections,
transactions, request payloads, affinity, bindings, or duplicate state.

## Node lifecycle

| Field | Type | Constraints |
|---|---|---|
| `phase` | `starting \| ready \| stopping \| stopped` | Monotonic transition; readiness is false except in `ready` |
| `liveness` | `alive \| unavailable` | Reports whether the core lifecycle API can answer |
| `readiness_reasons` | bounded reason codes | Empty only when configuration is committed and required local services/listeners are operational |
| `started_at` | monotonic timestamp | Used only for in-process timing |
| `watchdog_state` | `disabled \| healthy \| unhealthy` | Heartbeat is conditional on core health and shutdown progress |

Remote peer connectivity is not part of readiness. Lifecycle state is
transient and is never included in a backup.

## Drain operation

| Field | Type | Constraints |
|---|---|---|
| `operation_id` | opaque reference | Unique for one stop attempt |
| `phase` | `quiescing \| draining \| failing_pending \| disconnecting \| complete \| failed` | Terminal phase is recorded before application teardown |
| `started_at` | monotonic timestamp | Set when managed shutdown begins |
| `deadline` | monotonic timestamp | `started_at + configured drain duration` |
| `in_flight` | request correlation set/count | Owned by the request lifecycle boundary; no payload or AVP values |
| `outcome` | `drained \| deadline_expired \| disconnect_failed \| teardown_failed` | Bounded value emitted in the drain event |
| `peer_disconnects` | per-peer terminal outcomes | Cause-2 DPR, DPA/timeout and terminal join status; full peer context follows the existing event contract |

New requests are denied once `quiescing` begins. The drain deadline is
independent of the bounded DPA and supervisor teardown budgets. Pending
requests receive 3002 before transport removal begins.

## Backup set

| Field | Type | Constraints |
|---|---|---|
| `format_version` | positive integer | Unsupported versions reject before restore |
| `backup_id` | opaque identifier | Unique per artifact |
| `created_at` | UTC timestamp | No secret or user-provided text |
| `release_version` | version string | Identifies the release that created the backup |
| `schema_version` | positive integer | Identifies the operational configuration schema |
| `config_generation` | positive F10 version | One durable generation and its required history/LKG |
| `files` | list of manifest entries | Only allowlisted bootstrap, operational, history, LKG, certificate and key files |
| `files[].relative_path` | normalized relative path | No absolute paths, traversal, links, or paths outside approved roots |
| `files[].mode` | POSIX permission bits | Preserve regular-file/directory modes; reject setuid/setgid |
| `files[].size` | nonnegative integer | Must match authenticated archive contents |
| `files[].sha256` | 32-byte digest | Detects manifest/content mismatch after decryption |
| `encryption` | algorithm/key-wrap/nonce metadata | Versioned AES-256-GCM; 32-byte random key-file credential and fresh per-archive data key; chunk nonces are unique; credential material is never serialized |
| `artifact_path` | absolute output path | Outside release/repository roots; parent is service-account-owned mode `0700`; published artifact mode `0600` |
| `max_source_bytes` | fixed source-class limits | Bootstrap 1 MiB; current operational and each retained version 4 MiB; last-known-good 4 MiB; each external certificate/key 1 MiB |
| `max_source_count` | fixed positive integer | At most 10 retained versions and 12 external certificate/key files; at most 25 source files |
| `max_members` | 32 | At most 25 source files, one manifest, and six directory entries |
| `max_archive_bytes` | 65 MiB encrypted artifact | Maximum 64 MiB plaintext USTAR/PAX archive plus bounded header, framing, and 64 GCM tags; exceeded backups fail without publication |
| `max_chunks` | 64 | 1 MiB plaintext chunks; maximum 64 MiB plaintext and 64 AES-GCM invocations per archive |

All entries belong to one encrypted artifact. Ownership is not restored from
the archive; the service account owns restored files. Where topology-hiding
key material is present in a later feature, it is included only through an
explicitly registered allowlisted path and schema contract.

## Restore transaction

| Field | Type | Constraints |
|---|---|---|
| `restore_id` | opaque identifier | Unique transaction identity |
| `source_backup_id` | backup identifier | References the validated manifest |
| `phase` | `validating \| staged \| publishing \| committed \| rolled_back \| recovery_required` | A phase transition is journaled before effects |
| `staging_root` | private directory | Same filesystem as each destination being published |
| `prior_files` | retained previous set | Needed to reverse partial publication |
| `journal` | versioned durable record | Startup fails closed while unresolved |
| `result` | bounded outcome | No success outcome until all required destinations are verified |

Restore runs while the node is stopped. It authenticates and validates the
entire archive before extraction, stages every file, verifies checksums and
modes, then publishes the set. Any failure rolls back the prior files; an
interrupted transaction keeps the node not-ready until explicit recovery.

## Release activation

| Field | Type | Constraints |
|---|---|---|
| `current_release` | release version/path | Stable active path points to one immutable version directory |
| `previous_release` | release version/path | Retained until upgrade acceptance completes |
| `pre_upgrade_backup` | backup identifier | Verified configuration/bootstrap/key set for rollback |
| `migration_result` | `not_started \| succeeded \| failed` | Configuration schema migration is explicit |
| `readiness_result` | `not_checked \| ready \| failed` | Upgrade succeeds only after readiness |
| `rollback_result` | `not_started \| succeeded \| failed` | Success requires exact pre-upgrade release and configuration comparison |

The activation procedure is operator-driven. OTP hot code upgrade is a stretch
goal and is not part of this model.
