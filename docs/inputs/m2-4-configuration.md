# M2 step 4 — configuration, lifecycle, assembly (proposal)

Status: proposal for review. Change class: **Move** (tests unchanged), plus one
seam that keeps behaviour identical. Written 22 December 2026 from a read of
OpenDSC `19c65ec`. Module names below are the OpenDSC names; apply
`docs/rename-map.tsv` to get the current ones (step 3 renamed alarms, audit,
logging and observability modules).

## 1. What the code shows

The earlier plan (m1-registrations.md) said "config moves to core as a unit".
The code says otherwise. Of the ~19,800 lines in scope, most are the DRA's own
configuration model, not a platform service:

| Module | Lines | What it really is | Calls into Diameter/DRA code |
| --- | --- | --- | --- |
| `opendsc_config` | 5,680 | DRA configuration manager (peers, routes, DOIC, management views) | 8 modules: service, routing, registry, roles, screening, pseudonym_keys, sctp_params (+ alarm/audit/log, now core) |
| `opendsc_config_schema` | 4,328 | Schema of the DRA document | roles, sctp_params |
| `opendsc_config_store` | 2,295 | Versioned durable store; its documented fields are the Diameter file | doic_sequence_store (DOIC ledger) |
| `opendsc_config_migration` | 549 | Offline Diameter-global migration | none besides core |
| `opendsc_config_guard` | 561 | Fail-closed watchdog for warm changes; reads no config | **none** |
| `opendsc_config_credentials` | 394 | Pure management-user/token validation | **none** |
| `opendsc_lifecycle` | 891 | Readiness, liveness, drain, watchdog, in-flight accounting | `opendsc_config_schema:local_doic_bootstrap/…` (2 calls) |
| `opendsc_systemd` | 49 | sd_notify wrapper | **none** |
| `opendsc_backup` | 3,482 | Backup engine; archives the config store | config_store (9 calls), config (7), pseudonym (via M1 backup item) |
| `opendsc_assembly_*`, `opendsc_catalogue_coordinator` | 382 | Composition root: starts platform + Diameter as one tree | opendsc_app, opendsc_sup, opendsc_diameter_sup |

The reverse direction matters more. After step 3, modules **already in
`necto_core`** still call the DRA config manager (these are the temporary
exceptions allowed during M2):

| Core module (old name) | Calls |
| --- | --- |
| `opendsc_alarm_conditions` | `opendsc_config:identity_realm` (3) |
| `opendsc_alarm_sup` | `opendsc_config:alarm_history`, `identity_realm`, `runtime_config` |
| `opendsc_pseudonym_health` | `opendsc_config:snapshot` |
| `opendsc_audit` | `opendsc_config:audit_effect`, `authenticate`, `command_context`, `register_audit_permit`, `runtime_config`, `snapshot`; `opendsc_config_store:open_audit_sequence`, `reserve_audit_sequence` |
| `opendsc_log_policy` | `opendsc_config_schema:valid_identity` |
| `opendsc_trace` | `opendsc_config:observability_settings` |

These have to go by the end of M2 (core → nothing). Moving config into core
would hide them, not remove them.

## 2. Options

**A. Move everything into `necto_core` as planned.** One rename-and-move PR.
Core then contains the DRA document model and calls eight Diameter modules,
breaking the layer rule permanently. It would have to be undone in C1/C2.
Not recommended.

**B. Seam first, then move only the platform pieces (recommended).**

- 4a — **Seam.** New behaviour `necto_config_provider` in `necto_core` with
  exactly the callbacks the core modules use today (table above, ~12
  functions). The provider module comes from application env
  `necto_core.config_provider`, default `opendsc_config`. Core modules call
  `Provider:Fun(...)` instead of `opendsc_config:Fun(...)`. `opendsc_config`
  declares `-behaviour(necto_config_provider)`. The audit-sequence calls go
  through the same provider (`opendsc_config` forwards to its store).
  No behaviour change: same functions, same arguments, same process.
  Same pattern as the M1 backup-item behaviour.
- 4b — **Move the clean leaves** to `necto_core`: `opendsc_config_guard`,
  `opendsc_config_credentials`, `opendsc_systemd`, `opendsc_lifecycle`.
  The lifecycle's two `local_doic_bootstrap` calls go through the provider
  (one more callback). Rename per the usual map (`necto_config_guard`,
  `necto_credentials`, `necto_systemd`, `necto_lifecycle`).
- 4c — **Leave in `apps/opendsc`**: `opendsc_config`, `_schema`, `_store`,
  `_migration`, `opendsc_backup`, the assembly modules. They become the
  DRA's configuration and composition root and move with the DRA in C1.
  Extracting a generic versioned store and a generic backup engine is a
  **Behaviour** change for later (Spec Kit), not part of M2.

After B, the layer check should show **zero** core → opendsc calls except the
three exceptions already listed from M1 (removed by C2).

**C. Leave all of step 4 for C1.** Smallest effort now, but the core →
opendsc calls stay until C1 and the M2 exit check can't pass.

## 3. Proposed PRs (option B)

| PR | Content | Proof |
| --- | --- | --- |
| m2-4a-config-provider | behaviour + app env + call sites + `-behaviour` in opendsc_config | `scripts/check.sh full` green; `check_move.py` shows no test diffs; layer check lists the new provider calls as gone |
| m2-4b-platform-leaves | move four modules to `apps/core/necto_core`, rename map entries | `check.sh full` green; `check_move.py` clean apart from rename map |

## 4. Tests that need attention (known, not assertion changes)

- `management/test/core_boundary_test.exs`: the forbidden-name list
  (`opendsc_config_schema`, `opendsc_config_store`, …) stays valid because
  those modules stay in opendsc. Update only names that move in 4b, if any
  appear there.
- `test/config`, `test/lifecycle`: stay in root `test/` until M2 step 10.
- Any test that starts a fake config module must also set
  `necto_core.config_provider` if it replaces `opendsc_config`. Agent: list
  these before changing anything.

## 5. Instructions for the agent

1. Before editing, run xref to list every call from `apps/core/**` to
   `opendsc_config`, `opendsc_config_schema` and `opendsc_config_store`, and
   compare it with section 1. Stop and report if it differs.
2. Implement 4a only. Run `scripts/check.sh full`. Stop.
3. After review, implement 4b. Run `scripts/check.sh full`. Stop.
4. Don't change any test assertion. If a test needs a change beyond a renamed
   module or app-env setup, stop and report.
