# F12 S6a/S6d Proxy Interoperability

**Optional external evidence:** Not run against an independent implementation.
The local interop environment file was present, but `OPENDSC_INTEROP_PEER` was
not configured and no independent S6a/S6d MME/HSS peer was connected to the
local Diameter listener. This does not block F12 acceptance. Project-owned
loopback peers are required synthetic protocol tests, not independent
interoperability evidence.

The local loopback coverage exercises authorized ULR/AIR proxy and relay
traffic, policy rejection, malformed requests and answers, no-retry behavior,
and bounded drain behavior. These tests use synthetic identities and AVPs;
they do not establish interoperability with a vendor stack or prove behavior
for an external transport.

No external product/version, transport configuration, independent command
matrix, peer logs, or synthetic-data exchange result is claimed. T037 is
optional external evidence; if run, record the independent implementation and
version, transport, command scenarios, and synthetic-data results.

Local tests now cover a deliberately narrow root-DRMP removal profile:
vendor ID 0/code 301 is permitted only for supported S6a/S6d request commands
whose production dictionary marks it optional. The profile rejects nested and
other AVP paths. Its loopback case verifies the audit event, a policy change
while a request is in flight, and local failure without forwarding or retry
when a modified request fails revalidation. This does not constitute
independent interoperability evidence or a general AVP-removal proof engine.

Other F12 blockers remain: complete Release 19 conditional AVP/value-domain
validation has not been established, and the complete ordered acceptance
sequence has not passed. External peer interoperability is optional. See
[F12 acceptance evidence](F12-acceptance.md).
