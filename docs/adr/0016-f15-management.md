# ADR-0016: F15 management boundary and audit synchronization

## Status

Management implementation is incomplete. The journal transport mechanism below
was verified in a disposable rootless container on 2026-11-17; it is not evidence
that the shared development host is configured for management.

## Context

F15 adds an Elixir REST/CLI adapter to the Erlang core. F10 alone validates,
versions and persists operational changes, including schema-6 credential
authority. Management must not expose a listener before TLS, authentication,
server authorization and durable auditing are ready.

The existing asynchronous journal logger does not establish durable receipt.
Native journal submission and a subsequent control request use different
sockets, so sending a datagram and immediately synchronizing is insufficient:
the control request could be processed first.

Systemd 255 additionally rejects a non-root synchronization client even after
the control socket's filesystem permissions permit access. Merely adding the
service user to a group is not sufficient. Running OpenDSC as root or giving it
access to every journal control operation is not an acceptable workaround.

## Decisions

Use the separately built `management/` application and documented core APIs.
The CLI is an HTTPS client, not another configuration writer. Authentication
resolves current F10 authority on every request. Server role policy is
deny-by-default; capture masking/ownership and manager-atomic rollback rules
are additional constraints, not evidence that an absent capability exists.

Use a persistent `opendsc-audit` journal namespace, independently retained from
the general journal. Each event has an unguessable event ID, bounded allowlisted
fields, and the shared OTP JSON representation. The production protocol must:

1. Submit the event to the namespace's native datagram socket.
2. Observe that exact event in the same namespace, matching trusted sender
   metadata as well as the event ID. A successful socket send is not receipt.
3. Request synchronization of that namespace through a fixed-purpose broker.
4. Accept only the complete `SYNCED` acknowledgement followed by a newline.
   The broker writes this only after `journalctl --namespace=opendsc-audit
   --sync` returns successfully.

One absolute monotonic deadline covers the production caller's submit,
observation and acknowledgement stages. A timeout, missing acknowledgement,
socket/journal error, or unavailable broker never authorizes an effect or a
success response. Repeating an effect after an uncertain outcome is forbidden.
The serialized audit owner implements intent/result ordering and retained
pending-operation reconciliation without replaying effects.

Reconciliation runs at startup and before each subsequent valid admission,
before publishing its new intent. It shares the request's original deadline;
failure blocks the new effect. Synchronized uncertainty is retained without
redundant writes, and partial reconciliation progress survives a later failure.
No durable F10 operation-ID linkage exists to prove an unrecorded completion,
so configuration versions alone cannot turn unresolved actions into success.

The broker is a root-owned, socket-activated systemd service. Only the OpenDSC
OS group may connect. It accepts no commands, arguments, namespaces or paths
from clients; its only action is synchronization of the fixed audit namespace.
It has no capabilities, cannot gain privileges, uses a read-only system view
and restricted address families, and has runtime/termination deadlines.
Other journal control operations remain inaccessible to OpenDSC.

The namespace's persistent directory may grant the OpenDSC group read/search
access without granting write/delete access or access to the default journal.
Public audit history still requires administrator authentication at the API;
OS-level service access does not confer an HTTP role.

The HTTP request helper performs bounded body I/O on the calling HTTP process,
not the serialized audit owner or its effect worker. Parsed input or input
errors are then passed through the same authentication/authorization,
precondition and audit boundary; malformed bodies cannot bypass denied-action
auditing. Only a fixed server-owned operation and trusted callbacks select
providers. JSON object keys must be unique after decoding. Problem responses
project only core-owned symbolic validation labels/indexes, not rejected
values, and fail explicitly if complete diagnostics exceed the output budget.
These helpers do not themselves enable a listener or resource.

Cold listener startup now validates the complete management release settings
and TLS material, confirms F10's credential-free provisioning status, and
requires recovered synchronized native auditing before binding. An ordered
management-only supervision tree starts the prerequisite child before Bandit;
failure or timeout never leaves a listener running. Readiness rechecks current
authority/audit availability without calling or changing Diameter health.
The Erlang audit owner reads validated release `audit_timeout_ms` from F10
once and caps recovery and caller deadlines, including queued admission.
Only a recovered owner's PID-bound immutable bootstrap budget is published;
pending/network state stays private, and stale/recovering owners fail closed.
The runtime config parses only supplied, explicitly named cold environment
overrides, never operational documents or bearer tokens. Controllers cannot
increase inherited endpoint byte/depth/deadline limits. Generic Bandit
exception/protocol text logging and compression are disabled to avoid
payload-bearing framework diagnostics and compression side channels; adapter
failures retain the bounded structured events/problems. TLS/wire-level parser
failures outside Plug remain transport failures, not application problem
responses. No resource route is opened by this listener component.

Production broker units, restart-safe namespace permissions, bounded event
queries and dormant core lifecycle integration are implemented and tested in
isolation. Installation on the deployment host and full release integration
remain operator/shipping work. The native
`opendsc_audit_sync` client now checks root socket ownership/mode and Linux
peer credentials, accepts only the complete fixed acknowledgement, and preserves
the caller's absolute deadline. Its isolated socket tests do not establish
production receipt/order/reconciliation or deployment acceptance by themselves;
the integrated native fixture below supplies the component evidence.
No shared-host unit, journal setting or permission has been changed.

## Reproducible transport proof

Run `bash scripts/check_audit_namespace.sh` from the checkout. It requires
rootless Podman, the pinned OTP/Rebar3 toolchain, standard Linux command-line
tools, and explicit `OPENDSC_AUDIT_BASE_IMAGE` (an Ubuntu image digest),
`OPENDSC_AUDIT_SYSTEMD_VERSION`, `OPENDSC_AUDIT_DBUS_VERSION` and
`OPENDSC_AUDIT_NETCAT_VERSION` inputs. These are no longer repository-pinned;
record and verify them for each proof run.
The packaged management proof additionally requires
`OPENDSC_AUDIT_PROOF_IMAGE` to identify the built fixture by its full
`sha256:` image ID, rather than a mutable cached tag.
The script builds the fixture, disables container networking during execution,
mounts its newly created native-socket directory and read-only mounts of the
pinned OTP installation, compiled core modules and fixture client, and removes
its container and temporary socket directory on exit. The local image remains cached.
`CAP_SYS_ADMIN` is scoped to the rootless container's user namespace; the
container is not privileged and mounts no host system directories.

The following inputs identify a historical proof, not current defaults:

| Component | Verified input |
|---|---|
| Base image | Ubuntu digest `sha256:73b999393d07f2bf65a40373778a44dc9a6d54ad7718d29247d8ff9413c4d6a8` |
| Systemd/systemd-sysv | `255.4-1ubuntu8.18` |
| D-Bus | `1.14.10-4ubuntu4.1` |
| Test-only Unix client | netcat-openbsd `1.226-1ubuntu2` |
| Native event sender | OTP 29.1.2 `socket:sendto/5`, bounded to 1000 ms |

The test uses notice priority and a one-day automatic synchronization interval;
its normal path explicitly observes the native event before synchronizing.
It verifies an unprivileged namespace read, root-only control authorization,
group-authorized broker access, denial to an unrelated user, failure for an
absent namespace, and absence of the event from the default journal.

Suspending the namespace daemon makes the broker terminate without an
acknowledgement; resuming it restores successful synchronization. The
five-second broker runtime and one-second termination budget fit inside the
fixture's seven-second client deadline. A stopped namespace rejects direct
synchronization. Reading the persistent namespace directory while the service
is stopped, then reading again after restart, verifies event retention.

The fixture also runs the production codec and synchronization client inside a
bounded transient `opendsc.service` as UID 1000/GID 2000. It verifies the real
journal's trusted UID/PID/unit, native event/operation IDs, exact submitted
message and cursor before the production root-peer-checked synchronization
client accepts the broker acknowledgement. Reads explicitly select the
persistent namespace directory. Three synthetic events establish that
`--lines=+N` starts at the oldest match, `--after-cursor` continues without
repeating or skipping an entry, and `--cursor` includes its exact entry.
The production bounded reader now checks exact cursor equality before and
after continuation, rejecting a missing or vacuumed anchor rather than
treating a nearest seek as complete history.
The transient service exercises the production handler and audit owner, not
the complete OpenDSC release.
The fixture reports an unsuppressed missing optional `libsctp.so.1` warning;
the exercised transport is Unix sockets, not SCTP.

The fixture now uses the production native handler's synchronized writer and
recovery callback with the serialized owner. It verifies intent/effect/outcome
ordering, restart reconciliation without repeated unresolved writes, bounded
public history pagination, and actual OTP logger delivery without moving
general events into the audit namespace. Unreadable journal files fail
explicitly. A stopped disposable journal is deliberately corrupted without
changing its magic signature, then restored; the production query rejects
the corrupt store and succeeds after restoration.
An injected first-outcome write failure followed by an admitted public history
read verifies persisted request-time reconciliation and exactly one execution
of the original effect.

On systemd 255, `journalctl --verify --quiet` can exit zero while reporting that
it ignored a corrupt file. The command adapter therefore requires both zero
exit status and no verification diagnostics. It also checks protected
root-owned directories and readable regular single-link journal files with
restricted modes and native headers. These checks deliberately trade
availability for fail-closed history; verification cost shares the original
deadline and never permits a success-shaped partial result.

The fixture now uses the production broker/namespace units and checks read
permissions across daemon restart and rotation. Test-only age and space limits
exercise actual automatic expiry independently: native queries reject the
expired cursor and return empty history while a default-journal sentinel
remains readable. No manual vacuum or host clock change is used.

This is a real systemd/journal transport test, not a substituted audit provider.
It does not prove power-loss behavior of hardware, complete deployed-release
supervision, full role/REST/CLI parity, or acceptance of unavailable F14/F17
providers. Dormant core supervision and logger restoration have separate
EUnit/Common Test evidence. Management listener component tests use substituted
prerequisites, with separate real F10 authority and native transport evidence;
complete deployed-release/REST/CLI integration remains pending.

After explicit user approval, the fresh fixture run against the changed
budget owner passes. Its supervised-owner check now starts a real F10
authority from validated prepared bootstrap and a protected temporary store.
It verifies the non-default 3500 ms cold budget before and after owner
restart, then stops the authority and removes its store inside the disposable
container. This exercises the documented native child-startup bootstrap
contract, not confirmed full-node startup or management readiness; unrelated
alarm/node services are not substituted or started. The original missing-F10
fixture failure was reproduced before this correction. Production startup
requirements are unchanged. T022's foundation gate is verified; earlier denied
runs remain historical. No shared-host configuration workaround is allowed.

## References

- [systemd 255 journalctl synchronization and namespaces](https://www.freedesktop.org/software/systemd/man/255/journalctl.html)
- [systemd 255 journal persistence and synchronization settings](https://www.freedesktop.org/software/systemd/man/255/journald.conf.html)
- [systemd 255 socket activation](https://www.freedesktop.org/software/systemd/man/255/systemd.socket.html)
- [systemd 255 service deadlines](https://www.freedesktop.org/software/systemd/man/255/systemd.service.html)
