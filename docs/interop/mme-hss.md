# External MME/HSS interoperability report

**Status:** TCP I-F1-01 through I-F1-05 passed against a packaged runtime
built from an uncommitted worktree. Full release and F7 interoperability
acceptance remain outstanding.

## Packaged TCP two-peer wire evidence on 2026-11-13

The Linux release built with OTP 29.1.2 from base `e2ea88d` plus uncommitted
worktree changes ran with isolated configuration and separate inbound TCP
listeners. A private capture snapshot records correlated CEA 2001 responses
to the configured MME and HSS CERs. Both remote identities and realms matched
their configurations, both CERs contained grouped S6a Application-Id 16777251
for Vendor-Id 10415, and both CEAs advertised the Relay Application-Id. The
snapshot also contains 20 matching successful MME DWR/DWA pairs and 12 HSS
pairs, each spanning more than 30 seconds.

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
