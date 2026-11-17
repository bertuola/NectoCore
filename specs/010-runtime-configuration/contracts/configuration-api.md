# F10 core configuration API contract

**Normative contract; feature acceptance remains pending.** The approved
[dedicated-endpoint design](peer-transitions.md#dedicated-listener-endpoints)
resolves the topology blocker, not full production acceptance.
No REST/CLI or new remote endpoint.

## Authority and types

`opendsc_config` is the registered `gen_server` and sole write authority.
Its existing pure bootstrap/identity/schema functions remain documented public
facades; operational decode/read functions deliberately gain strict F10
semantics. No legacy permissive loading path may remain the startup authority.

**Approved implementation refinement, 2026-11-11:** pure operational
decode/read facades retain their one-argument forms and gain context-aware
two-argument forms. Context supplies the validated cold listener catalogue
and legacy import mapping. Context-free inbound decoding rejects explicitly;
it never invents endpoints, reads application environment or returns
syntax-only success. Startup supplies the context from validated bootstrap.
File/API validation shares the extracted schema module. These pure functions
do not apply changes or replace the version-checked mutation APIs below.

| Proposed function | Contract |
| --- | --- |
| `snapshot/0` | Return the single immutable committed snapshot; explicit not_ready before first commit |
| `status/0` | Active version/source, latest acknowledged persistence, pending obligations and bounded phase/outcome |
| `history/0` | Newest N version summaries, persistence progress and separate LKG availability |
| `export/1` | Protected canonical document for an available applied version; no live state or secrets |
| `apply/2` | `apply(ExpectedVersion, Document)`; complete document replacement, not an implicit patch |
| `update/3` | `update(ExpectedVersion, Operation, Actor)`; manager-owned operation with candidate validation and actor authorization. `{set_peer_enabled, PeerId, Boolean}` changes one peer's persisted administrative state without removing its configuration |
| `rollback/2` | `rollback(ExpectedVersion, TargetVersion)`; revalidate retained contents/resources and apply as a new version |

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

Dynamic configured peers are included in F10 `apply/2`: add, edit or remove
definitions together with dependent routes. Inbound definitions require an
exclusive compatible `listener_id` from the cold bootstrap catalogue.
Reassignment to a declared endpoint is warm; unknown/conflicting references
reject before effects. New endpoint definitions remain cold/restart-required.
Outbound additions need no inbound slot. Unknown incoming peers are not
automatically discovered or trusted.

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
- Invalid root/nested fields, duplicate JSON keys, malformed legacy entries,
  cold mixed updates and compiler diagnostics reject the entire document.
- Next request after applied acknowledgement uses its version; concurrent and
  retried requests never combine versions or use a failed candidate.
- Failure after each warm step restores the old state or triggers fatal stop.
- Fallback primary changes only after explicit apply/rollback persistence or
  deliberate operator repair/restart, not through background retry.
- Events, alarms, history/source/status and privacy markers match every outcome.
