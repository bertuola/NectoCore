# Implementation Plan: F8 SCTP Transport

**Branch**: `main` | **Date**: 2026-11-09 | **Spec**: [spec.md](spec.md)

## Summary

Add SCTP, including two-address multihoming, as a per-peer transport beside
TCP, built on OTP `diameter_sctp`. Make both address sides mandatory for every
peer, add per-listener/per-peer device (VRF) binding, named SCTP parameter
sets, per-path alarms and events, and a startup consistency check.

## Technical Context

Erlang/OTP 29.1.2 (minimum patch 29.0.2) and rebar3 3.28.0. No new dependency.
New modules: `opendsc_sctp_transport` (wrapper plus path poller) and
`opendsc_sctp_params` (set validation and option mapping). Changed:
`opendsc_config` (schema, mandatory local side, listeners, sets),
`opendsc_service` (listeners, per-peer transport module), `opendsc_registry`
(admission by local address/device), alarm/event catalogues.
SCTP is not loadable on this host (`sctp` module not loaded, `sudo` needs a
password), so SCTP Common Test cases skip with a clear reason until
`modprobe sctp`; the netns/VRF group needs root. See [research.md](research.md).

## Constitution Check

- II reuse OTP: wraps `diameter_sctp`; no fork. Pass.
- IX alarms: `sctp_path_down`, `sctp_parameters_inconsistent` added to defs and
  `docs/operations/alarms.md`. Pass.
- X/XII docs: schema tables, catalogues and `docs/configuration.md` updated with
  code. Pass.
- XI tests: CT suites parameterised over tcp/sctp; coverage gate 80% retained;
  root netns group excluded from CI. Pass, with the SCTP-unavailable skip
  recorded as a risk.
- XIII increments: `docs/increments/F8.md` does not exist; create it from the
  spec as the first task. Pass after that task.
- XV/XVI: strict admission; only the allowlisted offending SCTP remote
  addresses required by FR-010 are added to rejection diagnostics. Pass.
- XVII interop: F8 locally accepted, interop pending until F7 resumes.

Post-design re-check: no new violations.

## Design and Risks

- Peer entry gains `transport`; `peer_options/1` emits all `ip`/`raddr`
  entries, `{unordered, true}`, SCTP socket options and `bind_to_device`.
- F10 owns dedicated inbound listener assignments: unassigned SCTP endpoints
  remain inactive spares, and only configurations requiring SCTP peers need
  SCTP availability. Warm assignment uses an existing spare and retains F10's
  admission and atomic-update guarantees (owner decision, 2026-11-16).
- A poller in the transport process reads per-address state each second.
- The two-second event/alarm deadline starts at the kernel-reported path state
  change (owner clarification, 2026-11-12). Measure physical-to-kernel detection
  separately; retain the existing default timers.
- Risks: polling resolution (R2); no SACK frequency (R3); breaking F1 change
  touches fixtures and tests; `bind_to_device` privileges (R5); SCTP
  unavailable locally.
- Breaking change migration: pre-F8 peer files are skipped entry by entry with a
  logged reason; the docs include a conversion note.

## Project Structure

```text
specs/008-sctp-transport/  plan.md research.md data-model.md quickstart.md contracts/
src/transport/             opendsc_sctp_transport.erl opendsc_sctp_params.erl
src/opendsc_config.erl     schema + validation
src/diameter/opendsc_service.erl  listeners, per-peer module
test/transport/            opendsc_sctp_SUITE.erl (tcp+sctp groups, netns group)
docs/                      configuration.md, operations/alarms.md, increments/F8.md
```
