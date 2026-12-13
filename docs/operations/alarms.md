# Alarms

**Status:** Alarm management is implemented locally; F5 acceptance gates remain open.

Generated from application-owned alarm providers; do not edit by hand. Alarm conditions are distinct from structured log events. Peer and realm alarms are suppressed during startup grace.

| Alarm | Owner | Object | Severity | Raised when | Cleared when | Operator action |
| --- | --- | --- | --- | --- | --- | --- |
| `pseudonym_resolution_failing` | `diameter` | Configured roaming partner | `major` | Unresolvable pseudonyms exceed the configured rolling threshold | Unresolvable pseudonyms fall below the configured clear threshold | Inspect key and mapping availability, then restore or rotate safely |
| `peer_down` | `diameter` | Configured peer | `major` | Down beyond startup grace and raise debounce | Up beyond stable-up debounce | Investigate connectivity and peer health |
| `peer_overloaded` | `diameter` | Configured peer | `major` | At least one authorized overload condition is active for the peer | All overload conditions for the peer have ended | Investigate the reporting peer and affected routes |
| `local_overload` | `diameter` | Local node | `major` | Local in-flight request pressure reaches the configured high watermark | Local pressure reaches the clear watermark or local reporting is disabled | Investigate local traffic and capacity |
| `realm_unreachable` | `diameter` | Configured realm | `critical` | No usable route beyond startup grace and raise debounce | A route is usable beyond stable-up debounce | Restore the configured route peer |
| `capabilities_exchange_failed` | `diameter` | Configured peer | `major` | Identifiable exchange rejection, timeout or no common application | A successful exchange with the configured peer | Inspect peer configuration and capabilities |
| `backend_failing` | `diameter` | Configured backend | `major` | At least five backend failures or timeouts in a rolling 60-second window | Fewer than two backend failures or timeouts in a rolling 60-second window | Inspect backend availability and callback latency |
| `duplicate_peer_connection` | `diameter` | Configured inbound peer | `minor` | A duplicate inbound connection is rejected | No further duplicate rejection during the quiet interval | Investigate duplicate peer initiators |
| `memory_high` | `platform` | Local node | `major` | os_mon reports high system memory | A valid measurement is at or below the memory clear threshold | Investigate memory pressure |
| `disk_almost_full` | `platform` | Local mount | `major` | os_mon reports a nearly full disk | A valid measurement is at or below the disk clear threshold | Free space on the affected mount |
| `sctp_path_down` | `diameter` | Configured peer and remote SCTP address | `minor` | An SCTP path of a live association is inactive, including at connect time | The path becomes active or its association closes | Check the network path to the remote address |
| `sctp_parameters_inconsistent` | `diameter` | Configured SCTP peer | `warning` | Association maximum retransmissions exceed the sum of the path maximum retransmissions | The parameter set is corrected and the peer restarted | Correct the SCTP parameter set |
| `configuration_persistence_failed` | `platform` | Local node | `major` | A required active-configuration or recovery artifact remains pending after persistence failure | Every required pending artifact is durably published | Restore private storage access and verify the persistence obligation is resolved |
| `configuration_last_known_good` | `platform` | Local node | `major` | Startup selected the standalone last-known-good configuration because the primary source was unusable | A subsequent successful startup selected a valid primary configuration | Repair and validate the primary configuration, then restart the service |
