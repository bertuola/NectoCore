# Bounded F1 policy properties

`policy.config` is the independent expected-policy oracle. Whole-file errors
are startup failures; bad entries are skipped without reserving their id or
host; unknown top-level keys remain accepted. OTP's JSON decoder keeps the
first value for a duplicate object key; the peer-file oracle verifies that a
duplicate top-level `peers` key with a non-list first value fails as
`invalid_structure`. No new protocol validation is introduced.

The suite runs 1,000 generated peer-file trials, 1,000 SCTP peer/parameter-set
trials and 100 admission trials **per family**, then replays every policy row
deterministically. Peer-file cases carry
only a policy tag and an integer 0–8: at most three peers, eight nested arrays,
256-byte identities and 32 whitespace bytes. Admission cases contain a tag,
0–3 shared-address decoys and two booleans. Each trial opens at most three
client sockets, one listener and the existing outbound-direction probe.
Socket/event deadlines are 1–2 seconds; CT timetraps are 120 seconds for
peer-file cases and 600 seconds for each admission family. No family skips,
external endpoints, arbitrary atoms, production input, or unbounded binaries
are generated. All identities and privacy markers are synthetic.

After compiling the test profile, run normal CT with:

```shell
rebar3 ct --suite=test/opendsc_fuzz_SUITE
```

Failures print a minimized PropEr counterexample consisting only of safe
generator parameters, plus the helper name. Preserve the printed Erlang term.
In an Erlang shell with test and dependency ebins on its code path:

```erlang
opendsc_fuzz_SUITE:replay_peer_file([{unknown, 0}], "test/fixtures/fuzz").
opendsc_fuzz_SUITE:replay_sctp_peer_fields([{invalid_transport, 0}], "test/fixtures/fuzz").
opendsc_fuzz_SUITE:replay_admission(inet, [{host, 0, false, false}], "test/fixtures/fuzz").
opendsc_fuzz_SUITE:replay_admission(inet6, [{source, 0, false, true}], "test/fixtures/fuzz").
```

The helpers call `proper:check/3` and restore application environment and logger
configuration. Their fixture directory must be writable: the single uniquely
named peer file is removed in `after` cleanup. CT uses its private directory.
The application must be stopped before either CT or replay begins.

`oracle_negative_controls` checks independently, including `proper:check/3`
replay, that success substituted for either boundary's rejection is not accepted.
This is **not** evidence that N11
production-source mutation/replay has run. T064 still requires separate
isolated-worktree mutations of peer validation and admission, a failing run
and minimized replay for each, removal of each mutation, and measured clean
runs recorded by the parent in the feature quickstart. F1 T051 remains
explicitly waived, not passed.
