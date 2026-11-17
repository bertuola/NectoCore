# General logs and the F15 audit journal

General events keep the existing default journald destination and shared
`opendsc_json_formatter`. Do not set `LogNamespace` on `opendsc.service`:
that would move general events into the separately retained audit stream.
The [event catalogue](log-events.md) defines permitted fields and categories.
No application-managed log file or Elixir Logger backend is used.

## Linux installation

The verified baseline is systemd 255. Install the root-owned deployment files
from `config/systemd` before enabling the updated `opendsc.service`:

- `opendsc.service`, `opendsc-audit-sync.socket` and
  `opendsc-audit-sync@.service` belong in `/etc/systemd/system`.
- `journald@opendsc-audit.conf` belongs in `/etc/systemd`.
- `systemd-journald@opendsc-audit.service.d/10-opendsc.conf` belongs in
  `/etc/systemd/system/systemd-journald@opendsc-audit.service.d`.

The `opendsc` system user/group must already exist. Root performs installation,
`systemctl daemon-reload` and service enablement; the Erlang service never
installs units or changes host permissions. The main unit requires the audit
namespace daemon and socket broker but does not run OpenDSC as root.
The instance-specific journald drop-in sets group `opendsc`, directory mode
2750 and umask 0027, preserving service read access after journal rotation
without granting access to the default journal or its control endpoint.
Host journal administrators remain trusted OS administrators; REST roles do
not replace operating-system access controls.

## Independent retention

| Setting | Shipped namespace policy | Effect |
| --- | --- | --- |
| `Storage` | `persistent` | Query only `/var/log/journal/<machine-id>.opendsc-audit`. |
| `MaxRetentionSec` | `30day` | Maximum retained age, not a minimum retention guarantee. |
| `SystemMaxUse` | `512M` | Namespace disk-use ceiling; space pressure can shorten history. |
| `SystemKeepFree` | `1G` | Preserve free space on the containing filesystem. |
| `RateLimitIntervalSec` | `0` | Disable journal rate limiting for the dedicated audit stream. |
| `SyncIntervalSec` | `5min` | Automatic maintenance does not replace per-operation synchronization. |

Operators must review all three age/space limits against the actual disk and
audit volume. Journald owns rotation and expiry. The isolated fixture verifies
production permissions across rotation and actual independent age/space expiry
using smaller explicit test-only retention overrides. It checks native expired
cursor rejection and empty history while a default-journal sentinel survives.
It uses automatic journald expiry, not manual vacuum or host clock changes.
Full deployed-release/REST/CLI acceptance remains pending.
Do not silently vacuum history to work around an audit failure.
A missing/vacuumed continuation cursor is an explicit invalid query, never
successful nearest-position pagination.

## Admission, synchronization and recovery

The core starts a dormant `opendsc_audit_sup` as its last Linux child. It opens
no journal endpoint during ordinary disabled-management startup. Trusted
management startup must explicitly activate the fixed native owner after
validating the remaining prerequisites. Activation recovers retained records
before enabling admission and installs the native OTP logger handler without
replacing a conflicting handler. Application shutdown removes only a newly
installed handler and preserves unchanged preexisting logger configuration.
Audit-owner restart does not restart Diameter or configuration authority.
If the audit supervisor exhausts its restart intensity, its replacement is
dormant: trusted startup/reactivation is required; privileged dispatch must
remain unavailable meanwhile.

The owner serializes synchronized intent, effect and synchronized outcome.
Only a definite synchronized outcome permits returning the original provider
result. An error-valued provider result remains an error. Timeout or failure
after admission is uncertain, not cancellation, and effects are never
automatically replayed. Recovery correlates operation IDs and immutable actor
metadata, records newly unresolved intents as uncertain, and does not infer
completion from configuration versions alone. No durable F10 operation-ID
linkage currently exists to prove an otherwise unrecorded completion.

Before publishing a subsequent valid intent, admission also reconciles pending
outcomes whose synchronization was not confirmed. Reconciliation and the new
operation share the original deadline. Failure prevents the new intent and
effect; already synchronized uncertain outcomes are not rewritten. Partial
reconciliation progress is retained. An administrator history read admitted
through this boundary therefore observes prior reconciliation without replaying
the earlier action. A direct trusted local history query is read-only and does
not itself initiate reconciliation.

The broker is root-owned, accepts no client commands and can synchronize only
`opendsc-audit`. Its mode-0660 socket permits the service group, with at most
eight concurrent connections. Each broker has a five-second runtime and
one-second termination bound. The native client validates root peer
credentials and the exact acknowledgement under the original operation
deadline. A successful `logger:log` call is not a durability receipt.

History uses `opendsc:audit_history/1`, with `limit` 1-100 (default 50),
optional opaque `cursor`, and `timeout` 100-300000 ms (default 5000).
The trusted local Erlang API does not authenticate tokens. REST/CLI integration
must enforce administrator-only access and synchronize auditing of that
privileged read before exposing it. History may be read inside an admitted
audit effect without recursively calling the serialized owner.

## Explicit failures and bounds

The query runner allows only fixed read-only journalctl options and the
persistent namespace directory. It checks root-owned protected directories,
readable regular single-link journals and restricted permissions, then runs
bounded integrity verification. On systemd 255, verification can exit zero
while ignoring a corrupt file; any verification diagnostic is therefore also
a failure. Malformed/untrusted rows, incomplete JSON lines, excess output and
repeated cursors are not dropped or converted to empty history.

Queries return at most 101 rows including lookahead and 1 MiB command output.
The store admits at most 128 journal files; startup recovery accepts at most
10000 retained records, and pending operations are bounded to 10000.
Excess is an explicit availability failure, not truncation. Integrity checking
shares the caller's deadline and can make large histories unavailable.
These fail-closed bounds need operational sizing; they are not a throughput
or high-volume acceptance claim.

Run `bash scripts/check_audit_namespace.sh` for the isolated rootless Podman
proof. It uses production units and components and changes no host journal
settings. See [ADR-0016](../adr/0016-f15-management.md) and
[F15 status](../increments/F15.md) for verified evidence and remaining gates.
