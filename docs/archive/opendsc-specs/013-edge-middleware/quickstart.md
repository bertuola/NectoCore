# F13 Quickstart Validation

## Prerequisites

- Linux with Erlang/OTP 29.1.2 and rebar3 3.28.0.
- The test-only `opendsc_test_hss` OTP application, plus a configuration
  containing its backend module, a hosted identity, and loopback MME peers
  with the S6a dictionary.
- F10 configuration and F12 edge processing available in the test profile.

## Focused validation

Run the backend/store unit tests and the local Diameter integration suite:

```sh
rebar3 eunit --module=opendsc_backend_tests
rebar3 ct --suite=test/diameter/opendsc_backend_SUITE
```

Expected outcomes:

- The hosted S6a application is advertised under the backend identity.
- The loopback peer confirms the hosted Origin-Host and Auth-Application-Id
  from the received CEA; an unhosted application is rejected with 3007.
- An unadmitted peer receives 3010 without backend delivery, and a request
  for a non-local realm continues through routing rather than the local HSS.
- ULR and AIR reach the test HSS after the shared edge checks; unknown IMSI
  returns Experimental-Result 5001 with Vendor-Id 10415.
- An HSS-originated CLR reaches the test MME via the configured route and its
  answer returns to the backend.
- A configured non-S6a dictionary is advertised and used for both inbound
  backend delivery and `opendsc:request/5` outbound calls.
- A same-key in-flight retransmission invokes the backend once and both
  requests receive the same answer.
- Deadline, crash, store-full, eviction, expiry and restart cases match
  [the protocol contract](contracts/protocol.md).

## Acceptance checks

From the repository root, run `rebar3 fmt --check`, `rebar3 compile`,
`rebar3 xref`, `rebar3 dialyzer`, the targeted EUnit and Common Test commands,
and the ordered acceptance sequence in `docs/development/testing.md` with a
shared `REBAR_BASE_DIR` for EUnit and CT. Confirm generated event/alarm
catalogues and strict ExDoc are current. Record local synthetic/loopback
results as required protocol evidence. Independent-stack interoperability is
optional and is not required for F13 or F7 acceptance.

## Current local run record

On OTP 29.1.2 / rebar3 3.28.0, focused EUnit for the F13/configuration
modules completed with 255 tests and zero failures. The backend loopback suite
passed 25/25 cases, documentation governance passed 9/9, and the backup suite
passed 8/8 after its current schema-4 archive expectations were updated.
The relay and proxy duplicate-forwarding cases passed 2/2. These synthetic and
loopback peers are the required protocol evidence; independent-stack
interoperability is optional and was not run.
The added synthetic non-S6a application case passed its inbound and outbound
loopback exchanges.

`escript scripts/check_otp.escript`, `rebar3 fmt --check`, `rebar3 compile`,
`rebar3 xref`, `rebar3 dialyzer --base-plt-location _build/isolated-plt`,
`rebar3 release`, generated catalogue checks, strict ExDoc, and the README
check passed. A Dialyzer warning in backend answer-name handling was corrected
and rechecked.

The latest formatting, compile, xref and Dialyzer checks passed. After updating
the legacy managed-primary test for schema-4 migration, the configuration
Common Test suite passed 44/44. The latest full Common Test run reported 360
passed, 1 failed and 1 skipped out of 362: the configuration, diameter,
governance, lifecycle, routing and transport suites all passed (44, 81, 16,
17, 50 and 76 cases respectively). The sole failure was the IPv6 variant of
the existing direct-shutdown budget test in `opendsc_peer_SUITE`; its child
exited during `application_controller:call` before recording the expected stop
observation (exit status 74, fatal elapsed 6 ms). This is outside the F13
middleware path.

After the latest EUnit and CT runs, `rebar3 cover --min_coverage=80` passed
with 81% coverage (rounded in the report). The full EUnit run completed 983
tests with 8 failures: one alarm-disk
event-manager cleanup test exited with `noproc`, and seven dependency/tooling
inventory tests reported the unexpected `_build/default/lib/src` entry. The
F13 hosted validation-error test now decodes its S6a answer with the S6a
dictionary; the full diameter suite, including the backend loopback tests,
passed. The complete routing suite also passed 50/50, including the malformed
S6a answer and failover cases. The combined handwritten-core coverage gate
previously passed at 81.44% (9217/11318 executable lines).

The latest focused backend/storage EUnit run passed 25/25, and the backend
loopback CT suite passed 25/25. The latest strict toolchain pass includes the
OTP pin, formatting, compile, xref and Dialyzer checks. A follow-up grouped
invocation for release, profile audits and documentation checks was blocked
before execution by the command tool's unavailable interactive approval; the
earlier successful release, catalogue, README and strict ExDoc results remain
recorded above.

Dependency checks and audits for both profiles remain blocked by the
unexpected `_build/default/lib/src` inventory entry. Its empty,
mode-700 `_build/default/lib/src/opendsc.app.src` is timestamped 2026-11-15;
its provenance remains unknown, so it was not removed. The pinned OTP source
archive is now present at `$HOME/.kerl/archives/OTP-29.1.2.tar.gz`, and its
SHA-256 matches `config/tooling.lock`; the archive is optional for complete
inventories. A default dependency check retried with the archive exited 1
before release attribution because the extra `src` package directory changes
the resolved inventory. The file remains inaccessible to the current UID
(100000 owner, mode 700), and the shared source worktree is dirty. These are
acceptance blockers, not clean audit results. T030's verification and evidence
record are complete, but this is not an overall F13 acceptance claim. T034 and
T037 remain open; T032's full-suite rerun and blocker record are complete, and
T033's coverage threshold is met. T035 and T036 are complete. T007 and T017
are complete; the hosted validation-error regression is covered by the passing
backend loopback suite.
