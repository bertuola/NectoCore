# ADR 0012: F11 operational lifecycle and release recovery

- **Status:** Accepted for implementation; acceptance gates remain open
- **Date:** 2026-11-12
- **Decision owners:** OpenDSC maintainers

## Context

F11 adds systemd readiness and watchdog integration, bounded request draining,
protected configuration backup/restore, and side-by-side release migration.
The existing F10 configuration manager remains the only operational
configuration authority. OTP Diameter remains the owner of peer state
machines, disconnect exchanges, and transaction correlation.

## Decisions

1. Use the pinned OTP-compatible systemd notification integration and a
   `Type=notify` unit. Readiness is reported only after committed
   configuration and required local services/listeners are operational.
   Remote peer connectivity is not a readiness condition.
2. On managed stop, mark the node unready and refuse new work, drain
   in-flight requests to the cold bootstrap `drain_timeout_ms` deadline, fail
   only requests still pending with 3002, then use OTP Diameter's bounded
   cause-2 DPR/DPA teardown. Do not remove transports before the drain.
3. Keep the backup/restore core in Erlang and provide a release-local Elixir
   CLI. Online snapshots use authenticated loopback-only Erlang distribution
   RPC; the CLI passes a credential-file path and the core validates it
   locally. Backups authenticate an encrypted bounded archive and exclude
   runtime peer/session state.
4. Require the exact-size key file, destination directory, and published
   artifact permissions. Validate source identity and metadata around capture.
   Restore authenticates and stages the complete set before publication and
   uses a durable journal for interrupted recovery.
5. Upgrade immutable release directories through an operator migration
   executable and a stable symlink. Persist the verified pre-upgrade backup
   and release metadata in private state; report success only after readiness.
   On migration or startup failure, restore the previous release and matching
   configuration. External certificate/key mappings are persisted for
   rollback.
6. Do not implement hot code upgrade, HTTP health endpoints, new alarms, or
   a management API in F11.

## Consequences

The service-manager stop timeout must exceed the maximum drain plus existing
peer-disconnect and teardown budgets. The online backup wait is a separate
fixed 30-second ceiling. Operators must retain the previous release, backup,
key, and state record until rollback is no longer needed. The workflow
requires explicit external-file mappings when protected files are outside
the standard bootstrap/configuration roots.

Local synthetic/loopback tests are the required F7 protocol-verification basis;
independent-stack interoperability is optional. Production-like systemd-host
validation is a separate deployment check. F10 snapshot/restore and the
required local F7 shutdown/upgrade scenarios remain release gates; neither is
waived by this decision.

## References

- [F11 specification](https://github.com/bertuola/OpenDSC/blob/main/specs/011-operational-lifecycle/spec.md)
- [F11 implementation plan](https://github.com/bertuola/OpenDSC/blob/main/specs/011-operational-lifecycle/plan.md)
- [Operational lifecycle guide](../operations/lifecycle.md)
- [Release procedure](../development/releasing.md)
