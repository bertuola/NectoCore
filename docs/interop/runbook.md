# External MME/HSS interoperability runbook

> **F7 revision in progress:** The lifecycle, mandatory CI-subset, selected
> inbound F1 lifecycle, F4/F5, end-to-end, and F6 local drivers are implemented,
> but other F1 cases, trusted CI runner provisioning, and commercial acceptance
> are not. Do **not** use the historical
> full-payload capture instructions below. `make interop` uses the
> pre-persistence header-only capture path and leaves unsupported cases
> blocked.

All hostnames, addresses and realms in this document are
placeholders; real values live only in the gitignored
`scripts/interop/interop.local.env`. Do not commit captures or real
identifiers.

## Current supported execution

After creating and securing the private environment file, run `make interop`.
The runner starts OpenDSC and a filtered capture, waits for startup
capabilities evidence, and invokes the vendor hook for the supported
configured-peer capabilities, unknown-peer, ULR/ULA, AIR/AIA, route-precedence
and failover cases, plus selected F1 lifecycle, F4 structured logging, F5
alarm/recovery, F6 ineligible-pool/direct-host exception, and end-to-end cases.
Other planned cases are recorded as blocked until their case-specific driver
exists. A non-passing run is expected until all required cases and
independent-run provenance are verified.

The vendor hook is an operator-supplied executable outside the repository.
`up RUN_ID`, `ready RUN_ID`, and `down RUN_ID` must complete within the
configured deadline and must not emit data on stdout. `trigger CASE_ID` must
write exactly one ASCII JSON observation to stdout, with no diagnostics or
AVP values. Registered observation schemas are strict:

| Case | Required observation fields |
| --- | --- |
| `I-F1-01` | `source`, `mme_result_code`, `hss_result_code`, `identities_match`, `mme_s6a_advertised`, `hss_s6a_advertised`, `dsc_relay_advertised` |
| `I-F1-02` | `source`, `mme_result_code`, `hss_result_code`, `peers_healthy` |
| `I-F1-03` | `source`, `mme_result_code`, `mme_closed`, `hss_healthy` |
| `I-F1-04`, `I-F1-20` | `source`, `result_code` (2001), `peer_admitted`, `transport_closed`, `host_matches`, `realm_matches`, `tc_ms` |
| `I-F1-05` | `source`, `result_code`, `transport_closed`, `peer_admitted`, `end_to_end_id` |
| `I-F1-06`, `I-F1-07` | `source`, `result_code` (3010), `transport_closed`, `peer_admitted`, `end_to_end_id`, `host_matches`, `realm_matches`, `configured_direction` |
| `I-F1-08` | `source`, `result_code` (3010), `transport_closed`, `peer_admitted`, `end_to_end_id`, `host_matches`, `realm_matches`, `configured_direction` |
| `I-F1-09` | `source`, `original_connected_before`, `duplicate_closed`, `no_cea`, `original_healthy`, `duplicate_end_to_end_id`, `watchdog_end_to_end_id` |
| `I-F1-10` | `source`, `transport_closed`, `no_cer_sent`, `peer_admitted`, `deadline_met`, `deadline_ms` |
| `I-F1-11` | `source`, `transport_closed`, `no_cea_sent`, `peer_admitted`, `deadline_met`, `deadline_ms`, `tc_ms` |
| `I-F1-12` | `source`, `no_dwa_sent`, `transport_closed`, `mme_healthy`, `idle_before_dwr`, `idle_since_us`, `tw_ms` |
| `I-F1-13`, `I-F1-14`, `I-F1-15` | `source`, `disconnect_cause` (0/1/2 by case), `result_code` (2001), `transport_closed`, `other_peer_healthy` |
| `I-F1-16`, `I-F1-17`, `I-F1-18` | `source`, `disconnect_cause` (0/1/2 by case), `result_code` (2001), `transport_closed`, `other_peer_healthy`, `tc_ms` |
| `I-F1-19` | `source`, `mme_disconnect_cause`, `hss_disconnect_cause`, `hss_result_code`, `mme_no_dpa`, `mme_closed`, `hss_closed`, `shutdown_completed`, `only_two_connected`, `dpa_timeout_ms` |
| `I-F1-21` | `source`, `transport_refused`, `peer_admitted`, `tc_ms` |
| `I-F1-22` | `source`, `result_code` (2001), `identities_match`, `capabilities_match`, `host_ip_matches_local_bind` |
| `I-F4-01` | `source`, `capabilities`, `ulr`, `air`, `unknown_peer`; nested fields follow the relevant F1/F3 schemas |
| `I-F5-01` | `source`, `hss_offline`, `hss_recovered`, `mme_healthy`, `hss_result_code` |
| `I-F3-01`, `I-F3-02`, `I-F6-03` | `source`, `result_code`, `request_avps_preserved`, `answer_avps_preserved`, `end_to_end_id` |
| `I-F6-01` | `realm` and `host`, each using the F3 observation fields with distinct `end_to_end_id` values |
| `I-F6-02` | `source`, `result_code` (3002), `targets_not_delivered` (true), `end_to_end_id` |
| `I-F6-04` | `source`, `trigger` (`timeout`), `result_code` (3002), null `target_result_code` and `answer_avps_preserved`, `alternate_not_delivered`, `destination_realm_matches`, `alternate_available`, `end_to_end_id` |
| `I-F6-05` | `source`, `trigger` (`result_code`), matching `result_code` and `target_result_code` (3000–5999), `answer_avps_preserved` (true), `alternate_not_delivered`, `destination_realm_matches`, `alternate_available`, `end_to_end_id` |
| `I-F6-06` | `relay` (F3 observation fields), `destination_host_is_primary` (true), `destination_realm_matches` (true) |
| `I-E2E-01` | `capabilities`, `ulr`, `air`, `recovered_ulr`, `alarm`; nested fields follow the relevant F1/F3/F5 schemas |

Use only fixed source labels (`independent-mme-hss` or
`independent-unknown`), integer Diameter result codes and identifiers, and
boolean assertions. Unknown fields, strings other than the fixed source
labels, duplicate JSON keys, oversized output, or malformed observations are
rejected. The runner persists only the allowlisted observation; hook stderr
and lifecycle stdout are discarded. The hook must verify the observation at
the independent endpoint and must not infer it from OpenDSC logs.
These schemas do not by themselves prove a case runnable. The dispatcher now
selects validated `mme-outbound`, `hss-outbound`, and explicit MME host/realm
mismatch profiles where required. `MME_REMOTE_PORT`, `HSS_REMOTE_PORT`, and
`HSS_ALT_REMOTE_PORT` in the private environment file are the actual remote
Diameter listener ports, distinct from OpenDSC's inbound listener ports.
Before each direction-specific case, capture starts, the `configure` hook
prepares the commercial peer, and the lab restarts only its owned OpenDSC
process under the selected profile, waiting for bounded readiness evidence.
Missing remote ports or a missing/failed configure hook block the case.

## Topology and passes

The external MME and HSS connect **to** OpenDSC, which listens and relays S6a
(Application-Id 16777251) by realm.

| Node/peer | Placeholder host | Address | OpenDSC listener |
| --- | --- | --- | --- |
| MME | `mme.example.net` | `192.0.2.20` | `DSC_PORT` (example 3868) |
| Primary HSS | `hss.example.net` | `192.0.2.30` | `HSS_PORT` (example 3869) |
| Alternate HSS | `hss-alt.example.net` | `192.0.2.31` | `HSS_ALT_PORT` (example 3870) |
| OpenDSC | `dra.example.net` | `192.0.2.10` | One address; three exclusive peer listeners |

Run supported cases over **TCP** first. Repeat transport-visible peer,
relay, disconnect, and failover cases over **single-homed SCTP** only when
F8, the commercial peers, and the fail-closed capture path support them.
Record TCP and SCTP as separate runs. SCTP multihoming/path failover and
TLS/DTLS are deferred and must remain not verified.

Inbound peers cannot configure a remote port, so OpenDSC admits them by
identity and actual source address. `CLIENT_PORT` (example 2001) is a capture
expectation only; configure each peer with its assigned OpenDSC listener.

## Prerequisites

- OpenDSC release built on OTP 29.1.2 and installed on the OpenDSC host; the
  F5 alarm sampler service and history path provisioned (see
  [deployment](../deployment.md)).
- An approved `tcpdump` capture setup; kernel SCTP support for pass 2.
- External MME and HSS reachable from the OpenDSC host.

## Execute a run

1. Secure the ignored `scripts/interop/interop.local.env` using the
   placeholder-only example as a guide. Fill actual MME/HSS builds and
   Diameter-stack versions; do not infer them.
2. Configure the MME, primary HSS, and alternate HSS to connect to the
   OpenDSC address on their distinct listener ports. Confirm the test network
   is isolated and use synthetic subscriber/authentication data only.
3. For the local profile, run `make interop`. For the CI subset, the trusted
   runner entry point is `make interop-ci`; commercial CI execution remains
   pending until its isolated runner and environment secret are configured.
4. The runner performs preflight, starts capture before OpenDSC/vendor
   traffic, waits for peer-up evidence, runs supported noninteractive hooks,
   collects sanitized logs, and stops only resources owned by the run.
   Every wait is bounded. An unsupported case, absent hook, missing peer, or
   failed privacy check is recorded as blocked/failed and returns nonzero.
5. Review the private `result.json`, verified header-only captures and
   `report-review.md`. Add an approved sanitized record to `docs/interop/F7.md`
   without overwriting earlier evidence. Do not copy private configuration,
   raw logs, or real endpoint values into the report.

## Pass rule

A case passes only if **both** hold: the wire behavior is correct (messages and
Result-Codes confirmed in the capture) **and** OpenDSC logs, alarms and routing
decisions match the expectation. Any F1–F6 defect blocks F7; fix it under the
original feature's scope and re-verify the affected cases and the end-to-end
scenario.

## Case structure

Each case lists: prerequisites, steps, expected wire result, expected OpenDSC
log/alarm/routing result, and a result field (`pass` / `fail`, notes).

## F1 — peer connectivity

### I-F1-01 CER/CEA (MME and HSS)

- Prerequisites: OpenDSC running, capture started.
- Steps: start the external MME and HSS Diameter links.
- Wire: CER from each peer, CEA with `DIAMETER_SUCCESS` (2001) from OpenDSC;
  Origin-Host/Realm match configuration. The external peers advertise S6a
  Auth-Application-Id 16777251, including within
  Vendor-Specific-Application-Id (Vendor-Id 10415). OpenDSC advertises only
  Relay Auth-Application-Id 4294967295, as required by F1 and RFC 6733
  sections 2.4 and 5.3. Record the advertised capabilities. Source port is 2001.
- OpenDSC: `diameter.peer.up` for each peer; no `diameter.peer.admission_rejected`.
- Result: ____

### I-F1-02 Watchdog

- Steps: leave both links idle for at least one Tw interval.
- Wire: DWR/DWA exchanged in both directions' expected pattern with success.
- OpenDSC: `diameter.peer.watchdog` events; peers stay up.
- Result: ____

### I-F1-03 Clean disconnect

- Steps: stop the external MME link gracefully.
- Wire: DPR/DPA with success; the transport closes.
- OpenDSC: `diameter.peer.dpr_received`, then `diameter.peer.down`.
- Result: ____

### I-F1-04 Unrouted request is rejected (TCP only)

- Steps: send a valid proxiable request for a realm with no route or default
  route; omit Destination-Host so direct-host routing cannot bypass the test.
  Ensure Destination-Realm contains no whitespace or non-ASCII bytes.
- Wire: answer with `DIAMETER_REALM_NOT_SERVED` (3003), as specified by the
  [F6 routing model](../operations/routing.md). A matching route with no
  eligible peer instead returns 3002 and is tested by I-F6-02.
- OpenDSC: `diameter.routing.rejected` or `diameter.request.rejected`.
- Result: ____

### I-F1-05 Unknown source address (TCP only)

- Steps: connect from an address not in `peers.json`.
- Capture: include the unconfigured source address; a filter limited to the
  configured MME and HSS addresses will miss this case.
- Wire: the unconfigured source sends CER, receives CEA with
  `DIAMETER_UNKNOWN_PEER` (3010), then the connection closes without a
  successful capabilities exchange.
- OpenDSC: `diameter.peer.admission_rejected` with `unknown_address`; no
  `diameter.peer.up` for the unconfigured source.
- Result: ____

## F2 — governance and CI

### I-F2-01 Repository gates

- Steps: with F7 documents and inventory entries in place run
  `rebar3 eunit`, `rebar3 ct` and `rebar3 dialyzer` (and the governance
  suites).
- Expected: all pass. No external Diameter traffic is involved.
- Result: ____

## F3 — S6a relay (ULR/ULA, AIR/AIA only)

For these cases, enable Logger primary level `debug` after application
startup so `diameter.routing.selected` and `diameter.routing.forwarded`
are recorded. OpenDSC startup resets the primary level to `info`; setting
the bootstrap level alone is insufficient. A source-tree test launcher can
call `logger:set_primary_config(level, debug)` after
`application:ensure_all_started(opendsc)`. Keep the structured logging safety
filter enabled; do not enable payload tracing.

### I-F3-01 ULR/ULA

- Steps: trigger an Update-Location request from the external MME.
- Wire: ULR enters OpenDSC from the MME and leaves toward the HSS; ULA returns
  to the MME. Session-Id, End-to-End Id and AVPs are preserved; Result is
  success.
- OpenDSC: `diameter.routing.selected` then `diameter.routing.forwarded`; no
  AVP values in the events.
- Result: ____

### I-F3-02 AIR/AIA

- Steps: trigger an authentication information request from the MME.
- Wire/OpenDSC: as I-F3-01 for AIR/AIA.
- Result: ____

## F4 — structured logging

### I-F4-01 Event catalogue

- Steps: collect logs for the pass window.
- Expected: connection, routing and error events present as in
  [log events](../operations/log-events.md), in JSON, with no IMSI, MSISDN,
  authentication material, session ids or payloads.
- Result: ____

## F5 — alarm management

### I-F5-01 Peer down raise and clear

- Steps: stop an external peer longer than startup grace plus raise debounce;
  restart it and wait stable-up debounce.
- Expected: `peer_down` raised then cleared (`alarm.raised`, `alarm.cleared`).
- Result: ____

### I-F5-02 SCTP path alarm (SCTP pass)

- Steps: single-homed association only; confirm `sctp_path_down` is **not**
  raised in steady state.
- Expected: no spurious `diameter.sctp.path_down`.
- Result: ____

## F6 — routing model

### I-F6-01 Destination-Realm and Destination-Host

- Steps: send ULR with the HSS realm, once without and once with the HSS
  Destination-Host.
- Expected: both reach the HSS; routing log shows the selected peer and route
  tier.
- Result: ____

### I-F6-02 Ineligible pool

- Steps: stop the HSS link, then send ULR from the MME.
- Expected: `DIAMETER_UNABLE_TO_DELIVER` (3002) to the MME;
  `diameter.routing.rejected` (and `diameter.realm.unreachable`).
- Result: ____

### I-F6-03 AVP rules and failover

- Configure two eligible HSS candidates and a deterministic connection-failure
  trigger. Capture the first request to the primary and the retry to the
  alternate. The first transmission has T clear; the retry has T set and
  preserves End-to-End. Hop-by-Hop may change. A one-HSS topology is blocked
  for this case; it is not "not applicable."
- Direct-host connection failure is covered separately by I-F6-06. Direct-host
  timeout and Result-Code responses do not trigger failover (I-F6-04/05).
- Result: ____

### I-F6-04/05 Direct-host no-failover cases

- Steps: send a ULR to the primary HSS by Destination-Host while the
  Destination-Realm matches the configured HSS realm. For I-F6-04, let the
  primary time out; for I-F6-05, return a 3000–5999 Result-Code answer.
- Expected: the alternate remains available but receives no request. Timeout
  returns 3002; a Result-Code response is returned unchanged. These cases
  exercise the direct-host exception to normal realm routing failover.
- Result: ____

### I-F6-06 Direct-host connection-failure exception

- Steps: send a direct-host ULR to the primary HSS with a matching
  Destination-Realm, then cause connection setup to fail.
- Expected: the eligible matching realm route pool is used as the
  RFC 6733 §5.5.4 connection-failure exception; verify the alternate retry's
  T-flag and End-to-End correlation.
- Result: ____

## End-to-end scenario (AS-08)

### I-E2E-01

1. Peers connect (I-F1-01).
2. ULR/ULA and AIR/AIA relay (I-F3-01, I-F3-02).
3. Drop the HSS link; a ULR is answered 3002; `peer_down` and
   `realm_unreachable` alarms are raised and logged.
4. Restore the HSS link; alarms clear.
5. ULR/ULA relay resumes.

- Result: ____

Repeat per transport.

## After the pass

Fill the canonical [F7 report](F7.md) using the [template](template.md) with
placeholders only, including each external peer's implementation/build,
advertised capabilities, Tc/Tw,
OpenDSC version and commit, and the sign-off block. Never commit the
`interop-evidence/` directory or any capture.

## F1–F6 and end-to-end case traceability

The case IDs below are the local result-manifest contract. The source column
maps each case to the acceptance scenario in its owning feature specification
or increment. A case passes only when the expected wire behavior, privacy-safe
OpenDSC evidence, and any required independent endpoint observation agree.
Attach a verified header-only capture to every executed peer case; record
unsupported or unavailable cases as blocked, never passed or silently skipped.

| Case | Source acceptance | Procedure and expected result |
| --- | --- | --- |
| `I-F1-01` | F1 A1/A3/A4 | Connect configured MME and HSS; complete CER/CEA with expected identities/capabilities and success; observe two peer-up events. |
| `I-F1-02` | F1 A10/A20 | Keep peers responsive through watchdog intervals; verify DWR/DWA and healthy state without spurious down/retry. |
| `I-F1-03` | F1 A11 | Gracefully disconnect the MME; verify DPR/DPA success, close, and received/down events. |
| `I-F1-04` | F1 outbound-CEA identity-mismatch scenario | Return a CEA with the wrong Origin-Host; verify rejection, no peer-up, and retry scheduling. |
| `I-F1-05` | F1 A5 | Connect an unconfigured source and send CER; verify CEA 3010, close, admission-rejected event, and no peer-up. |
| `I-F1-06` | F1 A6 | Send CER from a configured address with only Origin-Host mismatched; verify CEA 3010 and identity-mismatch event. |
| `I-F1-07` | F1 A6 | Send CER from a configured address with only Origin-Realm mismatched; verify CEA 3010 and identity-mismatch event. |
| `I-F1-08` | F1 A7 | Connect inbound using the identity of an outbound-only peer; verify CEA 3010, close, and wrong-direction event. |
| `I-F1-09` | F1 A8 | Open a duplicate inbound connection; verify it is rejected without displacing the admitted connection or emitting down/up for the original. |
| `I-F1-10` | F1 A9 | Open inbound TCP without CER; verify timeout close and `capx_timeout` with inbound direction. |
| `I-F1-11` | F1 A9 | Connect outbound to a peer that withholds CEA; verify timeout close, outbound `capx_timeout`, and retry. |
| `I-F1-12` | F1 A10 | Withhold watchdog answers; verify DWR, suspect/down and close, with the specified outbound recovery behavior. |
| `I-F1-13` | F1 A11 | MME sends DPR with cause 0 (REBOOTING); verify DPA, close, logged cause, and role-appropriate retry. |
| `I-F1-14` | F1 A11 | MME sends DPR with cause 1 (BUSY); verify DPA, close, logged cause, and role-appropriate retry. |
| `I-F1-15` | F1 A11 | MME sends DPR with cause 2 (DO_NOT_WANT_TO_TALK_TO_YOU); verify DPA, close, logged cause, and role-appropriate retry. |
| `I-F1-16` | F1 A11 | HSS sends DPR with cause 0 (REBOOTING); verify DPA, close, logged cause, and role-appropriate retry. |
| `I-F1-17` | F1 A11 | HSS sends DPR with cause 1 (BUSY); verify DPA, close, logged cause, and role-appropriate retry. |
| `I-F1-18` | F1 A11 | HSS sends DPR with cause 2 (DO_NOT_WANT_TO_TALK_TO_YOU); verify DPA, close, logged cause, and role-appropriate retry. |
| `I-F1-19` | F1 A12 | Stop OpenDSC with multiple peers, including one silent peer; verify cause-2 DPRs start concurrently and each DPA deadline is bounded. |
| `I-F1-20` | F1 outbound-CEA identity-mismatch scenario | Return a CEA with the wrong Origin-Realm; verify rejection, no peer-up, and retry scheduling. |
| `I-F1-21` | F1 A2 | Refuse an outbound connection; verify connect-failed/reconnect-scheduled events and a retry within the configured Tc bounds. |
| `I-F1-22` | F1 A1/A3 | Accept an outbound OpenDSC connection; verify CER/CEA capabilities and the actual local source/Host-IP-Address. |
| `I-F3-01` | F3 AS-01 | Trigger ULR/ULA through MME → OpenDSC → HSS; verify success, preserved required AVPs/End-to-End, and selected/forwarded events. |
| `I-F3-02` | F3 AS-02 | Trigger AIR/AIA through MME → OpenDSC → HSS; verify result/correlation and preservation assertions at the trusted endpoint; persist no authentication payload. |
| `I-F4-01` | F4 AS-01–AS-03 | Collect the run's structured events; verify schema, required event references, and privacy filtering/masking. Confirm journald-only retention separately against host policy. |
| `I-F5-01` | F5 AS-01 | Hold a configured peer down through raise debounce, then restore it through stable-up debounce; verify peer-down and realm-unreachable alarms raise once and clear. |
| `I-F6-01` | F6 AS-03/AS-05, FR-002 | Send realm-only and direct-host requests; verify the configured precedence and that only the expected target receives each request. |
| `I-F6-02` | F6 AS-07 | Make all eligible HSS candidates unavailable; verify 3002 and a rejection/unreachable event, with no request delivered to an ineligible target. |
| `I-F6-03` | F6 AS-10, FR-023; RFC 6733 §5.5.4 | Fail the primary HSS connection; verify first T clear, alternate retry T set, End-to-End preserved, and only the permitted Hop-by-Hop change. |
| `I-F6-04` | F6 AS-11/AS-14, FR-003 | Use a direct Destination-Host peer that times out; verify no alternate retry and the specified bounded 3002 outcome. |
| `I-F6-05` | F6 AS-12, FR-003 | Return a direct-host Result-Code response; verify no alternate retry and that the answer is returned unchanged. |
| `I-F6-06` | F6 FR-003 | Fail a selected direct-host peer at connection setup; verify eligible matching route-pool fallback and the retry's T-flag/correlation behavior. |
| `I-E2E-01` | F7 AS-08 | In order, connect peers, relay ULR/ULA and AIR/AIA, take down/recover the HSS, verify alarm/log transitions, and confirm relay resumes. |

F2 governance is not a wire scenario: run its repository checks in the
ordinary CI/acceptance pipeline. For TCP and single-homed SCTP, record a
separate result per transport and mark unsupported combinations blocked.
TLS/DTLS and SCTP multihoming/path failover remain deferred.
