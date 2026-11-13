# F10 runtime-configuration interoperability report

**Status: Partial; F10 acceptance remains open and the feature is not
deployable.** This report records a source-tree run against the external MME
and HSS peers. It does not claim successful request/route correlation or
complete SCTP interoperability.

- External MME: CER `Product-Name` `HpeAnwMME`, Vendor-Id 35805; exact
  implementation version/build was not captured.
- External HSS: CER `Product-Name` `HpeAnwHSS`, Vendor-Id 35805; exact
  implementation version/build was not captured.
- OpenDSC: version `0.1.0`, base revision
  `c3b211eb3ceba0ef2cbaf11001127bd47215c5a1` plus uncommitted worktree
  changes; this was not a release validation.
- Date: 2026-11-12.
- Topology: external peers connected inbound to separate OpenDSC listener
  endpoints, MME on port 3868 and HSS on port 3869, for TCP and SCTP runs.
  Real IP addresses, Diameter hostnames/realms and private configuration
  remain only in ignored local test artifacts.
- Exact advertised application capabilities, external timer settings and
  terminal command transcript were not retained.

## Results

| F10 check | TCP | SCTP |
| --- | --- | --- |
| External peer admission | Pass: MME and HSS became usable | Partial: HSS became usable; MME did not |
| Targeted HSS removal and re-add | Pass: apply persisted version 2, emitted cause-2 DPR without DPA timeout, kept MME connected; re-add persisted version 3 and HSS reconnected | Not verified as a peer pair |
| ULR/ULA correlated to F10 route events | Not verified | Not verified |

During the TCP run, the user reported a successful ULR/ULA after HSS
re-addition. The F10 log contained no matching `diameter.routing.selected` or
`diameter.routing.forwarded` events, so the transaction cannot be attributed
to this runtime and does not establish route activation. No application
payload was retained. A header-only capture attempt was blocked by host
permissions.

## Outstanding evidence

T070 remains open until the external implementation versions/builds and exact
commands are recorded, a ULR/ULA is correlated with F10 routing events, and
both SCTP peers complete the required route/removal exercise. Captures or
private configuration must not be added to the repository. See the
[interop runbook](runbook.md) for the required wire/log pass criteria and the
[F10 quickstart](https://github.com/bertuola/OpenDSC/blob/main/specs/010-runtime-configuration/quickstart.md) for the
ordered acceptance evidence.

On 2026-11-12, a fresh private schema-2 TCP seed with explicit listener
assignments passed bootstrap, operational-document validation (two peers, one
route, zero skipped entries and compiler diagnostics), and secure-path
validation. A bounded source-tree launch request was denied by the execution
environment; noninteractive sudo was also unavailable. No process, traffic or
capture resulted, so these checks do not change the partial results above.
