# F10 peer transition contract

## Hard STOP: shared inbound listeners

**Historical limitation:** public `remove_transport/2` selects a configured
transport, not an accepted peer. Removing a shared listen Ref disconnects
unaffected peers; `disconnect_cb=ignore` cannot preserve them.

**B-INBOUND: resolved for the dedicated-endpoint topology.** On 2026-11-22
the user retained one endpoint per inbound peer but replaced preconfigured
spares with peer-local endpoints and added warm endpoint changes. The later
first-deployment decision removes the legacy migration requirement. The pinned standalone TCP/SCTP spike passes eight cases using stock transports
and documented operations; it is topology evidence, not by itself proof of the
production implementation. Peer-local endpoints and warm endpoint changes
are implemented and covered by the current Build-tier evidence in
[quickstart.md](../quickstart.md). Formal F10 acceptance remains pending
maintainer sign-off.

Sources and alternatives: [research R1](../research.md#r1-shared-inbound-removal-is-a-hard-stop).
No private peer functions/messages, accepted-socket injection, handcrafted
base messages, socket-close-as-DPR or global listener/service restart is
authorized.

## Dedicated listener endpoints

A listener endpoint is a peer-local operational definition, not an accepted
socket or a preallocated OS file descriptor. Each inbound peer defines:

| Field | Rule |
| --- | --- |
| `transport` | Existing supported TCP or SCTP; no TLS activation |
| `local_address` / `local_addresses` | TCP one address; SCTP existing multihoming rules |
| `local_port` | Required integer 1-65535 |
| `bind_device` | Optional existing device binding |

Reject overlapping binds for one transport, including wildcard/address-set
overlap; sharing a numeric port between TCP and SCTP is not itself a conflict.
Check remote-address/identity/realm rules and **at most one inbound peer per
endpoint** across the complete candidate, including disabled peers.
Outbound `local_port` is required and permits 0 for an ephemeral source port;
outbound `port` remains the remote destination port. SCTP parameter sets are
resolved for that peer's transport, not silently merged across peers.

For example, the following uses the required initial F10 schema version:

<!-- example: illustrative; schema 1 is required for the initial supported F10 release -->
```json
{
  "schema_version": 1,
  "peers": [
    {
      "id": "mme", "diameter_host": "mme.example.net",
      "diameter_realm": "example.net", "direction": "inbound",
      "address": "192.0.2.20", "local_address": "192.0.2.10",
      "local_port": 3868
    },
    {
      "id": "hss", "diameter_host": "hss.example.net",
      "diameter_realm": "example.net", "direction": "outbound",
      "address": "192.0.2.30", "port": 3868,
      "local_address": "192.0.2.10", "local_port": 0
    }
  ],
  "roles": [], "partners": [], "backends": []
}
```

A configured endpoint is **not an OS port reservation** while not installed;
another process can occupy the port.
Preparation checks resource availability, and apply confirms actual local
startup. Bind failure must reject/compensate, never mean installed success.
Adding a peer creates its listen Ref; removing it retires/joins that Ref and
frees the assignment.
Disabling a configured peer retains its endpoint assignment but retires its
peer-specific transport and blocks admission; re-enabling recreates the
transport. Existing connected owners are shut down through the OTP Diameter
service (including its DPR/DPA exchange), not by manually closing sockets or
implementing a second peer FSM.
Changing local addresses or port is a warm replacement. Conflicting endpoint
definitions reject the whole candidate before warm effects.

Each assigned endpoint has one listen Ref and one expected peer definition
revision. That Ref may still have several pending/duplicate accepted owners;
all must satisfy the *same* configured peer's admission rules. Existing
registry uniqueness prevents multiple usable connections. Removing the Ref
may close those pending attempts but cannot disconnect a different configured
peer. Same-source-IP peers remain valid on different destination endpoints;
neither IP uniqueness nor early CER parsing is required.

## Initial deployment

Provision peer-local endpoints directly. There is no required import of the
development listener catalogue or automatic conversion of older definitions.
Reject missing endpoint fields, old-only identity fields, `listener_id`,
unversioned documents and unsupported schema numbers without modifying their
source.

## Ownership and stage preparation

`opendsc_config` serializes desired changes and inverse records.
`opendsc_service` executes targeted public operations and owns Ref inventory.
`opendsc_registry` serializes actual owner/endpoint/admission state through
its public synchronous API, retaining private ETS. No test/operator reads ETS.

Before `add_transport`, register candidate/change/revision staging information.
Existing custom transport start associates owner/ref/peer synchronously.
Because callbacks can run before `add_transport` returns its Ref, use the
prepared change/revision carried with existing internal peer metadata to
correlate early owners; do not depend on a late up event to establish trust.
Public private transport-option tagging can supplement event correlation,
but may not replace exact owner/ref identity.

## Desired versus actual

An outbound desired peer owns its connect Ref; an inbound desired peer owns
the listen Ref for its peer-local dedicated endpoint. Desired endpoints are
configuration; current refs/owners remain network-driven state.
The service owns the endpoint-to-Ref inventory, the registry owns owner
admission, and the manager owns desired assignments and action ordering.
No accept broker or per-accepted-socket Diameter Ref is introduced.

`{ok,Ref}` from add means installed, not authenticated/connected. Live
capabilities/watchdog eligibility remains separate. Failed socket startup
must be surfaced through confirmed action/resource outcome rather than
mislabelled as successful connection; normal remote unavailability is not
itself invalid configuration.

Preserve registry-owned one-connection policy and `restrict_connections=false`.
New candidate-only owners are default-denied for application dispatch in
both ingress callbacks and outgoing pick/prepare paths until commit. Keep
mandatory protocol errors; never forward their payloads to a forbidden target.
Staged base protocol remains owned by OTP.

## Action and inverse records

| Action | Completion evidence | Compensation |
| --- | --- | --- |
| Install outbound transport | Exact Ref and installed config plus checked local startup outcome | Remove that Ref and join its terminal owners |
| Remove established outbound transport | Cause-2 DPR/DPA or DPA deadline, transport retirement and terminal join | Re-add full prior transport parameters; fresh Ref/owner |
| Replace outbound definition | Old retired/joined, then new installed; no overlapping usable bindings | Remove new, then restore old desired parameters |
| Add inbound definition on free endpoint | Exclusive staged assignment, exact new listen Ref and checked local startup | Remove/join that Ref and release staged assignment |
| Remove established inbound peer | Exact dedicated Ref removed; cause-2 DPR/DPA or deadline and all owned processes joined | Re-add prior endpoint/peer/options under a fresh Ref |
| Replace/reassign inbound definition | Old Ref fully retired/joined, new Ref installed on prepared endpoint; no usable overlap | Remove/join new Ref, then restore old endpoint and full parameters |

For swaps or multi-peer reassignment, retire/join all conflicting old refs
before installing new refs. The deterministic inverse order removes new refs
before restoring old assignments. Never stop an unchanged listener to free
capacity. Preserve endpoint ID, peer revision, complete effective transport
options and action identity in every intent/inverse record.

Use `diameter:add_transport/2` and `diameter:remove_transport/2` only at their
documented transport granularity. For established OKAY connections invoke the
existing disconnect callback `{dpr,[{cause,goaway},{timeout,DpaTimeout}]}`:
RFC 6733 sections 5.4.2-5.4.5. Missing DPA reaches the existing bound and
terminates; non-open candidates need not send DPR.

Removal return `ok` is not a terminal join. Check inventory, exact owned
process/connection termination and public events within a monotonic deadline.
A single down event is insufficient, particularly for not-yet-OKAY owners.
Record intent before effects and completion immediately after known success.
An unresolved operation that can still mutate transports after compensation
cannot be reported rolled_back; fence and fail-closed.

## Commit and request consistency

All required warm actions precede the one snapshot put. Registry may hold
old and candidate bindings, but eligibility compares the request's captured
definition revision and live owner. No second activation call after the put
may be needed for coherent interpretation.

Removing/replacing a peer may temporarily reduce that peer's availability.
Old requests keep old route/revision decisions and may fail if its old
connection disappears; they never retarget the replacement under the same ID.
Unchanged peers must remain usable. Candidate/retired/unknown owners are not
made eligible just because their public watchdog reports OKAY.

## Failure and fatal restoration

Reverse completed actions, remove added refs, restore prior desired params,
and verify the old committed version/transport intent. Do not expect old
socket IDs, live connections or in-flight work to be resurrected.

If restoration cannot be established, including an unknown late side effect,
fence application processing and use the independent lifecycle guard to
stop the node within a tested bound. Do not restart only the manager into
an old durable file and claim recovery. Ordinary global service shutdown is
only part of actual fatal/node stop, never a routine warm operation.

## Required proofs before production integration

- Standalone topology proof **passed**: shared-ref removal disconnects both;
  dedicated refs isolate removal for TCP and SCTP with cause-2 DPR/DPA and
  no-DPA deadline, unchanged Ref/application traffic, same-IP identities,
  endpoint reuse with a fresh Ref, and wrong-endpoint identity rejection.
  The spike is not the manager or production admission/compensation.
- Production TCP and SCTP: free endpoint activation, every accepted/pending
  owner joined, duplicate admission, SCTP multihoming/parameter sets, bind
  failure, endpoint swaps/reuse, and rollback validation.
- Two outbound peers: remove one, cause-2 DPR/DPA and no-DPA deadline, no
  service stop/unaffected-peer disconnect.
- New owner before up-event delivery; valid application requests before
  commit, after commit, during compensation and after a rejected candidate.
- Same-ID definition replacement, old request pinned across commit, no
  overlapping usable connections and no forbidden-target forwarding.
- Each warm action fails after earlier actions succeeded; inverse records,
  exact previous contents/version, fresh restored refs and no applied success.
- Late/duplicate events and delayed action results cannot mutate a new
  generation or falsely complete an old one.
- Disposable node: failed inverse/authority death gates traffic and exits
  nonzero within the guarded shutdown bound, including stalled shutdown.
