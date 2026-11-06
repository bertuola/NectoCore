# ADR-0007: Startup realm relay routing

## Status

Accepted implementation direction on 2026-11-06, including the user-approved
public-API adapter amendment. F3 local implementation/acceptance is verified;
this ADR does not close F1 or F2 or authorize a release.

## Context

F3 needs S6a/S6d ULR/AIR forwarding without turning the relay into an HSS,
payload decoder or full F6 route-selection engine. OTP Diameter already owns
framing, encoding, peer state, transaction correlation and timeouts. Its pinned
OTP 29.1.2 raw relay wrapper drops ordered Proxy-Info on locally generated late
errors. Post-evaluation cannot replace that answer, and public `diameter:call/4`
refuses the relay alias.

## Decision

- Read peers and optional `routes=[]` once at startup. Each valid route has a
  realm and exact retained-peer id; first valid canonical realm wins. Keep
  existing whole-file failures and per-entry skip/log behavior.
- Compile immutable realm routes in a pure helper. Do not infer routes,
  add a default, selection pool, failover, session affinity or duplicate cache.
  Keep the registry as sole connection/admission owner.
- Validate only the minimum base routing envelope. Preserve opaque application
  AVPs, flags, identifiers, origins and ordered Proxy-Info. Own loops precede
  unknown-realm lookup; exclude source/visited peers.
- Use public `diameter:call/4` with the existing base alias, explicit
  `{peer, Owner}` candidates and tagged request-local extra callback context.
  Require exact configured-target admission, public connection `watchdog=okay`,
  exchanged Auth/Acct/Vendor-Specific AppId or Relay support and ingress/
  visited exclusions; explicit candidates bypass normal application-index
  filtering and are not by themselves a usability guarantee.
- Let OTP encode, generate the outgoing hop, own transactions and enforce the
  fixed 5000ms answer timeout. Append the immediate exchanged sender Origin-Host
  as Route-Record and return raw answer header/AVPs with the incoming hop restored.
  Binary-only returned answers break pinned OTP message counters.
- Build local early/late errors explicitly to preserve Session-Id, ordered
  Proxy-Info and required Failed-AVP. Add no codec, process, ETS table or
  transaction/hop state store. Preserve original F1 base callback rejection.
- Emit safe routing events through the existing catalogue/allowlist. Hash
  Session-Id with lowercase SHA-256; log only validated bounded routing
  identities and safe headers. Forwarded debug means send intent, not success.
  Telemetry 1.4.2 has only count and configured peer/bounded application/command
  categories. No exporter, payload logging or subscriber/session telemetry.
- Generate a reviewed minimal TS 29.272 V19.6.0 dictionary only for tests;
  production retains `diameter_gen_relay`.

## Alternatives

The OTP `{relay, Options}` return is simpler but cannot satisfy late-error
Proxy-Info preservation on the pinned runtime. A custom codec/transaction
table duplicates OTP and is rejected. Changing OTP or using internal traffic
APIs is outside this increment. Full route precedence/selection/failover is F6,
not an implicit extension of the realm-only staging.

## Consequences and verification

The adapter needs compatibility tests for callback extras, answer-error paths,
raw header/AVP handling, hop restoration and eligibility checks. Narrow explicit
peer selection must fail closed on watchdog/application/admission changes.
Live synthetic ULR/AIR, negative routes/loops, concurrent/duplicate traffic,
5000ms failures and exact privacy/telemetry contracts are required evidence.
Windows tests cannot establish Linux acceptance. Fresh coverage/static checks,
F1's explicit T051 waiver and F2's open hosted/dependency/integration gates
remain independent. See the [testing guide](../development/testing.md).

On 2026-11-06 the user approved scoped acceptance decoupling: unfinished
complete F2 inventory/provenance/audit work is an external inherited limitation,
not a F3 feature-acceptance prerequisite. No F2 tooling, requirement or CI
security check changes. F3 still needs passing full EUnit/full CT, fresh serial
combined core coverage >=80%, compile/xref/Dialyzer, documentation and dependency
reconciliation. The native-lock fixture correction is verified; this decision
does not authorize release, Linux deployment or hosted acceptance.
