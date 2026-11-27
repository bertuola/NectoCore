# F14 Data Model: Topology Hiding

## Scope and ownership

F14 adds an S6a/S6d policy and persistent pseudonym mapping namespace. F10
owns validation and atomic publication of policy; bootstrap configuration
references protected key files; the topology-hiding pipeline consumes one
committed F10 snapshot per message. The mapping namespace is accessed through
the state-store boundary and is durable. F13 duplicate entries remain
volatile and are not included in this namespace.

The initial application is S6a/S6d, Application-Id `16777251`. Application
rules are dictionary-specific and direction-specific. No rule is inferred
solely from a string looking like a DNS name.

## Configuration entities

| Entity | Fields | Validation and behavior |
|---|---|---|
| Partner topology policy | Stable configured partner ID; enabled application IDs; ingress and egress enablement; partner-facing pseudonym realm; declared maximum host-name retention | Partner ID must identify the configured partner, not a transient connection. Only supported Application-Ids and directions are accepted. Missing/false enablement means unchanged traffic. |
| Retention policy | Old-key and mapping retention duration | Finite range 1–3650 days. When a partner policy is enabled, retention must be strictly longer than that partner's declared maximum time for retaining an issued host name. |
| Resolution alarm policy | Raise count, clear count, observation window | Defaults: raise at 5 failures, clear below 2, window 60 seconds. Require `1 <= clear < raise` and a positive finite window. Alarm is major and managed per partner. |
| Bootstrap key-ring reference | Active key ID and protected file references for active and retained keys | Key bytes are not operational JSON. All referenced files must be present, valid and readable with restrictive permissions before an enabled policy can become active. |

F10 operational configuration advances to schema version 5. Policy changes
are hot only when the F10 manager can validate and publish the complete
snapshot atomically. Bootstrap key-file reference changes and key activation
follow the key manager's validated rotation operation; partial activation is
forbidden.

Logical configuration shape (the same `topology_hiding` object is exposed by
the versioned REST/CLI policy resource; key-file references remain bootstrap
configuration):

```text
topology_hiding:
  retention_days: finite integer
  resolution_alarm:
    raise_count: positive integer
    clear_count: non-negative integer
    window_seconds: positive integer
partners:
  <partner-id>:
    topology_hiding:
      partner_facing_realm: DiameterIdentity realm suffix
      max_host_retention_days: finite integer
      applications:
        16777251:
          ingress: enabled | disabled
          egress: enabled | disabled
```

The bootstrap key ring identifies the active key and retained keys by
DNS-safe key ID, each backed by a protected file path. A key file contains
exactly 32 cryptographically random bytes. On supported Linux deployments,
the key file is readable only by the service account (mode `0600`) and its
parent directory is restricted to that account (mode `0700`). Invalid key
length, unsafe permissions, duplicate key IDs, missing files or an unknown
active key fail startup/activation visibly; there is no success-shaped
fallback.

## Key generation, rotation, and loss

1. Generate a fresh 32-byte key using OTP's cryptographic random source.
   Assign a new, unique, short DNS-safe key ID. Write it to a new protected
   file without overwriting a retained key.
2. Verify file contents, owner, permissions, and key ID. Add the file to the
   protected bootstrap key-ring reference and atomically select it as active.
   Emit the allowlisted `key rotated` event with the key ID and bounded
   outcome only.
3. New mappings use the active key. Existing `(partner, canonical host)`
   mappings remain stable and continue to use their original key ID until
   their mapping expires.
4. Retain every old key while any unexpired mapping references it, and never
   retain it for less than the configured old-key period. The period is
   strictly longer than each enabled partner's declared host-retention period.
5. Backup key files and mappings as one authenticated, protected F11 backup.
   Restore into staging, validate the entire key/mapping set and permissions,
   then publish it atomically. Never export key bytes in clear.
6. If all recoverable copies of a required key or mapping are lost, dependent
   pseudonyms are unresolvable. Do not synthesize a replacement mapping or
   route to a guessed host; fail closed, emit the unresolvable event, and
   account for the configured alarm.

Key bytes must not appear in source control, operational JSON, ordinary
exports, logs, alarm descriptions, or diagnostic output. Key files and
mapping backups are sensitive topology material and must be protected at rest
and in transit under F11 procedures.

## Pseudonym and mapping entities

### Pseudonym

| Field | Definition |
|---|---|
| Key ID label | Short lower-case DNS-safe identifier selecting the retained HMAC key. |
| Token label | First 16 bytes of HMAC-SHA-256, encoded as 26 lower-case, unpadded RFC 4648 Base32 characters. |
| Realm suffix | Validated partner-facing realm configured for this partner. It is a label sequence, not a transformed realm AVP. |
| Complete identity | `<key-id>.<token>.<partner-facing-realm>`; it must satisfy DNS label/name limits and the DiameterIdentity validator. |

The HMAC input is domain-separated and binds the stable partner ID and
canonical internal host identity. The selected key ID identifies the key used
to compute and verify the token; Application-Id is excluded so the same
internal host has a stable value across its S6a/S6d fields for that partner.
The partner ID prevents the same host's pseudonym from being correlated
across partners. Realm-valued AVPs remain unchanged.

### Durable mapping record

| Field | Purpose |
|---|---|
| Partner ID | Scope for which the pseudonym was issued. |
| Canonical internal host | Stable lookup key, using the existing DiameterIdentity DNS canonicalization. |
| Original host bytes | Exact value to restore in the AVP; canonicalization must not alter returned bytes. |
| Key ID and token | Pseudonym lookup key and HMAC verification inputs. |
| Issued-at and expires-at | Enforce finite retention; issuance refreshes the map lifetime, resolution alone does not. |
| Record format version | Permit explicit validation and future migration; unknown versions fail closed. |

Required uniqueness constraints are `(partner ID, canonical internal host)`
for the stable forward mapping and `(partner ID, key ID, token)` for reverse
resolution. Before sending a newly generated pseudonym, persist the complete
mapping. If a reverse-key collision maps to a different canonical host, do
not overwrite either record; fail transformation visibly and do not forward.

Resolution validates the pseudonym's complete identity and expected partner
realm, finds an unexpired reverse mapping in the same partner namespace,
loads the indicated retained key, recomputes the token, and compares it
without data-dependent timing. Only then may the exact original host bytes be
returned. Unknown key ID, missing/expired map, wrong partner/realm, malformed
identity, or authentication mismatch is unresolvable.

## Message transformation entities

| Entity | Responsibility |
|---|---|
| Transformation rule | Application ID, direction, AVP path, value kind (DiameterIdentity, selected UTF8String FQDN, Session-Id host prefix, or DiameterURI host), and internal-host matching rule. |
| Message transformation | Applies all matching rules to a private message copy using one partner policy snapshot; returns a fully transformed and validated message or an explicit error. |
| Resolution failure | Bounded reason, partner ID, application ID, command/direction, and AVP category; excludes payload and key material. Determines request rejection or answer discard behavior. |
| Alarm counter | Per-partner rolling count of unresolvable pseudonyms; raises at the configured threshold and clears below the configured clear threshold within the configured observation window. |

`Origin-Realm`, `Destination-Realm`, `SCEF-Realm`, and all other realm AVPs
are unchanged. For `Session-Id`, rewrite only the leading host component and
preserve all remaining bytes. For `Redirect-Host` and
`Trace-Reporting-Consumer-Uri`, rewrite only the parsed URI host component;
preserve the scheme, port, transport, protocol parameters, and all other URI
components. For grouped AVPs, recurse only to listed host-bearing leaves and
preserve unrelated children.

## State transitions

| State | Transition | Required result |
|---|---|---|
| Disabled policy | Valid F10 snapshot enables partner/application/direction and key ring validates | Policy becomes active atomically; no message is partially processed under old and new policy. |
| No mapping | Egress encounters a validated internal host | Compute partner-scoped token, atomically persist mapping, then emit pseudonym. |
| Active mapping | Same host and partner encountered after rotation | Reuse existing pseudonym until its expiry; do not silently change a partner's stored identity. |
| Retained mapping | Partner presents pseudonym after restart or rotation | Validate partner, key, token and expiry; restore exact original bytes. |
| Expired or unavailable | Mapping/key cannot be verified or retained | Fail closed; do not route or forward; emit event and count failure. |
| Rotation requested | New key is validated and selected | New mappings use new key; retained mappings continue to resolve with prior keys. |
| Backup restore | Complete protected archive validates in staging | Atomically publish matching key files and mappings; otherwise retain prior live state and return visible failure. |
