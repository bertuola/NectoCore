# External MME/HSS interoperability report

**Status:** TCP I-F1-01 through I-F1-05 passed against the packaged runtime
and source-tree runtime. I-F3-01/02 and I-F5-01 passed against the source-tree
runtime. Full release and remaining interoperability acceptance are outstanding.

- External MME implementation/build: `<implementation> <version/build>`
- External HSS implementation/build: `<implementation> <version/build>`
- OpenDSC version and commit: `0.1.0`, base `a1f49fd` plus the uncommitted
  F7 worktree changes.
- Setup: external MME (`mme.example.net`, `192.0.2.20`) and HSS
  (`hss.example.net`, `192.0.2.30`) connect to OpenDSC (`dra.example.net`,
  `192.0.2.10`, port 3868); client port 2001.
- Advertised capabilities: both external CERs include S6a 16777251 within
  Vendor-Specific-Application-Id (Vendor-Id 10415); OpenDSC CEA advertises
  Relay Auth-Application-Id 4294967295.
- OpenDSC timers: default Tc 30000 ms, Tw 30000 ms; external configured timers
  and exact implementation/build versions have not been confirmed.

## Results

| Feature | Cases | TCP | SCTP (single-homed) | Notes |
| --- | --- | --- | --- | --- |
| F1 | I-F1-01..05 | pass (packaged and source-tree runtimes) | not run | All five TCP cases verified on wire and in logs; isolated packaged release has no relay routes. |
| F2 | I-F2-01 | not run | n/a | |
| F3 | I-F3-01..02 | pass (source-tree runtime) | not run | Retry ULA/AIA returned 2001; four-hop relay, AVP preservation and DEBUG routing logs verified. |
| F4 | I-F4-01 | not passed: schema discrepancies | not run | Privacy checks passed on retained evidence; transport field paths and runtime envelope differ from the catalogue. |
| F5 | I-F5-01..02 | I-F5-01 pass (source-tree runtime) | not run | MME peer-down alarm raised and cleared; HSS stayed connected. I-F5-02 is SCTP-only. |
| F6 | I-F6-01..03 | not run | not run | |
| End-to-end | I-E2E-01 | not run | not run | |

## Not verified and deferred

SCTP multihoming and path failover; TLS/DTLS.

## Sign-off

| Executor | Reviewer | Date | Overall result |
| --- | --- | --- | --- |
| | | | incomplete |

## TCP I-F1-01 and I-F1-02 evidence

On 2026-11-10 at 15:07:38 UTC, both external peers sent CERs from client
port 2001 and received correlated CEAs with Result-Code 2001. Their
Origin-Host/Realm matched configuration. Both CERs advertised S6a within
Vendor-Specific-Application-Id; OpenDSC correctly advertised the Relay
Application-Id. The earlier `applications: []` log observation reflects the
top-level Auth-Application-Id field, not the grouped capabilities.

Both links remained up for more than the default OpenDSC Tw interval.
The decoded snapshot confirms five peer-initiated DWRs and correlated
successful DWAs per peer, spanning more than 30 seconds from capabilities
exchange. Journald contains `diameter.peer.up` and
`diameter.peer.watchdog` events for both peers under the temporary user unit
`opendsc-interop-tcp.service`. Local capture, decoded base messages and
journal evidence are retained in the ignored `interop-evidence/tcp/` directory.

These are source-tree results, not validated-release acceptance; release
assembly remains blocked by its bundled-file provenance check. No S6a
application requests were sent and no relay behavior is claimed.
The test node stopped gracefully at 15:08:49 UTC after approximately
71 seconds with both peers connected; peer-down events were recorded during
shutdown. The temporary sampler was stopped after the test. The
operator-managed packet capture was left running.

## TCP I-F1-03 evidence

On 2026-11-10, both peers were confirmed up at 15:14:07 UTC. At
15:14:33.405122 UTC the external MME sent DPR with Disconnect-Cause 2
(DO_NOT_WANT_TO_TALK_TO_YOU). OpenDSC returned DPA with Result-Code 2001
at 15:14:33.405988 UTC, preserving Hop-by-Hop and End-to-End identifiers.
The MME then closed the transport with TCP RST at 15:14:33.407306 UTC;
this was not a TCP FIN exchange.

The temporary user unit `opendsc-interop-disconnect.service` logged
`diameter.peer.dpr_received` and `diameter.peer.down` for the MME.
HSS remained connected, with no transport closure or peer-down event in
the observation window. The MME reconnected at 15:14:35.594623 UTC; the
operator action did not leave the link disabled.

The ignored `interop-evidence/tcp/` directory retains
`clean-disconnect.pcap`, `decoded-clean-disconnect.json` and
`journal-clean-disconnect.log`. The pass covers the required Diameter
disconnect exchange and transport closure, not a FIN-based TCP shutdown or
a sustained MME outage. It remains source-tree evidence, not release acceptance.
The test node was stopped deliberately at 15:15:52 UTC, producing later
peer-down events for both peers during cleanup; the temporary sampler was
also stopped. The operator-managed capture was left running.

## TCP I-F1-04 attempt

On 2026-11-10 at 15:24:02 UTC the MME sent an S6a AIR (command 318),
not ULR. Its Destination-Realm contained a trailing UTF-8 non-breaking
space (bytes C2 A0), making the Diameter identity invalid. Destination-Host
was absent. OpenDSC returned a correlated answer with
DIAMETER_INVALID_AVP_VALUE (5004) and Failed-AVP identifying
Destination-Realm; journald recorded `diameter.request.invalid` with
`protocol_validation_failed`. No application traffic reached HSS.

This did not exercise missing-route handling, so the initial attempt was
inconclusive. A retry required a valid proxiable AIR or ULR and a plain ASCII
unknown realm, with no trailing whitespace and no Destination-Host.
The expected result for an unknown realm is 3003 under F6, not the
3002 previously stated in this runbook; the runbook has been corrected
to match the implemented routing model and existing routing tests.

Local evidence is retained as `unrouted-request.pcap`,
`decoded-unrouted-request.json` (routing diagnostics only, no subscriber
AVP values) and `journal-unrouted-request.log` in the ignored
`interop-evidence/tcp/` directory.
The operator capture had already stopped when the evidence was inspected.
The temporary test node and sampler were stopped after recording the result.

## TCP I-F1-04 retry evidence

On 2026-11-10 at 15:28:24.233524 UTC, the external MME sent a valid
proxiable S6a AIR (command 318, Application-Id 16777251), with a plain ASCII
unknown Destination-Realm and no Destination-Host. OpenDSC returned a
correlated error answer with DIAMETER_REALM_NOT_SERVED (3003) at
15:28:24.234631 UTC. Hop-by-Hop and End-to-End identifiers matched.

The temporary user unit `opendsc-interop-unrouted-retry.service` logged
`diameter.routing.rejected` with `unknown_realm` and Result-Code 3003.
The capture contains no application traffic to or from HSS, and the journal
contains no forwarding event. Both peers remained connected during the
observation window. This satisfies the corrected I-F1-04 case against
the source-tree runtime; release acceptance remains outstanding.

Local evidence is retained as `unrouted-request-retry.pcap`,
`decoded-unrouted-request-retry.json` (routing diagnostics only, no subscriber
AVP values) and `journal-unrouted-request-retry.log` in the ignored
`interop-evidence/tcp/` directory.
The temporary test node and sampler were stopped after verification;
subsequent peer-down events belong to cleanup. The operator capture was
left running.

## Packaged TCP MME smoke on 2026-11-13

The Linux release built with OTP 29.1.2 from base `e2ea88d` plus uncommitted
worktree changes accepted one inbound external MME connection using isolated
test configuration and a transient sampler. OpenDSC logged `diameter.peer.up`
with the configured identity and source. OTP Diameter connection statistics
reported one CER received, one CEA sent with Result-Code 2001, and three
peer-initiated DWRs received with three successful DWAs sent. The connection
was up for about 34 seconds before deliberate release shutdown, which logged
a cause-2 DPR and peer-down.

The user supplied decoded packet exports covering the MME CER and OpenDSC CEA
with matching Hop-by-Hop and End-to-End identifiers and Result-Code 2001.
The MME advertised S6a in a grouped Vendor-Specific-Application-Id and
OpenDSC advertised the Relay Auth-Application-Id. Five peer-initiated
DWR/DWA pairs have matching identifiers and Result-Code 2001; the last
occurred more than 30 seconds after the CER. The exports also confirm the
OpenDSC-initiated cause-2 DPR and matching DPA with Result-Code 2001. Neither
the HSS nor the remaining F1 cases were exercised in this run; this is not an
I-F1-01/02 or external-peer-initiated I-F1-03 runbook pass.

An `alarm_environment_sample_failed` integration error was logged at startup;
the smoke does not establish F5 alarm-environment health. The release and
transient sampler were stopped. The supplied decoded packet exports, private
raw logs and connection statistics are retained in the session files; real
addresses and identities are not recorded in this report.

## Packaged TCP two-peer wire evidence on 2026-11-13

The same dirty-worktree release ran with isolated configuration and separate
inbound TCP listeners. A private capture snapshot records correlated CEA 2001
responses to the configured MME and HSS CERs. Both remote identities and
realms matched their configurations, both CERs contained grouped S6a
Application-Id 16777251 for Vendor-Id 10415, and both CEAs advertised the
Relay Application-Id. The snapshot also contains 20 matching successful
MME DWR/DWA pairs and 12 HSS pairs, each spanning more than 30 seconds.

An earlier snapshot records the MME sending a cause-2 DPR and receiving a
matching DPA 2001 before reconnecting; HSS was connected when checked afterward.
Another snapshot records a proxiable S6a request with no Destination-Host,
and a matching 3003 answer. No application packet to HSS was observed in that
snapshot. A final snapshot records repeated CERs from an unconfigured source
receiving matching CEA 3010 responses followed by OpenDSC TCP FIN; the configured
peers were connected when checked afterward. The final snapshot ends during
another attempt, so that last exchange is not counted as complete.

The retained OpenDSC log confirms peer-up and watchdog events for both peers,
the MME's received cause-2 DPR and down event, and no HSS down event during
that disconnect. The unrouted request's identifiers match an `unknown_realm`
rejection with result 3003; no HSS traffic occurred around that request.
The unknown-source attempts produced `unknown_address` rejection events and
no peer-up for that source. These observations satisfy TCP I-F1-01 through
I-F1-05 for this packaged-runtime run, not full release or F7 acceptance.

Private capture snapshots remain under the local capture directory, and the
application log remains in the session files; neither is committed. The
alternate-source retry and its packet capture were stopped. The isolated
release was subsequently restarted with persistent private logging and no
relay routes.

The earlier `alarm_environment_sample_failed` error recurred once at startup
after restart without a reason detail. Later on-demand memory sampling returned
`normal`, disk sampling succeeded, and the sampler preflight returned `ok`.
These checks do not identify the original failure or establish F5 acceptance.

## TCP I-F1-05 initial evidence

On 2026-11-10, the external MME attempted CER from an unconfigured source
address. The temporary user unit `opendsc-interop-unknown-source.service`
repeatedly logged `diameter.peer.admission_rejected` with `unknown_address`,
starting at 15:32:22 UTC. HSS remained connected; the unconfigured source
was not marked up.

The initial `unknown-source.pcap` used the old filter limited to the
configured MME and HSS addresses, excluding the unconfigured source.
It cannot establish the expected CEA 3010 or connection closure.
At 15:36 UTC no corrected capture was running, and this session's
noninteractive sudo capture attempt still required a password.
At that point I-F1-05 remained pending wire verification; rejection logs
alone were not a pass. The corrected capture was verified below.
Local journal evidence is retained in the ignored
`interop-evidence/tcp/journal-unknown-source.log`.

## TCP I-F1-05 retry evidence

On 2026-11-10, the corrected capture recorded six CER attempts from the
unconfigured MME source, starting at 15:39:10.701115 UTC. Each received
CEA with DIAMETER_UNKNOWN_PEER (3010), preserving the request's Hop-by-Hop
and End-to-End identifiers. OpenDSC then sent TCP FIN for each connection.

The configured peer file did not contain the test source. Journald recorded
`diameter.peer.admission_rejected` with `unknown_address`, and no
`diameter.peer.up` for that source. HSS remained connected during the
observation window. This satisfies I-F1-05 against the source-tree runtime,
not validated-release acceptance.

The ignored `interop-evidence/tcp/` directory retains
`unknown-source-retry.pcap`, `decoded-unknown-source-retry.json` and
`journal-unknown-source.log`. The earlier `unknown-source.pcap` does not
cover the test source and is not pass evidence.
The temporary test node and sampler were stopped after verification;
later HSS peer-down events belong to cleanup. The operator capture was
left running. Restore the MME's configured source address before relay tests.

## TCP I-F3-01 / I-F3-02 initial evidence

On 2026-11-10 at 15:49:36 UTC, the MME sent two AIRs (command 318) and
one ULR (command 316). The capture verifies all four hops for each
exchange: MME to OpenDSC, OpenDSC to HSS, HSS to OpenDSC, and OpenDSC
back to MME.

Application-Id, End-to-End identifier, Session-Id and application AVPs were
preserved. Hop-by-Hop identifiers correlated correctly on each leg.
Each forwarded request added one Route-Record identifying the ingress MME;
answers were returned with their AVPs unchanged. Subscriber and
authentication AVP values were compared locally, not copied into the report
or decoded summary.

Both AIAs returned Result-Code 2001. The ULA instead contained
Experimental-Result-Code 5420 (DIAMETER_ERROR_UNKNOWN_EPS_SUBSCRIPTION,
as defined in the repository's S6a dictionary). OpenDSC forwarded that
HSS response unchanged. This demonstrates error-answer relay, not the
successful ULR/ULA required by I-F3-01.

The temporary unit `opendsc-interop-relay.service` ran at the default
INFO level, which filters both routing-selected and routing-forwarded
DEBUG events. Consequently the initial I-F3-02 attempt had successful wire
evidence but lacked its required routing logs; neither initial F3 attempt
was a full pass.
The runbook now explicitly requires enabling DEBUG after application
startup for these cases. A retry also needs HSS test data that permits
a successful EPS Update-Location.

The ignored `interop-evidence/tcp/` directory retains `ulr-ula.pcap`,
`decoded-ulr-ula.json` (metadata and comparison results only) and
`journal-ulr-ula.log`.
The temporary test node and sampler were stopped after verification.
The operator capture was left running.

## TCP I-F3-01 / I-F3-02 retry evidence

On 2026-11-10 at 16:00:00 UTC, the external MME sent one AIR (command 318)
and one ULR (command 316). HSS returned AIA and ULA with Result-Code 2001,
and OpenDSC relayed both successful answers back to MME.

All four hops were verified for each exchange. Application-Id 16777251,
End-to-End identifier, Session-Id and application AVPs were preserved.
Hop-by-Hop identifiers were distinct between legs and correctly correlated
and restored. Each forwarded request added one Route-Record identifying
the ingress MME; the answer AVPs were returned unchanged.

The temporary unit `opendsc-interop-relay-retry.service` enabled DEBUG
after application startup. Each captured request matched a
`diameter.routing.selected` event followed by
`diameter.routing.forwarded`, selecting `external-hss`; command,
Application-Id, End-to-End identifier and the hashed Session-Id matched
the wire evidence. No request-validation or routing-rejection event was
recorded in this retry. Both I-F3-01 and I-F3-02 pass against the
source-tree runtime; release acceptance remains outstanding.

The operator restarted capture using the original `ulr-ula.pcap` path,
replacing the initial raw capture. Its initial decoded metadata remains
in `decoded-ulr-ula.json`, but the current raw file covers the retry.
A separate stable retry snapshot was saved as `ulr-ula-retry.pcap`.
The ignored `interop-evidence/tcp/` directory also retains
`decoded-ulr-ula-retry.json` (metadata and comparison results only) and
`journal-ulr-ula-retry.log`. No subscriber or authentication AVP values
were copied into the report or decoded summary.
The temporary test node and sampler were stopped after verification;
subsequent peer-down events belong to cleanup. The operator capture
was left running.

## TCP I-F4-01 logging audit

The audit examined seven saved TCP journal files: 653 JSON records,
comprising 363 application events and 290 metadata-only runtime events.
The 33 systemd lifecycle and test-launcher diagnostic lines were identified
separately rather than treated as application log records.

All JSON records parsed successfully and had valid event timestamps.
Application event names and severity levels matched the catalogue.
Connection, watchdog, disconnect, admission rejection, protocol-validation
failure, routing rejection, routing-selected and routing-forwarded events
were present. Session-Id correlation values were SHA-256-shaped hashes;
no raw Session-Id or prohibited payload/authentication fields were found.

Sensitive AVP values from the retained S6a captures were compared locally
against all seven journals, including raw, hexadecimal and base64
representations where applicable. No raw User-Name, Session-Id, RAND,
XRES, AUTN, KASME, authentication-vector or Subscription-Data value was
found. No secret values were copied into the audit output. The retained
captures contained no MSISDN value for a direct value comparison; no raw
MSISDN field was observed in the journals. This result is limited to the
retained evidence, not a guarantee about unexercised traffic.

I-F4-01 is not passed because the schema/catalogue checks found:

| Catalogue contract | Observed output | Finding |
| --- | --- | --- |
| `transport.bind_device` | `transport.bound_device` | Different key in all 653 records |
| `transport.local_addresses` | `transport.sctp_local_addresses` | Different key in all 653 records |
| `transport.remote_addresses` | `transport.sctp_remote_addresses` | Different key in all 653 records |
| Public event envelope only | Extra `$opendsc_normalized: null` in 290 runtime records | Internal normalization marker is not removed from runtime envelopes |

The transport values were null in these TCP runs; populated SCTP fields
were not exercised. The field-path discrepancy is visible between
`opendsc_log_events:field_path/1` and `opendsc_log:event/2`.
The runtime marker is retained by the runtime-report branch in
`opendsc_json_formatter`, unlike its normalized application-event branch.
These are schema discrepancies, not observed subscriber-data leaks.
They require correction under the logging feature's scope and re-verification.

Local evidence is retained as `log-catalogue.json`,
`logging-audit-structure.json` and `logging-audit-privacy.json` in the
ignored `interop-evidence/tcp/` directory. No source changes were made
as part of this audit.

## TCP I-F5-01 peer-down alarm evidence

On 2026-11-10 both peers were initially up. The external MME went down
at 16:08:43.366199 UTC and remained down for approximately 97.4 seconds.
The test retained the default 60000 ms startup grace, 30000 ms raise
debounce and 30000 ms stable-up clear debounce.

Journald recorded `alarm.raised` for `peer_down`, object `external-mme`,
severity `major`, at 16:09:33.010053 UTC. The raise occurred after both
startup grace and the peer-down debounce were satisfied.
MME recovered at 16:10:20.797621 UTC, following a captured CER/CEA
exchange with Result-Code 2001 and matching request/answer identifiers.
`alarm.cleared` for the same object and type was recorded at
16:10:50.799241 UTC, approximately 30.002 seconds after recovery.
Both alarm transitions were live events, not history replays.

HSS remained connected throughout the observation window, with captured
traffic during the MME outage and no HSS peer-down event or peer-down
alarm. Capture began after the initial MME disconnect; that transition
is established by the journal, while the capture verifies the recovery
exchange and uninterrupted HSS traffic. I-F5-01 passes against the
source-tree runtime; the F4 schema findings and release blocker remain open.

The ignored `interop-evidence/tcp/` directory retains
`peer-down-alarm.pcap`, a stable `peer-down-alarm-verified.pcap` snapshot,
`decoded-peer-down-alarm.json` and `journal-peer-down-alarm.log`.
The operator stopped capture after the alarm-clear check. The temporary
test node and sampler were stopped after verification; subsequent
peer-down events belong to cleanup.
