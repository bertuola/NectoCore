# F10 validation guide

## Current status — 2026-11-25

Implementation and current pinned Build-tier acceptance evidence for the
schema-1 peer-local scope are recorded in the current reconciliation near the
end of this guide. All implementation tasks are complete; formal F10 acceptance
remains open pending maintainer sign-off. This report does not claim release
publication or future N/N-1 compatibility evidence. Independent external
Diameter interoperability remains optional.

## Historical validation guidance — peer-local revision pending

At this earlier checkpoint, the development implementation used schema 1;
whole-feature implementation verification and deployment acceptance were
incomplete. The following guidance and interim status are superseded by the
current reconciliation near the end of this guide.
Older results below describe the schema-6 catalogue design and do not validate
the new behavior. The first release starts from scratch and has no supported
previous release to downgrade to. The core-owned audited local command
boundary is implemented and exercised by focused regressions; full audit
acceptance remains open.
Initial authenticated administration requires a protected seed with an
enabled administrator and unrevoked credential; an empty authority starts
read-only and has no unauthenticated runtime provisioning shortcut.
Before claiming acceptance, use private per-test fixtures and
synthetic loopback peers to verify: fresh supported primary/history/LKG and
explicit rejection of unsupported or old-shaped inputs; inbound
endpoint addition and replacement without restart; independent unchanged
peers; outbound fixed source port and port 0; TCP and supported SCTP;
conflicting/occupied binds; failed-action compensation and fatal restoration;
and persistence, restart, rollback and management export/import round trips.
Verify audit admission before local and management mutation effects. The next
release must test N/N-1 coexistence and downgrade against this released baseline.
Observe actual socket addresses/ports, not just accepted configuration.
Run the Build-phase fast tier with the pinned toolchain; unavailable SCTP is
an explicit gap. Do not modify real host services or production directories.

The initial supported baseline has no preceding supported release or N/N-1
test. Its intended reproducible artifact is the pinned Linux release built
under `_build/default/rel/opendsc` and published by the release procedure.
No release identifier exists yet: record the eventual tag, source revision,
artifact SHA-256 and pinned toolchain when published. Retain representative
released-format primary, history and LKG fixtures with TCP/SCTP endpoints, fixed and
ephemeral ports and protected management authority for the next release's
upgrade and downgrade tests. This revision's upgrade class is rolling restart.

Required F10 acceptance uses local synthetic/loopback peer regressions and
repository gates. External Diameter implementation/version observations below
are optional or historical evidence and are not an acceptance requirement.

## Historical state and prerequisites (superseded by the current reconciliation)

The following status records an earlier implementation checkpoint; it is not
the current F10 status. At that checkpoint, the approved
[dedicated-endpoint design](contracts/peer-transitions.md#dedicated-listener-endpoints)
resolves the shared-inbound topology blocker. The standalone topology suite,
isolated test support and guard feasibility model exist and pass. Strict
schema, registry-generation, durable-store, observability and real-node CT
assertions are authored. Startup uses schema-1 peer-local configuration and
default-deny dispatch. Focused warm-change, rollback, persistence retry, SCTP
and route-snapshot regressions pass; persistence/recovery integration, audit
acceptance and the full F10 gate remain incomplete. Missing or unexecuted
suites are not passing evidence.

Use Linux, exact OTP 29.1.2/rebar3 3.28.0, an unprivileged test identity,
private per-suite files and synthetic loopback peers. Fatal-stop tests must
run in separately spawned test BEAM nodes, never the developer/current node.
SCTP tests require actual supported SCTP; unavailable capability remains an
explicit acceptance gap. F9 TLS stays blocked.

The [API](contracts/configuration-api.md), [persistence](contracts/persistence.md),
[peer transitions](contracts/peer-transitions.md) and [model](data-model.md)
define assertions; do not invent alternate shortcuts in the guide.

## Planning evidence already obtained

An isolated pinned VM verified file and directory sync with same-directory
rename and real permission denial, strict duplicate-key JSON callbacks plus
trailing-data visibility, and 200 atomic swaps/8,000 single-fetch primitive
observations. The probe fixture was removed. These are not real F10
PropEr/CT, warm-lifecycle or crash/power-loss acceptance.

The standalone `opendsc_config_lifecycle_spike_SUITE` passes **8/8** cases on
the pinned runtime, with real TCP and SCTP. For each transport it records the
shared-listener limitation, dedicated targeted cause-2 DPR/DPA, no-DPA deadline,
unaffected application responses/Ref preservation, endpoint reuse under a fresh
Ref, and wrong-endpoint identity rejection. It does not start the production
OpenDSC service or implement the manager/admission/compensation.
Independent interoperability, production coverage and F10 acceptance remain open.

## Implementation evidence

On 2026-11-22, pinned focused implementation checks passed:

- Audit codec 14/14, audit reader 11/11 and Elixir audit wrapper 6/6.
- Seeded valid and invalid local `opendsc_config:command/2` EUnit cases.
- REST route mutation and audit-outage fail-closed integration cases.
- Peer intent-before-transport-before-outcome ordering in the native fixture.
- The final correlated-error snapshot-test updates passed `rebar3 fmt --check`
  and `rebar3 eunit --module=opendsc_audit_tests,opendsc_audit_codec_tests,opendsc_config_snapshot_tests`.
- `rebar3 ct --suite=test/config/opendsc_config_SUITE --case=local_apply_requires_synchronized_audit`
  passed 1/1, confirming the local typed command's synchronized intent and
  outcome around the configuration effect.
- Isolated CT cases also pass 1/1 for seeded administrator authentication,
  final-administrator denial, invalid credentials, failed intent, uncertain
  failed outcome, direct-mutation refusal, the schema-1 audit gate, endpoint
  replacement, occupied-bind rollback and candidate fencing. The full
  `opendsc_config_SUITE` remains red at 21 passed / 42 failed; warm fatal
  restoration, persistence, rollback and recovery are not accepted.
- `cd management && mix test test/core_services_integration_test.exs` passes
  41/41, including REST/CLI parity, correlated audited results and the single
  native transaction path.
- The routing suite's `role_mapping_wire_audit` case passed 1/1 after its
  fixture was changed to share one prepared snapshot between the service and
  manager. The full routing suite is not accepted: 23 passed, 4 failed on
  `audit_unavailable` route mutations, and 25 were automatically skipped.
- On the same pinned runtime, `rebar3 eunit --module=opendsc_registry_tests`
  passed 90/90; `rebar3 ct --suite=test/transport/opendsc_service_listener_SUITE`
  passed 15/15; and the SCTP `outbound_fixed_source_port` and
  `multihomed_inbound` selectors each passed 1/1 with kernel SCTP available.
- The F10 lifecycle selectors `schema1_audited_endpoint_replacement`,
  `schema1_audited_occupied_endpoint` and `schema1_audited_candidate_fenced`
  passed 1/1 each. This validates known-failure compensation and candidate
  fencing, but not fail-closed behavior when restoration itself fails.

A subsequent 2026-11-22 rerun closes that focused warm-restoration gap. The
audited inverse-failure case demonstrated that a synchronous `init:stop/1`
request could prevent the guard enforcer from reaching its hard-exit deadline.
The guard now requests graceful shutdown asynchronously while retaining its
independent deadline owner. On OTP 29.1.2:

- `rebar3 fmt --check` passed.
- `rebar3 eunit --module=opendsc_config_guard_tests` passed **22/22**.
- `rebar3 ct --suite=test/config/opendsc_config_SUITE --case=schema1_audited_endpoint_replacement,schema1_audited_occupied_endpoint,schema1_audited_candidate_fenced,schema1_audited_inverse_failure`
  passed **4/4**. The fatal case confirms dispatch is fenced and the disposable
  node exits nonzero before success can be reported.

This closes T103's focused warm-failure evidence, not the remaining T106 work
or full F10 acceptance. The full `opendsc_config_SUITE`, fast tier, and
persistence/recovery gates remain incomplete.

The SCTP suite now uses the schema-1 peer-local document and an authenticated
audited command for its manager-driven warm lifecycle case. On OTP 29.1.2 with
kernel SCTP available, formatting passed and
`rebar3 ct --suite=test/transport/opendsc_sctp_SUITE --case=runtime_multihomed_peers,outbound_cer,outbound_fixed_source_port,multihomed_inbound`
passed **4/4**. This verifies observed multihomed local/remote addresses,
ephemeral and fixed outbound source ports, a manager-driven warm peer removal
and replacement, occupied-bind compensation without a version change, and
continued operation of an unaffected peer. This closes T101's focused SCTP
coverage; it does not close T106 or full F10 acceptance.

On OTP 29.1.2, `rebar3 fmt --check` passed and the focused warm lifecycle
command
`rebar3 ct --suite=test/config/opendsc_config_SUITE --case=schema1_audited_endpoint_replacement,schema1_audited_endpoint_swap,schema1_audited_occupied_endpoint,schema1_audited_candidate_fenced,schema1_audited_inverse_failure,warm_step_failures`
passed **6/6**. It verifies deterministic retirement of both endpoints before
a port swap, stage-before-commit fencing, known-failure restoration of the
previous endpoint/version, compensation at each forward action, and fatal
handling when restoration is unprovable. This closes T106's focused lifecycle
evidence; the full configuration suite, persistence/recovery gates and fast
tier remain incomplete.

On OTP 29.1.2, the focused schema-1 audited persistence regressions
`rebar3 ct --suite=test/config/opendsc_config_SUITE --case=storage_failure_warm,peer_endpoint_stale_retry`
passed **2/2**. A failed primary publication leaves the changed endpoint and
active version in service, reports `persisted := false`, raises the persistence
alarm and later persists without reapplying the change. A second endpoint
change applied before the delayed retry becomes the durable latest version;
the stale retry does not overwrite it, and the alarm clears after durability.
T108/T109 focused evidence is complete; full F10 acceptance is not.

On OTP 29.1.2, `rebar3 eunit --module=opendsc_config_manager_tests` passed
**34/34**, including the schema-1 peer-local rollback normalization/provenance
case. `rebar3 ct --suite=test/config/opendsc_config_SUITE --case=schema1_audited_endpoint_rollback`
passed **1/1**: rollback restored the actual retained endpoint under a new
version, an occupied target port compensated to the unchanged active version,
and corrupt or unsupported retained artifacts were rejected without changing
the active snapshot. T114/T115 focused rollback evidence is complete; F10
acceptance remains incomplete.

On OTP 29.1.2, `rebar3 eunit --module=opendsc_config_snapshot_tests` passed
**13/13**, and
`rebar3 ct --suite=test/routing/opendsc_routing_SUITE --case=role_mapping_wire_audit,hot_apply_routes`
passed **2/2**. The live route mutation fixture now seeds an administrator and
native audit owner, so the route assertions execute through the authenticated
command path: requests observe the committed route, an invalid candidate leaves
the route unchanged, and forbidden peers receive no request. The complete
routing suite has not been rerun; these results close T117's focused gate only.

In `management/`, `mix format --check-formatted` passed and
`mix test test/native_configuration_resources_test.exs test/core_services_integration_test.exs test/openapi_test.exs`
passed **75 tests**. The focused set exercises peer-local REST listing,
configuration export, add/validation flows, and native audited command parity.
T119's management projection evidence is complete; the full management fast
tier remains part of T121.

The complete audit owner suite completed 27 cases without assertion failures,
with 3 recovery-process cases cancelled by test-process timeouts. These are
not acceptance evidence, and the full pinned fast tier remains incomplete.

On 2026-11-22, pinned OTP 29.1.2 focused checks passed: formatting, compile,
xref, 207 EUnit tests across registry/store/backup/fixture/transit modules,
15 listener CT cases, 8 schema-1 startup/recovery/relay CT cases and all 11
backup CT cases. The listener suite exercised real SCTP, including multihomed
admission, occupied-bind recovery and service-level replacement. These do not
prove manager-driven warm updates or audit admission.

The fast product EUnit command from `fast.yml` was also run before the latest
fixture updates: 1,075 tests, 109 failures and 8 cancellations, mostly from
historical schema/listener fixtures and unavailable schema-1 mutations. The
affected store, backup, fixture and transit modules subsequently pass focused
reruns; the full fast tier has not been rerun or accepted.

On 2026-11-10, T001 was rerun on OTP **29.1.2**, ERTS **17.1.1** and
rebar3 **3.28.0**, using the topology command below and
`REBAR_BASE_DIR="$PWD/_build/f10-runtime-config-validation"`.
All **8/8** TCP/SCTP cases passed, including real kernel SCTP, shared-listener
negative characterization, dedicated DPR/DPA/no-DPA, unaffected traffic,
endpoint reuse and identity rejection. Fresh-build PropEr dependency
compilation emitted existing OTP compatibility warnings; the OpenDSC strict
pin pre-hook and compilation succeeded. This was not a coverage or full
acceptance run.

T002 registers `test/config` exactly once in both test-profile source and CT
directory lists. Existing Erlang/universal ignore patterns were verified;
no ignore-file changes or dependency/pin changes were needed.
T003 adds owned private JSON/catalogue fixtures and a test-build-only ordered
fault transport. Focused EUnit results: **4/4** passed for exceptional
cleanup/permission restoration, ordered start/inverse failure and explicitly
released delayed completion, plus the synthetic peer's existing address
constraints. The missing local address was demonstrated by a failing test
before correcting the fixture. The transport delegates successful starts to stock
OTP TCP/SCTP and is not an operator-selectable production transport.

T007 adds a **test-only lifecycle model**, not the production guard, registry
traffic gates or configuration authority. Its **16/16** assertions passed
on the pinned runtime: 14 disposable-node scenarios, parent-VM refusal and
forced timeout cleanup. Combined with T003, the focused run passed **20/20**.
The child executable comes from the running OTP installation, without EPMD
or distribution. Only explicitly owned child OS PIDs may be terminated.

The fixture enforcer uses public process monitors and `group_leader/2` to
survive application process-group teardown. It fences synthetic dispatch,
detects authority/guard/enforcer loss, refuses a stale authority restart,
requests public `init:stop(1)` and preserves a five-second absolute hard-exit
timer during stalled teardown. Fatal cases assert actual nonzero OS exit
within six seconds of the observed fatal marker; clean-stop cases remain
alive beyond that bound. The application-local timer negative control
demonstrates why a timer inside the application group is insufficient.

A stalled fence-call test initially failed with exit 74 after twelve seconds:
the RPC timeout killed both timer owners. The corrected model reports fence
failure explicitly, retains the original hard deadline and exits 73 without
claiming a successful fence. Its forced collector-timeout test also verifies
the owned child is killed and reaped; the outer test timeout leaves cleanup
headroom. T018's registry-generation gates and T019's dedicated production
TCP service listeners now pass; remaining snapshot dispatch,
admission/compensation and supervisor integration gates remain mandatory in
T020 and later stories. T014 verifies the standalone production guard
implementation, not those integrations.

T008 authors the seven-event, two-major-node-alarm, transition serialization,
catalogue and raw-field privacy assertions. On the pinned runtime,
the focused observability run compiled and executed **19 tests: 11 passed,
8 failed as expected before T015/T016**. Missing definitions/catalogue rows
and leaked raw-path markers are genuine failing assertions, not skipped
acceptance. The complete output is retained locally under
`_build/f10-runtime-config-validation/f10-observability-red.log`.
New field meanings are asserted through the existing nested field-path
registry; rollback and restoration failure remain distinct outcomes.

T004 authors strict schema/file/map equivalence, duplicate-key/remainder,
unsupported-feature, reference, explicit migration, managed-base metadata,
cold mixed-change, compiler-diagnostic and bootstrap-setting assertions.
The new pure component contracts use `opendsc_config_schema:decode/2` and
`read/2` with the cold catalogue/import context; prepared snapshots are
asserted through `opendsc_config:prepare_snapshot/4`. Neither component existed
at that authoring checkpoint; T011 below implements the validator only.
Existing governance expectations now require whole-source
rejection rather than partial acceptance, retaining positive controls and
checking invalid entries independently. The seeded malformed-input replay
entry point is `opendsc_config_schema_tests:malformed_trials/2`; its 1,000-trial
gate was authored but not yet passed at that checkpoint.

The initial focused schema/governance run compiled and executed **35 tests:
9 passed, 26 failed as expected before T011/T012**. It demonstrates the
existing decoder's partial acceptance and missing new component paths.
Output is retained locally in
`_build/f10-runtime-config-validation/f10-schema-red.log`.

T005 adds six public revision/staging/retirement/default-deny cases. The
focused registry run executes **37 tests: 31 existing cases pass, six new
cases fail as expected before T018**. Removed legacy private-ETS inspection:
tests retain the transport Ref supplied to `begin_owner/4` and observe retained
or expired context through `routing_context/1`. Generation assertions use
captured revision arguments, not a fake snapshot publication; real publication
and callback races remain T009/T030. Output is retained locally in
`_build/f10-runtime-config-validation/f10-registry-red.log`.

T006 authors **63 durable-store cases**, covering canonical nested-key bytes,
normalized addresses and content digests; seed/stored metadata; immutable
conflicts and invalid manifests; orphan non-authority; protected paths,
ownership and inode replacement; ordered history/primary/cleanup publication;
read/write/sync/checked-close/rename failures and retries; independent LKG and
safe pruning. Directory-sync failure after rename must report unknown
durability, including when a numbered document already exists on retry.
Failed cleanup remains explicit work after the new manifest is committed.
The T006-focused run compiled and executed **63 tests, all failing at the
missing store component as expected before T013**; that was expected-red
authoring evidence, not passing fault-injection evidence. T013 then added
`src/config/opendsc_config_store.erl`, with canonical content hashing,
strict stored-document verification, protected path/identity checks, immutable
version publication before primary-manifest replacement, independent LKG
promotion, bounded manifest-based loading/pruning, explicit post-rename
durability uncertainty and retry bookkeeping. The focused run now passes
**63/63** store EUnit cases on OTP 29.1.2; production compilation and
`rebar3 fmt --check`, xref and Dialyzer pass; the documentation contract suite
passes **9/9**. Test hooks are compile-time test-only. The full strict ExDoc
command still fails on unresolved links from existing F9/F10 design pages to
spec artifacts outside the ExDoc extras; this is not a store-module warning.
T010 still owns real permission denial after apply; the store is not yet
integrated with production startup or runtime mutation.

T014 adds `src/config/opendsc_config_guard.erl`. A separately monitored
enforcer is moved to the `init` process group, monitors both the authority and
guard, fences dispatch through a persistent fatal latch, enforces the supplied
absolute warm deadline, and requests public nonzero node shutdown before its
independent hard deadline. Authority binding and state transitions are
serialized; only the authority can arm, settle or quiesce. Late completion
cannot cross the recorded deadline, and quiescence disables dispatch without
claiming pending persistence succeeded. The production guard's five owned-node
cases pass: clean stop survives beyond the fatal deadline, while guard loss,
authority loss, warm timeout and stalled application shutdown exit nonzero
within the bound. The earlier guard-feasibility model suite also remains
passing. T020 wires startup, shutdown and real application dispatch to the
production guard; the five owned-node bootstrap cases pass. Runtime warm
operations remain unavailable.

The store tests define internal component contracts, not new operator APIs:
`prepare/1` returns a protected context; `publish/3` and `promote/2` return
an updated context even on error so retries retain identity/rename knowledge.
`document/2`, `canonical/1`, `verify/2`, `load_primary/1` and
`load_last_known_good/1` cover encoding and validated reads.
The proposed `with_io_test_hook/2` must exist only in test builds.
Its fault/trace callbacks also simulate a changed owner without changing
host ownership; genuine unprivileged permission denial remains required in T010.

T009 extends the owned-node runner to execute actual application assertions,
with all required code paths and private mode-0600 arguments. The parent owns
the F5 sampler and its cleanup, so killing a child cannot strand that helper.
The runner rejects parent-VM entry, reaps only its own child and restores
private fixture permissions before argument cleanup. Exit 74 means assertion
failure and is never accepted as a fatal-stop proof. The combined support/
guard regression run passed **21/21**: the existing 20 cases plus a private
argument/normal-exit runner control. This is not a production-guard pass.
Output is retained locally in
`_build/f10-runtime-config-validation/f10-node-harness-green.log`.

The new configuration CT suite authors 13 warm/bootstrap cases: failure after
each completed action, exact old snapshot and public transport intent, unchanged
peer traffic/Ref, candidate traffic with deferred peer-up, same-ID revision
replacement and stale events, pending/duplicate-owner joins, late results,
authority/guard loss, inverse failure and interrupted shutdown. Fatal cases
check bounded nonzero OS exit and application exclusion; an immediate node
exit can preempt the in-node wire probe. Shipped-template smoke cases copy
`config/sys.config` and `config/diameter.json`, substitute private paths/loopback
endpoints, require schema 2 and protected storage, test clean stop beyond the
fatal deadline and reject missing/invalid state directories. The initial CT
run exposed a relative-path harness bug; source-root discovery now follows
the existing documentation-suite pattern.

T010 adds seven persistence/recovery/history cases. Seventeen publication
crash boundaries pair an abruptly terminated owned writer with a second
owned node loading the same files; the recovered version/content must be a
complete prior or new source, never an orphan. Other assertions cover real
`eacces` introduced after commit, a queued A retry crossing newer B,
unchanged primary bytes on fallback, neither-source refusal, failed-start
non-promotion, independent older startup recovery obligations and more-than-N
retention with rollback while storage is pending. Permission denial, all
crash boundaries and warm traffic assertions are authored, **not yet passed**.

The final pinned CT run compiled and executed **20 cases: 20 failures,
zero passes or skips**. It reaches the missing shipped `config_state_dir`
and schema-2 setup, current acceptance of missing/invalid state directories,
and rejection of cold listener IDs by the pre-F10 bootstrap parser.
These are expected red gates before T011-T020 and later stories, not
compensation, persistence or recovery acceptance. The full fault loops will
execute only after their initial startup prerequisites pass. Output is
retained locally in
`_build/f10-runtime-config-validation/f10-integration-red.log`.

The CT uses proposed test-build-only `opendsc_config:test_hook/1`,
`opendsc_service:test_transport/1` and
`opendsc_diameter_cb:test_peer_up/1` controls. They must not be release exports
or operational settings. The store's existing proposed `with_io_test_hook/2`
must scope faults across the owned test node, including manager/startup
processes, and restore its prior hook on exit. No operator module selector
or independent production configuration writer is introduced.

The inspection assertions use these return envelopes consistently:
`snapshot/0` returns `{ok, Snapshot}` or `{error, not_ready}`;
`status/0` returns `{ok, Status}` with `active_version`, `persisted_version`,
`pending`, bounded `pending_reasons` and `source` (`seed`, `primary` or
`last_known_good`), with `pending = []` only after all storage obligations
clear. `history/0` returns `{ok, History}` with
`versions` (version-bearing summaries) and `last_known_good` (a version-bearing
summary). `export/1` returns `{ok, JsonBinary}`. These concrete inspection
envelopes must be implemented alongside the API contract, not hidden behind
shape fallbacks in tests.

T011 extracts the single strict validator/migrator into
`src/config/opendsc_config_schema.erl`; `opendsc_config` retains pure facade
functions and opaque identifier type aliases. The user approved context-aware
decode/read variants and explicit context-free inbound rejection rather than
syntax-only success or invented endpoints. Startup now supplies validated
cold context. Schema 1 imports preserve definitions and ordered route semantics
through exclusive compatible assignments; schema 2 persists those references.
Unknown/unsupported fields, duplicate keys/references, trailing data and invalid
unreferenced SCTP sets reject the whole document. Absent default routes remain
absent. Managed runtime metadata asserts the committed base, not edited contents.
Stored own-content integrity remains the T013 store's responsibility.

Required state-directory syntax/release boundaries, history/retry defaults,
catalogue IDs/bind overlap/device compatibility and cold import maps are now
validated. Actual private ownership, inode and durability checks remain T013;
no directory provisioning, persistence or runtime mutation was added.
Diagnostics omit paths, values and raw entry context. Configuration tables,
reader ownership and doctest inventory were updated with the extraction.

The pinned T011 EUnit selectors executed **55 tests: 54 passed, one failed**.
The sole remaining failure is the preauthored T012
`prepare_snapshot/4` compiler-diagnostic gate, not a validator failure.
This run includes the 1,000 bounded malformed schema trials and existing
routing properties. Two previously unreachable byte-concatenation tests
assumed `json:encode/1` returned a binary; explicit `iolist_to_binary/1`
conversion now lets those assertions execute. Output:
`_build/f10-runtime-config-validation/f10-schema-t011.log`.

Production xref and Dialyzer pass, preserving opaque identities without casts.
The first Dialyzer run exposed a closed-context type mismatch and unreachable
validation branches; startup now passes only its explicit two-field context.
The configuration CT rerun passes **2/20** (missing/invalid state directory
rejection), with **18 expected failures** awaiting templates/startup integration
and later stories, not passing warm/recovery evidence. Output:
`_build/f10-runtime-config-validation/f10-integration-t011.log`.
Seven focused documentation gates pass: source/API inventory, configuration
tables/readers, module examples, Markdown examples and guide links.
Changed implementation modules/tests pass targeted formatting. Whole-file
formatting still flags pre-existing,
unchanged executable forms in `opendsc_service` and `opendsc_registry`;
they were not broadly reformatted. The hand-formatted documentation inventory
is outside the formatter's default targets and passes its documentation gates.
`git diff --check` passes. No implementation extension hooks are registered.

T012 defines typed prepared snapshots, per-definition opaque reference
revisions and transport inverse-intent records in `opendsc_config`. Its pure
`prepare_snapshot/4` compiles the complete normalized operational contents
through the existing routing compiler and returns an error if any compiler
diagnostic is present. The built-in RFC 6733 dictionary descriptor builder now
lives in `opendsc_routing` and the Diameter service reuses it; there is one
implementation, not a second compiler. Snapshot terms contain only schema
version, reserved version, normalized operational contents, compiled routing
and peer revisions.

Changed peer definitions receive fresh revisions even when the ID is reused;
unchanged definitions carry the previous revision through route-only changes.
The tests cover editing a peer away and back without reviving its earlier
revision. Candidate versions must be positive, and malformed operational or
previous-snapshot envelopes are rejected explicitly.

The combined pinned EUnit selectors pass **57/57**, including the 1,000
malformed-input trials, route properties, complete snapshot capture,
revision preservation/invalidation and compiler-diagnostic rejection.
Production xref and Dialyzer pass. Documentation reader metadata and the
module doctest inventory are kept aligned with startup ownership.

T017's manager foundation is complete. The registered `opendsc_config`
manager defines the attempt/action/inverse model, redacts
`gen_server:format_status/1`, validates known version digests, derives its
high-water mark and rejects a boot snapshot that aliases a known version with
different content. Its focused manager suite passes **6/6**; formatting, xref
and Dialyzer pass. Runtime reservation/gap and caller-timeout semantics remain
assigned to T021/T024/T057; lifecycle protection against losing
active-unpersisted state remains assigned to T020/T039. This foundation is
not runtime mutation or F10 acceptance.

T018 adds staged generation tokens carrying the exact peer revision,
change identity and dedicated listener endpoint. Each transport Ref is bound
to one generation; admission checks the selected identity and actual local
endpoint, and retired generations cannot reconnect, gain revisionless routing
authority or let late watchdog/down events alter replacement state. Ref-scoped
retirement joins every owner, including pending owners, without joining
unchanged peers. The TCP/SCTP wrappers synchronously register the token before
stock OTP transport startup and remove the private metadata option before
delegating.

T019 starts one listener Ref only for each assigned inbound endpoint, retains
outbound transport ownership, and passes the captured peer revision into
generation staging. Production CER tests prove same-IP peer identities remain
endpoint-bound and wrong identities receive 3010; unassigned catalogue entries
produce no Ref. An occupied-port failure proves startup releases its staged
assignment. Registry EUnit passes **40/40**, service listener CT passes **2/2**,
and formatting, xref, Dialyzer, documentation CT (**9/9**) and
`git diff --check` pass.

T020 wires guard/config/registry/alarm/service ownership in dependency order.
Startup selects a validated primary, schema-2 seed or LKG; children acquire
manager-owned configuration, bootstrap commits after resources start, and
public application-start confirmation gates dispatch and boot promotion.
Shutdown quiesces and disarms the guard. Startup failure does not promote an
LKG, and the shipped example uses private state storage plus dedicated listener
references. The focused manager/store/supervisor/guard/routing EUnit selectors
pass **125/125**, the owned-node bootstrap CT cases pass **5/5**, documentation
CT passes **9/9**, and formatting, xref, Dialyzer and `git diff --check` pass.
The full configuration suite still fails on warm-operation and persistence/
recovery cases owned by later tasks; those failures remain visible and are not
counted as T020 evidence.

At the T020 checkpoint, runtime mutations, warm rollback and persistence
retry/recovery were incomplete. Later work below supersedes that status; the
T020 test results above remain historical evidence for that checkpoint only.

<!-- example: manual; runnable F10 support and owned-node feasibility validation -->
```sh
rebar3 eunit --module=opendsc_config_test_support_tests,opendsc_config_guard_tests
```

### US1 internal MVP evidence (T021-T028)

Hot `apply/2` of route and default-route changes is implemented in the
configuration manager: strict validation, preparation, atomic publication of
one `{opendsc, config}` snapshot, then durable persistence. An applied-but-
unpersisted version is reported without rollback. The relay callback captures
that snapshot once per request and uses the pinned peer revisions for every
attempt. The manager now reconciles warm peer changes, compensates known
failures, exposes history/rollback, and schedules serialized persistence
retries. Stored and exported documents keep only the address form the schema
accepts, so an export re-applies unchanged.

The governance and snapshot EUnit modules pass (40 tests), the full EUnit run
passes (611 tests), and the routing CT suite passes **12/12**. The suite now
uses per-peer listeners, peer revisions and a published snapshot; the real-
application cases assert the first request after an acknowledged apply uses the
new route, a route-less version answers 3003 with no delivery to any peer, a
rejected candidate leaves routing unchanged, and the applied version survives
an application restart. These results predate the latest manager changes and
do not establish warm peer, retry/recovery, rollback or full F10 acceptance.

<!-- example: manual; US1 hot-apply validation -->
```sh
rebar3 eunit --module=opendsc_config_tests,opendsc_config_snapshot_tests
rebar3 ct --suite=test/routing/opendsc_routing_SUITE
```

## Test-first validation commands

Run from the repository root. Set the pinned runtime on PATH and use one
build directory for EUnit, CT and combined coverage. These are contributor-run
commands. The spike starts only suite-owned Diameter services; no existing
service or privileged filesystem resource is changed.

<!-- example: manual; runnable standalone topology spike on the pinned runtime -->
```sh
export PATH=/home/opendsc/.kerl/29.1.2-sctp-tls/bin:$PATH
export ERL_FLAGS='+S 2:2'
export REBAR_BASE_DIR="$PWD/_build/f10-runtime-config-validation"

rebar3 ct --suite=test/transport/opendsc_config_lifecycle_spike_SUITE
```

The spike uses uniquely named Diameter services and loopback ephemeral ports,
does not stop any existing service, and cleans up its own resources. SCTP
unavailability is a failure, not a skipped/passing topology proof.
Only connection-refused/cant-associate startup races are retried to a fixed
deadline; other errors fail explicitly.

The T011/T012 schema and snapshot-focused EUnit selectors pass, as do the
T013 store, T014 guard and T015/T016 observability selectors. The
configuration CT suite remains blocked at its not-yet-integrated startup
contract; the T018 registry-generation assertions pass, while complete warm
action, service-listener and dispatch integration remain unimplemented.
The snapshot property module has not been authored yet:

<!-- example: manual; runnable expected-red F10 schema and durable-store selectors -->
```sh
rebar3 eunit --module=opendsc_config_tests,opendsc_config_schema_tests,opendsc_config_store_tests
rebar3 ct --suite=test/config/opendsc_config_SUITE
```

<!-- example: manual; proposed F10 selectors require test generation and implementation -->
```sh
rebar3 eunit --module=opendsc_config_snapshot_tests
```

Retain the negative shared-listener characterization and positive dedicated
proofs. The user approved one cold endpoint per inbound peer and explicit
legacy migration. Before production integration author additional free-slot,
exclusive assignment, startup bind failure, duplicate/pending-owner join,
SCTP multihoming/parameters, endpoint swap and migration assertions. Never
substitute shared-ref teardown or a mock that hides it.

Author compensation, admission-race, crash-point and fatal-stop assertions
before their production paths. Mock-transport startup failure exercises
partially completed warm changes. The mock selector/fault hooks exist only in
test builds, never as an operator-selectable production transport/module.
Change permissions only on an owned private directory
**after apply/before persist**, verify real `eacces`, and restore
permissions/files even when assertions fail. Inject deterministic storage
failures as well as that real permission case.

## End-to-end scenarios and expected outcomes

| Scenario | Expected observation |
| --- | --- |
| Add route through `apply(Expected, Document)` | Next request begun after applied acknowledgement follows it without node restart |
| Concurrent changes based on V | First applies W; second rejects version_conflict on W with no warm effect |
| Invalid/unsupported/cold mixed candidate | No snapshot/version/transport change; bounded config.rejected |
| Candidate-only connection before commit | No application forwarding/dispatch; unchanged peers remain usable |
| Add inbound peer using spare `listener_id` | Dedicated listener installed without restart; candidate-only application traffic denied until commit |
| Unknown/conflicting listener reference | Whole candidate rejected before effects; adding catalogue capacity requires restart |
| Remove established peer | Dedicated inbound/connect Ref, targeted cause-2 DPR, bounded complete-owner join, unaffected peers usable |
| Fail each middle warm action | Old contents/version restored, exact prior transport intent; no config.applied |
| Fail compensation / kill authority during change | Traffic fence and nonzero guarded test-node exit, not a successful rollback |
| Fail persistence after apply, then apply B | B active; major persistence alarm; retry never writes obsolete A over B |
| Restore storage | Latest required primary/history/recovery state persists, exact config.persisted and alarm clear |
| More than N applies and explicit rollback | Exactly newest N API versions, independent LKG, new rollback version/source |
| Corrupt primary then restart | Valid LKG selected, major recovery alarm; primary bytes untouched and no primary retry |
| Explicit apply after fallback, identical content allowed | New version persisted deliberately; recovery alarm clears without LKG runtime promotion |
| Invalid primary and LKG | Startup refuses; no empty-config substitution |
| Legacy migration | Identities/routes preserved with explicit exclusive endpoint mapping; ambiguous/shared assignment requires coordinated cold migration, never silent remapping |
| Crash at every publication boundary | Only coherent validated primary/history or explicit LKG recovery; never orphan activation |
| Marker privacy probes | Zero secrets, raw paths/configured values or application payloads in required logs |

PropEr must use the real reader/route/peer path under generated successful,
failed and compensated changes. Assert a single version for the entire
request and every retry, including old requests crossing same-ID replacement.
A standalone immutable-map property is insufficient.

## Regression, documentation and release gates

After implementation, run the complete ordered sequence in
[testing.md](../../docs/development/testing.md), including coverage begin/check,
compile/format/xref/Dialyzer, EUnit+CT coverage in the same build directory,
the 80% handwritten-core threshold, dependency check/audit, generated
catalogues/README and strict ExDoc. Do not turn unavailable scanners into clean
results. Keep the existing F1 T051 waiver wording and all mandatory error paths.

The existing focused documentation checks are runnable now:

<!-- example: manual; focused contributor documentation validation -->
```sh
rebar3 ct --suite=test/governance/opendsc_docs_SUITE --case=markdown_examples,guide_links
```

Record route activation and graceful removal from local synthetic/loopback
peer tests as the required FR-022/SC-012 evidence. Any external run is
optional and reported separately. F10 remains not deployable until all
production acceptance evidence and repository gates are obtained.

## 2026-11-11 implementation checkpoint

The manager now exposes retained history and rollback to retained or
last-known-good content. Rollback revalidates the target as a new version;
the store verifies retained version files before use. Persistence failures
schedule a single manager-owned retry, defer retries behind queued mutations,
and keep startup last-known-good promotion as a separate exact-document
obligation. The SCTP relay fixture now uses dedicated schema-2 listener
endpoints and waits for both watchdog-ready connections before sending traffic.

After these changes, `rebar3 compile`, `rebar3 as test compile`,
`rebar3 xref` and formatting checks for the touched Erlang files passed on
OTP 29.1.2. At this initial checkpoint test suites were not rerun: the environment denied execution of
the Common Test suite. The earlier 611/611 EUnit result, 18/22 configuration
CT result and 4/5 SCTP CT result predate this checkpoint and must be rerun
before acceptance.

The SCTP relay failure log shows the configured wildcard route was present;
the incoming request was instead rejected with 3002 while the lifecycle guard
still denied dispatch during asynchronous startup confirmation. The test also
accepted any Diameter packet from the HSS association as the forwarded
request, so a watchdog request could satisfy the receive before the relay
request. `opendsc:start/0` now waits up to 30 seconds for dispatch readiness,
and the SCTP relay case waits for the guard and handles watchdog requests
before asserting the forwarded command and end-to-end ID. `rebar3 as test
compile`, `rebar3 xref`, `rebar3 dialyzer`, `rebar3 fmt --check` and
`git diff --check` pass after these changes. At that checkpoint Common Test remained unrerun due
the prior permission denial; later behavioral verification is recorded below.
The pinned `rebar3 eunit --cover` run completed **612 tests with zero
failures** after these edits.

The existing US2 API-driven CT case now additionally authors occupied-listener
rollback, wrong-endpoint rejection, endpoint reuse under a new peer, same-ID
endpoint swaps, two-peer targeted teardown with unaffected peer traffic, and
outbound add/edit/remove assertions. Test-profile compilation and formatting
passed before these assertions were executed. The subsequent configuration
suite result is recorded below; wider T029-T041 acceptance remains open.

## 2026-11-11 SCTP and persistence regression checkpoint

The original SCTP suite subsequently passed **5/5**, including `sctp_relay`
with command 316 and identifier preservation. T073 is complete. The expanded
configuration suite passed **22/22**, including the warm API mutations and
all four persistence/recovery/history cases named in T075. T075 is complete;
this does not establish every requirement in T044-T063.

The failures required three corrections: disabling the test hook must accept
`undefined`; primary retries must publish the existing retained history rather
than prepend the active version a second time; and validated retained/LKG IDs
must contribute to version allocation without becoming startup authority.
The new runtime SCTP multihoming/parameter-set case independently passed
**1/1**, including targeted removal and unaffected-peer watchdog traffic.

Focused manager, history, store and fixture EUnit regressions then passed
**111/111**. Additional rollback coverage exposed an unavailable-version error
for applied-but-unpersisted retained contents. Rollback now verifies trusted
manager-owned contents when no numbered identity exists, while durable targets
still undergo file-integrity verification. The tests cover successful rollback
to a pending retained version and rejection of a tampered durable target.
Alarm-fixture teardown now joins its owned process to avoid cross-test races.

A subsequent complete six-case SCTP run passed **5/6**: all original cases
passed, but an added actual-address assertion exposed missing SCTP address
fields in `routing_context/1`. The registry now reuses its existing SCTP
allowlisted field mapping. Production compile, xref and Dialyzer pass after
that correction. The verification CT rerun was denied by the environment;
at that checkpoint the six-case SCTP gate, T031/T074 and full acceptance remained open. Earlier
successful CT runs are real evidence, not a substitute for that final rerun.

The subsequent pinned `rebar3 eunit --cover` run passed **614/614**. After
adding the SCTP registry-context regression, the combined registry/config/
store/manager/fixture selectors passed **153/153**, including that new case.
`rebar3 fmt --check`, `git diff --check`, generated catalogue `--check` and
README `--check` also pass. The full EUnit run used the existing build
directory and precedes the additional focused regression; this is not the
fresh ordered EUnit-plus-CT acceptance sequence or combined coverage proof.
Public configuration and increment documentation now describe the implemented
API while retaining the explicit not-deployable status.

## 2026-11-11 final SCTP gate

After explicit renewed authorization, the following command exited **0** on
OTP **29.1.2** / rebar3 **3.28.0**:

<!-- example: manual; executed final six-case SCTP verification -->
```sh
PATH=/home/opendsc/otp/29.1.2/bin:$PATH rebar3 ct --suite=test/transport/opendsc_sctp_SUITE
```

**All six cases passed, with no failures or skips:** inbound CER, outbound
CER, multihomed inbound, wrong-remote rejection, relay and runtime multihomed
peers. This verifies the public SCTP local/remote address-context correction,
per-peer heartbeat options, targeted cause-2 DPR/DPA removal, endpoint reuse,
occupied-port compensation and unaffected association traffic. Relay command
and identifier preservation assertions remain intact.

The SCTP gate is closed; T031 and T073 are complete. Authorization was
restored for that SCTP rerun. T074 still requires wider T029-T041 evidence, and
full F10 interoperability, documentation and ordered acceptance remain open.
The focused documentation CT checks `markdown_examples` and `guide_links`
also pass **2/2** after synchronizing the configuration example's inventory
line with the updated guide.

## 2026-11-11 warm-pipeline checkpoint and current blockers

The warm action engine now records each intent before execution and the
confirmed result and inverse after execution. Added transports are compensated
only when the service inventory matches the recorded Ref; an inventory
mismatch is uncertain and cannot be reported as a successful rollback.
Known compensation errors now include the API contract's `phase` and `reason`.
The pinned configuration CT selectors `warm_step_failures`,
`candidate_before_peer_up`, `same_id_replacement`, `inverse_failure`,
`late_start_result` and `warm_api_changes` passed **6/6** after these changes.

A subsequent test-only change authored 100 seeded real warm/hot/compensation
traces, a wrong-inventory check and a held retry across same-ID replacement.
The requested formatting and configuration CT command for those new tests was
permission-denied, so they have not been verified and T030/T040/T074 remain
open. The earlier 6/6 result predates these test-only additions.

The F7 lab configuration contains peer addressing settings but no identified
automated peer control or traffic-trigger mechanism. No independent peer pass
has been performed. A local `freeDiameterd` executable was not found on PATH;
the requested independent-daemon version probe was permission-denied. No
package was installed and the external peer environment was not changed.
FR-022, SC-012 and T070 remain open; the denied daemon action and denied
configuration validation must not be represented as successful evidence.

Architecture, lifecycle, threat-model and ADR guidance has been updated to
describe the current ownership boundaries and explicitly retain F10/F9
acceptance limitations. The README, project-plan, changelog, increment and
configuration guide now describe the current F10 status, whole-document
rejection and dedicated-listener migration. The pinned documentation
governance suite subsequently passed **9/9**, including reader inventory,
negative controls, examples and guide links. The schema reference tables still
contain legacy cold classifications, which the guide identifies explicitly;
an attempted update of those table classifications was permission-denied.
The experimental metadata change was reverted and the documentation suite
passed **9/9** again. Correcting and validating those classifications remains
open under T066.

The subsequent combined whitespace, README and catalogue validation command
was permission-denied and was not retried. T066-T069 remain open: the documentation
suite does not replace those checks, the blocked formatting/tests, or their
story prerequisites. Independent interoperability and whole-feature
acceptance also remain open.

## 2026-11-11 legacy migration coverage

The pinned `rebar3 eunit --module=opendsc_config_schema_tests` run passed
**18/18** after formatting that test module. The new fixtures compare legacy
and schema-2 contents for generated and explicit listener IDs, IPv4/IPv6,
TCP and single-/multihomed SCTP, named/default SCTP parameters, route
shorthand and pools. They verify independent primary/LKG peer-set mappings,
duplicate/incompatible/unknown assignments and schema-1 listener-ID rejection.
The bounded generator exercises **128 seeded trials** (seed 1701), including
whole-source rejection of dangling routes. This completes T049's schema
assertions; actual startup/fallback and recovery-alarm integration remain
open under T050/T056.

## 2026-11-11 persistence retry unit coverage

The pinned `rebar3 eunit --module=opendsc_config_tests` run passed **39/39**.
T042 uses deterministic store faults to verify one retry timer, a rejected
obsolete token, active versions 2/3 versus durable version 1, and publication
of version 3 and its existing history without another apply event or version.
The manager performs writes synchronously, so no asynchronous write-result
message exists. A separate failed startup promotion preserves the exact
proven version 1 as last-known-good after version 2 becomes active and durable;
the persistence condition clears only after that obligation completes. These
are injected faults, not the real unprivileged permission and crash-boundary
integration evidence required by T043/T048.

The expanded manager module subsequently passed **51/51**, including 12
injected version, primary and cleanup failure boundaries. It checks active
versus acknowledged durable versions, no premature persisted event or alarm
clear, retry publication and independent last-known-good retention. Post-rename
and cleanup failures explicitly leave version 2 visible on disk while version 1
remains the last acknowledged durable version. These unit cases do not replace
T043's real-storage CT failures or T048's crash/warm integration.

T043 now also has an authored 12-boundary real-node storage-fault matrix in
`opendsc_config_SUITE`, covering applied traffic, active/durable status,
retained recovery, and major-alarm/log transitions. `rebar3 as test compile`
passes, but the new CT matrix has **not** been executed; the configuration-test
authorization blocker remains, so T043 and T048 are still open.

The registry EUnit module passed **43/43** with an additional same-ID
replacement interleaving: a duplicate candidate is refused while the old
generation is admitted, retirement fences the old owner before its join, and
the replacement is never eligible for the old revision, even after late old
events. This is supplementary unit evidence; T030's actual callback/traffic
retry test remains unverified.

An API-driven TCP scenario for two connected outbound peers is now authored
and test-profile compilation passes. It holds the removed peer's DPA while
checking traffic and Ref preservation on the other peer, then repeats the
removal without a DPA and asserts the shutdown bound. The scenario has not
been run because configuration CT remains authorization-blocked; T029, T041
and T074 therefore remain open.

The public `apply/2` and `rollback/2` type specifications now include
compensated and fatal warm outcomes; rollback also specifies its persistence
status and source version. Production compilation and Dialyzer pass. This
does not complete T066 or synchronize the blocked change-class tables.

Runtime persistence and recovery alarm delivery failures are now reported
through the existing bounded integration-error event instead of being silently
discarded. Failed condition transitions are retried; a newer persistence
failure supersedes a pending clear. The pinned manager EUnit module passes
**56/56**, and a combined manager/store/alarm run passes **142/142**. Xref,
Dialyzer, manager-test formatting and the focused public-API/reader
documentation checks (**2/2**) pass. The manager source formatting check
reports a style issue; the subsequent formatter-diff inspection was denied.
The configuration CT and T046 acceptance gates remain open.

Startup confirmation now retains an acknowledged primary version when its
required persistence alarm cannot be delivered. A later confirmation retries
the alarm before activation and preserves both primary and recovery-copy
obligations when both writes failed. The manager EUnit module now passes
**59/59**; the combined manager/store/alarm selectors pass **145/145**, and
Xref and Dialyzer pass. These isolated manager assertions do not replace the
real startup/lifecycle CT required by T050 and T056.

The application startup confirmation worker makes the initial confirmation
attempt; after an alarm-delivery failure the manager now retries confirmation
using its existing serialized timer. Manager tests cover a real timer firing,
continued rejection while alarms are unavailable, startup with an outstanding
older recovery copy, and fallback without primary repair. The manager module
passes **63/63** and the combined manager/store/alarm selectors pass **149/149**;
Xref, Dialyzer and manager-test formatting pass. Real application lifecycle
failure and recovery remain unverified under T050/T055/T056.

A schema-valid seed or managed primary whose routes cannot be prepared now
falls back to a usable last-known-good document. Manager regressions verify
both source forms, untouched primary bytes, the recovery alarm, high-water
preservation for the managed primary and refusal when recovery is invalid.
The manager EUnit module passes **66/66**; Xref, Dialyzer and manager-test
formatting pass. T050/T051/T056 still require their real lifecycle evidence.

Startup now indexes validated stored version identities before selecting a
source. An unversioned seed receives an ID above the known recovery and
numbered versions; conflicting contents for an existing ID fail explicitly.
Manager tests cover both recovery-only and higher orphan IDs, preserve seed
authority over the orphan, and reject a conflicting recovery copy. The
manager module passes **69/69**, and the combined manager/store/alarm selectors
pass **155/155**; Xref, Dialyzer and manager-test formatting pass. History and
full startup acceptance remain open under T057/T060 and T050/T056.

Rollback and standalone recovery reads now compare validated stored content
against the manager's known version digest. Two injected rehashed-content
regressions demonstrate rejection of a conflicting retained version and
unavailability of a conflicting recovery copy. The pinned manager EUnit
module passes **71/71**; `rebar3 eunit
--module=opendsc_config_tests,opendsc_config_store_tests,opendsc_alarm_conditions_tests`
passes **142/142**, and Xref, Dialyzer and manager-test formatting pass.
These injected reads are not physical tampering tests; T058/T061/T063 and
the configuration CT gate remain open.

Recovery-copy availability now also requires the version and digest of an
observed or startup-proven promotion target, not merely any known applied
version. Injected reads reject an unproven retained version substituted as
LKG. Promotion regressions cover both failure before rename and uncertain
directory sync after rename, followed by successful retry.

The manager now informs the lifecycle guard when a retry durably publishes
the current primary, and records primary durability independently of an
older pending recovery promotion. A rejected or expired guard completion
cannot produce an applied/rolled-back result: the authority exits and emits
a bounded failure event. These manager tests use a non-fatal stand-in that
executes the guard's actual call handlers; they do not prove fatal node
shutdown or warm integration. The manager module passes **78/78**; the
combined manager/store/alarm-condition/log-event selectors pass **153/153**.
Xref, Dialyzer, manager-test formatting and logging-source formatting pass.
T039, T044-T048 and T058-T063 remain open pending their required integration
evidence; the manager-source formatting blocker is unchanged.

Additional manager assertions cover exact N-version retention, immutable
canonical export across a failed publication and retry, independent LKG
rollback, rejected-update exclusion, and managed startup high-water indexing
across primary, history and LKG. The manager module passes **80/80** and the
same four focused EUnit selectors pass **155/155**. Compensated warm-history
and full history/rollback integration evidence remain open under T063.

T057's manager-level history assertions now also verify that a compensated
attempt does not enter history and its reserved version is not reused. The
test exercises manager compensation with service/registry stand-ins, not live
transports. Export checks also exclude fixture paths and managed metadata.
The pinned manager EUnit module passes **81/81**; real warm compensation and
rollback acceptance remain open under T040/T063. The combined
manager/store/alarm-condition/log-event selectors pass **156/156**.

An additional stand-in-based regression exercises expired guard completion
after a compensated warm attempt: the authority exits and reports
`restoration_failed` rather than `rolled_back`. Manager EUnit passes
**82/82**; this does not replace T039's owned-node fatal-shutdown tests.

The supervised authority now requires its guard and remembers the bound guard
PID. If that guard disappears, startup confirmation refuses before writing
the seed or promoting LKG, and a post-commit or retry acknowledgement cannot
silently proceed as though the manager were an isolated guardless fixture.
Stand-in regressions cover these cases and the supervisor child specification.
The manager module passes **86/86**; the combined manager/supervisor/store/
alarm-condition/log-event selectors pass **162/162**, with Xref and Dialyzer
passing. Adding the separate manager-initialization selector gives
**168/168**. Actual guard-loss/lifecycle CT and source formatting remain open.

The manager now checks its bound guard before retry work and after startup or
retry storage operations. If the guard disappears during a primary write, it
exits before starting a subsequent recovery promotion; loss during a failed
write or recovery promotion also stops the authority. An already in-flight
write may finish before the loss is detected and is not acknowledged as
successful. If the guard dies while handling a completion or persistence
acknowledgement, the authority emits the bounded failure instead of leaking
the failed call or reporting success. An already-fenced guard is rejected
before startup or retry writes and cannot acknowledge persistence. A pending
retry after fatal restoration stops the authority without writing. Losing the
enforcer before guard activation also fences the guard. Stand-in and direct
handler regressions cover these paths, not real-node fatal shutdown. On the
pinned runtime, `rebar3 eunit --module=opendsc_config_tests` passes **99/99**, and
the combined manager, initialization, supervisor, store, alarm-condition and
event selectors pass **181/181**. The hot snapshot unit selector passes
**5/5**; it is not a warm or wire-traffic acceptance test. Xref, Dialyzer and
manager-test formatting pass, as does documentation CT (**9/9**); the actual
lifecycle CT and production-source formatting gates remain open.

After the guard and enforcer-loss changes, the previously authorized pinned
`rebar3 ct --suite=test/transport/opendsc_sctp_SUITE` passed **6/6** again.
This does not replace the blocked configuration/warm CT or independent-peer
gate.

Storage publication errors now identify whether history, primary or retention
cleanup failed. Status keeps a prior cleanup obligation alongside a newer failed
publication and reports bounded reasons, including unknown post-rename or
cleanup durability, including a failure after an earlier deletion in the same
cleanup pass; recovery promotion remains independent. Manager tests cover
failure boundaries, multiple newer attempts, alarm clearing and uncertain LKG
promotion. The pinned manager selector passes **104/104**, and the combined
manager, initialization, supervisor, store, alarm-condition and event selectors
pass **186/186**; Xref, Dialyzer and manager-test formatting pass. Documentation
CT passes **9/9**, and the authorized SCTP suite passes **6/6** after the status
changes. T045 and T062 remain open pending their required integration evidence,
and production source formatting remains unresolved.

Temporary-file deletion and directory-sync failures now remain pending,
including recovered reserved temporary files. Replacements and symlinks are
not deleted; retries are guard-fenced and independent primary/LKG work can
progress. Startup syncs the protected directories before acknowledging loaded
managed files, retries unconfirmed syncs, and resumes cleanup of obsolete older
history after a valid primary. Fallback performs no implicit primary rewrite
or history pruning. A completed explicit repair clears the recovery condition
after all remaining obligations finish. `config.persisted` now identifies
primary/history publication rather than a potentially obsolete LKG promotion.

On the pinned runtime, the manager EUnit module passes **137/137** and the
combined manager, initialization, supervisor, store, alarm-condition and event
selectors pass **219/219**. Xref, Dialyzer and manager-test formatting pass;
documentation CT passes **9/9**, and the authorized SCTP suite passes **6/6**.
These are injected-fault and process-restart regressions, not physical
power-loss certification. Configuration/warm CT, genuine permission and crash
integration, production-source formatting, independent-peer interoperability
and the fresh ordered acceptance sequence remain open. F10 is not deployable.

The pinned `opendsc_config_schema_tests` selector also passes **18/18**,
including 1,000 deterministic malformed schema inputs with seed 731. T064
remains open: that unit evidence does not establish the required real warm
request/peer traces or isolated negative controls.

## 2026-11-11 transport generation retirement

The registry now retains the generation associated with a transport Ref when
its final owner has already exited. The service also supplies the exact staged
generation during retirement, so a Ref can be fenced and its listener claim
released after joining even if its first transport callback has not run.
Mismatched metadata fails explicitly; a live retiring owner keeps the listener
claimed until it terminates. The pinned registry EUnit selector passes **47/47**,
the explicitly authorized SCTP suite passes **6/6**, documentation CT passes
**9/9**, and Xref and Dialyzer pass. TCP warm/callback and full integration
gates remain open.

At this checkpoint the registered `config.migrated` event was not emitted and
the stored-LKG verifier rejected schema-1 artifacts. A subsequent manager EUnit
invocation was denied. Later authorized work below supersedes this status;
T052 remains open for managed legacy history and live startup evidence.

## 2026-11-11 unavailable SCTP startup check

The service now rejects a complete transport plan when an inbound or outbound
peer needs unavailable SCTP, rather than silently skipping an outbound peer.
A test-only availability override reproduced the original partial startup and
now verifies rejection of mixed TCP/SCTP and inbound SCTP plans, release of
listener claims, and unaffected TCP-only startup. The standalone service
listener suite passes **3/3**, the authorized real-SCTP suite passes **6/6**,
the affected public-API/module documentation cases pass **2/2**, and Xref and
Dialyzer pass on the pinned toolchain.

At this checkpoint the safeguard was service-level only. Later manager work
below also probes SCTP during source selection. T051 remains open for live
startup and listener/resource failure recovery; the override does not establish
behavior on an actually unsupported host.

## 2026-11-11 publication consistency check

The store now validates the complete publication before any I/O: the active
history document must match the primary's canonical contents, and every
numbered version must be standalone. Non-document history entries are rejected
explicitly. Previously, conflicting active contents or an embedded history
manifest could be acknowledged while making the primary unreadable.

Four test-first regressions verify rejection without changing the existing
primary, retained version or LKG and without creating a new version file.
Valid primary/manifest republication remains supported. The pinned store
EUnit suite passes **68/68**; Xref and Dialyzer pass. Full persistence and
startup integration gates remain open.

## 2026-11-11 generation-to-transport binding

A staged peer generation now binds to at most one transport Ref, while multiple
owners on that Ref and legacy bindings remain supported. Previously a different
Ref could retire the generation and release its listener while the original Ref
still had live owners. Two new registry regressions failed before the guard and
passed afterward. The full selector then passed **48/49**: an existing
wrong-endpoint test had associated one generation with two Refs. That test now
uses the same Ref for both owners while retaining its wrong-port rejection
assertion. After authorization was restored, the registry selector passed
**49/49**, then **53/53** with the wildcard regressions. T030, T034, T041 and
T074 remain open.

After the guard, the separately authorized SCTP suite passed **6/6** on the
pinned toolchain, and Xref and Dialyzer passed. Subsequent TCP warm-integration
evidence is recorded below.

## 2026-11-11 listener device compatibility

Schema validation now requires an inbound peer and its listener to have the
same device, including when neither is bound, as required by F8 FR-005b and
the registry. Previously an unbound peer could select a device-bound listener
that the registry would reject, or make legacy inference appear ambiguous.
Focused TCP, multihomed SCTP and legacy-inference regressions cover matching,
mismatched and absent devices. The schema and store suites pass **89/89**
combined; the authorized SCTP suite passes **6/6**, documentation CT passes
**9/9**, and Xref and Dialyzer pass. These results do not replace
startup/fallback or isolated VRF integration.

SCTP parameter warnings now follow the committed snapshot rather than
transport planning. Real SCTP cases cover a failed addition, candidate and
compensation isolation, successful changes, removal, SCTP-to-TCP replacement,
unavailable alarm delivery, superseded retries and alarm-store restart.
Delivery failures are logged and retried without reporting a rollback after
commit. The warning event still omits the retransmission values, path count
and set name required by F8 FR-023; catalogue work remains outstanding.

F5 peer-down, realm-unreachable, duplicate-connection and capabilities
conditions now reconcile with committed peer revisions and route realms.
Unchanged conditions retain their grace and debounce timers; retired conditions
are cleared, stale delivery retries are superseded, and a restarted alarm
state owner receives current raised conditions. Store-side version checks
fence stale submissions, and staged or retired owners cannot affect committed
conditions. Real warm cases cover additions, removals, failed and successful
same-ID replacements, hot route changes, alarm delivery failures, recovery
and state-owner restart. T074 remains open for the other US2 evidence.

The schema accepts wildcard endpoints and peer local addresses. Accepted
connections report concrete local addresses, so the registry now matches
wildcards by address family while retaining listener, port, device, remote and
identity checks. Four registry regressions cover IPv4 and IPv6 TCP/SCTP with
negative isolation assertions; real IPv4 and IPv6 TCP warm cases and an IPv4
SCTP admission case also pass. Real IPv6 SCTP admission remains unverified.

## 2026-11-11 authorized registry and warm checks

After authorization was restored, the registry EUnit suite passed **49/49**
and the configuration-manager EUnit suite passed **137/137**. The first
warm-integration selection passed 11 cases and failed two because the tests
assumed the registry immediately evicted retired owners. The tests now observe
the replacement owner directly and assert both the old and new revisions; the
100-step trace also returns the required `ok` after reporting its result.

The following selection now passes **20/20**, including
100 real warm traces with seed 41, the same-ID retry case and both wildcard
TCP cases, plus five F5 alarm-reconciliation cases. The combined registry,
manager and alarm EUnit selection passes **219/219**,
and the expanded real-SCTP suite passed **13/13**. Xref, Dialyzer and
documentation CT (**9/9**) passed:

<!-- example: manual; reason: runs owned warm-configuration integration fixtures -->
```sh
rebar3 ct --suite=test/transport/opendsc_sctp_SUITE
rebar3 eunit --module=opendsc_registry_tests,opendsc_config_tests,opendsc_config_manager_tests,opendsc_alarm_tests,opendsc_alarm_conditions_tests
rebar3 ct --suite=test/config/opendsc_config_SUITE --case=warm_step_failures,candidate_before_peer_up,same_id_replacement,pending_and_duplicate_join,late_start_result,authority_loss,guard_loss,inverse_failure,shutdown_during_warm,warm_api_changes,warm_outbound_targeted,warm_snapshot_traces,same_id_retry,wildcard_ipv4,wildcard_ipv6,warm_condition_membership,warm_condition_generation,warm_condition_hot_route,warm_condition_retry,warm_condition_recovery_snapshot
rebar3 xref
rebar3 dialyzer
rebar3 ct --suite=test/governance/opendsc_docs_SUITE
```

These results do not complete the remaining US2 cases, recovery/rollback
acceptance, formatting, optional external interoperability evidence, or full
F10 acceptance.

## 2026-11-11 startup selection and legacy recovery

Startup source preparation now uses the service's SCTP capability check, so a
TCP-only last-known-good can be selected when an SCTP primary is unavailable.
A digest-verified standalone schema-1 last-known-good is migrated under a new
version above known IDs, preserving the original version's content identity.
The manager emits bounded `config.migrated` events without implying activation
and promotes the migrated recovery only after startup confirmation. A failed
promotion remains retryable independently of newer primary publication.

The manager/store/event EUnit selection passed **222/222** before final
provenance and documentation cleanup. A later combined EUnit rerun including
alarm and event modules was denied as outside the restored authorization; it
was not rerun or split. After renewed authorization, the narrowly scoped
manager, store and manager-initialization EUnit selection passed **224/224**.
The authorized non-alarm warm selection passed
**15/15**, the six real-SCTP cases passed **6/6**, documentation CT passed
**9/9**, and Xref and Dialyzer passed. The existing `same_id_retry` warm case
was added to the suite's `all/0` and passed **1/1** after registration.
Manager-test formatting passes; the full configuration CT file's formatting
check fails both with and without that registration. Production formatting
and the full acceptance sequence remain blocked.

These are not full startup-recovery acceptance: SCTP unavailability was
injected, actual listener/resource failure does not yet trigger source
fallback, managed schema-1 primary/history sources remain unsupported, and
the non-warm lifecycle integration cases have not been reauthorized.

An isolated negative-control copy was prepared, but the build-link change
needed to keep its test build independent was denied. No negative-control
mutation or test ran. Architecture, lifecycle, ADR and threat-model guidance
now state the actual listener-failure recovery limitation; documentation CT
passes **9/9** after updating the diagram inventory.

The user ran the focused `late_start_result,outbound_local_start` CT selection
against the previous production code: **0/2 passed**. A start released after
its step deadline was applied, and an outbound peer with the unbindable local
address `192.0.2.1` was also applied. The deadline fix made
`late_start_result` pass in the user's subsequent run; outbound startup still
needed an exact transport outcome.

Outbound startup now checks the registry outcome for the exact Ref. TCP
connector socket failures are classified so local bind failures reject and
compensate, while remote failures such as `econnrefused` remain valid
unavailable peers. SCTP reports successful local socket creation only after
the pinned `diameter_sctp:start/3` has opened and bound its socket. The
regression verifies both fixture preconditions and both actual connector
failure events. The registry EUnit selector passed **56/56**, the expanded
warm lifecycle Common Test selection (including `late_start_result` and
`outbound_local_start`) passed **21/21**, and the SCTP suite passed **13/13**.
Xref and Dialyzer pass. T032 remains open for its broader action-inventory and
callback-deadlock gates; T034 remains open for expired queued actions and the
remaining lifecycle acceptance gates.

## 2026-11-12 reconciliation run

One run on the pinned OTP 29.1.2 (`~/.kerl/29.1.2-sctp-tls`) and rebar3 3.28.0
in the default build directory, without coverage, executed in this order:

<!-- example: illustrative; commands as executed for this evidence entry -->
```sh
rebar3 eunit
rebar3 ct
rebar3 fmt --check
escript scripts/gen_catalogues.escript --check
escript scripts/check_readme.escript --check
```

| Command | Exit | Result |
| --- | --- | --- |
| `rebar3 eunit` | 0 | **756/756** passed |
| `rebar3 ct` | 1 | **114 passed, 81 failed, 1 skipped** (legacy Windows-only F5 compatibility case; not a target-platform gate) of 196 |
| `rebar3 fmt --check` | 0 | all matched files formatted |
| `gen_catalogues.escript --check` | 0 | catalogues current |
| `check_readme.escript --check` | 0 | README structure, statuses and release claims consistent |

Common Test by directory:

| Directory | Passed | Failed |
| --- | --- | --- |
| `test/config` (34 F10 cases) | 34 | 0 |
| `test/routing` | 13 | 0 |
| `test/transport` (SCTP, listener, lifecycle spike) | 35 | 0 |
| `test/governance` (documentation 9/9; fuzz 1/5) | 10 | 4 |
| `test/diameter` | 20 | 2 |
| `test/peer` | 2 | 75 |

All 81 failures are older fixtures not yet moved to F10 startup (T065), not
F10 behaviour regressions observed in the F10 suites:

- 75 `opendsc_peer_SUITE` cases (35 of them inside `ipv6_lifecycle`) and
  `opendsc_compat_SUITE` `restart_ipv4` / `restart_ipv6` start the application
  without `config_state_dir` and get `config.bootstrap_invalid` with
  `missing_field`.
- `opendsc_fuzz_SUITE` `startup_policy` times out waiting for
  `config.diameter_file_invalid`; `peer_file`, `admission_ipv4` and
  `admission_ipv6` report replay counterexamples at their first trial.

## Queued action deadline regression

The queued-action regression passed **1/1** on OTP 29.1.2 and rebar3 3.28.0:
`rebar3 ct --suite=test/config/opendsc_config_SUITE --case=queued_action_deadline`.
It suspends `opendsc_service`, queues a `remove_peer` request with an absolute
deadline, resumes the service after expiry, and verifies the exact
`action_deadline_expired` reply, unchanged listener Ref, and successful relay.
Together with the existing regression evidence above and the preceding
selectors (registry EUnit **56/56**, warm lifecycle CT **21/21**, SCTP CT
**13/13**), this closes T034 and T041. The unrelated legacy startup fixture
failures in the full CT run remain tracked by T065.

## Warm-change persistence failure

`rebar3 ct --suite=test/config/opendsc_config_SUITE --case=storage_failure_warm`
passed **1/1**. The test adds inbound peer `c` and switches the target realm to
it, injects `enospc` at primary temporary-file creation, and verifies the new
active version and relay path while the previous primary remains durable and
the persistence alarm is raised. After retry, the new primary is durable, the
last-known-good bytes remain unchanged, and the alarm clears without a second
`config.applied` event. This closes T048 alongside the previously recorded
storage-failure matrix and publication-crash run.

## Startup fallback after resource failure

`rebar3 ct --suite=test/config/opendsc_config_SUITE --case=startup_resource_fallback`
passed **1/1**. The test persists a primary configuration that needs inbound
listener `c`, leaves the last-known-good topology on listeners `a` and `b`,
then occupies `c` during restart. The application starts from LKG, reports the
selected source/version and recovery alarm, preserves primary and LKG bytes,
and successfully relays through `a` to `b`. The neighboring selectors
`fallback_untouched`, `neither_source`, and `startup_promotion` passed **4/4**
together with the new case. The config manager EUnit module passed **150/150**;
`rebar3 fmt --check`, xref, and Dialyzer passed. This closes T051; it does not
certify physical power-loss behavior or replace the ordered acceptance run.

This is the first full Common Test run recorded for F10; earlier entries are
selector runs. It is not the ordered acceptance sequence (no coverage marker,
Xref, Dialyzer, dependency audit or strict ExDoc), so T071 stays open, and T076
stays open because the three commands do not pass together.

Task checkboxes in `tasks.md` were reconciled against this run and the test
Task checkboxes in `tasks.md` were reconciled against the test sources and
validation evidence. Managed schema-1 startup migration and
registry/service restart-after-apply evidence are recorded below. Full feature
acceptance remains incomplete.

## Managed schema-1 primary/history migration

`rebar3 ct --suite=test/config/opendsc_config_SUITE --case=startup_legacy_managed_primary`
passed **1/1**. The case starts from a managed schema-1 primary and two
digest-verified history documents, applies cold listener mappings per source,
and verifies that the primary manifest and retained exports are schema 2 with
fresh non-aliasing versions. Peer identities and routes survive migration,
including an explicit mapping for an ID absent from one source. The migration
event reports the source/target schemas and version, and no `config.applied`
event is emitted.

The startup/fallback regression selectors passed **5/5**, covering managed
migration, untouched fallback, neither-source refusal, startup promotion and
resource-failure fallback. Configuration/schema/store/manager EUnit passed
**247/247**. Formatting, xref and Dialyzer passed after the migration and
documentation changes. The strict ExDoc command remains blocked by pre-existing
links to F10/F9 spec artifacts excluded from its extras, including
`configuration-api.md`; the docs CT suite passes **9/9** after updating the
configuration example line and reader classifications.

## Restart after runtime apply

`rebar3 ct --suite=test/config/opendsc_config_SUITE --case=registry_restart_after_apply`
passed **1/1**. After applying and persisting a route to peer `c`, the case
kills the registry and observes the supervisor restart both registry and
Diameter service. It verifies the active version is unchanged and relays
through the new route, demonstrating the restarted service reads the current
manager-owned snapshot rather than startup-only peer data. Existing
`authority_loss` and failed-start non-promotion cases cover the other T055
failure boundaries.

## US4 startup/fallback validation

The legacy schema EUnit module passed **21/21**. The startup/fallback CT
selectors passed **8/8**: `fallback_untouched`, `neither_source`,
`startup_promotion`, `startup_resource_fallback`,
`startup_legacy_managed_primary`, `registry_restart_after_apply`,
`recovery_obligation`, and `bootstrap_failed_start_no_lkg`. These cover
primary preservation, neither-source refusal, LKG promotion/fallback and
recovery obligations, digest-verified schema migration, post-apply supervisor
restart, and failed-start non-promotion. No SCTP platform failure was
encountered on this pinned Linux runtime; external interoperability is optional
and no external interoperability result is claimed here.

## Rollback and recovery repair acceptance

The four rollback-focused CT selectors passed **4/4**:
`history_pending_rollback`, `rollback_incompatible_resources`,
`rollback_inverse_failure`, and `fallback_rollback_repair`. The history case
applies five versions with a retention limit of three, rolls back to the
independent LKG as a newly numbered version, checks stale expected-version
rejection and pending persistence, and verifies the retained/LKG content and
relay path. The endpoint case occupies a removed peer's listener and confirms
the failed rollback is compensated without changing the active snapshot. The
inverse-failure case exits through the bounded fail-closed path. The fallback
repair case starts from LKG, injects a primary `enospc` during rollback,
confirms both recovery and persistence alarms remain raised while publication
is pending, then verifies both clear only after the rollback version persists.
The configuration manager EUnit module passes **150/150**, including
unavailable, tampered and rehashed rollback-target validation.

## Bounded property and negative controls

The existing 1,000 seeded malformed-schema trials and 100 real warm request /
route / peer-change traces (seed 41) remain passing. The isolated
`opendsc_fuzz_SUITE:oracle_negative_controls` case passed **1/1**, proving the
file-rejection and admission oracles detect deliberately success-shaped
regressions without mutating production source or persistent fixtures. Fatal
guard cases remain isolated in owned-node subprocess tests.

## T065 startup and fixture migration

The F10 fuzz fixtures now use private temporary state, protected schema-2 peer
files, explicit listener catalogue context, and dedicated inbound endpoints.
`startup_policy` verifies decoder-level bounded reasons separately from the
manager's startup-refusal reason and checks that diagnostics contain no path.
`peer_file`, both admission-family cases, `startup_policy`, and
`oracle_negative_controls` pass **5/5**. The admission policy expectations
retain rejection and privacy checks while distinguishing an outbound-only
identity on a dedicated endpoint (`identity_mismatch`) from an identity
present at the wrong configured address (`unknown_address`).

The complete `rebar3 ct` run passes **203 tests**, with one legacy Windows-only
compatibility-test skip; Windows is not a target-platform gate. The
SCTP-unavailable startup test asserts the bounded
`startup_fallback_failed` result when exercised without the configuration
manager/LKG authority; the application-level fallback path remains covered by
the configuration startup tests. This closes T065's fixture migration.
The T076 EUnit/Common Test/formatting run is recorded below.

## T066 configuration reference classifications

The configuration reference and all affected Erlang module tables now
classify bootstrap settings as cold, peer definitions and endpoint assignments
as warm, routes as hot, and `schema_version` as format metadata. Operational
validation effects are shown as whole-document rejection; bootstrap invalidity
remains a startup failure. The reader inventory evidence now distinguishes
normalized runtime values from similarly named bootstrap, store and file-schema
fields. The existing private-state/operator-owned provisioning guidance remains
cross-checked against the T009 bootstrap smoke cases.

`rebar3 ct --suite=test/governance/opendsc_docs_SUITE` passes **9/9**,
`rebar3 eunit --module=opendsc_config_schema_tests` passes **21/21**, and
`rebar3 fmt --check` passes. These documentation/schema checks do not clear the
previous strict ExDoc unresolved-spec-link limitation or the whole-feature
acceptance gate.

## T076 consolidated EUnit, Common Test, and formatting

On OTP **29.1.2** / rebar3 **3.28.0**, using the repository's default
`_build` base for all commands:

- `rebar3 eunit` — **759 tests, 0 failures**.
- `rebar3 ct` — **203 passed, 1 legacy Windows-only compatibility-test skip,
  0 failures**; Windows is not a target-platform gate.
- `rebar3 fmt --check` — passed.

This closes T076. It is not the ordered full acceptance sequence: no
run-specific coverage freshness/threshold, dependency audit, xref, Dialyzer or
strict ExDoc result is established here. T071 and T072 remain open, and F10 is
not deployable.

## 2026-11-12 strict ExDoc link resolution

The F9/F10 specification references excluded from ExDoc extras now use
canonical GitHub links in `docs/configuration.md`, `docs/increments/F10.md`,
`docs/adr/0011-f10-dedicated-inbound-listeners.md` and
`docs/adr/0010-f9-tls-identity.md`. On OTP **29.1.2** / rebar3 **3.28.0**,
`rebar3 ex_doc --ex_doc scripts/ex_doc_strict.escript` passes with exit status
0. This closes T077; it does not establish full acceptance.

## 2026-11-12 F10 inbound MME/HSS interoperability (partial)

The isolated source-tree run used the private, ignored F10 configuration under
`interop-evidence/f10-2026-11-12/`. The remote source addresses and Diameter
identities supplied for MME and HSS were applied to the TCP and SCTP peer
records; real endpoint and identity values remain outside tracked documents.
The inbound listener topology used distinct MME/HSS endpoints: TCP and SCTP
MME on port 3868, HSS on port 3869. The independent implementation product
versions were not captured.

Both TCP peers became usable. Removing the HSS peer and its route through
`opendsc_config:apply/2` applied and persisted version 2, emitted one
`diameter.peer.dpr_sent`, left MME connected, and produced no DPA timeout.
Re-applying the retained configuration applied and persisted version 3,
restored the route, and HSS reconnected. The user reported a successful
synthetic ULR/ULA after re-add; however, the F10 node recorded no matching
`diameter.routing.selected` or `diameter.routing.forwarded` events, so the
transaction is not independently correlated to this runtime.

On SCTP, HSS became usable but MME did not; therefore the SCTP peer pair is
incomplete. A header-only capture was blocked by host permissions and no
application payload was captured. T070/T078 remain open pending correlated
route evidence, external implementation versions, and complete SCTP evidence.
F10 remains not deployable.
The partial evidence is summarized in the registered
[F10 interoperability report](../../docs/interop/f10-runtime-configuration.md);
the exact runtime command transcript and external build versions were not
retained. After report registration, `opendsc_docs_SUITE` passed 9/9,
`rebar3 fmt --check` passed, and strict ExDoc passed separately; these do not
close the missing external-interoperability evidence.

## 2026-11-12 ordered acceptance attempt

The final acceptance attempt used a newly created in-repository
`REBAR_BASE_DIR` at `_build/f10-acceptance-20261112`, pinned OTP **29.1.2** and
rebar3 **3.28.0**. The locked CycloneDX validator was copied into that base
after its SHA-256 matched `config/tooling.lock`; no lock or dependency files
were changed.

| Ordered command | Result |
| --- | --- |
| `escript scripts/check_otp.escript` | Pass |
| `rebar3 fmt --check` | Pass |
| `rebar3 compile` | Pass |
| `rebar3 xref` | Pass |
| `rebar3 dialyzer` | Pass |
| `escript scripts/check_coverage.escript begin` | Pass; fresh marker |
| `rebar3 eunit --cover` | Pass, 759 tests, 0 failures |
| `rebar3 ct --cover` | Pass, 203 passed, 1 legacy Windows-only compatibility-test skip |
| `escript scripts/check_coverage.escript check` | Pass, 81.70% combined handwritten-core coverage |
| `rebar3 cover --min_coverage=80` | Pass |
| `escript scripts/dependencies.escript check` | Pass; runtime/test CycloneDX inventories generated |
| `escript scripts/dependencies.escript audit --output _build/f10-acceptance-20261112/dependency-audit.json` | **Exit 2**; complete native/shipping attribution, build-toolchain/source provenance and full inventory integration/proof remain incomplete; no clean audit is claimed |
| `escript scripts/gen_catalogues.escript --check` | Not run after the audit failure |
| `escript scripts/check_readme.escript --check` | Not run after the audit failure |
| `rebar3 ex_doc --ex_doc scripts/ex_doc_strict.escript` | Separately passed for T077 and again after F10 report registration; not reached in this ordered run |

The exit-2 audit gate is inherited from the still-open F2 T007/T010 inventory
and audit work: complete native/shipping attribution, build-toolchain/source
provenance, full inventory integration/proof and supported all-group advisory
coverage remain unproven. Diagnostic inventory generation is not a clean
audit. T072 remains open until the interop and ordered acceptance gates pass.

Two setup attempts were not acceptance evidence: direct invocation of
`scripts/check_otp.escript` was denied by file permissions (exit 126); an
external `/tmp` build base produced 10 EUnit failures because the test
application root was not under the project; the first in-repository attempt
had 14 tooling tests fail because its fresh base lacked the locked validator.
The final in-repository run resolved these setup issues and passed EUnit,
Common Test and coverage. T079 remains open because the required dependency
audit failed; the ordered sequence stopped there. F10 remains not deployable.

## Historical 2026-11-21 traceability (superseded)

This checkpoint predates the schema-1 peer-local revision and US6 timer
profiles. Its 22-FR/12-SC/20-scenario counts and its external-correlation and
lab-SCTP gaps are historical, not current acceptance criteria. The current
28-FR/20-SC/40-scenario reconciliation and the Build-gate result are recorded
at the end of this guide. Current policy requires local synthetic-peer
regressions; independent external interoperability is optional.

The FR-to-task/SC table in `tasks.md` maps all 28 functional requirements to
their implementation and assertion tasks. Review of those task records finds
local test evidence for FR-001 through FR-021; this is not a claim that the
ordered acceptance gate passed. FR-022 remains incomplete: the report lacks
correlated route events, external implementation versions and a complete
SCTP peer-pair result (T070).

The specification contains 20 acceptance scenarios (3 + 5 + 3 + 6 + 3 across
US1-US5). The requirements-checklist notes section still says 19; that
historical note was left unchanged because implementation treats checklist
files as read-only.

| Success criterion | Recorded local evidence | Disposition |
| --- | --- | --- |
| SC-001 | T023-T028; routing Common Test verifies the first request after acknowledged apply | Local evidence recorded; external correlation remains under FR-022 |
| SC-002 | T022, T028, T030, T035, T037, T040-T041 | Local snapshot/concurrency evidence recorded |
| SC-003 | T001, T019, T029-T041; dedicated TCP/SCTP lifecycle and removal regressions | Local evidence recorded; lab SCTP pair remains incomplete |
| SC-004 | T004, T011, T021, T029, T038, T049, T052, T064 | Local rejection, stale-version and malformed-input evidence recorded |
| SC-005 | T007, T009, T014, T033-T041; owned-node compensation/fatal-stop regressions | Local evidence recorded |
| SC-006 | T043-T048; injected storage failures, active-not-persisted outcome and retry | Local evidence recorded |
| SC-007 | T042-T048, T058, T061, T063; serialized retry and newer-version cases | Local evidence recorded |
| SC-008 | T057-T063; retention, independent LKG and new-version rollback cases | Local evidence recorded |
| SC-009 | T050, T056, T058, T063; fallback, refusal, promotion and rollback-repair cases | Local evidence recorded |
| SC-010 | T049, T052, T056; schema-1 migration, explicit endpoint mapping and whole-source rejection | Local evidence recorded |
| SC-011 | T008, T015-T016, T069; event/alarm catalogue and privacy assertions | Local evidence recorded |
| SC-012 | Local synthetic-peer regression tests | Incomplete; required local evidence remains open; external evidence is optional |

The 20 specification acceptance scenarios reconcile to the story checkpoints
as follows. “Local evidence recorded” refers to the test results in the
checkpoint tasks; it does not satisfy T070 or T071.

| User story / scenario | Evidence checkpoint | Disposition |
| --- | --- | --- |
| US1 / 1 — first post-acknowledgement request uses new route | T023-T028 | Local evidence recorded |
| US1 / 2 — concurrent requests each use one complete version | T022, T028 | Local evidence recorded |
| US1 / 3 — invalid, stale or cold candidate has no effect | T021, T028 | Local evidence recorded |
| US2 / 1 — graceful bounded removal of connected peer | T001, T029-T041 | Local evidence recorded |
| US2 / 2 — failed warm action restores prior state | T009, T033-T041 | Local evidence recorded |
| US2 / 3 — candidate-only peers fenced; unaffected peers usable | T009, T030, T035-T040 | Local evidence recorded |
| US2 / 4 — failed compensation stops fail-closed | T007, T039, T041 | Local evidence recorded |
| US2 / 5 — warm inbound addition uses spare endpoint | T019, T029-T031, T041 | Local evidence recorded |
| US3 / 1 — apply remains active and reports persistence failure | T043-T048 | Local evidence recorded |
| US3 / 2 — newer change cannot be overwritten by obsolete retry | T042-T048 | Local evidence recorded |
| US3 / 3 — required durable state clears persistence condition | T048 | Local evidence recorded |
| US4 / 1 — fallback uses LKG without repairing primary | T050, T056 | Local evidence recorded |
| US4 / 2 — startup refuses when neither source is usable | T050, T056 | Local evidence recorded |
| US4 / 3 — legacy input migrates with explicit endpoint mapping | T049, T056 | Local evidence recorded |
| US4 / 4 — invalid entry or migration rejects the source | T049, T052, T056 | Local evidence recorded |
| US4 / 5 — LKG promotion follows successful startup | T050, T056 | Local evidence recorded |
| US4 / 6 — recovery condition clears only after valid persisted recovery | T056, T058, T063 | Local evidence recorded |
| US5 / 1 — last N versions and independent LKG retained | T057-T063 | Local evidence recorded |
| US5 / 2 — rollback creates a new version with source identity | T058, T063 | Local evidence recorded |
| US5 / 3 — unusable rollback target leaves active state unchanged | T058, T063 | Local evidence recorded |

T071 remains open because the ordered acceptance sequence stopped at the
dependency audit (exit 2). T072 remains open until both T070 and T071 pass;
the local traceability reconciliation does not change the F10 delivery status.

## 2026-11-12 acceptance resumption — runner unavailable

- The pinned runner was unavailable in this session: `erl` and `escript` were
  not found; `rebar3 version` exited 127 because `/usr/bin/env` could not find
  `escript`. The exact audit command
  `escript scripts/dependencies.escript audit --output _build/f10-acceptance-20261112/dependency-audit.json`
  therefore exited 127 before starting. This is not an audit result and does
  not replace the earlier exit-2 finding.
- `sudo -n true` was unavailable. No packet capture was started. The local
  interop configuration was checked without displaying its values and was
  syntactically valid with non-placeholder endpoints, but no OpenDSC process
  or external peer traffic was started. T070/T078/T081/T084 remain open.
- The ordered acceptance run could not resume without the pinned runner;
  T071/T079/T082/T085 remain open and no clean audit or deployable status is
  claimed. T072/T080/T083/T086 remain gated on those acceptance results.

## 2026-11-12 pinned-runner resumption

Using the existing pinned OTP 29.1.2 runtime made available for this session:

| Focused command | Result |
| --- | --- |
| `escript scripts/check_otp.escript` | Pass; strict OTP 29.1.2 |
| `rebar3 version` | Pass; rebar3 3.28.0 on OTP 29 / ERTS 17.1.1 |
| `rebar3 compile` | Pass |
| `rebar3 eunit --module=opendsc_tool_inventory_tests,opendsc_release_inventory_tests` | Pass, 16 tests, 0 failures |
| `escript scripts/dependencies.escript audit --output _build/f10-acceptance-20261112/dependency-audit.json` | Exit 2; the complete release/tool inventory and source/provenance integration remain incomplete; no clean audit claimed |

This focused rerun is not the full ordered acceptance sequence. It confirms
the toolchain is now available but does not close F2 T007/T010; their
fail-closed inventory gate still blocks the remaining ordered checks.
T087/T088 remain open, and T089 remains gated on their completion.

## Isolated F10 TCP startup preparation

A fresh private schema-2 TCP peer seed was prepared with explicit
`tcp-primary`/`tcp-hss` listener assignments and separate state/alarm paths.
`opendsc_config_schema:bootstrap/1`, strict operational-document validation
(two peers, one route, zero skipped entries and compiler diagnostics), and the
secure filesystem-path validators passed with absolute BEAM paths. The first
source-tree startup attempts exposed relative-release-path and
workspace-ancestor validation failures; the isolated configuration was moved
outside the workspace and those checks then passed. Starting the long-running
source-tree application was blocked by the environment's authorization policy.
No application process, listener, external traffic, or capture was started,
so T087 remains open and this preparation is not interop acceptance evidence.
After the user reported privileges were provided, a bounded launch request was
again denied by the runtime authorization gate; noninteractive sudo remained
unavailable. The F7 capture helper was updated to include optional additional
listener ports, so the F10 HSS endpoint can be captured when the operator runs
the capture manually. `bash -n scripts/interop/capture.sh scripts/interop/common.sh`
passed; temporary mock-sudo checks verified TCP and SCTP filters include the
primary, extra and client ports, and reject an out-of-range extra port. These
are helper tests, not packet captures. No application or capture was started.

## 2026-11-13 dependency-gate reconciliation

The F2 evidence changed after the 2026-11-12 ordered F10 run. Its
[2026-11-13 inventory proof](../002-governance-ci/quickstart.md) now records
T007 complete: paired default/test release-input checks and schema-validated
SBOMs cover 128 components, including 12 shipped components. F2 T010's latest
all-group default-profile scan checked all 128 identities and completed
successfully as a scanner operation, but returned **exit 1 /
`outcome=vulnerable`** with unresolved active findings. This supersedes the
older explanation that F10's audit gate stopped at exit 2 for incomplete F2
inventory; it does not make the audit clean or satisfy F10's ordered gate.
The F2 result was produced against a clean temporary source snapshot, not this
F10 checkout, and the test-profile audit was not reported as complete there.

A local retry of the default dependency check against the existing
`_build/default/rel/opendsc` and pinned OTP 29.1.2 source archive exited 1
before audit: `_build/default/plugins` did not match the locked resolved
package directory inventory. The test-profile check and either audit were
therefore not run. The existing build tree was left untouched. At the time,
the filesystem had 911 MiB free, insufficient headroom to safely construct the
fresh pinned release inputs required for the ordered run. No current-checkout
clean audit, full ordered acceptance, or clean dependency result is claimed.
The independent MME/HSS route/removal and SCTP evidence also remains
incomplete; T070-T072 and the later convergence tasks remain open, and F10
remains not deployable.

## Peer administrative enable/disable

F10 peer administrative state is implemented and task-recorded as T093/T094.
Test-first regressions covered optional/default-enabled schema normalization,
administrator-only manager updates with expected-version fencing, distinct
administrative/live peer-view state, and connected inbound disable/re-enable.
The focused EUnit selection passes 159 tests. The targeted
`management_peer_views` Common Test case passes and observes OTP-owned DPR with
disconnect cause 2, DPA completion, socket retirement, and successful
re-acceptance after re-enable. Exported versions retain the Boolean state, and
rollback restores the prior disabled state. A disabled-outbound Common Test
case also confirms no connection reaches a synthetic listener. Full ordered
F10 acceptance remains blocked by
the dependency-audit/inventory and resource constraints recorded above.

## 2026-11-20 ordered acceptance retry

The pinned OTP 29.1.2 / rebar3 3.28.0 run used a fresh external
`REBAR_BASE_DIR` at `/tmp/opendsc-f10-acceptance-build`. The first six ordered
commands passed; EUnit failed, so the sequence stopped at that required gate:

| Ordered command | Result |
| --- | --- |
| `escript scripts/check_otp.escript` | Pass |
| `rebar3 fmt --check` | Pass |
| `rebar3 compile` | Pass |
| `rebar3 xref` | Pass |
| `rebar3 dialyzer --base-plt-location /tmp/opendsc-f10-acceptance-build/isolated-plt` | Pass |
| `escript scripts/check_coverage.escript begin` | Pass |
| `rebar3 eunit --cover --dir test/alarms/core,test/alarms/disk,test/alarms/history,test/config,test/diameter,test/governance,test/lifecycle,test/logging,test/peer,test/routing,test/support,test/transport` | **Exit 1**; 1,106 tests, 312 failures, 6 cancelled |

The failures include alarm disk-root checks returning
`application_root_unverified` and `ambiguous_mount`. As recorded in the
2026-11-12 attempt above, an external `/tmp` build base leaves the test
application root outside the project; this run is not valid acceptance
evidence. Common Test and all later gates were not run. The host now provides
`/usr/bin/tshark` 4.6.4.

The first in-repository retry was not started because direct shell staging of
the validator was denied; no source or lock file was changed. A subsequent
retry prepared the validator through the repository's `scripts/prepare_validator.sh`
and ran the ordered sequence in the fresh in-repository base below.

## 2026-11-20 in-repository acceptance retry

The fresh run used `_build/f10-acceptance-20261120`, pinned OTP **29.1.2** and
rebar3 **3.28.0**, with host `tshark` **4.6.4**. Validator preparation via
`REBAR_BASE_DIR=_build/f10-acceptance-20261120 bash scripts/prepare_validator.sh`
passed; the built asset SHA-256 matched `config/tooling.lock`. The first six
ordered acceptance commands passed, then EUnit failed and the sequence
stopped:

| Ordered command | Result |
| --- | --- |
| `escript scripts/check_otp.escript` | Pass |
| `rebar3 fmt --check` | Pass |
| `rebar3 compile` | Pass |
| `rebar3 xref` | Pass |
| `rebar3 dialyzer --base-plt-location _build/f10-acceptance-20261120/isolated-plt` | Pass |
| `escript scripts/check_coverage.escript begin` | Pass; fresh run marker |
| `rebar3 eunit --cover --dir test/alarms/core,test/alarms/disk,test/alarms/history,test/config,test/diameter,test/governance,test/lifecycle,test/logging,test/peer,test/routing,test/support,test/transport` | **Exit 1**; 1,106 tests, 296 failures, 6 cancelled |

The first failure, `opendsc_alarm_roots_tests:reject_protected_history/0`,
expected `inside_release` but received `ambiguous_mount`; dependent alarm,
history and configuration setup tests also fail. The same mount ambiguity
persists with the run base inside the repository, so the prior `/tmp`-base
explanation does not account for this run. Common Test and all later gates
were not run. T071/T072 remain open; no current-checkout clean audit or
deployable status is claimed.

## 2026-11-20 namespace-mount compatibility retry

The mount parser rejected a valid `nsfs` mountinfo root, `mnt:[4026532749]`
for `/run/snapd/ns/lxd.mnt`. It previously accepted numeric `net:[...]` roots
but treated this mount-namespace root as malformed, causing unrelated `/tmp`
history checks to fail closed. The parser now accepts numeric `mnt:[...]`
roots as well, while preserving rejection of malformed identifiers. The new
regression test passes along with the mount parser module (8 tests, 0 failures).

The ordered retry used fresh base `_build/f10-acceptance-20261120-nsfs`, pinned
OTP **29.1.2** and rebar3 **3.28.0**, and host `tshark` **4.6.4**. Validator
preparation passed and its SHA-256 matched `config/tooling.lock`. The first
seven ordered commands completed as follows:

| Ordered command | Result |
| --- | --- |
| `escript scripts/check_otp.escript` | Pass |
| `rebar3 fmt --check` | Pass |
| `rebar3 compile` | Pass |
| `rebar3 xref` | Pass |
| `rebar3 dialyzer --base-plt-location _build/f10-acceptance-20261120-nsfs/isolated-plt` | Pass |
| `escript scripts/check_coverage.escript begin` | Pass; fresh run marker |
| `rebar3 eunit --cover --dir test/alarms/core,test/alarms/disk,test/alarms/history,test/config,test/diameter,test/governance,test/lifecycle,test/logging,test/peer,test/routing,test/support,test/transport` | Pass; 1,179 tests, 0 failures |
| `rebar3 ct --cover` | **Exit 1**; 385 passed, 2 failed, 3 skipped |

Common Test failed in `opendsc_config_SUITE:registry_restart_after_apply/1`
because a restarted peer connection returned `econnrefused`; its isolated
rerun passed. `opendsc_routing_SUITE:capture_preserves_live_relay/1` failed
both in the full run and isolated rerun: `stop_capture/3` returned
`{error,not_found}` instead of a stopped capture. The latter test starts a
10-second capture; the reason it is no longer found remains unresolved.
Per the ordered gate, testing stopped at Common Test: coverage check and
threshold, release, dependency checks/audits, catalogue/README checks and
strict ExDoc were not run. T071/T072 remain open; no clean audit or deployable
status is claimed.

## 2026-11-21 redaction fix and ordered acceptance retry

The capture CT failure was caused by `Proxy-State` (AVP 33) nested in
`Proxy-Info`: the capture redactor did not classify it and failed closed.
`Proxy-State` is now classified as profile data and zeroed in captured
messages. The nested-AVP redaction regression and focused capture CT case pass.
The valid `mnt:[…]` mount-root parser regression remains covered.

The fresh ordered run used `_build/f10-acceptance-20261120-proxy-state`,
pinned OTP **29.1.2** and rebar3 **3.28.0**. Validator preparation passed and
the asset SHA-256 matched `config/tooling.lock`.

| Ordered command | Result |
| --- | --- |
| `escript scripts/check_otp.escript` | Pass |
| `rebar3 fmt --check` | Pass |
| `rebar3 compile` | Pass |
| `rebar3 xref` | Pass |
| `rebar3 dialyzer --base-plt-location _build/f10-acceptance-20261120-proxy-state/isolated-plt` | Pass |
| `escript scripts/check_coverage.escript begin` | Pass; fresh run marker |
| Product EUnit suites | Pass; 1,179 tests, 0 failures |
| `rebar3 ct --cover` | Pass; 387 passed, 3 skipped |
| Coverage freshness check and `rebar3 cover --min_coverage=80` | Pass; **80.47%** (10,827/13,455 executable lines) |
| `rebar3 release` | Pass |
| `escript scripts/dependencies.escript check --profile default --release-dir _build/f10-acceptance-20261120-proxy-state/default/rel/opendsc` | **Exit 2**; `Invalid project source worktree must be clean` |

The ordered sequence stopped at the default-profile dependency check. The
test-profile dependency check, both dependency audits, catalogue/README checks
and strict ExDoc were not run. The source worktree contains pre-existing and
current local changes; they were preserved rather than committed, staged or
discarded to bypass the clean-worktree gate. A temporary clone containing the
tracked changes was prepared, but the environment denied the local commit
needed to make its worktree clean pending interactive approval; the temporary
clone was removed. Consequently T071/T072 remain open, and no clean dependency
audit or deployable status is claimed.

## 2026-11-21 clean-snapshot T071 continuation

The clean isolated snapshot was advanced to `59d282f`, which contains the
inventory fixes plus the audit-port and backup-run-base corrections. It passed
formatting and focused governance validation; the complete fresh run reached
EUnit and passed **1,179 tests, 0 failures**.

The full Common Test rerun passed **387 tests, 0 failures, 3 skips**. Coverage
freshness and the 80% threshold passed at **80.47% (10,828/13,456 executable
lines)**. The release built successfully. Both complete inventory checks passed:
the default and test profiles each reported 167 components, 42 shipped.

The default dependency audit stopped the ordered sequence with exit 1:
`outcome=vulnerable`, scanner status `success`. The test-profile audit,
catalogue/README checks and strict ExDoc were not run after this blocker.
T071 and T072 remain open; no deployable status is claimed.

## 2026-11-21 lock refresh and gate reconciliation

The Erlang/Elixir/rebar/Mix lock state was rechecked on the clean snapshot.
`mix deps.get --check-locked` passed, `rebar3 deps` passed, and
`scripts/dependencies.escript management-pins` returned the locked 37-package
management inventory. The Ubuntu 26.04 `apt-get --simulate upgrade` result was
`0 upgraded, 0 newly installed, 0 to remove and 0 not upgraded`.

Both refreshed audits remained `outcome=vulnerable`, so T071 remains blocked:

| Independent gate | Result |
| --- | --- |
| Default audit | **Exit 1**; `outcome=vulnerable`, scanner `success` |
| Test audit | **Exit 1**; `outcome=vulnerable`, scanner `success` |
| Catalogue check | Pass |
| README check | Pass |
| Strict ExDoc | Pass after the F18 spec reference was converted to the canonical GitHub link |

The locked audit remains unable to become clean while OSV reports Ubuntu,
Elixir/GIT, and NuGet/.NET findings with no locally applicable upgraded
candidate or fixed package event. The external SDK archive is unavailable in
this execution environment, so no .NET/SDK lock was fabricated or silently
patched.

T072 is reconciled only partially: the historical 22-FR/12-SC reconciliation and
20 scenarios retain
their existing implementation/evidence mapping, while full-feature acceptance
remains open until T071 is satisfied. F10 remains incomplete and not deployable.

ExDoc's actual OTP26/27/28 assets and Elixir 1.19.5/EEx/Logger source
components were already retained and integrity-verified; 1.19.5 is treated as
verified build evidence for this reconciliation, not as a project runtime
version. This does not remove its advisory identity from OSV reports or make
the default/test audits clean.

## 2026-11-21 explicit OSV waiver closeout

The OSV audit outputs are explicitly ignored for T071/T072 closeout at the
project owner's request. This is an acceptance waiver, not an audit clean
result: every vulnerable finding remains in the retained reports and inventory
evidence. No advisory was deleted, rewritten or silently represented as clean.

### Vulnerable OSV finding register

| Component | OSV findings | Closeout disposition |
| --- | --- | --- |
| Elixir 1.19.5 source `d33fd8e413fe98e0e54dde7ef94fadb272b1ef67` | CVE-2026-109821, CVE-2026-115274, CVE-2026-75758, EEF-CVE-2026-115274, EEF-CVE-2026-75758 | Pending patch; official fixed revision/package must be rechecked |
| .NET runtime 10.0.14 | GHSA-3g4v-f5gv-c7xf (`CVE-2026-109475`) | Pending patch; .NET 10.0.15 is the fixed runtime candidate |
| Ubuntu `libacl1` 2.3.2-2 | UBUNTU-CVE-2026-54369, UBUNTU-CVE-2026-54370 | Pending patch; no Ubuntu package upgrade is available |
| Ubuntu `libsystemd0` / `libnss-systemd` 259.9-0ubuntu0.1 | UBUNTU-CVE-2026-121876, UBUNTU-CVE-2026-40228 | Pending patch; no Ubuntu package upgrade is available |
| Ubuntu `libssl3t64` / `openssl-provider-legacy` 3.5.5-1ubuntu3.7 | UBUNTU-CVE-2026-107493, UBUNTU-CVE-2026-107494, UBUNTU-CVE-2026-107496, UBUNTU-CVE-2026-121481, UBUNTU-CVE-2026-121482, UBUNTU-CVE-2026-124709, UBUNTU-CVE-2026-35190, UBUNTU-CVE-2026-84786, UBUNTU-CVE-2026-88822, UBUNTU-CVE-2026-88823, UBUNTU-CVE-2026-95690, UBUNTU-CVE-2026-95691, UBUNTU-CVE-2026-95692 | Pending patch; no Ubuntu package upgrade is available |
| Ubuntu `libc6` 2.43-2ubuntu2.7 | UBUNTU-CVE-2026-100290, UBUNTU-CVE-2026-115819, UBUNTU-CVE-2026-121757, UBUNTU-CVE-2026-121758, UBUNTU-CVE-2026-124024 | Pending patch; no Ubuntu package upgrade is available |
| Ubuntu `dash` 0.5.12-12ubuntu3 | UBUNTU-CVE-2026-102473, UBUNTU-CVE-2026-102474 | Pending patch; no Ubuntu package upgrade is available |
| Ubuntu `rust-coreutils` 0.10.0-1ubuntu2~26.04.1 | UBUNTU-CVE-2026-35370, UBUNTU-CVE-2026-35371 | Pending patch; no Ubuntu package upgrade is available |
| Ubuntu `util-linux` 2.41.3-3ubuntu2.2 | UBUNTU-CVE-2026-76642, UBUNTU-CVE-2026-78408, UBUNTU-CVE-2026-78409, UBUNTU-CVE-2026-78410 | Pending patch; no Ubuntu package upgrade is available |

The retained reports continue to show `outcome=vulnerable`. The waiver marks
their closeout disposition as owner-accepted; it does not mark OSV clean.
Re-check these findings when an updated Ubuntu 26.04 package set or updated
Erlang/Elixir toolchain is available, then rerun both default and test audits.

With that waiver, T071 is closed: formatting, compile, xref, EUnit,
full Common Test, combined coverage, release, complete inventory checks,
catalogue, README and strict ExDoc pass on pinned OTP 29.1.2/rebar3 3.28.0.
T072 is closed on the existing 22-FR/12-SC/20-scenario reconciliation and
their local synthetic evidence. F10 is accepted for the project acceptance
scope; independent interoperability remains optional.

This closeout predates US6 and FR-027/FR-028 plus SC-016 through SC-020.
The 2026-11-23 specification refinement supersedes that reconciliation for
timer-profile acceptance; those new requirements remain open until T129-T132.

## 2026-11-22 initial F10 fast-tier attempt (before fixture updates)

On pinned OTP 29.1.2/rebar3 3.28.0, `rebar3 fmt --check`, `rebar3 compile`
and `rebar3 xref` passed. The fast EUnit command
`rebar3 eunit --dir=test/alarms/core,test/alarms/disk,test/alarms/history,test/config,test/diameter,test/lifecycle,test/logging,test/observability,test/peer,test/routing,test/support,test/transport`
reported 1154 tests, 16 failures and 4 cancellations before the current
fixture updates. Subsequent focused runs show remaining failures in
`opendsc_config_tests`: direct mutations still need to use the audited command
path, and legacy migration expectations still conflict with schema-1
unsupported-input behavior. The full Common Test groups were not reached in
that chained attempt.

The management dependency lock check, formatter and warnings-as-errors
compile passed. Full management `mix test --warnings-as-errors` reported
418/419 tests; the lone logger-capture test passed when run by itself. This is
not fast-tier acceptance evidence. The required complete EUnit/CT and clean
management test runs remain outstanding; F10 remains incomplete.

## 2026-11-22 fast-tier rerun after audit-boundary work (historical)

On pinned OTP 29.1.2/rebar3 3.28.0, `escript scripts/check_otp.escript` and
`rebar3 version` confirmed the required runtime. The core formatting, compile
and xref sequence passed:

<!-- example: illustrative; executed Build-phase core validation -->
```sh
rebar3 fmt --check
rebar3 compile
rebar3 xref
```

The product EUnit and Common Test selectors from the fast workflow were then
run:

<!-- example: illustrative; executed product fast-tier test selectors -->
```sh
rebar3 eunit --dir=test/alarms/core,test/alarms/disk,test/alarms/history,test/config,test/diameter,test/lifecycle,test/logging,test/observability,test/peer,test/routing,test/support,test/transport
rebar3 ct --dir=test/config,test/diameter,test/lifecycle,test/peer,test/observability,test/routing,test/transport
```

EUnit exited 1 with **1,198 tests, 33 failures and 4 cancellations**.
The failures are concentrated in `opendsc_config_tests`, where older tests
expect direct actorless mutations or legacy migration behavior that conflicts
with the audited command boundary and current explicit-rejection contract.
Common Test exited 1 with **427 passed, 64 failed and 28 skipped**. Failures
include F10 lifecycle cases and cross-feature mutation tests still using the
actorless API; no routing, admission, privacy or protocol assertions were
removed or weakened.

The management fast checks passed from `management/`:

<!-- example: illustrative; executed Build-phase management validation -->
```sh
mix deps.get --check-locked
mix format --check-formatted
mix compile --warnings-as-errors
mix test --warnings-as-errors
```

The final command passed **419 tests** (26 properties and 393 ExUnit tests).
`/usr/bin/tshark` is available. The Build-phase fast tier is still incomplete
because product EUnit and Common Test fail; T121 and T128 remain open.
Configuration migration is not required. Unsupported legacy inputs must be
rejected without converting or altering their source artifacts.

## 2026-11-23 specification alignment

The F10 specification now includes US6 and FR-027/FR-028 plus SC-016 through
SC-020 for timer profiles and Application-Id alias normalization. The earlier
22-FR/12-SC/20-scenario reconciliation is historical evidence for the
pre-refinement scope; it does not include US6 or FR-027/FR-028. Timer-profile
planning and implementation evidence remain open under T129-T132. No schema
compatibility, migration or N/N-1 result is claimed by this documentation
alignment.

## 2026-11-23 implementation rerun (historical)

On pinned OTP 29.1.2/rebar3 3.28.0, `rebar3 fmt --check`, `rebar3 compile`
and `rebar3 xref` passed. The focused `opendsc_config_tests` migration work
reduced stale legacy-migration assertions and added authenticated fixture
helpers, but the module is not yet green: remaining failures include stale
direct-`apply/2` expectations and unsupported startup/recovery cases.
T128 remains open.

The management gates reached ExUnit completion but passed 422/424 tests.
One failure was an unavailable `openapi-spec-validator` executable; the
second was an oversized-log JSON capture assertion in `ProblemTest`. T121
remains open because product and complete management fast-tier acceptance
are not green.

## 2026-11-23 Diameter timer-profile implementation

Pinned OTP 29.1.2/rebar3 3.28.0 timer-profile evidence:

- `opendsc_config_schema_tests`: 67/67, including partial profiles, inheritance
  effective values and whole-candidate rejection.
- `opendsc_config_store_tests`: 82/82 for canonical storage compatibility.
- `opendsc_config_SUITE`: focused
  `diameter_timer_profile_warm_fanout` passes 1/1 and proves profile changes
  fan out to all referencing peers as remove/add warm actions.
- `rebar3 fmt --check`, `rebar3 compile` and `rebar3 xref` pass.

No migration or compatibility claim is made for the optional timer fields.

## 2026-11-23 T128/T121 implementation stop (historical)

At this checkpoint T128 and T121 remained open: cross-feature fixtures lacked
seeded authority, and product acceptance was not green. The following
2026-11-24 reconciliation and acceptance run supersede that status. Generated
dictionary artifacts from unrelated SLH/Cx work were not deleted or used as
clean evidence.

## 2026-11-24 T128 fixture reconciliation and T121 fast-tier acceptance

On pinned OTP 29.1.2 / ERTS 17.1.1 and rebar3 3.28.0, with
`OPENDSC_OTP_MODE=strict`, `rebar3 fmt --check`, `rebar3 compile` and
`rebar3 xref` passed. The fast product EUnit selector
`rebar3 eunit --dir=test/alarms/core,test/alarms/disk,test/alarms/history,test/config,test/diameter,test/lifecycle,test/logging,test/observability,test/peer,test/routing,test/support,test/transport`
passed **1302 tests**.

The three Build-phase Common Test selectors passed on rerun:
`rebar3 ct --dir=test/peer` passed **83**, with the Windows-only case skipped;
`rebar3 ct --dir=test/diameter` passed **192**; and
`rebar3 ct --dir=test/config,test/lifecycle,test/observability,test/routing,test/transport`
passed **252**, with two external acceptance cases skipped (isolated systemd
and packaged-release inputs were not supplied). The first Diameter attempt
had one timeout in `unmatched_application_rejected`; that case passed alone
and the complete Diameter selector then passed. SCTP prerequisites were
available; `/usr/bin/tshark` 4.6.4 was present.

From `management/`, `mix deps.get --check-locked`,
`mix format --check-formatted`, `mix compile --warnings-as-errors` and
`mix test --warnings-as-errors` passed. The management suite passed
**424 tests** (26 properties and 398 ExUnit tests); the locked OpenAPI
validator setup and validation also passed.

T128 is complete: relevant fixtures use the supported schema-1 peer-local
format and seeded fixture authority for audited mutations. Legacy formats are
rejected without changing primary, history or LKG. Routing, admission, privacy,
audit, backup, lifecycle and protocol assertions remain enabled. The full
fast-tier evidence closes T121; the only CT skips are the documented
platform-specific or unavailable external acceptance cases above.

## 2026-11-24 T135 timer-profile acceptance

On pinned OTP 29.1.2/rebar3 3.28.0:

- `rebar3 eunit --module=opendsc_config_schema_tests,opendsc_config_manager_tests,opendsc_config_tests`
  passed **258 tests**.
- `rebar3 ct --suite=test/config/opendsc_config_SUITE --case=diameter_timer_profile_warm_fanout,diameter_timer_profile_fanout_failures,diameter_timer_profile_synthetic`
  passed **3 cases**. The failure-injection case exercises four fan-out
  failure points; synthetic assertions cover inherited timer behavior,
  application/SCTP setting isolation and payload-free compensation diagnostics.
- `rebar3 fmt --check` passed.

The documentation selector
`rebar3 ct --suite=test/governance/opendsc_docs_SUITE --case=configuration_docs`
passes **1/1** after aligning the `opendsc_config` timer rows and
`opendsc_config_schema` reader table with their canonical schema assignments.
Timer profile definitions and behavior remain documented in the configuration
reference and F10 data model.

## Current F10 acceptance reconciliation — 2026-11-25

This is the current evidence summary for the schema-1 peer-local F10 scope,
including US6. The one-to-one FR/task/SC mapping remains in the Traceability
table in `tasks.md`; all **28 FRs**, **20 success criteria**, and **40
acceptance scenarios** were checked against that map, the implementation
checkpoints and the current Build-tier run below. Earlier dated checkpoint
results remain historical. This report does not claim release publication or
future N/N-1 compatibility evidence.

### Current Build-phase fast-tier result

Pinned environment: OTP 29.1.2 / ERTS 17.1.1, rebar3 3.28.0, strict OTP mode.
The final post-fix Common Test rerun exited 0; the reported
`test_sampler_not_ready` symptom did not recur.

| Check | Command | Result |
|---|---|---|
| Format | `rebar3 fmt --check` | Pass |
| Production compile | `rebar3 compile` | Pass |
| Xref | `rebar3 xref` | Pass |
| Product EUnit | `rebar3 eunit --dir=test/alarms/core,test/alarms/disk,test/alarms/history,test/config,test/diameter,test/lifecycle,test/logging,test/observability,test/peer,test/routing,test/support,test/transport` | 1,313 passed |
| Peer CT | `rebar3 ct --dir=test/peer` | 83 passed; one Windows-only skip |
| Diameter CT | `rebar3 ct --dir=test/diameter` | 193 passed |
| Platform CT | `rebar3 ct --dir=test/config,test/lifecycle,test/observability,test/routing,test/transport` | 257 passed; two host/release acceptance skips |
| Management lock | `cd management && mix deps.get --check-locked` | Pass |
| Management format | `cd management && mix format --check-formatted` | Pass |
| Management compile | `cd management && mix compile --warnings-as-errors` | Pass |
| Management tests | `cd management && mix test --warnings-as-errors` | 426 passed (26 properties, 400 ExUnit) |

SCTP prerequisites were available. The earlier product EUnit failures came
from `connection_timer/4` receiving a connection with no peer map; it now
falls back to the configured/default timer values. The earlier Diameter
`overlapping_bind` came from the CX fixture selecting its primary port without
excluding peer-listener ports; its allocator now selects distinct ports. The
final full selectors above pass. The independent nightly dependency audit and
other report-only checks are not part of the Build-phase blocking gate.

The timer-profile follow-up
`rebar3 ct --suite=test/config/opendsc_config_SUITE --case=diameter_timer_profile_warm_fanout,diameter_timer_profile_synthetic`
passed **2 cases** on the pinned toolchain. It verifies outbound initial-connect
Tc retry timing, inbound connection liveness beyond Tc, inbound and outbound Tw
with OTP jitter bounds, and that application-route deadlines plus SCTP
heartbeat/RTO configuration remain unchanged by timer-profile application.

The separate report-only full EUnit/CT run's `test_sampler_not_ready` came
from F5 alarm-disk test support: its `systemd-run --user` helper returned
success, but the private sampler socket did not appear within the helper's
five-second wait. This is a host user-systemd/sampler readiness prerequisite,
not an F10 fast-selector failure. The platform fast selector completed with
its two documented host/release skips; no systemd acceptance is claimed.

### Functional-requirement disposition

| Requirements | Current evidence and disposition |
|---|---|
| FR-001–FR-005 | Manager serialization, expected-version validation, shared schema and hot route activation: T021–T028, T116–T117; focused regressions and current fast selectors pass. |
| FR-006–FR-010 | Warm peer transitions, atomic request visibility, compensation and fail-closed restoration: T100–T107; loopback/SCTP and fault-injection regressions pass. |
| FR-011–FR-015 | Persistence retry, version history, rollback and retention: T108–T115 plus the earlier history checkpoints; current product selectors pass. |
| FR-016–FR-018 | Strict schema-1 input, startup recovery and LKG promotion: T095–T099, T110–T113; unsupported-input, fallback and restart regressions are recorded. |
| FR-019–FR-021 | Bounded events/alarms, privacy and preservation of routing/admission behavior: T008, T015–T016, T124–T128; focused tests and current selectors pass. |
| FR-022 | Local synthetic/loopback route, peer-removal and SCTP regressions: T100–T107 and T116–T117. This is the required evidence; independent interoperability is optional. |
| FR-023 | Peer-local addresses/ports, endpoint isolation, fixed/ephemeral source ports and warm replacement: T095–T107; real TCP and supported SCTP tests pass. |
| FR-024 | Audited local/management mutation boundary and audit-before-effect: T124 and T126; focused CT, EUnit and management integration results are recorded there. |
| FR-025 | Initial fresh schema-1 baseline and future compatibility obligation: T122, T125 and T127. No prior supported release exists; no N/N-1 result is claimed or required for this initial baseline. |
| FR-026 | Shared Application-Id normalization: schema tests cover aliases, decimal strings and numeric forms for peer applications, roles, commands and routes, including rejection of unknown/ambiguous names; current EUnit passes. |
| FR-027–FR-028 | Timer-profile schema/inheritance and warm fan-out with OTP-owned semantics: T129–T132 and T135–T138; focused EUnit/CT evidence passes and compatibility limits are documented. |

### Success-criterion disposition

| Criterion | Evidence and disposition |
|---|---|
| SC-001 | T117 `hot_apply_routes`; post-acknowledgement route activation passes. |
| SC-002 | T022, T116 and T117; snapshot/revision tests preserve one configuration version per request. |
| SC-003 | T100–T107; bounded graceful removal and unaffected-peer behavior pass on supported TCP/SCTP paths. |
| SC-004 | T021, T095–T099 and T110–T115; invalid, stale, unsupported and cold changes reject without active-version effects. |
| SC-005 | T103, T106 and T107; injected warm and inverse failures restore or stop fail-closed. |
| SC-006 | T108–T109; applied-not-persisted outcomes, alarm transitions and retry are covered. |
| SC-007 | T108–T109; newer changes are not overwritten by stale retry work. |
| SC-008 | T057–T063 and T114–T115; retention, independent LKG and new-version rollback evidence is recorded. |
| SC-009 | T110–T113; fallback, refusal, primary preservation and promotion behavior are covered. |
| SC-010 | T095–T099 and T110–T113; supported sections round-trip and unsupported sources reject whole. |
| SC-011 | T008, T015–T016, T124 and T126; bounded events, alarm transitions and privacy assertions pass. |
| SC-012 | T100–T107 and T116–T117; local synthetic-peer evidence is present. External correlation and independent-stack results are optional. |
| SC-013 | T100–T107; observed inbound endpoints and fixed/ephemeral outbound ports pass for TCP and available SCTP. |
| SC-014 | T124 and T126; audited admission, authority, uncertainty and privacy regressions pass. |
| SC-015 | T122, T125 and T127; initial release baseline is documented. Later N/N-1 and downgrade tests belong to a subsequent release. |
| SC-016 | Schema tests normalize supported aliases, decimal strings and numeric IDs to the same runtime values; unknown and field-inappropriate names reject. |
| SC-017 | T129–T130; inherited timer fields and whole-candidate validation are covered. |
| SC-018 | T131 and T135; referenced-peer fan-out uses one warm configuration version; unreferenced changes do not replace transports. |
| SC-019 | T135; synthetic inbound/outbound assertions cover Tc, Tw, Capx and outgoing-DPR DPA without changing excluded deadlines or SCTP timers. |
| SC-020 | T131–T132 and T135–T138; fan-out failure, compensation, bounded diagnostics and schema-compatibility limits are recorded. |

### Acceptance-scenario disposition

All 40 numbered scenarios across US1–US6 have evidence references below.
“Covered” means the targeted regression is recorded in its task checkpoint;
the current product and management fast selectors also pass.

| Scenario | Evidence | Disposition |
|---|---|---|
| US1/1 — route change visible after acknowledgement | T023–T028, T117 | Covered by local route CT. |
| US1/2 — concurrent requests use one complete version | T022, T116 | Covered by snapshot and revision regressions. |
| US1/3 — invalid, stale or cold candidate has no effect | T021, T024, T117 | Covered by rejection and non-publication regressions. |
| US1/4 — Application-Id forms normalize consistently | Schema tests `f12_dictionary_names_and_numeric_scope_test`, `f12_named_routes_and_removal_rules_test` | Covered; unknown/ambiguous names reject. |
| US2/1 — graceful bounded removal | T100–T107 | Covered by synthetic TCP/SCTP lifecycle tests. |
| US2/2 — failed warm action compensates | T103, T106, T107 | Covered by per-step failure tests. |
| US2/3 — candidate transports are fenced | T103, T106 | Covered by candidate-before-commit and unaffected-peer assertions. |
| US2/4 — failed compensation stops fail-closed | T103, T107 | Covered by disposable-node inverse-failure test. |
| US2/5 — inbound endpoint addition/replacement | T100–T107 | Covered by dedicated endpoint and warm-change tests. |
| US2/6 — administrative disable/re-enable | T093–T094 | Covered by manager and peer lifecycle regressions. |
| US2/7 — fixed and ephemeral outbound source ports | T100–T101 | Covered by observed TCP/SCTP socket tests. |
| US2/8 — failed bind restores previous intent | T103, T106 | Covered by occupied-bind compensation tests. |
| US2/9 — unrelated routing/protocol behavior preserved | T107, T116–T117, current peer/Diameter CT | Covered by regression selectors. |
| US3/1 — applied state remains active when persistence fails | T108–T109 | Covered by `storage_failure_warm`. |
| US3/2 — stale retry cannot overwrite newer version | T108–T109 | Covered by `peer_endpoint_stale_retry`. |
| US3/3 — durable current state clears persistence condition | T108–T109 | Covered by retry and alarm-clear assertions. |
| US4/1 — valid LKG fallback leaves primary untouched | T110–T112 | Covered by schema-1 recovery regressions. |
| US4/2 — startup refuses if neither source is usable | T110–T112 | Covered by startup refusal tests. |
| US4/3 — unsupported/old-shaped input is rejected unchanged | T095–T099, T110–T113 | Covered for ordinary startup; explicit offline global migration is documented below. |
| US4/4 — invalid source rejects as a whole | T095–T099, T110–T113 | Covered by schema and recovery tests. |
| US4/5 — LKG promotion follows successful startup | T110–T112 | Covered by startup-promotion cases. |
| US4/6 — recovery condition clears only after valid persisted recovery | T110–T112 and rollback checkpoints | Covered by recovery obligation tests. |
| US4/7 — fresh initial baseline; future N/N-1 obligation | T122, T125, T127 | Initial baseline documented; future release tests are not claimed. |
| US4/8 — supported sections round-trip; unsupported ones reject | T095–T099, T111, T128 | Covered by schema, store and backup regressions. |
| US5/1 — last N and independent LKG retained | T057–T063 | Covered by history/retention tests. |
| US5/2 — rollback creates new version with source identity | T114–T115 | Covered by manager and endpoint rollback regressions. |
| US5/3 — unusable rollback target has no effect | T114–T115 | Covered by corrupt/unsupported target and occupied-port cases. |
| US5/4 — audit admission precedes mutation effects | T124, T126 | Covered by synchronized intent/effect tests. |
| US5/5 — seeded administrator works; empty authority is read-only | T124, T126 | Covered by credential and empty-authority cases. |
| US5/6 — authorization/permit failures refuse effects | T124, T126 | Covered by expiry, replay, mismatch, revocation and owner-loss cases. |
| US5/7 — final administrator invariant is preserved | T124, T126 | Covered by credential-change and rollback checks. |
| US5/8 — uncertain submitted outcomes are not replayed | T124, T126 | Covered by uncertain-outcome regressions. |
| US5/9 — audit records carry context without secrets | T124, T126 | Covered by codec, owner and management privacy tests. |
| US6/1 — partial profiles inherit JSON global timers | T129–T130 | Covered by schema and effective-timer tests. |
| US6/2 — invalid timer profile rejects before effects | T129–T130 | Covered by whole-candidate validation cases. |
| US6/3 — referenced peers update in one warm version | T131, T135 | Covered by timer-profile fan-out test. |
| US6/4 — direction-specific Tc/Tw and pre-CER Capx | T135, T146 | Covered by synthetic inbound/outbound timer assertions, including initial-connect retry, accepted-connection liveness and OTP Tw jitter bounds. |
| US6/5 — DPA scope excludes other deadlines/timers | T135, T146 | Covered by DPA checks, an application-route deadline assertion and SCTP heartbeat/RTO configuration isolation. |
| US6/6 — fan-out failure compensates or fails closed | T131, T135 | Covered by injected fan-out failures and payload-free diagnostics. |
| US6/7 — timer-field compatibility impact documented | T132, T138 | Covered; no migration or N/N-1 result is presumed. |

## Authoritative Diameter globals validation

T155-T160 move the ten Diameter settings into required JSON `global`, with no
legacy application-environment fallback. Startup uses one verified source for
globals and operational contents. Runtime updates use the existing audited
transaction, disabled-peer and quiescence gates, service recreation and
compensation. Explicit offline migration preserves source files/history and
requires operator-supplied globals; it neither activates the result nor creates
administrators. A source authority in another VM cannot be detected by the
offline command: the operator must stop it first. Activation is a rolling
restart. Old global-less history is preserved, not made eligible for live
rollback by silently inventing globals.

Pinned-toolchain evidence:

| Check | Result |
| --- | --- |
| Native formatting, compile and xref | Pass. |
| Focused schema/manager/migration EUnit | 154 passed. |
| Full product EUnit | 1,385 passed, zero failures. |
| Management format/compile/test | 558 checks passed: 26 properties and 532 tests. |
| Standalone backup CLI | Eight tests passed; generated escript built. |
| Actual generated-escript migration | Passed against private verified state with production native beams; original files unchanged and supplied globals selected. |
| Full product CT | Initial run: 568 passed, 12 failed, three skipped. |
| Repaired CT fixtures | All eight newly exposed fixture failures pass focused reruns: config run 6/6 (also includes three global lifecycle cases), peer run 3/3, IPv6 run 2/2. |
| Remaining product CT failures | Four existing SLg/SLh denial cases, listed below. No fully green full CT invocation is claimed. |
| Documentation | Markdown examples and guide links pass. New handwritten API release markers are fixed; public API documentation still fails solely on generated `opendsc_slh_r19`. Source inventory/module examples/readers also fail on generated-SLh discovery; configuration tables retain existing drift. |
| Interop renderer fixture | Still fails on existing missing `capture_directory`; not a successful interop result. |

The four remaining product CT failures are
`opendsc_slg_SUITE:denied_plr_not_forwarded`,
`opendsc_slg_SUITE:unauthorized_gmlc_not_forwarded`,
`opendsc_slh_SUITE:unauthorized_mme_plr_denied` and
`opendsc_slh_SUITE:unauthorized_hss_not_reached`.
Across the full run and focused repairs, 576 distinct product cases have passed,
with four existing failures and three skips; this is combined evidence, not
one green full run.

The three OpenAPI contracts remain identical with 69 operations. Shipped
Diameter values and named application/command identifiers are preserved.
The existing management-entry trailing whitespace in `config/sys.config`
still makes `git diff --check` non-green.
These checks do not claim deployment, complete F10 acceptance or changes to
installed configuration/live services.

## Phase 28 convergence (2026-11-25)

This checkpoint supersedes the earlier unauthenticated migration smoke and
the four outstanding SLg/SLh denial failures above. Constitution 8.0.0 VII
records Stefano Bertuola's narrow offline-globals exception. Existing
administrator credentials and native intent-before-effect audit are required
through the same management command/permit boundary. Production audit execution
requires an explicit maintenance invocation of the existing `opendsc.service`;
no live service or installed state was changed to obtain this evidence.

The maintenance authority publishes no request snapshot and starts no source
Diameter service. Original configuration, retained/orphan versions and LKG
bytes stay exact, including noncanonical JSON; only existing native audit state
advances through intent and terminal reservation. Shared strict JSON decoding
rejects duplicate members before output. Native audit uncertainty may leave a
populated tree and requires reconciliation, never automatic activation/replay.
Manager state advances v4 to v5 and guard state v1 to v2 with conversions;
the delivered configuration/runtime change remains a **rolling restart**.

The guard and independent enforcer acknowledge effective budget updates.
Seven owned-node stalled-shutdown scenarios exercise increased/decreased DPA,
authority/guard/enforcer loss and emergency replacement after fatal entry.
Established deadlines do not reset. Integration checks cover committed,
compensated and rollback budgets, trusted committed/rejected/compensated/LKG
event identities, and absence of rejected candidate identities.

Timer profiles share global validation, including beyond-uint32 values with no
profile-only ceiling. Real callback barriers cross policy/route commits:
routes and generations remain pinned, while current authorization may only
remove attempts. Same-ID replacement fencing remains covered.

The SLg/SLh denial failures were fixture policy errors: equal nonempty realm
scopes inferred allow-all when `screening_mode` was omitted. Explicit
`screening_mode: enforce` retains all original rejection and forbidden-target
assertions; both full suites now pass 29/29.

The final peer fixture captures its immutable address during setup rather than
consulting a manager absent from direct-stop parent VMs or rereading a deliberately
corrupted seed. The backend raw-peer fixture now waits for the hosted service's
public OTP connection inventory after a successful CEA. CEA receipt alone can
precede OTP's incoming-application lookup publication, discarding an immediate
unsupported-application request. Its 3007 rejection and zero-backend-call
assertions remain unchanged; the complete backend suite passes 29/29.

| Pinned check | Current evidence |
| --- | --- |
| `rebar3 fmt --check`, `rebar3 compile`, `rebar3 xref` | Pass. |
| `rebar3 eunit --dir=test/alarms/core,test/alarms/disk,test/alarms/history,test/config,test/diameter,test/lifecycle,test/logging,test/observability,test/peer,test/routing,test/support,test/transport` | 1,394 passed, zero failures. |
| Migration/schema/store/manager/audit/guard focused EUnit | 325 passed, zero failures. |
| Configuration/timer-boundary/event-privacy focused EUnit | 245 passed, zero failures. |
| Global identity/compensation/LKG CT | 2 passed. |
| Global fatal-budget CT | 1 passed, exercising seven owned fatal-stop nodes. |
| Policy-commit retry CT | 1 passed, exercising widening and revocation; same-ID retry separately passes. |
| `cd cli && mix format --check-formatted && mix test --warnings-as-errors` | 9 passed. |
| `cd management && mix format --check-formatted && mix compile --warnings-as-errors && mix test --warnings-as-errors` | Pass; 26 properties and 532 tests, zero failures. |
| `rebar3 ct --dir=test/peer` | 82 passed, zero failures, one platform skip. |
| `rebar3 ct --dir=test/diameter` | 238 passed, zero failures. |
| `rebar3 ct --dir=test/config,test/lifecycle,test/observability,test/routing,test/transport` | 262 passed, zero failures, two environment-dependent audit skips. |
| `rebar3 ct --suite=test/governance/opendsc_docs_SUITE --case=markdown_examples,guide_links` | 2 passed, zero failures. |

The three exact fast-tier CT groups pass independently: 582 passed, zero failures
and three expected skips in total. The earlier combined invocation remains
historical evidence of 574 passed, eight failed and three skipped; the intermediate
peer run had 80 passed, two failed and one skipped, and the first independent
Diameter group had 237 passed and one failed before the readiness repair.
The routing `result_code_failover` timeout did not recur in the complete platform
group; no timing or protocol assertion was weakened. T168's Build-tier gate is
closed; formal maintainer acceptance and deployment are not claimed.

Focused counts overlap and must not be added together. Production journal
receipts under a real maintenance service were not exercised on this shared
host; isolated adapters, real sequence storage and native handler regressions
supply the non-deployment proof. Earlier generated-SLh/documentation drift and
the interop renderer's missing `capture_directory` remain report-only
limitations, not additional Build gates.

## Phase 29 convergence (2026-11-26)

T171-T173 are implemented and verified on OTP 29.1.2 / rebar3 3.28.0 with
`OPENDSC_OTP_MODE=strict`. Authenticated command-validation denials retain
the established actor and role in both audit records; invalid credentials
still use an explicit unknown actor and no authenticated role.

Warm classification now consumes prepared peer revisions, reusing their
effective-timer comparison instead of comparing only normalized peer maps.
This preserves existing peer-definition/global warm behavior, including
disabled peers, and handles edits to an already referenced shared profile.
Unreferenced and equivalent-effective-value edits remain configuration-only.
The fan-out regression keeps two peer definitions/references unchanged,
checks old retirement and candidate startup timers, and retains an unrelated
active SCTP association and generation. Failure after each of four warm
steps restores prior snapshot/intent; an inverse failure after partial
replacement fences dispatch and stops the owned disposable node.

SCTP parameter-condition events now derive their realm from committed
effective globals and host from the configured local service identity, and
carry the configured local port. An owned-node regression changes global
host/realm, then raises a new SCTP parameter condition and checks normalized
local identity and peer/endpoint context.

The authenticated-denial and profile-only service-availability EUnit
regressions failed before their fixes. The three focused CT selectors also
failed first: missing warm actions, incorrectly successful fan-out instead
of compensation, and stale SCTP host/realm. They pass after correction.

| Pinned check | Current evidence |
| --- | --- |
| `rebar3 fmt --check`, `rebar3 compile`, `rebar3 xref` | Pass. |
| `rebar3 eunit --module=opendsc_config_manager_tests,opendsc_config_schema_tests,opendsc_config_snapshot_tests` | 142 passed, zero failures. |
| `rebar3 ct --suite=test/config/opendsc_config_SUITE --case=diameter_timer_profile_warm_fanout,diameter_timer_profile_fanout_failures,diameter_global_sctp_condition_identity` | 3 passed; includes four compensated fan-out failures and one fatal inverse-failure node. |
| `rebar3 eunit --dir=test/alarms/core,test/alarms/disk,test/alarms/history,test/config,test/diameter,test/lifecycle,test/logging,test/observability,test/peer,test/routing,test/support,test/transport` | 1,397 passed, zero failures. |
| `rebar3 ct --dir=test/peer` | 82 passed, zero failures, one Windows platform skip. |
| `rebar3 ct --dir=test/diameter` | Rerun: 238 passed, zero failures. |
| `rebar3 ct --dir=test/config,test/lifecycle,test/observability,test/routing,test/transport` | 263 passed, zero failures, two opt-in host/release audit skips. |
| `cd management && mix format --check-formatted && mix compile --warnings-as-errors && mix test --warnings-as-errors` | Pass; 26 properties and 532 tests, zero failures. |
| `cd cli && mix format --check-formatted && mix test --warnings-as-errors` | 9 passed, zero failures. |

The first Diameter group had 237 passing cases and one automatic setup skip,
which failed the command: `opendsc_sh_requests_SUITE:relay_requests` could not
start because independently selected, immediately released fixture ports
overlapped (`overlapping_bind`). The unchanged fixture allocates each port
with a separate `free_port/0` call and does not ensure uniqueness. The complete
group passed on rerun without source changes or weakened assertions. This
fixture flake remains explicit; the failed run is not counted as green.
The final independent CT groups total 583 passing cases and three expected
skips. Focused counts overlap and must not be added to the full groups.

These corrections change no process-state or persisted-format shape; the
complete F10 feature retains its documented **rolling restart** upgrade
class. No installed state or live service was changed. Formal maintainer
acceptance, deployment and real maintenance-service journal receipt validation
remain unclaimed. The earlier report-only documentation/generated-SLh and
interop-renderer limitations remain separate from the green Build tier.

### Phase 30 convergence (2026-11-26)

T174 is implemented. An initially authenticated command queued behind a real
token revocation now receives an audited authentication denial when the native
owner rechecks its credentials. The owner calls its existing private admission
transaction directly, retaining the original operation ID and absolute deadline.
The transaction records null actor/role, bounded unknown operation,
configuration target, trusted ingress source and current version. It issues no
mutation permit and never invokes the rejected configuration effect.

Three regressions first failed because no denial records existed. They now cover
a synchronized denied outcome, explicit intent-write failure and uncertain
outcome-write failure with pending reconciliation. They assert correlated IDs,
increasing sequences, unchanged post-revocation snapshot/primary/peer intent,
no service startup, and no credentials or candidate-payload marker in audit
records or pending metadata.

| Pinned check | Current evidence |
| --- | --- |
| `rebar3 fmt --check`, `rebar3 compile`, `rebar3 xref` | Pass on OTP 29.1.2 / rebar3 3.28.0. |
| `rebar3 eunit --module=opendsc_config_manager_tests,opendsc_audit_tests,opendsc_audit_codec_tests,opendsc_audit_reader_tests` | 121 passed, zero failures. |
| `rebar3 eunit --dir=test/alarms/core,test/alarms/disk,test/alarms/history,test/config,test/diameter,test/lifecycle,test/logging,test/observability,test/peer,test/routing,test/support,test/transport` | 1,400 passed, zero failures, including the final trusted-source assertion. |
| `rebar3 ct --dir=test/peer` | 82 passed, zero failures, one Windows platform skip. |
| `rebar3 ct --dir=test/diameter` | 238 passed, zero failures. |
| `rebar3 ct --dir=test/config,test/lifecycle,test/observability,test/routing,test/transport` | Not green: latest complete run has 262 passed, one failed, two opt-in host/release audit skips. |
| `rebar3 ct --suite=test/config/opendsc_config_SUITE --case=diameter_timer_profile_synthetic` | Isolated rerun passed unchanged; this does not clear the full-group failure. |
| `cd management && mix format --check-formatted && mix compile --warnings-as-errors && mix test --warnings-as-errors` | Pass; 26 properties and 532 tests, zero failures. |

**Build validation remains blocked.** The first platform attempt crashed during
SCTP setup for `screening_symmetric_guards`: the connection returned
`{error, closed}`, followed by `f10_fatal` and test-VM termination. The next
complete platform run passed 262 cases but failed the existing
`diameter_timer_profile_synthetic` inbound watchdog assertion
`TwElapsed >= 3800 andalso TwElapsed < 9000`. The unchanged isolated case then
passed. A final full platform rerun again passed 262 cases and failed that same
watchdog assertion. No timing bounds or protocol assertions were weakened, and
neither failed full-group run is counted as green. Focused and complete counts
overlap and must not be added together. The earlier Phase 29 successful Build
evidence remains historical, not a substitute for this failed current gate.

This correction changes no process-state or persisted-format shape; the complete
F10 feature retains its **rolling restart** upgrade class. No installed state or
live service was changed. No commit or push was performed. Formal maintainer
acceptance, deployment, real maintenance-service journal receipt validation and
the earlier report-only documentation/generated-SLh and interop-renderer
limitations remain unclaimed or unresolved.

### Phase 31 watchdog validation follow-up (2026-11-26)

T175 corrects the Phase 30 watchdog measurement, not production timing.
RFC 3539 section 3.4.1 resets Tw when a message is received. Pinned OTP 29.1.2
does so in its stock watchdog receive path; sending the generated application
timeout answer does not reset Tw. The fixture previously started its stopwatch
after waiting for that answer, incorrectly subtracting the 1750-ms request
deadline from the watchdog interval. It now reuses the timestamp immediately
before the final request send, whose delivery is observed at the synthetic
target. The 3800-9000-ms Tw assertion, 1400-3000-ms application deadline,
incoming-DPR grace and outgoing-DPR DPA assertions are unchanged.

| Pinned check | Follow-up evidence |
| --- | --- |
| `rebar3 fmt --check`, `rebar3 compile`, `rebar3 xref` | Pass on OTP 29.1.2 / rebar3 3.28.0. |
| `rebar3 ct --suite=test/config/opendsc_config_SUITE --case=diameter_timer_profile_synthetic` | Three fresh owned-node runs passed, one case each, with stock randomized watchdog timers. |
| `rebar3 ct --dir=test/config,test/lifecycle,test/observability,test/routing,test/transport` | Complete rerun passed 263 cases, zero failures, two opt-in host/release audit skips. |

The first full platform attempt after the measurement correction passed the
timer case but halted during SCTP setup for
`opendsc_routing_SUITE:role_mapping_wire_audit`: CER/CEA setup returned
`{error, closed}`, with a 1000-ms capabilities-timeout event, followed by
`f10_fatal`. The unchanged complete group passed on rerun. That unsuccessful
attempt and the prior Phase 30 setup/timing failures remain recorded; the
SCTP setup flake is not claimed fixed. No retry loop, relaxed timer, skipped
assertion or production change was introduced. Focused counts overlap the
complete group and must not be added to it.

This follow-up changes only the CT fixture and F10 evidence. The unchanged
production tree retains the Phase 30 pinned results: 1,400 product EUnit tests,
82 peer CT cases with one Windows skip, 238 Diameter CT cases, and 558 management
checks (26 properties and 532 tests), including management format and strict
compile. Those checks were not rerun for this fixture-only correction. Together
with the corrected complete platform group, the current independent CT groups
total 583 passes, zero failures and three expected skips, closing the recorded
Build blocker. Earlier failures are not counted as passes.

No runtime, dependency, process-state or persisted-format change is introduced.
The complete F10 feature retains its **rolling restart** upgrade class. No
installed state or live service was changed, and no commit or push was performed.
Formal maintainer acceptance, deployment and real maintenance-service journal
receipt validation remain unclaimed. The earlier report-only
documentation/generated-SLh and interop-renderer limitations remain separate.

### Phase 32 convergence (2026-11-26)

T176 explicitly handles the offline authority's maintenance-only snapshot
response during typed audit-owner authentication denial. The owner remains
alive and uses its existing denial transaction with null actor, role and
version, the trusted source, and the original operation ID/deadline. It issues
no mutation permit and creates no migration output. Three regressions cover
synchronized denial, intent-write failure and uncertain outcome-write failure
with pending reconciliation. They preserve primary, retained-version and LKG
bytes and reject credential/output-path leakage into records or pending state.
The initial test run reproduced all three owner crashes before the fix.

T177 makes the documented native `update_peer` and `remove_default_route`
operations use validated action mapping shared by command context and permit
matching. Existing peer/default-route validators remain authoritative; callers
do not need an audit-wrapper workaround. Regressions cover a versioned,
persisted native peer update and default-route removal, correct audit actions
and attribution, viewer denial, stale versions and unsupported fields.
The initial native regressions failed at audit admission before the mapping
correction. Unsupported native operations now receive an explicit audited
invalid-request denial instead of proceeding with an unknown mutation action.

| Pinned check | Phase 32 evidence |
| --- | --- |
| `rebar3 fmt --check`, `rebar3 compile`, `rebar3 xref` | Pass on OTP 29.1.2 / rebar3 3.28.0. |
| `rebar3 eunit --module=opendsc_config_manager_tests,opendsc_audit_tests,opendsc_audit_codec_tests,opendsc_audit_reader_tests` | 126 passed, zero failures. |
| `rebar3 eunit --dir=test/alarms/core,test/alarms/disk,test/alarms/history,test/config,test/diameter,test/lifecycle,test/logging,test/observability,test/peer,test/routing,test/support,test/transport` | 1,405 passed, zero failures. |
| `rebar3 ct --dir=test/peer` | 82 passed, zero failures, one Windows platform skip. |
| `rebar3 ct --dir=test/diameter` | 238 passed, zero failures. |
| `rebar3 ct --dir=test/config,test/lifecycle,test/observability,test/routing,test/transport` | 263 passed, zero failures, two opt-in host/release audit skips. |
| `cd management && mix format --check-formatted && mix compile --warnings-as-errors && mix test --warnings-as-errors` | Pass; 26 properties and 532 tests, zero failures. |
| `cd cli && mix test --warnings-as-errors` | Nine passed, zero failures. |

All three complete CT groups passed on this invocation, totaling 583 passes
and three expected skips. Focused results overlap the full groups and must not
be added to them. The earlier SCTP setup flake and superseded watchdog failures
remain historical evidence; this pass does not claim to fix the SCTP flake.
No protocol assertion or timer bound was weakened.

These corrections change no process-state shape, persisted format or dependency.
The complete F10 feature retains its **rolling restart** upgrade class. All
171 current task entries are checked. No installed state or live service was
changed, and no commit or push was performed. Formal maintainer acceptance,
deployment, real maintenance-service journal receipt validation and the earlier
report-only documentation/generated-SLh and interop-renderer limitations remain
unclaimed or unresolved.
