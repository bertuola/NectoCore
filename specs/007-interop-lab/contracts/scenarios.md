# F7 Local Synthetic Scenario Contract

Required acceptance scenarios use project-owned synthetic and loopback
Diameter peers. Cases assert protocol outcomes plus OpenDSC
event/alarm/routing behavior. They do not prove independent interoperability.
Optional external reports are recorded separately and are not CI or
acceptance prerequisites.

## Required scenario groups

| Group | Minimum wire behavior | Pass evidence |
|---|---|---|
| F1 capabilities/admission | Synthetic peers exchange CER/CEA with required identities and capabilities; duplicate/direction cases are exercised by local fixtures. | Test assertions for command, flags, correlation, CEA code and privacy-safe peer event. |
| F1 watchdog/disconnect | DWR/DWA remains healthy; DPR/DPA closes the selected peer without disrupting the other connected peer. | Captured command/flags/correlation; peer-up/watchdog/DPR/down events and bounded close outcome. |
| F1 unknown source | A source not configured for admission sends CER; OpenDSC responds with CEA 3010 and closes without peer-up. | Capture and `diameter.peer.admission_rejected` reason; no successful peer admission. |
| F3 ULR/ULA | Synthetic MME's ULR is relayed to the synthetic HSS and ULA is returned to the MME. | Test assertions for Result-Code, End-to-End correlation and routing events. |
| F3 AIR/AIA | Synthetic MME's AIR is relayed to the synthetic HSS and AIA is returned to the MME. | Test assertions; no authentication AVP payload enters a persisted trace. |
| F6 route precedence | Realm and Destination-Host cases select only the expected configured HSS endpoint according to F6 precedence. | Header capture, selected/forwarded events and observed response result. |
| F6 ineligible pool | With all configured eligible HSS targets unavailable, the MME receives 3002 and no target receives the request. | Header capture, rejection/unreachable events, and negative assertion at target endpoints. |
| F6 failover/T flag | First request is sent with T clear. After primary synthetic-peer transport failure, retry is sent to alternate with T set and the End-to-End identifier preserved; Hop-by-Hop may change. | Local wire/test assertions. For a direct Destination-Host, connection failure may enter the matching route pool; timeout and Result-Code do not trigger failover, per F6 FR-003. |
| End-to-end | Connect peers, relay ULR/ULA and AIR/AIA, remove/restore HSS availability, observe alarm/log transitions, and confirm relay resumes. | Ordered per-case evidence and one run result with transport and runtime details. |

## Ordinary CI

CI runs the repository's focused local synthetic and loopback tests, including:

- F1 configured-peer establishment, watchdog/disconnect when supported, and
  unknown-source rejection.
- F3 ULR/ULA and AIR/AIA.
- F6 route selection and alternate-HSS failover with T set.

No vendor environment, external endpoint, license or dedicated runner is
required.

## Optional external-profile coverage

An optional external run may use the mapped peer-evidence cases `I-F1-01` through
`I-F1-22`, `I-F3-01` and `I-F3-02`, `I-F4-01`, `I-F5-01`,
`I-F6-01` through `I-F6-06`, and `I-E2E-01`. The minimum CI run requires
`I-F1-01`, `I-F1-05`, `I-F3-01`, `I-F3-02`, `I-F6-01`, and `I-F6-03`.
Any additional case selected in a run must also pass for the run to pass.
`I-F2-01` is a repository-level governance gate, not a peer-evidence case:
run its build, test, documentation, and workflow checks in the repository
acceptance sequence rather than recording it as a passed lab scenario with no wire capture. These
coverage checks do not replace the required local synthetic test suite.
External-run provenance and external case completeness apply only to an
optional external report.

## Case result

Local test results are `passed` or `failed` and must include all applicable
wire and OpenDSC assertions. Optional external reports may use
`passed`, `failed`, `blocked`, or `not_run`; absence of external peers never
blocks local acceptance. Never infer a T flag, CEA code, or HSS delivery from
logs alone when the selected test requires wire evidence.
