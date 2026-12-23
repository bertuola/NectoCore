# Data Model: Alarm Project Roots

- **Runtime root**: Absolute OTP or bundled-release path.
- **Application path**: Absolute path from the code server.
- **Development project**: Nearest application ancestor containing both
  a regular `rebar.config` and an `apps/core` directory.
- **Protected roots**: Runtime root, plus the development project when the
  application is outside the runtime root.

No persisted format, state transition or external interface is introduced.
