# Optional F7 External-Evidence Data Model

This model applies only to optional external-peer evidence. Required F7
acceptance uses local synthetic/loopback tests. External reports must be
identified as optional or historical and must never be treated as a substitute
for local acceptance or as evidence that synthetic tests prove
interoperability.

## Entities

| Entity | Fields | Constraints |
|---|---|---|
| Peer implementation | `product`, `vendor`, `role` (`MME` or `HSS`), `product_build`, `diameter_stack_version` | For optional external runs, record observed versions without inference. Missing external metadata blocks only that optional report. |
| Lab run | `run_id`, `feature`, `started_at_utc`, `completed_at_utc`, `tier`, `transport`, `opendsc_version`, `commit`, `worktree_state`, `otp_version`, `rebar3_version`, `overall_status` | `run_id` is unique and never reused. Status and peer metadata describe the optional external run only. |
| Scenario result | `case_id`, `status`, `started_at_utc`, `completed_at_utc`, `expected`, `observed`, `log_event_refs`, `capture_refs`, `block_reason` | Status is `passed`, `failed`, `blocked`, or `not_run`. A pass requires the contract's wire and OpenDSC evidence. A blocked or not-run case has a nonempty reason and cannot contribute to acceptance as passed. |
| Capture artifact | `artifact_id`, `path_or_ci_uri`, `format`, `sha256`, `transport`, `capture_scope`, `snap_length`, `privacy_check` | Contains transport metadata and the Diameter common header only; contains no AVP payload. A failed/missing privacy check prevents use or upload. Local artifacts remain ignored; CI artifacts use synthetic identities and short retention. |
| Private lab configuration | MME/HSS endpoint addresses and identities, OpenDSC addresses, transport, vendor hook paths, license references | Used only by the optional external profile; resides only in operator-owned ignored configuration or CI secrets. Never copy values into tracked reports, manifests, or logs. |

## Relationships

- One feature run has one or more peer implementation records and scenario
  results.
- Each scenario result may reference multiple captures, but captures belong
  to exactly one run directory/artifact.
- F6 failover requires a primary and alternate HSS endpoint. The T-bit
  assertion is tied to the same scenario and transport evidence.
- A run result can be published to `docs/interop/<feature>.md` only after
  identifiers and evidence references are sanitized.

## State and invariants

1. A run starts as `running`, records preflight and tool/peer versions, then
   ends exactly once as `passed`, `failed`, or `blocked`.
2. Preflight failure ends the affected run as `blocked`; it does not produce
   passing scenario defaults.
3. Each started scenario ends as `passed`, `failed`, or `blocked`; scenarios
   not reached remain `not_run`.
4. Capture begins before connection/case traffic and stops on both success
   and failure. Cleanup only stops resources created by that run.
5. Captured bytes are truncated before AVP data. Any AVP bytes, private
   configuration, or sensitive marker in the capture/evidence pipeline
   invalidates the artifact.
6. Optional external-workflow uploads contain only allowlisted synthetic-data
   files. They do not gate ordinary CI or F7 acceptance.

## Scale

An optional external run can repeat mapped cases over TCP or SCTP when
available. Each run uses a distinct directory; no automatic deletion or reuse
of previous evidence is allowed. Ordinary CI runs local synthetic tests only.
