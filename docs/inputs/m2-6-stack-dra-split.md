# M2 step 6 — Diameter stack / DRA split (proposal)

Status: proposal for review. Change class: **Move**, plus one extraction that
keeps behaviour identical. Written 22 December 2026 from OpenDSC `19c65ec`
(module names are OpenDSC's; apply `docs/rename-map.tsv` for current ones)
and NeXgenDiameter's `diameter-source-inventory.md` (its xref edges match;
it proposed everything for one `nexgen_diameter` app and made no stack/DRA
distinction, so it gives no destinations).

## 1. The constraint that decides it

Layer rule: `necto_dra` may call `necto_diameter`; `necto_diameter` may call
only itself and core. So a module can go to the stack only if **nothing it
calls stays in the DRA**.

Applied to the code:

- `opendsc_registry` (peer registry, 4,089 lines) calls `opendsc_routing`,
  `opendsc_screening`, `opendsc_doic` and the config manager.
- `opendsc_sctp_transport`, `opendsc_transport`, `opendsc_socket` call
  `opendsc_registry`.
- `opendsc_service` (1,664 lines) calls the config manager ~35 times
  (`peer/0`, `peer_id/0`, `config/0`, …), `opendsc_routing` and `opendsc_registry`.
- `opendsc_diameter_cb` (3,276 lines) calls 24 modules: it *is* the relay.

So peer state, transport and the `diameter` service are, today, part of the
DRA. Moving them to the stack would require a design change (a peer/service
API that does not know about routes, screening or the DRA config), which is
**Behaviour** work, not a move.

**Proposal:** in M2 the stack is the **Diameter protocol library**: the
dictionaries, interface validation, the backend callback contract, the
RFC 7683 overload helpers, SCTP parameter sets and the capture codec.
Peer, transport and service stay in `necto_dra` and are promoted later, in
a stack increment done when the second Diameter function (the ePDG's AAA
side, SWm/S6b) needs a Diameter client. This is the start plan's rule for
step 8: doubtful modules go to the DRA first.

## 2. One extraction needed first (6a)

Two small helpers block otherwise-pure protocol modules:

| Helper | Defined in | Used by modules going to the stack |
| --- | --- | --- |
| `valid_identity/1` (+ its private `diameter_identity/2`) | `opendsc_config_schema` (also forwarded by `opendsc_config`) | `opendsc_doic` (6), `opendsc_slh_validation` (via config, 1) |
| `identity_key/1` (`ascii_lower/1`) | `opendsc_routing` | `opendsc_s6a_validation` (4), `opendsc_doic` (2) |

6a: new module `necto_diameter_identity` in the new stack app with
`valid/1` and `key/1`, **bodies copied exactly**. The old exported
functions stay and delegate to it, so every existing caller and test is
unchanged. The stack modules call `necto_diameter_identity` directly.

## 3. Destinations

### `apps/stacks/necto_diameter` (stack, new)

| Module(s) | Lines | Why it is stack | Calls after 6a |
| --- | --- | --- | --- |
| Generated dictionaries: `opendsc_s6a_r19`, `opendsc_s13_r19`, `opendsc_cx_r19`, `opendsc_sh_r19`, SLg/SLh, DOIC RFC 8581, `etsi`, `rfc4004_mip`, `rfc7683_oc`, `rfc7944`, `rfc8583` + `dia/*.dia` + the five `scripts/gen_*.escript` | ~19,000 generated | 3GPP/IETF dictionaries | each other |
| `opendsc_backend` | 62 | callback contract for hosted Diameter applications | none |
| `opendsc_cx_validation`, `_s6a_`, `_s13_`, `_sh_`, `_slg_`, `_slh_validation` | 4,242 | per-interface message validation (TS 29.272/.328/.229/.172/.173) | dictionaries, identity |
| `opendsc_doic`, `opendsc_doic_local` | 990 | pure RFC 7683 overload helpers | backend, identity |
| `opendsc_sctp_params` | 221 | SCTP parameter sets and socket options | none |
| `opendsc_capture_pcapng`, `_redactor`, `_cx`, `_sh` | 954 | Diameter capture codec: pcapng framing, AVP redaction, Cx/Sh AVP classification by dictionary grammar | dictionaries, each other |

None of these emits events or alarms, so the stack needs no catalogue yet.

### `apps/nf/necto_dra` (everything else, step M2.7)

Peer and transport (`opendsc_registry`, `_sctp_transport`, `_transport`,
`_socket`), service and relay (`opendsc_service`, `opendsc_diameter_cb`),
routing (`opendsc_routing`, `_roles`), `opendsc_screening`,
`opendsc_topology_hiding`, pseudonyms (`opendsc_pseudonym`, `_keys`,
`_store`, `_backup`), backends (`opendsc_backend_dispatch`, `_health`,
`_store`), DOIC sequence authority (`opendsc_doic_authority`, `_evidence`,
`_lock`, `_reservation`, `_sequence_owner`, `_sequence_store`, `_startup`,
`_tls`), `opendsc_capture` (capture service: quota, retention, reads DRA
config), config (`opendsc_config`, `_schema`, `_store`, `_migration`),
`opendsc_backup`, `opendsc_backup_item`, assembly, `opendsc_app`,
`opendsc_sup`, `opendsc_runtime_sup`, `opendsc_catalogue_compat`, the
`opendsc_diameter` app (Diameter-owned event/alarm catalogues), and the
`opendsc` facade (split in M2.7: platform calls to `necto_core`).

Correction to my earlier note: `opendsc_capture_cx` and `_sh` go to the
stack, not the DRA, because the redactor calls them.

## 4. Names

- Stack modules: `opendsc_` → `necto_diameter_` (e.g. `necto_diameter_s6a_validation`,
  `necto_diameter_doic`, `necto_diameter_capture_pcapng`).
- **Dictionary module names stay unchanged in M2** (`opendsc_s6a_r19`,
  `etsi`, `rfc7683_oc`, …). They are bootstrap values
  (`application_modules`) and appear in generated `.hrl` record names;
  renaming them is operator-visible. Only the files move.
- DRA modules in M2.7: `opendsc_` → `necto_dra_`.

## 5. Pull requests

| PR | Content | Proof |
| --- | --- | --- |
| m2-6a-identity | create `apps/stacks/necto_diameter` (empty app + `necto_diameter_identity`); old functions delegate | `check.sh full`; `check_move.py main` clean (existing identity tests now exercise the new module through the delegating functions) |
| m2-6b-dictionaries | move `dia/`, `generated/` and the generator scripts' output paths into the stack app; pre-hooks updated | `check.sh full`; generated files byte-identical (`sha256sum` before/after) |
| m2-6c-protocol | move the modules in the stack table, rename to `necto_diameter_*` | `check.sh full`; `check_move.py main`; layer check shows `necto_diameter` calling only itself, core and OTP |

The layer check from M2.5 must also cover `apps/stacks`: a stack module
calling anything in `apps/opendsc` is a violation. Add that in 6a.

## 6. Instructions for the agent

1. Before 6a, confirm with xref that the stack-table modules call only what
   section 3 says (after counting the two helpers). Stop and report any
   other edge.
2. Do one PR at a time; stop after each `scripts/check.sh full`.
3. Never change a test assertion. Tests stay in root `test/` until M2.8.
4. For 6b, record `sha256sum` of every generated file before the move and
   compare after.
