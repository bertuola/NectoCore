# Interoperability

**Status:** F7's local lifecycle, six-case mandatory CI subset, selected F1
cases, F4/F5, all F6 cases and the end-to-end driver are implemented. All five
historical F1 TCP cases passed against a packaged dirty-worktree release; the
revised full pass remains incomplete and unsigned. See the report for results
and remaining cases.

- [Canonical F7 report](F7.md): current F7 run records, blockers, and sign-off.
- [Historical external MME/HSS report](mme-hss.md): prior per-feature and
  per-transport observations; not a substitute for the revised F7 acceptance.
- [F10 runtime-configuration report](f10-runtime-configuration.md): partial
  TCP/SCTP peer and targeted-removal evidence; route correlation and full SCTP
  acceptance remain outstanding.
- [F12 S6a/S6d proxy report](F12-s6a-proxy.md): independent interoperability
  remains blocked because no external S6a/S6d peer was available.
- [F12 acceptance evidence](F12-acceptance.md): focused checks, ordered
  acceptance blockers, and remaining gates.
- [F7 runbook](runbook.md): current supported subset and vendor-hook contract,
  with the historical F1–F6 procedure explicitly marked non-executable.
- [Template](template.md): reusable per-feature result and runbook case
  format for later independent verification.

The planned lab covers TCP and single-homed SCTP; current historical evidence
is partial TCP only, and the revised F7 acceptance run has not been recorded.
SCTP multihoming, path failover and TLS/DTLS are not verified. Project-owned
test peers are not independent interoperability evidence. Hostnames, addresses
and realms in committed documents are placeholders; captures and real
identifiers are never committed.
