# ADR-0004: Disconnect cause on local stop

- Status: Accepted
- Date: 2026-11-02

## Context

When the application stops, connected Diameter peers must receive a DPR with a
defined Disconnect-Cause. The cause should describe an intentional local
shutdown without implying an error or peer rejection.

## Decision

Send `DO_NOT_WANT_TO_TALK_TO_YOU` (value 2) in the Disconnect-Cause AVP for each
connected peer during local shutdown. Continue to answer a received DPR with a
DPA and honor the cause supplied by the remote peer for logging/reconnect
behavior.

## Consequences

Peers can distinguish an intentional local stop from a reboot or protocol
error. The selected cause does not change the F1 retry behavior or the shared
bounded shutdown deadline. See the [F1 lifecycle requirements](https://github.com/bertuola/OpenDSC/blob/main/docs/increments/F1.md).
