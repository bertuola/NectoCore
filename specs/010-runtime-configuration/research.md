# F10 research decisions

**Date:** 2026-11-10. **Result:** approved dedicated-endpoint design;
topology public-API blocker resolved, production acceptance still outstanding.
Source references are public contracts unless explicitly labelled otherwise.
Pinned runtime: OTP 29.1.2, ERTS 17.1.1, Diameter 2.7.2; rebar3 3.28.0.
No alternative runtime or private API is approved.

## Request pinning and live authorization (2026-11-25)

The maintainer approved pinned routing, candidates and peer generations plus current
deny-only authorization. Policy commits may revoke an outstanding retry, but may
not add targets or redirect it onto a newer route or generation. This preserves
F12 revocation safety without treating mutable authorization as routing authority.
Real callback barriers exercise policy widening/revocation across a route commit;
same-ID replacement separately proves generation fencing.

## R0: Peer-local endpoint revision (2026-11-22)

**Decision:** Keep the dedicated inbound topology proved in R1, but move
local address sets and ports into peer definitions. Permit outbound
local port 0 or a fixed port and support warm per-peer endpoint changes.
The later initial-deployment decision removes legacy migration. This supersedes R1's
preconfigured-spare and cold-catalogue decision, not its shared-listener
limitation. The schema-1 reset is no longer required; the current development
implementation uses that number, and peer-local acceptance remains open.

**Rationale:** Operators can add/change per-peer endpoints without a node
restart while retaining independent listener removal. The peer owns desired
endpoint values; the service and registry continue to own live transport
refs and admission. Existing rollback and fatal-restoration rules remain.

**Alternatives:** Shared listeners do not provide selective removal via the
documented transport API. A cold catalogue forces preprovisioning. Private
OTP calls, socket handoff and a new broker are not approved.

**Evidence and open proof:** Pinned `diameter_tcp` passes remaining connect
options to its socket module; pinned `diameter_sctp` accepts a `port` option
when opening the connecting socket. This code inspection is not evidence
that OpenDSC binds, observes or restores those ports correctly.
Test real TCP and supported SCTP fixed/ephemeral binds, collisions and warm
rollback on the pinned runtime before implementation acceptance.

## R1: Shared inbound removal is a hard STOP

**Original finding:** `B-INBOUND = ERROR unsupported_public_api` for selective
removal on the existing shared listeners. This finding remains true; the
approved redesign replaces that topology rather than inventing a teardown API.

**Rationale:** Existing `opendsc_service:listeners/1` creates shared TCP/SCTP
listen transports, while `peer_transports/1` creates distinct outbound
connect transports. Public `diameter:remove_transport/2` predicates select
`Ref`, transport type and options from `add_transport/2`, not an accepted
`peer_ref()`/PID. The removal terminates the corresponding transport processes.
A listen transport can have multiple accepted connections.

Public `disconnect_cb` chooses DPR/close behavior before termination.
`ignore` means no callback decision, not "keep this peer connected"; the
default still sends DPR. Removing the shared listener therefore cannot retain
unaffected accepted peers. Public peer inspection is
`diameter:service_info(ServiceName, PeerRef)`, not an invented arity-1 call.
Inspection maps a peer to a transport; it does not disconnect that peer.

**Sources:** pinned
[diameter.erl](https://github.com/erlang/otp/blob/OTP-29.1.2/lib/diameter/src/base/diameter.erl)
public documentation/types for `remove_transport/2`, `transport_pred()`,
`disconnect_cb`, `peer_ref()` and `service_info/2`; public
[remove_transport documentation](https://www.erlang.org/doc/apps/diameter/diameter.html#remove_transport/2).
Pinned `diameter_service` implementation corroborates that shutdown selects
all watchdogs under a removed Ref; that observation is not a new public API.

**Alternatives considered:** Whole-service/listener restart violates unaffected
peer preservation. Closing a socket is not cause-2 DPR. Sending a handcrafted
DPR reimplements OTP base protocol. Private peer/watchdog calls are forbidden.
The broker/ticket alternative was investigated: stock `diameter_tcp` does
not document accepted-socket injection; its `{module,M}` hook is source-level,
not a documented adoption contract. Stock `diameter_sctp` exposes neither
socket adoption nor per-association Ref assignment. Public `gen_sctp:peeloff/2`
alone cannot inject an association into the stock Diameter listener.
A custom framing transport or private handoff is not approved.

**Approved decision, 2026-11-10:** `B-INBOUND = RESOLVED` for **dedicated
listener endpoints**, one configured inbound peer per endpoint/Ref. The user
explicitly approved distinct local ports/IPs, preconfigured spare endpoints
for warm additions and a one-time cold migration from shared endpoints.
The [peer contract](contracts/peer-transitions.md#dedicated-listener-endpoints)
defines catalogue IDs, operational `listener_id`, exclusive admission,
staging, inverse actions and explicit legacy import. Cold endpoint capacity
is not an OS socket reservation or a new connection-count limit.

This uses documented `diameter:add_transport/2`, `remove_transport/2`,
`capabilities_cb` and `disconnect_cb`, with stock TCP/SCTP framing and FSMs.
No new socket-module hook, broker, private OTP inspection or runtime pin
change is required. Same-source-IP peers use different local endpoints.

**Pinned evidence:** `test/transport/opendsc_config_lifecycle_spike_SUITE.erl`
passes **8/8** cases on OTP 29.1.2 / Diameter 2.7.2, including real kernel SCTP:
two shared-listener negative cases; four dedicated-listener DPA/no-DPA cases;
two wrong-endpoint identity rejection cases. The dedicated cases also prove
continued application responses on the unchanged Ref during/after removal
and reuse of the removed endpoint by another identity under a fresh Ref.
The no-DPA cases observe cause 2 and closure after the configured 250 ms
deadline, below the 2250 ms test bound.

Initial spike failures exposed expected asynchronous listener startup and
the public inventory's proplist shape. Bounded retries handle only TCP
`econnrefused` / SCTP `cant_assoc`; unexpected failures remain test errors.
No test interprets an add return as a connected peer or a remove return as
terminal completion. Tests use uniquely named services, loopback ephemeral
ports, owned sockets and checked cleanup; no existing node/service is stopped.

This is a topology-level proof, not F10 acceptance: real manager admission
races, duplicate/pending-owner joins, SCTP multihoming/parameters, compensation,
fatal shutdown, persistence and PropEr remain test-first implementation gates.
Local synthetic tests are the required protocol verification; independent
interoperability is optional evidence. F9 is independently blocked.

## R2 - Public outbound lifecycle, asynchronous completion

**Decision:** For individually owned outbound refs, use `add_transport/2`,
`remove_transport/2` and the existing disconnect callback. Await bounded
terminal observations before replacement/compensation is considered complete.

**Rationale:** `add_transport` returns before connection establishment.
`remove_transport` returning `ok` is not a documented terminal/DPA join.
Public `disconnect_cb` accepts `{dpr,[{cause,goaway},{timeout,T}]}`; cause 2
is DO_NOT_WANT_TO_TALK_TO_YOU. Graceful DPR applies to established OKAY peers;
not-yet-open candidates may terminate without DPR. Preserve RFC 6733 sections
5.4.2-5.4.5 and the existing `dpa_timeout_ms`/shutdown bounds.

Use public transport inventory, connection info, registry-owned monitors and
terminal observations together. A delayed down event must not demote a
replacement generation. Re-add of a removed transport creates a new Ref.
Missing total quiescence/unknown side effects are restoration failure, not
permission to claim rollback.

**Alternatives considered:** Treating installed as connected, treating a down
event as the only terminal proof, or globally stopping the service.
**Evidence still required:** targeted two-outbound-peer cause-2/no-DPA tests,
pending-CER removal, late events, replacement no-overlap and every inverse
action. No such F10 CT acceptance is claimed here.

## R3 - Default-deny generation-aware application gating

**Decision:** Keep the existing synchronous transport-start owner association;
stage config revisions in the registry before adding transports and gate both
incoming application dispatch and outgoing selection/preparation.

**Rationale:** Public `capabilities_cb` can veto connection admission, but
there is no documented inactive-transport switch. Public `peer_up` does not
guarantee that no request arrives before it returns; subscriber events are
asynchronous. Snapshot-only route gating misses ingress and same-ID replacement
races. The actual wrapper already registers owner/ref/peer before returning
from transport start, so an asynchronous up-event lookup is unnecessary.

**Sources:** pinned
[diameter_app.erl](https://github.com/erlang/otp/blob/OTP-29.1.2/lib/diameter/src/base/diameter_app.erl),
`peer_up`, `pick_peer`, `handle_request`; `diameter.erl` capabilities/event
contracts; local `opendsc_transport:start/3`, SCTP adapter and registry APIs.

Keep the current `restrict_connections=false` and registry-owned uniqueness:
switching to OTP's default cluster restriction is not an F10 fix.
Configuration revision tags are not live peer status. A known staged peer
can complete base exchange but cannot be an authorized application source or
target until the snapshot contains that revision. Mandatory protocol-error
responses remain required; no application payload is forwarded by this gate.

**Alternatives considered:** Only `pick_peer`, only `peer_up`, or changing the
registry's private ETS into an operator API.
**Proof gate:** Real callback-window/commit/rollback race tests, including
same-ID replacement and forbidden-target negative assertions.

## R4 - One snapshot fetch, full-request pinning

**Decision:** Capture `{opendsc, config}` once on ingress and retain its routes,
peers/revisions and version through every retry. Keep network state in private
registry ETS, adding `read_concurrency` without enabling external reads.

**Rationale:** Existing relay callbacks receive compiled startup routes as
an application extra argument. They otherwise keep request-local retry state
and use public `diameter:call/4`. Replace the configuration authority, not
that protocol/transaction model. Two atomic reads can still observe different
versions, so a `persistent_term` put alone is insufficient.

**Sources:** constitution VII;
[persistent_term](https://www.erlang.org/doc/apps/erts/persistent_term.html);
project-plan sections 9.1/14.9; current callbacks/routing compiler.
**Alternatives considered:** Multiple persistent keys, route-only hot swap,
or refreshing the current snapshot before each retry.

## R5 - One strict schema and migration path

**Historical:** The later initial-deployment decision supersedes this section's
schema numbering and legacy migration requirements. The new schema is 1 and
there is no legacy import.

**Decision:** Extract handwritten `opendsc_config_schema`; retain the existing
`opendsc_config` pure API/type facade while making it the writer process.
Use OTP `json:decode/3` callbacks to reject duplicate object keys before map
collapse and reject non-whitespace trailing data. Keep field names binary;
never create atoms from configuration input.

**Rationale:** Current `decode_operational/1` skips invalid entries, ignores
some root metadata and returns diagnostics; `opendsc_routing:compile/4` can
also omit invalid AVP expressions with diagnostics. Both behaviors must become
whole-candidate rejection at the manager boundary. Reusing the compiler is
correct only if every diagnostic rejects preparation.

Unversioned input is rejected; the initial supported operational format is
fresh schema 1 and legacy import/migration is not required. Reject invalid
named SCTP sets even if unreferenced, and reject unknown root/nested fields.
File and API inputs use the same normalized operational validator and
resource/reference rules; managed metadata is separated from operational data.
Existing development documents remain unchanged and are accepted only when
they independently satisfy the supported schema and peer-local fields.

**Source:** [OTP JSON documentation](https://www.erlang.org/doc/apps/stdlib/json.html#decode/3),
whose source link identifies OTP-29.1.2. `object_push` receives Key/Value/Acc;
`decode/3` returns unparsed remainder.
**Alternatives considered:** A JSON/schema dependency, permissive legacy
import followed by validation of only retained entries, and silent last-key wins.
Use sorted binary-key object entries through documented JSON encoder callbacks
and `json:encode_key_value_list_checked/2` for canonical output. Do not rely on
map iteration order or hash the manifest/digest recursively.

## R6 - Durable file publication requires directory sync

**Decision:** Use public `file:open(Directory,[read,raw,directory])`,
`file:sync/1`, same-directory temporary files, checked close, rename and
directory sync. Reuse existing protected-path checks and the F5 installation
pattern, but do not call alarm-history binary codecs for JSON configuration.

**Rationale:** File sync before rename alone does not establish durable rename.
The directory mode is documented and already used in
`opendsc_alarm_history_file`, `opendsc_alarm_history_install` and
`opendsc_alarm_disk_lock`. No shell utility, private `prim_file` call or new
native dependency is needed. Temp/destination must share a filesystem.

**Sources:** [file:open/2](https://www.erlang.org/doc/apps/kernel/file.html#open/2),
[file:sync/1](https://www.erlang.org/doc/apps/kernel/file.html#sync/1),
[file:rename/2](https://www.erlang.org/doc/apps/kernel/file.html#rename/2).
File docs warn that guarantees vary by platform; F10 targets the proven Linux
filesystem boundary rather than declaring every filesystem safe.

**Alternatives considered:** Rename without directory sync, truncating primary
in place, or pretending a post-rename sync failure is a successful persist.

## R7 - Atomic history manifest and independent recovery

**Decision:** Sync immutable numbered version documents first. Publish the
primary operational document plus its managed history manifest atomically
last. Prune only after that commit, never deleting currently referenced or
required recovery data. Last-known-good is standalone, atomically promoted
only after confirmed successful startup.

**Rationale:** N separate renames are not an atomic transaction. An old primary
must remain recoverable until a new primary and all referenced versions are
durable. Orphan staging/version files are not authoritative active state.
A recovery copy linked to prunable history would not be independent.

Startup fallback never rewrites primary or schedules its repair. Explicit
identical-content apply can deliberately persist a replacement as a new
version. Preserve the known current/durable version distinction through
post-rename failures and interrupted history cleanup.
**Alternatives considered:** Updating last-known-good on every apply, choosing
the highest numbered file as active, or exposing half-written history.

## R8 - Serialized latest-state persistence

**Decision:** All publications are executed under the manager's single writer
ordering. A retry timer contains an obligation identity, not an old document
to write blindly. Reconcile current active/history obligations when it fires.

**Rationale:** Newer updates and rollback are allowed during failed persistence.
A retry must not overwrite newer current state. An older proven-startup
last-known-good obligation is a different target and must remain distinguishable.
Persistence bookkeeping is not added to the hot request snapshot.

**Alternatives considered:** Blocking all future updates, uncoordinated writer
workers, or clearing alarms after an obsolete write.

## R9 - Lifecycle failure needs an independent guard

**Decision:** Separate lifecycle-only guard from configuration write authority.
Arm it around warm transitions and monitor authority loss. Block application
eligibility before bounded graceful node stop; enforce nonzero hard-stop only
if the graceful budget expires.

**Rationale:** A crashed manager cannot run its own stop timer or preserve an
in-memory inverse ledger. Ordinary child restart from old arguments can also
lose active unpersisted versions without a node restart. An uncertain restore
must become the user's explicit fail-closed outcome.

**Sources:** public [init:stop/1](https://www.erlang.org/doc/apps/erts/init.html#stop/1),
[erlang:halt/1](https://www.erlang.org/doc/apps/erts/erlang.html#halt/1);
existing service shutdown budget. No unsafe halt is executed in this session.
**Alternatives considered:** Timer only inside the failed process, claiming
supervisor/application death is necessarily node death, or returning success
after a timed-out action can still mutate transports.
**Proof gate:** Disposable-node tests of graceful/fallback stop, including
blocked cleanup, authority death and no further application forwarding.

## R10 - Observability and acceptance are part of the design

**Decision:** Add the seven configuration events and two node/major alarms
through existing definitions, not hand-edited generated catalogues. Keep
validation reasons bounded and payload/path/value free. Use the existing
alarm manager and privacy/negative-control patterns.

**Rationale:** "Applied", "persisted", successful compensation and failed
restoration are different outcomes. Primary-file recovery and persistence
failure are different conditions. F10 cannot be accepted on synthetic peers
alone; retain local synthetic-peer regression coverage and the exact full-test
order. External implementation results are optional evidence.

**Alternatives considered:** Success-shaped fallback, raw exception/JSON
logging, silent unsupported-platform alarm omission or skipping interop.

## R11 - Diameter timer profiles are audited warm configuration

**Decision:** Add optional `diameter_timer_sets` and peer
`diameter_timer_set` fields to the operational schema. Effective values inherit
the corresponding current bootstrap settings for omitted assignments or fields.
Validate the complete candidate, resolve every reference and reject referenced-
profile deletion before effects. A profile change affecting peers is a warm
fan-out in one configuration version. The transport lifecycle uses old timers
for retirement and candidate timers for replacements. Unreferenced profiles
require no transport replacement.

**Rationale:** Tc, Tw, Capx and outgoing-DPR DPA are OTP-owned connection/
watchdog lifecycle timers, not application request deadlines or SCTP
association parameters. Candidate timers must not be applied during old
transport retirement, and Capx must be selected from configured
transport/endpoint intent before CER identity is learned.

**Alternatives considered:** Applying timer values directly to live socket
options, treating an unreferenced profile as a peer restart, or adding timer
defaults outside existing bootstrap validation. None is approved.

**Implementation evidence:** The optional profile and peer-reference fields
are implemented in operational schema 1. Omitted assignments and profile
fields inherit the corresponding bootstrap values; complete-candidate
validation and warm fan-out use the existing configuration transaction.
Synthetic tests cover timer selection, old/new transport behavior, failure
compensation and payload-free diagnostics.

**Compatibility limit:** No migration, downgrade or cross-release N/N-1
compatibility result is claimed for these fields. The initial schema-1 release
has no supported predecessor; future releases must test against the preserved
N-1 baseline.

## Actual planning evidence

On 2026-11-10 an isolated pinned VM performed:

1. Protected temporary-file write/sync/close, same-directory replacement and
   directory sync; old content before rename, new content after; mode-0500
   private directory produced `eacces` for the unprivileged writer.
2. Nested duplicate-key rejection through documented `object_push`; a second
   JSON document was exposed as unparsed trailing bytes.
3. 200 single-key snapshot swaps with 8,000 single-fetch reader observations,
   with no mixed primitive observations.

All three probes passed and their temporary directory was removed. The first
probe invocation had an Erlang command-quoting parse error before execution;
the corrected invocation passed. These are **primitive capability probes**,
not F10 unit/CT/PropEr acceptance, transport proofs, filesystem power-loss
certification or 80% core coverage. The later eight-case dedicated-endpoint
spike in R1 resolves B-INBOUND at topology level; it does not extend the
filesystem/PropEr evidence or claim full production acceptance.
