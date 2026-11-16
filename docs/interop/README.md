# Interoperability

**Status:** F7 required acceptance is local synthetic/loopback tests plus
repository governance checks; no independent Diameter stack is required in
ordinary CI. External-peer reports and the manually dispatched workflow are
optional or historical evidence and do not determine acceptance.

- [F7 acceptance and optional external evidence](F7.md): local acceptance
  status and optional external run records.
- [Historical external MME/HSS report](mme-hss.md): prior per-feature and
  per-transport observations; not a substitute for the revised F7 acceptance.
- [F10 runtime-configuration report](f10-runtime-configuration.md): partial
  TCP/SCTP peer and targeted-removal evidence; route correlation and full SCTP
  acceptance remain outstanding.
- [F12 S6a/S6d proxy report](F12-s6a-proxy.md): optional external
  interoperability observations.
- [F12 acceptance evidence](F12-acceptance.md): focused checks, ordered
  acceptance blockers, and remaining gates.
- [F7 runbook](runbook.md): optional external-peer profile and vendor-hook
  contract.
- [Template](template.md): reusable per-feature result and runbook case
  format for later independent verification.

Required local synthetic/loopback tests do not establish independent
interoperability. The optional external profile covers TCP and single-homed
SCTP; historical external evidence is partial TCP only. SCTP multihoming, path
failover and TLS/DTLS are not verified. Hostnames, addresses and realms in
committed documents are placeholders; captures and real identifiers are
never committed.
