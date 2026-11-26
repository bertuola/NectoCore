# F10 core configuration API contract

**Normative contract; feature acceptance remains pending.** The approved
[dedicated-endpoint design](peer-transitions.md#dedicated-listener-endpoints)
resolves the topology blocker, not full production acceptance.
The per-peer endpoint revision is partially implemented; acceptance is pending.
No new REST/CLI or remote endpoint is required.

## Authority and types

`opendsc_config` is the registered `gen_server` and sole write authority.
Its existing pure bootstrap/identity/schema functions remain documented public
facades; operational decode/read functions deliberately gain strict F10
semantics. No legacy permissive loading path may remain the startup authority.

Peer-local endpoint validation needs no bootstrap listener reference. The
initial deployment does not migrate unversioned or pre-release formats except
for Constitution VII's explicit offline Diameter-global preparation;
a document is accepted based on the released schema and validation rules,
not on an unverifiable claim about where it originated.
File/API validation shares the extracted schema module. Pure decoding
functions do not apply changes or replace the version-checked mutation APIs.

| Proposed function | Contract |
| --- | --- |
| `snapshot/0` | Return the single immutable committed snapshot; explicit not_ready before first commit |
| `status/0` | Active version/source, latest acknowledged persistence, pending obligations and bounded phase/outcome |
| `history/0` | Newest N version summaries, persistence progress and separate LKG availability |
| `export/1` | Protected canonical document for an available applied version; no live state or secrets |
| audited apply | Complete document replacement, not an implicit patch; carries attributable actor/context and expected version |
| audited update | Manager-owned, version-checked operation with candidate validation and audit admission; `{set_peer_enabled, PeerId, Boolean}` changes one peer's persisted administrative state without removing its configuration |
| audited rollback | Revalidate retained contents/resources and apply as a new version with attributable actor/context and expected version |

## Audited mutation boundary

### Offline Diameter-global preparation

Constitution 8.0.0 VII permits only verified schema-1 input lacking `global`,
with complete operator-supplied JSON globals. This is not a legacy-schema
import. The single typed core command authenticates against the source's
existing administrator authority and uses the existing native audit owner.
Empty authority, disabled/revoked credentials and non-administrators cannot
prepare output. No administrator-provisioning path is introduced.

The operator stops the source node and executes the command in explicit
maintenance mode under `opendsc.service`, retaining its fixed trusted native
audit identity. The maintenance process starts no Diameter service, publishes
no request snapshot and admits no runtime configuration operations. It
synchronizes audit admission before any output-tree effect, rechecks the
verified source before publication, and preserves original configuration,
history and last-known-good bytes. The source native journal and sequence
counter necessarily advance; this audit-state change is explicitly approved.
Reserve the terminal sequence before copying the counter into the new tree.
Success requires a synchronized outcome. An uncertain effect/outcome is not
cancellation or permission to activate output or automatically retry it.

### Runtime commands

**Partially implemented; acceptance remains pending.** The Erlang core owns one typed
configuration command boundary for local callers and the REST/CLI adapters.
It authenticates using the existing management credentials, derives the actor
and role from current authority, and uses the existing `opendsc_audit` owner
for synchronized intent and outcome. The core does not depend on Elixir.
An actor map, role, source, effect callback or audit receipt supplied by a
caller is not proof of authentication or admission. A local command accepts
credentials through a protected channel, without exposing them in arguments
visible to untrusted processes, logs, status reports or audit records.

Provision the first enabled administrator and its active credential record in
the protected fresh seed before starting the node, using the
[credential record format](../data-model.md#operational-document). An empty management
authority may start but is read-only: it does not permit configuration
mutations, an unauthenticated first-administrator operation or an invented
system actor. The existing `provision_administrator/2` bypass must be removed
or made incapable of mutation. Provisioning is not exposed as an unauthenticated
REST or local runtime command. Recovery from an empty authority requires
secure offline reprovisioning of a fresh installation or restoring an
authorized backup by the existing recovery procedure, not automatic replacement
or deletion of existing state. Provisioning is outside the runtime command
boundary; its attribution and access controls are the deployment operator's
responsibility, not an internally audited operation.

The core starts or activates its supervised native audit owner independently
of the Elixir application when an audited command is needed. Activation and
recovery must complete before admission; unavailable audit leaves mutation
unavailable, not unaudited. Do not hold the configuration manager while
activation obtains bootstrap state.

1. Authenticate the caller and derive bounded, trusted source metadata at
   the interface boundary. Record a local-origin marker when no network
   source address exists; never invent an IP address. Determine the operation,
   target and expected version from the typed request. Reject unsupported
   operations; never accept arbitrary provider functions from a request.
2. The core audit owner synchronizes an intent using the authenticated actor,
   role, action, target, source and correlation ID before any configuration
   or transport effect. Extend the existing audit envelope and allowlist as
   needed to carry constitution XXI fields, synchronized timestamp and
   detectable sequence, without breaking retained audit records.
3. Only after synchronized intent, the audit owner registers a short-lived,
   single-use authorization with `opendsc_config`. Registration is accepted
   only from the current supervised audit owner for a typed, authenticated
   command, not from its generic public callback API. Bind it to the audit
   operation ID, authenticated identity, action, expected version and exact
   request digest. A failed registration admits no effect.
4. The owner invokes the manager through its effect worker with that
   authorization. The manager consumes it atomically, rejects missing,
   expired, reused or mismatched authorizations, rechecks current authority
   and expected version at execution, and only then prepares/applies the
   mutation. The manager never synchronously calls the busy audit owner
   while its effect is running. Owner loss invalidates unused authorizations.
5. The audit owner synchronizes the outcome before reporting a definite
   result. If outcome synchronization or an already-submitted effect times
   out, return an explicit uncertain outcome and preserve existing pending
   reconciliation; never claim the effect was cancelled or replay it.

The local `command/2,3` path implements synchronized intent/outcome,
manager-bound one-use permits, operation-ID binding, actor reauthentication,
request digests and deadline-bounded registration. Management resource
mutations use the same native provider command path; adapters do not open a
second audit transaction. Actorless `apply/2`, `update/3`, `rollback/2` and
runtime provisioning remain blocked. Focused audit-boundary CT, core EUnit and
management ExUnit cover expiry, current-authority recheck, owner loss, privacy
and uncertain outcomes. The full F10 fast tier and remaining cross-feature
fixture acceptance are still open under T121/T128.

Existing actorless `apply/2` and `rollback/2` and direct manager messages
must not provide an alternative mutation path; remove or adapt their
callers. Actor-bearing `update/3` and `rollback/3` alone do not prove audit
admission. Authentication and authorization failures, including local ones,
use the audited denial path; an unavailable audit owner refuses mutation
without changing version or transports. No duplicate audit transaction is
created by the REST/CLI adapter around this core configuration command.
The [F15 operation inventory](../../015-management-api-cli/contracts/operations.md)
defines the role required for each supported resource change. Local commands
use the same effective-change rules: a complete apply touching multiple
resources requires permission for every effective change, and an operator
rollback may not change credential authority. Authorization uses the current
authority, not the authority in a rollback target.

The interface boundary does not accept a claimed internal PID or receipt.
The BEAM node and its privileged in-process code are trusted; this contract
does not claim that arbitrary code execution inside the VM is sandboxed.
Protect distributed Erlang and interactive node access under their existing
security controls. Audit records follow constitution XXI and exclude secrets,
raw candidates and request digests.

For each newly written record, the source is the address observed at the
trusted network boundary, or an explicit local-origin marker where no address
exists. The target identifies the affected configuration or credential object
without embedding its contents. Authentication failures use an unknown actor
and no authenticated role, never an identity claimed by the caller.
Within a node, newly written records have positive sequence numbers allocated
in increasing consecutive order; a failed write may consume a number and
leave a detectable gap. Recovery preserves the high-water mark so numbers are
not reused after restart and missing numbers are detectable. When the sequence
cannot be recovered reliably, audit admission fails closed. Retained older
records without these fields remain readable as historical records; missing
fields are not fabricated and continuity across that boundary is not claimed.
The exact wire encoding is not prescribed.

`ExpectedVersion` is positive and mandatory. `Document` accepts JSON binary or
the equivalent binary-key decoded JSON object through one validator; arbitrary
Erlang terms/atoms are not an alternative configuration language. `schema_version`
and optional managed metadata follow the [model](../data-model.md).

## Processing and results

At processing time compare the expected version with current **active**, not
last durable version. A queued call is not a reservation. Mismatch returns
`{error, {version_conflict, CurrentVersion}}` before preparation/warm actions.
The prior queued call may have succeeded but remained unpersisted; its new
active version is still the required precondition.

Other rejection returns `{error, #{outcome => rejected, version => V,
phase => Phase, reasons => Reasons}}`. Reasons contain bounded known field
identifiers, optional numeric indices and reason codes, never raw values,
paths, documents or stack traces. Cold settings return `restart_required`;
unknown future fields/transports return an explicit unsupported/validation
reason, never a downgrade. State/version/transports remain unchanged.

Dynamic configured peers are included in audited apply: add, edit or remove
definitions together with dependent routes. Peers specify local
addresses and `local_port`; an inbound endpoint is exclusive, and `listener_id`
is not a peer-local field. Adding or changing peer-local endpoints is warm.
Conflicting inbound binds and invalid candidates reject before effects;
runtime bind failures follow ordinary compensation/fail-closed rules.
Unknown incoming peers are not automatically discovered or trusted.

The operational document may also contain `diameter_timer_sets` and
`peers[].diameter_timer_set`. Profile names are bounded identifiers; a profile
may contain only `tc_ms`, `tw_ms`, `capx_timeout_ms`, and `dpa_timeout_ms`.
Supplied values reuse the existing bootstrap validation for that timer field;
omitted fields and peer assignments inherit the corresponding bootstrap value.
Unknown fields, invalid values, unresolved references, and removal of a
referenced profile reject the complete candidate before effects. An unreferenced
profile change is configuration-only; changes affecting peers are warm
transport replacements under one version. Existing transports retire with old
timer intent and replacements start with candidate intent. Compensation restores
configuration and transport intent, not sockets or in-flight requests.

The manager-authorized `update/3` operation `{set_peer_enabled, PeerId,
Boolean}` is version checked and persisted as a normal warm configuration
change. Disabling retains the peer definition, prevents new outbound attempts
and peer-specific inbound admission, and retires active transports using the
OTP Diameter service. Re-enabling restores normal configured behavior. Invalid
peer IDs and non-Boolean values are rejected before effects. The peer view
reports administrative state separately from observed connectivity.

Successful apply returns `{ok, #{outcome => applied, version => NewVersion,
persisted => Boolean}}`, with optional rollback-source version. `false`
means active service changed and required persistence is pending/uncertain.
It must not be encoded as an ordinary rejection implying no effect.
Status distinguishes acknowledged durable publication from pending history,
recovery or cleanup work.

Known compensated failure returns `{error, #{outcome => rolled_back,
version => PreviousVersion, phase => warm, reason => Code}}`. It does not
enter history or emit `config.applied`. Configuration and transport intent
are restored, not historical sockets or in-flight traffic.

Failed restoration is fatal: gate application traffic and stop the node.
Emit `config.apply_failed` with restoration_failed. A caller may observe a
bounded fatal error or connection/process loss; it must never receive
rolled_back/applied success. Do not keep the node serving an uncertain version.

Caller timeout/exit does not cancel an already executing mutation. The result
is outcome-unknown: inspect status/active version before resubmitting. A
repeat with the old expected version conflicts after a successful first call;
no blind double-apply is assumed. The API does not introduce an operation-ID
idempotency store or an abort API.

## Rollback, identical apply and startup

Rollback strips target's managed publication metadata after verifying its
stored integrity; its contents go through ordinary validation/preparation.
The target may be in retained history or the independently retained LKG.
The target version is provenance, not the new assigned version. Missing
targets/resources fail before altering active state. Normal compensation
and persistence semantics apply.

An explicit identical-content apply creates a new version and runs persistence;
this is an intentional operator recovery action. Do not optimize it into a
no-op that leaves a damaged primary unrepaired.

Startup uses the same operational validator/compiler. It has no caller
expected-version precondition because no active runtime mutation is being
submitted. Invalid/missing primary falls back only to validated LKG and leaves
primary untouched. It does not schedule an automatic primary retry.

## Observability and privacy

Use exactly the spec's seven event names and two major node conditions.
`config.applied` is commit success even if subsequent persistence fails;
`config.persisted` is exact acknowledged durable publication. Version conflict
uses `config.rejected`; failed compensation is not logged as rollback success.
All peer lifecycle logs retain existing actual full peer context.

No logs/API diagnostics contain raw JSON, paths, configured predicate values,
subscriber payloads, private keys or unrestricted exception terms. Exports
include only validated protected configuration references. Generated catalogue
and privacy tests must cover all outcomes before delivery.
Implement the manager's public `gen_server:format_status/1` callback to redact
candidate/state/last-message content in crash diagnostics as well as ordinary
events; test exceptional termination with privacy markers.

## Required acceptance assertions

- Two updates queued from V: first success creates W; second conflicts on W
  without warm actions, even if W is not yet persisted. The same holds for rollback.
- Invalid root/nested fields, duplicate JSON keys, unsupported older schemas,
  cold mixed updates and compiler diagnostics reject the entire document.
- Next request after applied acknowledgement uses its version; concurrent and
  retried requests never combine versions or use a failed candidate.
- Failure after each warm step restores the old state or triggers fatal stop.
- Fallback primary changes only after explicit apply/rollback persistence or
  deliberate operator repair/restart, not through background retry.
- Events, alarms, history/source/status and privacy markers match every outcome.
- Seeded administrator authentication permits an authorized command; an empty
  authority permits no runtime mutation or first-administrator shortcut.
- Local and management commands share one audit transaction; a synchronized
  intent precedes effects, and forged, expired, reused or mismatched admission,
  revoked authority and owner loss cannot authorize them.
- Credential changes and rollback cannot remove the final enabled administrator
  with an active credential. Outcome or submitted-effect uncertainty is reported
  without automatic replay.
- Inspect local and remote audit records for all required fields and privacy;
  verify increasing sequences and gap detection across restart, including
  failure to recover the sequence and reading retained legacy records.
