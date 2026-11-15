# ADR-0014: F7 interoperability evidence and capture privacy

## Status

Accepted implementation direction on 2026-11-14. The local evidence
foundation and synthetic verification checks are implemented; commercial
local/CI runs and F7 acceptance remain blocked.

## Context

F7 requires independent commercial MME/HSS evidence for existing Diameter
behavior, including S6a relay and failover. Captures are useful for proving
wire-level commands, flags, and correlation, but full S6a packets can contain
subscriber and authentication AVPs. The lab also needs reproducible run
records without publishing real endpoints, identities, or private logs.

The local and CI environments differ in privileges and access to licensed
vendor peers. Synthetic loopback peers can verify the harness and protocol
oracles, but cannot establish independent interoperability or commercial
build provenance.

## Decision

- Filter capture data before persistence. Persist only link/IP/transport
  metadata and observed Diameter common-header bytes; never save an
  unfiltered pcap for later redaction. Reject unsupported, malformed, or
  ambiguous frames and any capture whose independent verifier cannot
  establish the header-only boundary.
- Support only the framing the filter can prove: bounded Ethernet/IP/TCP or
  SCTP paths, tracking TCP stream segmentation/coalescing and supported SCTP
  DATA/control chunk boundaries. Reject fragmented IP, unknown SCTP DATA
  layouts, multiple ambiguous chunks, truncated streams, and other
  unprovable framing. Verification after persistence is defense in depth,
  not permission to persist payloads first.
- Keep raw journals and per-case private configuration owner-only in the
  ignored run directory. Publish logs only through explicit event/field
  allowlists and validate the complete sanitized-output schema. Bind selected
  F4 events to hash-verified raw/sanitized streams and the full capture window.
- Use a unique durable run-ID registry, hash-bound manifest references, and
  explicit `passed`, `failed`, `blocked`, and `not_run` states. A synthetic
  oracle pass is not independent-run evidence. Keep overall passing disabled
  until peer provenance and a complete independently verified run are
  validated.
- Run locally against operator-authorized vendor containers or VMs. CI uses
  the same commercial implementation on an isolated trusted non-root runner;
  it does not fall back to project-owned peers. Upload only an explicit
  current-run allowlist of sanitized manifests/logs and verified header-only
  captures with short retention.
- The operator is responsible for physical network isolation, synthetic
  subscriber data, commercial authorization, and protecting vendor access.
  Software preflight can reject detectable unsafe settings but cannot prove
  licensing, independence, or physical isolation.

## Alternatives considered

- **Capture full packets and redact afterward:** rejected because AVPs would
  already have been persisted and could survive in temporary files, crash
  artifacts, or failed cleanup.
- **Trust a fixed snap length or capture display filter:** rejected because
  variable headers, segmentation, coalescing, and SCTP chunks can make a
  fixed truncation point include payload or lose required headers.
- **Use only sanitized logs or synthetic peers:** rejected because logs do
  not independently prove wire flags or delivery, and project-owned peers do
  not satisfy F7's independent implementation requirement.
- **Upload all run files for convenience:** rejected because private
  configuration, raw journals, full pcaps, stale evidence, and vendor images
  must not cross the publication boundary.

## Consequences

The evidence pipeline fails closed and can produce useful failure diagnostics
without retaining AVPs. It has a narrower supported capture surface and may
block traffic it cannot classify safely. Header captures cannot prove AVP
contents; those assertions must come from trusted endpoints as sanitized
observations and must be correlated with wire and OpenDSC evidence.

Commercial peer builds, actual runs, rootless CI capability, physical
isolation, and owner sign-off remain external acceptance gates. See the
[F7 result report](../interop/F7.md), [scenario runbook](../interop/runbook.md),
and [threat model](../security/threat-model.md).
