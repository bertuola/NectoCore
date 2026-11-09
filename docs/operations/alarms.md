# Alarms

**Status:** Alarm management is implemented locally; F5 acceptance gates remain open.

Generated from `opendsc_alarm_defs`; do not edit by hand. Alarm conditions are distinct from structured log events. Peer and realm alarms are suppressed during startup grace.

| Alarm | Object | Severity | Raised when | Cleared when | Operator action |
| --- | --- | --- | --- | --- | --- |
| `peer_down` | Configured peer | `major` | Down beyond startup grace and raise debounce | Up beyond stable-up debounce | Investigate connectivity and peer health |
| `realm_unreachable` | Configured realm | `critical` | No usable route beyond startup grace and raise debounce | A route is usable beyond stable-up debounce | Restore the configured route peer |
| `capabilities_exchange_failed` | Configured peer | `major` | Identifiable exchange rejection, timeout or no common application | A successful exchange with the configured peer | Inspect peer configuration and capabilities |
| `duplicate_peer_connection` | Configured inbound peer | `minor` | A duplicate inbound connection is rejected | No further duplicate rejection during the quiet interval | Investigate duplicate peer initiators |
| `memory_high` | Local node | `major` | os_mon reports high system memory | A valid measurement is at or below the memory clear threshold | Investigate memory pressure |
| `disk_almost_full` | Local mount | `major` | os_mon reports a nearly full disk | A valid measurement is at or below the disk clear threshold | Free space on the affected mount |
