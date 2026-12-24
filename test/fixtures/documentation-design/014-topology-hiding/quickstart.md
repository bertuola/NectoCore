# F14 Topology Hiding: Validation Quickstart

This guide describes the local validation scenarios required for F14. It uses
synthetic loopback peers only; do not use production subscriber data or
production keys in tests or packet captures.

## Prerequisites

- Linux development/CI environment with OTP 29.1.2 and rebar3 3.28.0.
- Repository dependencies already fetched and validated by the pinned
  `config/tooling.lock`.
- Synthetic S6a/S6d peer fixtures and test-only internal host names.
- Wireshark for the optional independent capture inspection.

The Common Test fixture creates ephemeral key material in a private temporary
directory and removes it during teardown. It must not read or modify operator
key files. The test HSS and peer identities are synthetic.

## Run focused validation

From the repository root:

<!-- example: manual; reason: focused validation runs synthetic Diameter peers in the contributor's checkout -->
```sh
rebar3 fmt --check
rebar3 eunit --module=opendsc_pseudonym_tests,opendsc_topology_hiding_tests
rebar3 ct --suite=test/diameter/opendsc_topology_hiding_SUITE
```

## Configure the policy

Use the authenticated management REST resource
`GET/PUT /v1/policies/topology-hiding` or the HTTPS CLI commands
`topology show` and `topology replace`. A replacement supplies the complete
`topology_hiding` policy object as bounded JSON on stdin, sends the current
configuration version, and is administrator-only. Both interfaces return the
same F10 validation, persistence, and version-conflict outcomes. Key paths
and key bytes are not accepted by this operational policy resource.

The EUnit tests cover identity bounds, deterministic partner-scoped
pseudonyms, exact restoration, collisions, expiration, and retained key
selection. The Common Test suite starts synthetic loopback peers and asserts
the complete request/answer and backup/restart behavior.

## Acceptance sequence

1. Enable the test policy for the synthetic partner and S6a/S6d application
   in the fixture configuration. Confirm the test uses a single committed
   configuration generation.
2. Run attach, Update-Location and Cancel-Location exchanges, including
   Insert-Subscriber-Data and an HSS-originated Cancel-Location addressed to
   a previously issued pseudonym.
3. At each peer send boundary, recursively search all forwarded AVPs and
   supported grouped/URI/Session-Id locations for every configured internal
   host fixture. Expected result: zero internal host matches. Assert that
   realm AVPs, non-host Session-Id components, and non-host URI components
   are unchanged.
4. Restart the node with the same protected test backup and send the
   pre-restart pseudonym again. Rotate to a new test key and repeat with both
   a retained pseudonym and a newly issued mapping. Expected result: the old
   mapping still reaches the correct internal MME; new mappings use the new
   key ID.
5. Inject unknown, expired, wrong-partner, missing-key and tampered
   pseudonyms. Expected result: no route or delivery to an unverified host;
   return 3002 for a request or a correlated answer where a valid error
   answer can be formed, otherwise discard the answer and log the bounded
   failure.
6. Include the node's own identity in Route-Record and verify the existing
   loop detection still rejects the request. Repeat with hiding disabled and
   with a second partner to prove policy isolation.
7. Exercise persistence failure, mapping collision, partial/corrupt backup,
   and restore failure. Expected result: visible errors, no partial
   forwarding or partial state publication, and no success-shaped fallback.
8. Cross the configured alarm raise threshold and then its clear condition.
   Assert the major alarm transitions and required events; assert that logs
   contain no key bytes or application payload.

The test must run the leak assertion on every message actually forwarded by
the suite, not just the named acceptance exchanges.

## Wireshark spot check

Capture only the synthetic loopback run. Open the capture in Wireshark with
the installed Diameter dissector and inspect every captured S6a/S6d request
and answer. Confirm the peer-visible AVP host values match the test
pseudonyms, realm values remain unchanged, and no fixture internal host name
appears in any forwarded Diameter AVP. Delete the local capture after
inspection; do not publish it.

## Expected outcome

The focused format, EUnit and Common Test commands pass; the automated leak
assertion reports zero internal-host leaks across all forwarded messages;
pre-rotation pseudonyms resolve after restart and key rotation; failure cases
are visibly rejected; and the Wireshark spot check agrees with the automated
wire-level assertions.
