# F24 Planning Research

## Standards and Dictionary Decisions

**Decision:** Build separate, reviewed SWx, SWm and S6b dictionaries from
TS 29.273 V19.2.0 and allowlisted shared inputs.

**Rationale:** The applications have distinct Application-Ids and command
profiles. SWd uses the underlying application rather than a fourth application.

**Repository/OTP inheritance inventory:**

- Base: `diameter_gen_base_rfc6733`.
- NAS: repository `rfc4005_nas.dia` and OTP bundled RFC 4005 profile.
- EAP: repository `rfc4072_eap.dia`, which inherits base and NAS; verify
  TS 29.273 SWm command restrictions and AVP sensitivity.
- Other RFC 7155 shared AVPs: verify and inherit only explicit names and
  exact code/Vendor-Id/type/flags metadata.
- RFC 5779: profile source only; no application or command extension.
- RFC 5778: S6b/DSMIPv6 reference only; DSMIPv6 remains deferred.
- TS 29.273: source of 3GPP vendor AVPs and conditional fields.

**Alternatives considered:** One combined dictionary was rejected because
SWx/SWm/S6b Application-Ids and command grammars differ. Recursive
inheritance was rejected because it can import unreviewed AVPs. A hand-written
dictionary was rejected because repository generation and compile checks
must remain deterministic.

## SWd Border Decisions

**Decision:** Fail the whole protected route when role-compatible protection
cannot be demonstrated; do not make the decision message-dependent.

**Rationale:** This prevents unrecognized AVPs or one-message success from
bypassing border safeguards and preserves relay transparency.

## SWm Redirect Decisions

**Decision:** Permit a temporary session-keyed `ALL_SESSION` redirect route
only for authorized targets. Reserve capacity before forwarding; fail
pre-send at capacity without eviction.

**Rationale:** This satisfies the selected RFC 6733 cache behavior without
adding general EAP server affinity. Chained redirects and protocol-failure
handling remain standards review gates.

## Open Planning Gates

1. Pin inherited 3GPP/shared AVP metadata and grouped closure.
2. Verify SWm, S6b and SWx M-bit and unknown-AVP behavior for each role.
3. Verify role legality for `Session-Id`, `Route-Record` and infrastructure
   address rejection.
4. Verify redirect chaining, cache recovery and ePDG failure indication.
5. Verify real F17 capture and F14 topology-hiding evidence before acceptance.
