# NectoCore Constitution

Version 1.0.0 · Ratified: on merge · Replaces the OpenDSC, NeXgenCore and
NeXgenDiameter constitutions for this repository

## Scope

NectoCore is an open-source 4G and 5G core on Erlang/OTP: one platform
(`necto_core` and its sibling Core applications), protocol stacks, and the
network functions that run on them, in one repository. The user plane
(UPF, SGW-U, PGW-U) lives in a separate repository and is out of scope here.

## Part A: Principles for the whole repository

### I. Three layers, one direction
`apps/nf` may call `apps/stacks` and `apps/core`; `apps/stacks` may call only
`apps/core`; `apps/core` calls neither. The build's xref layer check enforces
this, including dynamic calls with fixed module names and module names read
from configuration.

### II. Functions talk only through interfaces
A network function never calls another network function's modules. Functions
communicate through their 3GPP interfaces, via their stacks. Co-located
functions may use a stack's internal transport, which carries the same
messages with the same semantics.

### III. Hot standby by design
Every application declares in its manifest the redundancy modes it supports
(A, B, C) and a class for every table it owns (replicated, rebuildable,
local). Every function that holds sessions supports mode C. Restart
indicators seen by peers (GTPv2-C Recovery, PFCP Recovery Time Stamp,
Diameter Origin-State-Id) do not change on a takeover. Applies from C1 for
declarations and from R2 for replication.

### IV. Moved code first, new code second
Platform and stack code comes from OpenDSC by moving it. A new capability is
built only when a named consumer needs it, in a behaviour increment.

### V. Manifests are the contract
From C1 on, every event, alarm, metric, admission class, configuration
section, REST resource, backup item and replicated table is declared in the
owning application's manifest. Undeclared use fails the build.

### VI. Stable operator and peer contracts
Event names, alarm types, metric names, configuration keys, REST paths,
audit outcomes and anything a peer sees on the wire change only in a
behaviour increment that lists each change and its migration. Renaming
modules never changes these.

### VII. One door for management
From management v2 on, every action from REST, Server-Sent Events, CLI or web
goes through the operations API and is authorised and audited there.

### VIII. Privacy by construction
Subscriber identities, addresses and session IDs are never metric labels.
Logs, captures and traces redact them by default; clear identities need an
explicit grant. Topology hiding strips internal identities and trace context
towards untrusted peers.

### IX. Upgrade safety
Versions N and N+1 interoperate across the mate sync protocol, the deployment
document (migrations in both directions), replicated state records and all
data exchanged between mates. From R3 on, the mixed-version pair test is a
release gate.

### X. Core decides whether, applications decide how
Core measures load and health and decides admission. Applications answer in
their own protocol's terms (Diameter result codes, GTP causes, SBI problem
details, DOIC).

### XI. Four outcomes
Platform functions return success, failure, degraded or unavailable.
Unavailable is never reported as success.

### XII. OTP design, one failure domain
Supervision trees, explicit state, per-application supervisors and memory
limits. The BEAM is one failure domain: native code inside it is limited to
OTP's own `crypto` and `asn1`; any other native code runs in a separate OS
process or an external daemon.

### XIII. Standards traceability
Behaviour taken from a standard cites it by number and release (for example
3GPP TS 29.274 Rel-19, RFC 6733) in the module documentation. Where a
reference implementation disagrees with the specification, the specification
wins.

### XIV. Reference code rule
No code is copied or closely translated from GPL, AGPL or BSL projects
(open5gs, osmo-ePDG, ClaudIA 5GC, Ella Core and others). Apache-2.0 code may
be ported, keeping its copyright notice and listing it in `NOTICE`.

## Part B: Stack and function rules

### Diameter
Reuse OTP's `diameter` application for peers, transport and encoding. Relay,
proxy and edge roles are explicit configuration; screening, topology hiding
and AVP manipulation live in one edge layer. DOIC (RFC 7683, RFC 8581) is
implemented in the stack.

### Protocol stacks in general
A stack is a library that provides instances; a network function owns its
instances (identity, peers, transports, network context). Each stack's
Common Test suites run against both the external and the internal transport
with identical expected results. Each supported interface has synthetic
peers that run in CI without external systems.

### Network functions
Each function documents its interfaces, its redundancy modes and its state
classes in its own `README.md` and manifest.

## Platform constraints

Ubuntu 26.04.1 LTS, x86_64. Erlang/OTP 29. Elixir for management and web,
Phoenix LiveView, no Node.js toolchain. Apache-2.0 licence. Module and
application names use the `necto_` prefix.

## Change classes

Every pull request states its class in its title: `move:` or `feat:` / `fix:`.
When unsure, it is a behaviour change.

### Move
Relocating, renaming or splitting modules and applications, and adding a
registration behaviour that replaces a direct call with the same result.

Proof, all three:
1. The moved tests are unchanged apart from module and application names:
   `scripts/check_move.py <base>` passes with the rename map in
   `docs/rename-map.tsv`.
2. `scripts/check.sh full` passes.
3. The xref layer check passes.

No spec is needed. The pull request lists the ledger lines it closes.

### Behaviour
Anything an operator, a peer, an application or a test can observe.

Gates:
1. Spec Kit `specify`, `plan` and `tasks`; `analyze` before `implement`.
2. Tests written first and seen to fail.
3. Every operator- or peer-visible change listed in the spec (principle VI).
4. Operator documentation updated in the same pull request.

## Quality checks

On every pull request: `scripts/check.sh` (format, compile with
`warnings_as_errors`, xref with the layer check, EUnit and Common Test for the
touched applications and their dependents, `mix test` for touched Elixir
applications). Nightly: the full suite, Dialyzer, fuzzing.

Not gates: evidence files, protected or immutable tags, SBOMs, exact SHA
pins, parity runs per increment. The OpenDSC v1.0.0 baseline (526 cases) runs
once, at M4, and before the old repositories are archived.

## Governance

Amendments by pull request with the reason. Version numbers: major for a
removed or redefined principle, minor for a new principle or section, patch
for wording. Spec Kit `analyze` checks a feature only against the principles
that apply to its class and to features that already exist.
