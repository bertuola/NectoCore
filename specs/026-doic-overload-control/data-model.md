# F26 DOIC Data Model

## Ownership and lifetime

Active received and locally reported overload conditions are transient.
Received per-scope OCS records, bounded post-expiry recovery, the shared local
reporting OCS, and inactive received-sequence tombstones live in versioned
private ETS owned by `opendsc_registry`; callers use its synchronous API and
never access the table directly. The table is cleared when the registry
restarts. The registry restart order also restarts the alarm subsystem and
Diameter service.

The durable local DOIC state is the reporting sequence high-water mark
required by RFC 7683 section 5.2.3. A versioned file under the protected
configuration state directory stores counters by Application-ID and report
type. A separately operated trusted online authority holds the complete
independent identity and sequence history and enforces writer fencing.
An active condition is never
restored from the ledger. The first-ever
sequence for an Application-ID/report type is zero; a later reporting OCS
generation or content change uses a strictly higher committed value. A
changed counter is atomically committed before its OLR can be emitted.
Absence of the ledger does not establish a fresh installation. Explicit
authorized, audited provisioning requires verified fresh-install evidence;
recovery of a previously used identity requires trustworthy evidence that
the restored marks are at least the last committed marks. If such evidence
cannot be established, leave Diameter unavailable rather than reset.
Verify the authority's complete vector and generation on normal startup as
well as restore, including for a syntactically valid stale ledger. Reserve
at the authority before local durable publication and emission; recover an
authority-ahead ledger only through the audited recovery operation.
Reporting sequences are Unsigned64: at the maximum, a required new sequence
fails closed visibly without wrapping or reuse; Diameter application admission
does not resume until the condition can be safely resolved and revalidated.
Bounded DPR/DPA shutdown exchanges remain available for connected peers.

## Entities

| Entity | Key and fields | Validation and lifetime |
|---|---|---|
| Received OCS | Application-ID, report scope (`host`, `realm`, or `peer`), target identity; `record_version`, source peer, sequence number, selected algorithm, reduction percentage, expiry on the monotonic clock, active/expired state | Created only from a supported OLR received from an authorized connected peer. Host/Realm targets must match the corresponding transaction identity. A Peer report's `SourceID` must match the connected peer. Expiry or withdrawal ends the reported condition but retains an inactive sequence tombstone for the association; neither active state nor tombstones survive restart. |
| Post-expiry recovery | Application-ID, report scope and target; `record_version`, source peer, original monotonic expiry deadline | Created only on expiry of a 100% report. Sample a 1% probability of normal routing at expiry, increasing linearly to 100% after 30 seconds; retain no active report or alarm. A newer accepted report including withdrawal, source-peer cleanup or restart removes recovery. |
| Local overload condition | Node key; `record_version`, active state, configured high/clear thresholds, current in-flight count | High transition at or above the configured high threshold (default 80%); clear at or below the configured clear threshold (default 60%). Disabled when no positive capacity reference is configured. Signal only; it never rejects a request by itself. |
| Local reporting OCS | Application-ID, report type (`PEER-REPORT`) and selected algorithm; `record_version`, active/withdrawn state, reduction, validity, current sequence, first-emission monotonic time and withdrawal-retention deadline | Shared across recipient peers as RFC 7683 reporting-node OCS. Refresh validity with a newly committed sequence; retransmissions do not extend expiry. Retain the inactive zero-duration OCS until all previously advertised reports can have expired; each eligible answer carries the withdrawal during that period. |
| Transaction capability | Application-ID, peer identity, whether the original upstream request contained `OC-Supported-Features`, support for loss and Peer-Report, negotiated reporting algorithm | Request-local; capture upstream presence before outgoing adaptation and derive capabilities from the current transaction. Never used as durable peer configuration or inferred from a previous connection. |
| Reporting sequence ledger | Canonical reporting identity, `format_version`, authority generation, owner certificate fingerprint, and Application-ID/report type with last committed sequence | Durable; owner is the lowercase 64-character SHA-256 digest of the DER leaf client certificate. Retain historical application keys within the authority response limit even after configuration changes. Explicitly provisioned and updated atomically after authority reservation and before a new/update/withdrawal OLR is sent. Missing, invalid or unavailable ledger state is an explicit startup/send error, not a reset-to-zero fallback. |

## Configuration

| Setting | Default | Validation and effect |
|---|---:|---|
| `local_capacity_reference` | `undefined` | `undefined` or integer 1 through 2,147,483,647; unset disables new active reports, permits retained withdrawals and never blocks admission. |
| `local_high_watermark_percent` | 80 | Integer 1 through 100; activate local pressure at or above this occupancy. |
| `local_clear_watermark_percent` | 60 | Integer 0 through 99 and less than the high watermark; clear local pressure at or below this occupancy. |
| `local_reduction_percent` | 25 | Integer 1 through 100; requested local loss reduction. |
| `local_report_validity_seconds` | 30 | Integer 1 through 86,400; local Peer OLR validity. |

These are cold bootstrap settings read from the release application
environment and validated by the existing configuration authority. They do
not enter operational peer/route JSON.

The received OCS lookup is indexed so the route callback can query matching
conditions by Application-ID and request scope before final peer selection.
Peer-report OCS follows RFC 8581's Application-ID plus `SourceID` identity.
Host and Realm entries follow RFC 7683's Application-ID and transaction
target; the reporting peer is retained as provenance for authorization,
diagnostics and lifecycle cleanup. The local reporting OCS is shared across
eligible recipients; only transaction-local capability state is per peer.

## State transitions

1. **Receive:** Validate the transaction capability, ingress authorization,
   report type, scope identity, algorithm and values. Compare sequence numbers
   within the matching OCS; ignore duplicate/stale reports and unsupported
   algorithms. Apply RFC 7683 serial-number rollover handling.
2. **Activate/update:** Store the accepted OCS with a monotonic expiry derived
   from its validity duration. For received reports, use 30 seconds when the
   validity is absent or above 86,400; zero withdraws and 86,400 is valid
   (RFC 7683 §7.5). Apply a supported newer report independently of other
   scope keys. Absence of an OLR in a later answer does not withdraw an
   existing OCS.
3. **Withdraw/expire:** A zero-duration report or expiry ends the reported
   matching condition and retains its latest sequence as an inactive
   tombstone for the association. Peer lifecycle cleanup removes conditions
   and tombstones sourced from that peer. Emit the ended event and clear the
   major alarm only when no active condition remains for its alarm identity.
   Expiry of a 100% report additionally starts the separate, monotonic
   30-second recovery ramp; a newer accepted report including withdrawal
   supersedes it, and peer cleanup or restart removes it.
4. **Select:** For each request, query active conditions before final peer
   selection. Apply Host/Realm treatment first, then Peer-Report treatment;
   account for prior Host/Realm throttling when applying the peer reduction.
   The loss algorithm samples the requested percentage per matching request.
   Recovery samples the complement of the linearly increasing allowed share;
   it never suppresses another matching active report or authorization.
   For selected requests, prefer an authorized eligible diversion that
   excludes the overloaded target; otherwise return the RFC 7683 error
   appropriate to the likely outcome of retrying elsewhere.
5. **Report local pressure:** Update the local condition from the existing
   node-wide in-flight request count. When an OCS change needs a sequence,
   commit it before emission. Include the shared Peer OLR in every eligible
   answer to a transaction whose peer negotiated the extension; include
   OpenDSC's identity in both the negotiated capability and the OLR's
   `SourceID`. Retransmit the current sequence until half its validity has
   elapsed since its first emission, then commit a higher sequence before the
   next eligible answer extends validity. Serialize refresh and emission;
   a failed commit prevents emission of the update. Each peer must receive a
   newer sequence before its prior expiry to keep abatement uninterrupted.
   After clear retain the zero-duration
   OCS until the latest possible expiry of all previously advertised reports,
   and include it in every eligible answer during that period. Serialize
   clearing and report emission so in-flight emissions cannot shorten this
   bound. A new active condition supersedes the withdrawal using a higher
   committed sequence. If no eligible answer is sent, the advertised
   validity bounds each peer's active report.
6. **Restart/upgrade:** Discard active OCS. Validate the durable ledger and,
   for each previously allocated local reporting key, reconstruct an inactive
   withdrawal retained for 86,400 seconds from restart. Allocate and commit
   a higher sequence before emitting it; never restore active pressure.
   Repeated restarts restart the conservative retention period. Unset capacity
   suppresses new active reports, not retained or reconstructed withdrawals
   sent in eligible answers under RFC 8581 section 6.2.4.
   Gen_server state and ETS records carry versions, and any shape change
   includes `code_change/3` conversion.
