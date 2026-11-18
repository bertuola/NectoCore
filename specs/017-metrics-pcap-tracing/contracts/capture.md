# Capture Provider and Artifact Contract

## Management operations

The existing F15 operations remain the only external entry points:

- `POST /v1/captures` starts one capture.
- `DELETE /v1/captures/{capture_id}` stops the authorized active capture.

Both use the existing HTTPS authentication, role checks and synchronized
audit boundary. The provider is authoritative for capture ID, owner, peer,
masking mode, expiry and lifecycle state. Request fields cannot spoof owner
or permission. Operators may start masked captures and stop only their own
masked capture; administrators may request unmasked subscriber capture and
stop any active capture.

The successful request/result schemas are added to the existing F15 OpenAPI
document only after the F17 provider API is implemented. Requests select a
configured `peer_id`, `masking_mode` and finite duration. Masked duration
defaults to 60,000 ms and is bounded to 1..300,000 ms. Unmasked duration is
explicit and bounded to 1,000..300,000 ms. A second active capture returns a
conflict. A start without valid finite quota returns an explicit unavailable
or capacity problem; it does not create a file.

Starting an unmasked capture requires an administrator and audit admission
before opening a file. If audit admission fails, no capture starts. Capture
completion, expiry, redaction failure, writer failure or quota exhaustion is
reported as a bounded provider result and structured event, never as success
when the artifact is incomplete.

## Storage and retention

Artifacts are local pcapng plus protected sidecar metadata in a configured
absolute directory owned by the service account (directory `0700`, files
`0600`). No management download endpoint is added. Only authorized host
operators can read files. The API does not expose host paths.

The quota is a required finite positive `capture_storage_quota_bytes`, with
no default. All pcapng, sidecar, temporary and active bytes count. The writer
checks the prospective exact size before each durable write. It rejects new
starts when full and never deletes unexpired captures to make space. An active
capture stops before a write crosses quota. Retention defaults to 86,400,000
ms after completion and is capped at 604,800,000 ms. Expired-file deletion
failure remains visible and does not release accounted quota.

On restart, absolute expiry/completion/retention timestamps are reloaded.
An active record is failed immediately; its incomplete artifact is removed,
never resumed or presented as complete. A failed removal remains accounted
against the quota and is reported. Startup and periodic cleanup remove expired
completed artifacts and report failures.

## File format and safety

The artifact is pcapng and contains synthetic IPv4 frames with documentation
addresses (`192.0.2.1` and `192.0.2.2`), synthetic client/server ports
40000/3868, and TCP or SCTP framing matching the configured peer transport.
For SCTP, use cleartext PPID 46, stream zero, unordered DATA chunks and a
valid CRC32c checksum. Packet comments may contain only sequence,
direction, configured peer ID and redaction status. No actual host, IP, port
or AVP value is copied into a synthetic header or comment. Validate the output
with Wireshark/tshark's native Diameter dissector.

The callback's raw packet is transient. Before the writer accepts a record,
the core must decode it with the active dictionary, recursively redact
classified sensitive AVPs, and re-encode it. Authentication material is
zeroed to same-length bytes in every mode. Masked mode also redacts subscriber
identifiers, subscriber profile, UE network and location data; unmasked mode
relaxes only subscriber-identifier masking. Session-Id may remain in the
capture per project-plan section 9.10. An unknown AVP, unsupported
dictionary, malformed message, unavailable sensitivity classification or
encode failure stops capture; the offending packet is never written.

F14 topology hiding is applied before recording an egress message. Captured
ingress records represent the message as received from the selected peer.
Capture does not change the live Diameter message or routing outcome.
