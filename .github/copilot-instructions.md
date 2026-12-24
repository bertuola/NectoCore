# Instructions for coding agents in the NectoCore repository

NectoCore is a 4G and 5G core on Erlang/OTP 29. Read `.specify/memory/constitution.md`
before any change; it is short and it decides what is allowed.

## Layout and layer rules

- `apps/core/`   platform applications (`necto_core`, `necto_mgmt`, `necto_web`, ...)
- `apps/stacks/` protocol stacks (`necto_diameter`, later `necto_gtpv2c`, ...)
- `apps/nf/`     network functions (`necto_dra`, later `necto_epdg`, ...)
- `nf` may call `stacks` and `core`; `stacks` only `core`; `core` neither.
- A network function never calls another function's modules.

## Change classes

- A **move** relocates or renames code without changing behaviour. Do not
  edit test logic in a move. Use `scripts/rename_modules.py` for renames and
  prove the move with `scripts/check_move.py <base-ref>`.
- Anything observable is a **behaviour** change: it needs a Spec Kit spec,
  tests written first, and every operator- or peer-visible change listed.
- Module renames never change event names, alarm types, metric names,
  configuration keys, REST paths, journal namespaces, unit names or anything
  a peer sees on the wire.

## Commands

- `scripts/check.sh` runs format, compile, xref and the tests for what changed.
- `scripts/check.sh full` runs everything.
- Finish every task as `docs/agent-loop.md` says: commit, push the working branch (`git push -u origin HEAD`), open the pull request (`gh pr create --fill`), run `scripts/ci_wait.sh`.
- Never merge, tag, push to `main`, force-push or delete branches; the maintainer does that.
- Do not create evidence files, pin files or parity reports unless a task
  explicitly asks for one.

## Scope of a session

Work only in the area named by the task (for example `apps/stacks/necto_diameter`).
If a change outside it seems necessary, stop and say so in the summary
instead of making it.

## Reference projects

The workspace contains other cores. They are **design references only**:
`open5gs`, `osmo-epdg`, `claudia-5gc`, `ellacore`. Never copy or closely
translate their code. `free5gc` is Apache-2.0: porting is allowed only with
its copyright notice kept and an entry added to `NOTICE`. The 3GPP and IETF
specifications are the source of truth.

## Style

- Erlang formatted with `erlfmt`; Elixir with `mix format`.
- Cite the specification and release in module docs for protocol behaviour.
- Supervision per application; no unsupervised processes.
- No NIFs other than OTP's `crypto` and `asn1`.

## Design documents
- `docs/design.md`: architecture, layer rules, resiliency, migration order (master copy).
- `docs/start-plan.md`: how M0–M2 were done, decisions taken, open follow-ups.
- `docs/inputs/`: one approved proposal per step; read the one named in the task.
When a task changes a decision recorded in `docs/design.md`, update that file in the same pull request.
