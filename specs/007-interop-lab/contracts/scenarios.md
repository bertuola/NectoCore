# F7 Independent Scenario Contract

The commercial EPC's MME and HSS are the independent endpoints. Cases use
their own Diameter implementation. The full local profile runs TCP and, when
F8 prerequisites hold, single-homed SCTP. CI runs only the supported,
non-root TCP subset. Each case must record expected and observed behavior,
OpenDSC event/alarm/routing references, and a verified header-only capture.

## Required scenario groups

| Group | Minimum wire behavior | Pass evidence |
|---|---|---|
| F1 capabilities/admission | Configured peers exchange CER/CEA successfully with required identities and capabilities; duplicate/direction cases from F1 are included where the commercial stack can drive them. | Captured command, flags, and correlation header; result manifest with observed CEA code and privacy-safe peer event. |
| F1 watchdog/disconnect | DWR/DWA remains healthy; DPR/DPA closes the selected peer without disrupting the other connected peer. | Captured command/flags/correlation; peer-up/watchdog/DPR/down events and bounded close outcome. |
| F1 unknown source | A source not configured for admission sends CER; OpenDSC responds with CEA 3010 and closes without peer-up. | Capture and `diameter.peer.admission_rejected` reason; no successful peer admission. |
| F3 ULR/ULA | MME's ULR is relayed to the HSS and ULA is returned to the MME. | Header capture plus sanitized test observation of Result-Code/End-to-End correlation and routing events. |
| F3 AIR/AIA | MME's AIR is relayed to the HSS and AIA is returned to the MME. | Header capture plus sanitized test observation; no authentication AVP payload enters a persisted trace. |
| F6 route precedence | Realm and Destination-Host cases select only the expected configured HSS endpoint according to F6 precedence. | Header capture, selected/forwarded events and observed response result. |
| F6 ineligible pool | With all configured eligible HSS targets unavailable, the MME receives 3002 and no target receives the request. | Header capture, rejection/unreachable events, and negative assertion at target endpoints. |
| F6 failover/T flag | First request is sent with T clear. After primary HSS transport failure, retry is sent to alternate HSS with T set and the End-to-End identifier preserved; Hop-by-Hop may change. | Captures from both legs and sanitized header assertion. For a direct Destination-Host, connection failure may enter the matching route pool; timeout and Result-Code do not trigger failover, per F6 FR-003. |
| End-to-end | Connect peers, relay ULR/ULA and AIR/AIA, remove/restore HSS availability, observe alarm/log transitions, and confirm relay resumes. | Ordered per-case evidence and one run result with transport and runtime details. |

## CI subset

CI includes the scenarios in the table that the commercial EPC images can run
without root, at minimum:

- F1 configured-peer establishment, watchdog/disconnect when supported, and
  unknown-source rejection.
- F3 ULR/ULA and AIR/AIA.
- F6 route selection and alternate-HSS failover with T set.

The primary and alternate HSS must be separate eligible endpoints. If the
vendor environment cannot induce a deterministic primary failure or
observe the T-bit retry, failover is `blocked`, not `passed`. Missing
vendor automation can be tolerated for local manual tests only; CI cases must
be noninteractive.

## Required run coverage

The local run requires the mapped peer-evidence cases `I-F1-01` through
`I-F1-22`, `I-F3-01` and `I-F3-02`, `I-F4-01`, `I-F5-01`,
`I-F6-01` through `I-F6-06`, and `I-E2E-01`. The minimum CI run requires
`I-F1-01`, `I-F1-05`, `I-F3-01`, `I-F3-02`, `I-F6-01`, and `I-F6-03`.
Any additional case selected in a run must also pass for the run to pass.
`I-F2-01` is a repository-level governance gate, not a peer-evidence case:
run its build, test, documentation, and workflow checks in the repository
acceptance sequence rather than recording it as a passed lab scenario with no wire capture. These
coverage checks do not replace case evidence or feature-report validation.
F4 scenario validation and event binding are implemented, as are strict
per-case peer/configuration snapshots. Independent commercial-run provenance,
full scenario-driver coverage, and final report acceptance remain gated; an
overall passing result is unavailable until those gates and all required
independent cases pass.

## Case result

Each result is `passed`, `failed`, `blocked`, or `not_run`. `passed` requires
all applicable wire, OpenDSC and evidence assertions. `blocked` includes
missing commercial test capability, licenses, runner support or capture
verification. Never infer a T flag, CEA code, or HSS delivery from logs alone
when the case requires capture evidence.
