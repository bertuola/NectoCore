# Installation

No published OpenDSC release is claimed here. Build from a reviewed source
checkout; a working branch is not an accepted F2 release.

## Required build environment

Use the versions in `.tool-versions`:

- Erlang/OTP 29.1.2
- rebar3 3.28.0
- Linux for deployment and release builds; the supported CI target is Ubuntu 24.04

Linux is the only supported deployment target. Windows installation and
release artifacts are not required; see the
[platform policy](deployment.md#supported-platform-policy).

The native release requires glibc 2.43 or newer on the target host. Check the
host with `getconf GNU_LIBC_VERSION` before installation; this requirement does
not update the host's libc or guarantee compatibility with every distribution.

Verify the repository's exact OTP pin and inspect the rebar3/ERTS versions
before building. Run `rebar3 version` to inspect the installed rebar3 and ERTS
versions after the pin check:

<!-- example: shell; reason: verifies the pinned OTP and rebar toolchain -->
```sh
escript scripts/check_otp.escript
```

The first command must succeed with the pinned OTP 29.1.2. Rebar3's version
output includes its version and ERTS. Do not use a newer OTP runtime to produce
a release. The latest-29 compatibility lane is advisory and is not the shipping
baseline.

## Build from source

From the repository root:

<!-- example: manual; reason: full compile, test, and release sequence is contributor-operated -->
```sh
rebar3 compile
rebar3 eunit
rebar3 ct
rebar3 release
```

The tests use loopback-only synthetic peers. They do not prove external
interoperability or hosted F2 acceptance. A local release is assembled under
`_build/default/rel/opendsc`; build Linux artifacts on Linux for the target
architecture.

## Runtime configuration

The release includes `config/sys.config` and `config/diameter.json`. Set
JSON `global` identity/address/timer fields and the `sys.config` `diameter_file`
path before starting. Use loopback addresses for local testing.
Peers are read only at startup. See [configuration](configuration.md) for
every setting, peer-file property, validation rule, and failure effect.

The startup sample is **illustrative, not a production deployment template**.
OpenDSC does not authenticate peers cryptographically; admission compares
configured Diameter identities with the observed TCP source address.
Do not expose a listener beyond a trusted network or add a peer without
reviewing the threat model.

## Running and stopping

After building and reviewing the local configuration, the relx console starts
the packaged node:

<!-- example: manual; reason: starts an interactive node and is covered by the isolated lifecycle suite -->
```sh
_build/default/rel/opendsc/bin/opendsc console
```

Stop OpenDSC through its application API so peer shutdown is bounded and
observable. The F1 API is `opendsc:stop().`; stopping OpenDSC does not stop
shared OTP dependencies. Use the release's normal node shutdown procedure
after the application has stopped. Console use and the stop call are
interactive/manual; the Common Test lifecycle suite is the automated bounded
shutdown equivalent.

No systemd unit or other service-manager integration is provided; that belongs
to F11. A local successful build does not establish a complete, audited
release. F2's inventory and advisory barriers must pass before any release is
treated as accepted.
