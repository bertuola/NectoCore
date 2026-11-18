# ADR-0016: F14 partner-scoped topology-hiding pseudonyms

## Status

Accepted for planning; implementation and acceptance remain pending.

## Context

F14 must present stable, reversible partner-facing identities for internal
Diameter hosts. The pseudonym must be a valid Diameter identity, distinguish
partners, identify its key generation, survive node restart, and remain
resolvable through key rotation and the configured partner-retention period.
The required form is
`<key-id>.<encoded-labels>.<partner-facing-realm>`. Key bytes are held in
bootstrap-referenced files and must never appear in operational JSON, logs, or
clear exports.

Two candidates were evaluated: deterministic authenticated encryption using
AES-SIV (RFC 5297), and keyed HMAC pseudonyms backed by a durable mapping
table.

## Decision

Use partner-scoped HMAC-SHA-256 pseudonyms with a durable reverse-mapping
table behind the state-store abstraction.

- Use a 32-byte key from OTP's cryptographic random source. The HMAC input is
  domain-separated and includes the configured partner ID and the
  canonicalized internal host identity.
- Use the first 16 HMAC bytes as a 128-bit token, encoded as lowercase,
  unpadded RFC 4648 Base32 (26 characters, one DNS-safe label). The key id is
  a short DNS-safe label; append the configured partner-facing realm as the
  remaining identity labels.
- Keep a stable forward mapping per `(partner, canonical internal host)`.
  Reuse it for that partner after key rotation; issue new mappings with the
  active key. Never share a mapping across partners.
- Persist a new mapping before sending its pseudonym. Store both the
  canonical lookup identity and the exact original host bytes needed to
  restore the AVP. A token collision with a different host fails closed and
  is never overwritten.
- Resolve only when the partner namespace, key id, durable mapping, expiry,
  and recomputed HMAC all match. An unavailable or lost key makes its
  pseudonyms unresolvable even if a mapping row remains.
- Retain mappings and old keys for a configurable, finite period that is
  strictly longer than the operator-declared maximum time each enabled
  partner may retain an issued hostname. Refresh mapping expiry on issuance;
  retain an old key while any unexpired mapping still references it.
- Include key files and mapping state together in F11 protected backup and
  restore. Keep the mapping namespace durable without changing F13's volatile
  duplicate-state behavior.

The pseudonym's partner-facing realm suffix is part of the generated
DiameterIdentity only. Origin-Realm, Destination-Realm, and other realm AVPs
remain unchanged. Known URI-valued AVPs rewrite only their URI host component;
their scheme, port, transport and protocol parameters are preserved.

## Rationale

The pinned OTP 29.1.2 `crypto` documentation does not list AES-SIV among its
supported cipher APIs, and a local `crypto:supports(ciphers)` check found no
SIV cipher while HMAC was available. Implementing RFC 5297 from lower-level
primitives or adding a cryptographic dependency would create avoidable
cryptographic risk. AES-SIV ciphertext also grows with the input host before
Base32 encoding, making the final identity length dependent on the original
host and harder to fit alongside the key-id and realm.

HMAC is a fixed-length OTP-supported primitive and does not reveal the
original host length. The mapping table provides reversibility and permits
stable partner-specific pseudonyms. Its durability, backup size, permissions,
and key/map consistency are explicit operational costs, but those are
manageable within the existing state-store and F11 backup boundaries.

The storage design adds a durable pseudonym namespace to the existing state
abstraction; it does not persist the generic volatile state used for F13
duplicate handling. Backups protect both mapping data and keys as one
consistent set. If all copies of a required key or mapping are lost, affected
pseudonyms cannot be resolved and requests fail closed.

## Alternatives considered

- **AES-SIV (RFC 5297):** rejected because there is no public AES-SIV cipher in
  the pinned OTP crypto API, custom construction or a new dependency would be
  required, and ciphertext length can exceed the identity budget.
- **Random pseudonyms with a table:** rejected because they are not
  deterministic and stable.
- **HMAC without a reverse map:** rejected because a one-way MAC cannot
  restore a partner-issued pseudonym to its internal host.
- **AES-GCM with a deterministic nonce:** rejected because it is not an
  equivalent misuse-resistant deterministic construction.

## Consequences

F14 must implement durable mapping reads/writes, atomic map publication,
collision detection, key-file permission checks, expiry, rotation, and
consistent backup/restore. Missing or corrupt data must fail visibly before
forwarding. Key and map loss are operationally recoverable only from a
protected backup; without one, existing pseudonyms become unresolvable.
The S6a/S6d transformation contract must test that one internal host remains
stable for one partner, differs for another partner, and resolves after
restart and rotation.

## References

- F14 design artifacts: `specs/014-topology-hiding/plan.md` and
  `specs/014-topology-hiding/research.md`.
- [RFC 5297](https://www.rfc-editor.org/rfc/rfc5297)
- [OTP crypto Algorithm Details](https://www.erlang.org/doc/apps/crypto/algorithm_details.html)
