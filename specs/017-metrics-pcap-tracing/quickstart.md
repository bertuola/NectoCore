# F17 Validation Quickstart

F17 is in progress. This guide lists focused checks for the implemented metrics,
capture and tracing foundations; passing focused tests does not constitute
feature acceptance. Use the exact toolchain in `.tool-versions` on Linux.

## Prerequisites

- OTP 29.1.2, rebar3 3.28.0 and Elixir 1.20.5.
- Test dependencies from the checked-in rebar/Mix locks.
- A protected, service-owned capture directory and a finite
  `capture_storage_quota_bytes` for release tests.
- `tshark` for the required native TCP/SCTP pcapng dissection test.
- An authenticated TLS OTLP collector and deployment environment variable
  referenced by `otlp_authorization_secret_ref` for release export tests.

## Focused tests

From the repository root:

```sh
rebar3 eunit --module=opendsc_metrics_tests,opendsc_capture_redactor_tests,opendsc_capture_pcapng_tests,opendsc_capture_tests,opendsc_trace_tests
rebar3 ct --suite=test/observability/opendsc_capture_SUITE
cd management
mix test test/metrics_test.exs test/capture_resources_test.exs test/tracing_test.exs test/openapi_test.exs
mix format --check-formatted
```

The capture Common Test suite intentionally fails with
`tshark_required_for_pcapng_acceptance` when `tshark` is unavailable; this is a
required gate, not a skipped test. Management OpenAPI tests also require the
`openapi-spec-validator` executable.

On 2026-11-19, all seven capture-suite cases passed under OTP 29.1.2, including
configured-dictionary fallback and native TCP/SCTP Diameter dissection with
`tshark`. Focused synthetic-peer tests verified exported relay and backend
stage spans, trace/log correlation, payload privacy, and relay and backend
answers after an injected exporter failure. A loopback collector that drops
the TLS connection also produced a payload-free export-failure diagnostic
without changing subsequent backend answers. A live relay test verified
capture and unchanged answers during an injected write failure. The dependency
inventory check is blocked by a foreign-owned stale entry under
`_build/default/lib/src`.

The ordered acceptance attempt on 2026-11-19 passed formatting, compilation,
xref and Dialyzer, but EUnit failed (173 failures and two cancellations).
Many configuration fixtures omit the newly required capture settings; the
alarm logging subprocess also lacks the OpenTelemetry API on its code path.
The fresh build directory used for this attempt was outside the repository,
which also caused application-root and inventory-fixture failures. This run
therefore provides no combined coverage or full acceptance evidence.

A second ordered attempt used a repository-local build and again passed
formatting, compilation, xref and Dialyzer, but EUnit reported 19 failures.
After correcting fixtures and native package-alias reconciliation and providing
the checksum-verified CycloneDX tool, an EUnit rerun including the F17
observability tests passed 1136 tests. Common Test and the combined coverage
gate were not run as part of that rerun, so full acceptance remains open.

The next fresh ordered run on 2026-11-19 passed formatting, compilation,
xref, Dialyzer and all 1136 EUnit tests. Common Test reported 378 passes, six
failures and three skips: the backend and relay trace cases, IPv6 shutdown
budget, TCP and SCTP AVP selection, and SCTP dedicated DPA. The two audit
acceptance cases and the Windows F5 compatibility case were skipped. The
combined coverage gate and subsequent release and dependency checks were not
reached.

The final rerun on OTP 29.1.2 passed formatting, compilation, xref, Dialyzer,
all 1167 EUnit tests, and 384 Common Test cases (three platform/audit skips).
The combined Erlang coverage gate passed at 80%; management tests and
coverage passed at 86.73%, including the Mix formatter check. Strict ExDoc,
release construction, generated catalogues, and README checks also passed.
The six earlier Common Test failures were resolved, including clearing
per-request trace assertions of unrelated buffered spans and completing the
test-only configuration fixtures. Dependency inventory/audit checks remain
blocked because the dependency checker requires a clean source worktree; the
current implementation is intentionally uncommitted. The marker-based
coverage begin/check sequence was not run (the combined `rebar3 cover` gate
did pass), so T027 remains incomplete.

On 2026-11-20, the post-rebase acceptance run under OTP 29.1.2, rebar3 3.28.0,
and Elixir 1.20.5 passed formatting, compilation, xref, Dialyzer, 1,136 EUnit
tests, 384 Common Test cases (three skips), the fresh marker-based coverage
check, and the 80% core coverage gate at 81.01% (10,802/13,334 executable
lines). The Common Test run included `test/observability`; `tshark` was
available. Management formatting, warnings-as-errors compilation, and tests
passed (406 tests; 86.67% coverage). Release construction, generated
catalogues, and the README check also passed. The README F20 status was
synchronized with its existing roadmap entry.

Release inventory verification exposed F17-related lock/checker gaps:
`inets` was missing from the locked OTP release applications, and the
dependency checker did not normalize temporary application modes, typed relx
roots, or shipped Erlang dependency `lib/` files. These were corrected along
with the release-root digest, and the opt-in release-inventory suite passed
13 tests. In a clean validation checkout, the dependency check proceeded past
those issues but stopped at `Build OTP files differ from lock: asn1`; the
dependency audits were therefore not reached. Strict ExDoc also failed on
unresolved cross-links in the F13/F18/F19/F20 increment documents. T027
remains open until the pinned OTP inventory and strict documentation checks
pass and both dependency audits complete.

On 2026-11-20, the F17 inventory fixes from the amended main commit were
applied to the `~/workspace/OpenDSC` checkout. `rebar3 fmt --check` passed.
Strict ExDoc failed on unresolved F13/F19/F20 links. The default dependency
check failed because `_build/default/lib/src` is an unexpected stale entry.
The opt-in release-inventory EUnit run reported 13 tests, three failures:
the host is Ubuntu 26.04 rather than the reviewed Ubuntu 24.04 native
baseline, and the existing release artifact does not contain the F17
application inventory. These results do not replace the clean, pinned
acceptance run or close T027.

After repairing the F13/F19/F20 documentation links and using the existing
local F18 link fix, strict ExDoc passed on 2026-11-20. The documentation
Common Test suite passed all nine cases; the README and generated catalogue
checks also passed. The dependency inventory and audits remain unverified:
this checkout is dirty, its default build contains a stale entry, and the host
does not match the reviewed Ubuntu 24.04 native inventory baseline.

On 2026-11-20, retention and focused capture tests passed after the convergence
fixes. The supervised capture restart case remains blocked: the independent
disk sampler's runtime probe returned `command_failed` before OpenDSC started.
The existing bootstrap test fails at the same probe, and the sampler EUnit
suite reported six failures. The disk-command EUnit suite also reported
`unsupported_timeout` for its basic command test; this host is outside the
reviewed native baseline. T032 remains open pending a successful integration
run; subsequent convergence tasks and full acceptance remain incomplete.

On 2026-11-20, GNU-prefixed `gnutimeout` and `gnuhead` support resolved the
Ubuntu 26.04 disk-sampler preflight; the disk command/service tests and the
supervised capture restart and warm-configuration cases passed. Focused
metrics and tracing tests passed, including a synthetic relay while the tracer
provider was suspended. The peer application-request integration case also
passed after providing its private capture fixture.

The subsequent fresh Ubuntu 26.04.1 run passed the pinned OTP check,
formatting, compilation, xref and Dialyzer. Its ordered EUnit stage reported
1,116 tests with 15 failures: the isolated build lacked the CycloneDX
validator and the native inventory test still requires the reviewed Ubuntu
24.04 lock. The validator was then copied from the existing tool after its
SHA-256 matched `config/tooling.lock`; this does not establish a reviewed
Ubuntu 26.04 inventory. The 40-test governance rerun then had one failure,
the native inventory baseline mismatch. Management formatting,
warnings-as-errors compilation and all 407 tests passed at 86.68% coverage
after installing the missing OpenAPI validator in an isolated session
environment. Strict ExDoc, catalogue and README checks passed. The
documentation suite initially detected new public functions missing from its
doctest inventory; after updating the inventory, its module-examples case
passed. Full acceptance, fresh combined coverage and both dependency audits
remain unverified.

## Release checks

Configure `capture_directory`, finite `capture_storage_quota_bytes`, and
`capture_retention_ms` in protected bootstrap configuration. To enable tracing
export, configure a validated HTTPS `otlp_endpoint` and a deployment-supplied
`otlp_authorization_secret_ref`; do not put the resolved secret in `sys.config`.
Exercise the `/v1/metrics` viewer-authenticated scrape, masked and
administrator-only unmasked capture flows, expiry/retention, restart cleanup,
quota/write failures, trace context propagation and exporter failure isolation.
Confirm the live Diameter outcome is unchanged for every capture/export failure.

The full acceptance sequence is in `docs/development/testing.md`. Run EUnit and
Common Test in one `REBAR_BASE_DIR`, then run formatting, compilation, xref,
Dialyzer, coverage, dependency audits, generated catalogue/README checks,
OpenAPI validation and strict documentation checks. F17 remains unaccepted
until all required checks—including native TCP/SCTP decoding—pass.

See [metrics](./contracts/metrics.md), [capture](./contracts/capture.md),
[tracing](./contracts/tracing.md) and [data model](./data-model.md).
