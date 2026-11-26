# F10 durable publication and recovery contract

**Normative contract; feature acceptance remains pending.** Persistence
follows successful warm actions under the
[dedicated-endpoint contract](peer-transitions.md#dedicated-listener-endpoints);
the topology spike is not production acceptance.

**Initial deployment:** The first supported F10 release uses explicitly
versioned schema 1. Unversioned documents, unsupported schema numbers and
obsolete development-only fields are not imported or converted. Reject an
invalid source explicitly without overwriting, deleting or partially
accepting it. Provision a fresh supported seed and private state directory;
do not silently initialize over existing data.

Constitution 8.0.0 VII narrowly permits explicit offline preparation of verified
schema-1 state lacking Diameter globals. It adds operator-supplied globals as a
new version in a new private tree; it does not convert other schemas or alter
source configuration/history/LKG bytes. Existing native audit records and the
sequence counter advance through the authenticated command boundary before
publication. The prepared counter includes the terminal reservation. Preserve
verified retained/orphan/LKG bytes exactly, even when valid JSON is not
canonical; only the new version is newly encoded. No automatic activation,
administrator provisioning or inferred legacy values are permitted.

## Release baseline and future compatibility

The initial release has no earlier supported release and therefore no
pre-release downgrade target or N/N-1 test result. The earlier schema-6
development implementation is not evidence of a supported deployment.
Retain the released artifact and test fixtures as the N-1 baseline
for the next release. For every subsequent release, design, implement and
test compatible reads and writes in both directions, mixed-version operation,
interrupted recovery, upgrade and downgrade against the actual preceding
supported release. Never silently lose endpoint intent or persisted history.
Any future incompatible schema change needs its own explicit compatibility
and migration design before that release; it cannot assume this initial-release
decision waives constitution XVIII.

## Layout and ownership

`diameter_file` remains the cold reference to the current operational JSON.
`config_state_dir` is the protected absolute mutable-state directory outside
release artifacts. Proposed members: `versions/<V>.json` and
`last-known-good.json`. Do not rename the bootstrap setting or auto-watch it.

Primary and state parents are trusted/private; files mode 0600, managed
directories 0700, no symlink/hardlink/path-escape aliases. Reuse existing
Linux path/mount checks and error vocabulary where applicable, without
coupling configuration to alarm-history binary framing. Detect target
replacement and ownership/inode changes rather than following an unexpected
path. Primary/state may have distinct parents; every rename's temporary
file must be in its destination directory/filesystem.

Named version files hold canonical schema/version/operational contents.
The primary also contains the managed history manifest described in the
[model](../data-model.md). LKG is standalone and omits that manifest.
Only the configuration authority authorizes/writes these artifacts. No shell
commands, extra native helper or private OTP filesystem calls are required.

## Publication order

After runtime commit, with mutation/retry publication serialized:

1. Determine the latest active version and newest N applied history entries.
   Validate existing numbered files against their expected version/digest;
   never silently overwrite conflicting immutable content.
2. Write each missing numbered document through an exclusive same-directory
   temporary, restrict permissions before contents, write canonical JSON,
   check `file:sync/1` and close, rename and sync its parent directory.
3. Build primary with its active contents and exact retained manifest.
   Write an exclusive sibling temporary; sync/close; rename over primary;
   sync the primary directory. Check every return and identity boundary.
4. Only after durable primary publication, prune obsolete unreferenced files,
   respecting standalone recovery obligations; sync cleanup directory changes.
5. Acknowledge complete persistence for that version and emit `config.persisted`
   only when all required publication/retention obligations succeeded.

Do not delete the old primary's required history before a new manifest is
durable. Numbered files staged before primary rename are not permission to
activate the numerically highest version. Files awaiting post-commit cleanup
are not additional API-retained versions.

A cleanup failure is explicit pending storage work. Do not lose knowledge
that primary may already contain the new version, and do not claim a rollback
or clear the persistence condition prematurely.

## Failure, uncertainty and retry

Before rename: old primary remains complete. After rename but failed directory
sync: durability is **unknown**, not known failure-to-apply and not acknowledged
success. In either case keep the runtime version active and return applied/
not-persisted. After restart it may be old or new; unacknowledged does not mean
guaranteed absent.

Raise `configuration_persistence_failed` for failed required primary/history/
recovery/cleanup obligations and emit bounded `config.persistence_failed`.
Retry one at a time after `config_persist_retry_ms`; permit later serialized
apply/rollback. A retry is resolved against latest manager state when executed,
not the old payload captured by its timer.

If active changed A -> B, no A retry may replace B's primary or clear B's
pending state. Required startup-LKG promotion for A is a distinct typed target:
it can persist the proven-startup A copy without replacing B's primary.
Only completed current obligations clear the condition. No repeated snapshot
put, new applied version or new apply event on retry.

## Startup and promotion

1. Validate primary JSON/schema, all managed metadata and referenced history,
   then prepare resources/compile without partial use.
2. If unusable, validate and prepare standalone LKG. Preserve primary
   bytes/nonexistence, expose recovery source/version, raise its major alarm.
   Do not schedule primary repair merely because fallback succeeded.
3. If both unusable, fail startup. Never substitute empty peers.
4. Commit only after startup resources succeed. Confirm application startup
   through the public application lifecycle before LKG promotion.
5. Promote a standalone copy atomically with the same file/directory-sync
   discipline. A failed promotion retains the prior valid LKG, raises the
   persistence condition and retries only that recovery obligation.

Recovered immutable history may be validated/indexed, but orphan files are
never selected as active automatically. IDs found valid are considered for
version high-water, not authority. A source aliasing a known version to
different contents is invalid. A valid seed without an applied version is
assigned one by the manager; invalid or unsupported source documents are
rejected whole. A seed still requires a supported `schema_version`.

Explicit applied/persisted runtime update/rollback repairs primary and can
clear the recovery alarm. Manual repair alone is not observed until a valid
primary startup. Successful runtime persistence does **not** promote LKG.

## Fault/crash matrix

Author assertions before the corresponding implementation:

| Fault point | Required result |
| --- | --- |
| Temp open/write/sync/close failure | Runtime stays new; old complete primary remains; pending status/alarm |
| Version-file directory sync failure | No primary commit referencing unacknowledged history |
| Primary rename failure | Old primary/history still usable |
| Primary directory sync failure | New runtime active, durability unknown, no success acknowledgement |
| Crash before primary commit | Prior complete source or explicit valid-LKG fallback; never activate orphan |
| Crash after primary commit | New complete source/history, or valid recovery if external corruption exists |
| Retention cleanup interruption | Current referenced set/recovery safe; retry cleanup; no silent failure |
| LKG temp/rename/sync failure | Old valid LKG not corrupted; persistence condition distinct from fallback |
| Primary damaged, valid LKG | Zero automatic primary writes/retries; recovery alarm remains |
| Neither valid | Startup refused and errors visible |
| Read-only/full storage then A/B updates | Applied versions remain active; repaired storage persists latest B |

Use private test directories; inject permission denial **after apply** so
preparation does not simply reject an already inaccessible resource. Mode
changes must genuinely produce `eacces` under an unprivileged test identity;
root bypass is not a passing read-only test. Restore fixtures in all paths.
Process-crash fault tests verify recovery logic, not physical power-loss
certification of arbitrary filesystems or disks.
