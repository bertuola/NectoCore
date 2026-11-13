# F11 lifecycle interoperability report

**Status:** Not run. No independent peer, version, or lab result is claimed.

F11 acceptance requires two independent checks against the F7
interoperability environment:

1. **Shutdown/drain:** Record the independent Diameter implementation and
   version. Verify that new work is refused after shutdown begins, an answer
   completed before the drain deadline is preserved, a request still pending
   at the deadline receives 3002, and cause-2 DPR/DPA handling completes
   within the configured aggregate bound.
2. **Upgrade/rollback:** Record old and new release identities, schema
   migration, and the independent environment. Capture the canonical
   pre-upgrade configuration identity, upgrade and observe readiness, then
   roll back and compare the active release and configuration to the exact
   captured values.

The local `opendsc_release_SUITE` exercises migration failure, startup
failure, successful readiness, external-file mapping preservation, and
rollback against synthetic systemd and CLI fixtures. It is not independent
Diameter interoperability evidence. The systemd-host smoke test and F10
acceptance also remain open.

| Scenario | Peer and version | Release/config identity | Result | Evidence |
|---|---|---|---|---|
| Shutdown and drain | Not run | Not captured | Pending | Not available |
| Upgrade and rollback | Not run | Not captured | Pending | Not available |
