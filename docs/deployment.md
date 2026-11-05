# Deployment

**Status:** F1 supports a plain OTP release; operating-system service
integration is not implemented. F11 completes this page.

## Current F1 behavior

Build a release on Linux for the target architecture. Start the generated
release in the foreground with its `bin/opendsc foreground` command. The F1
application stops its peer activity within a bounded shutdown path and sends
the configured stop disconnect cause to connected peers.

This is not a systemd unit or a production deployment recipe. The project is a
learning project and is not intended for production networks. Use the
[configuration reference](configuration.md) for the current startup settings.

## Deferred to F11

F11 will document the delivered service-manager integration, readiness and
drain behavior, backup/restore, upgrades, and rollback. Those capabilities must
not be inferred from this page or from the current foreground release command.
