# ADR-0008: F5 alarm management and persistent history

## Status

Accepted implementation direction; local implementation is wired, while F5
feature acceptance remains open. See the [F5 verification guide](https://github.com/bertuola/OpenDSC/blob/main/specs/005-alarm-management/quickstart.md)
for current evidence and remaining gates.

**Platform policy amendment (2026-11-12):** Linux-only deployment support
supersedes the former Windows secondary-platform commitment. Existing Windows
behavior and dated validation remain compatibility/history, not deployment
acceptance requirements. See the
[current policy](../installation.md#supported-platform-policy).

## Context

F5 adds peer, realm, capabilities, duplicate-connection, memory and disk
alarms. The node needs authoritative active state, transition history, a
bounded in-node history query, and safe structured transition logs. OTP's
`alarm_handler` marker cannot serve as authoritative occurrence state, and
the approved F4 logging contract does not permit a rotating-file sink.

## Decision

- Keep the OTP default SASL alarm handler. Emit one standard set and clear
  marker per occurrence; route later changes through the F5 event and state
  owner. Alarms represent conditions, while structured events record changes.
- Keep active alarms and acknowledgement state in memory. Persist bounded
  transition records, including acknowledgement events, but omit operator
  identity and acknowledgement state. Reloaded records never restore live
  alarms or acknowledgements. Provide filtered, time-range, bounded
  `history_query/1` over durable records and preserve `history(N)` for the
  in-node memory window.
- Use an OTP-only, versioned history store at an explicitly configured
  absolute path outside the release. The operator provisions a private
  directory and is responsible for exclusive ownership by OpenDSC's OS
  identity and fixed privileged mount topology. Linux mountinfo validation
  rejects release aliases and ambiguous topology, but OTP cannot guarantee
  protection against concurrent same-UID or privileged mutation.
- Support durable history and environmental disk sampling on Linux, including
  WSL. Linux application startup fails closed unless history, lock and
  authenticated sampler preflight pass. Disk commands run in an
  independently supervised systemd user service with cgroup cleanup. Operators
  install and maintain that per-history service; OpenDSC development
  validation did not install or enable a persistent unit.
- Retain the existing Windows compatibility behavior that disables F5
  explicitly. Do not start F5 handlers, timers, environmental policy or
  volatile history on Windows; no Windows deployment support is promised.
- Preserve the F4 nested event schema, privacy masking, standard-output/
  journald-only policy and SHA-256 Session-Id semantics. Do not log raw mount
  paths or operator identities.

## Consequences

Linux deployments need operator-provisioned persistent history storage and the
sampler service before enabling F5. Missing or unsafe prerequisites prevent
Linux application startup; Windows application startup remains available
without F5. History outages keep live transitions and logs operating but
queries report unavailable storage and recovery reports retained gaps.
Persistent-service/reboot behavior, slow-storage acceptance, complete suite
coverage and overall Linux/release acceptance remain open. No hard termination
guarantee is made for an uninterruptible kernel wait.
