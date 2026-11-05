# Contributing to OpenDSC

OpenDSC is a learning project. Before a substantial change, open an issue to
discuss its scope and protocol or security implications. Small, well-scoped
corrections may be submitted directly as a pull request.

## Local validation

Use the exact OTP and rebar3 versions in `.tool-versions`. Run the checks that
cover the change and include their results in the pull request:

<!-- example: manual; reason: contributors run the focused validation commands in their own checkout -->
```sh
scripts/check_otp.escript
rebar3 compile
rebar3 eunit
rebar3 ct
rebar3 xref
rebar3 dialyzer
rebar3 cover --verbose
```

For governance and current F2 inventory/audit limitations, see
[development testing](docs/development/testing.md). Follow the repository's
[coding guidelines](docs/development/coding-guidelines.md) and
[release and dependency update guide](docs/development/releasing.md). Do not
report an incomplete dependency inventory or an unavailable advisory scan as
clean.

## Pull requests

Submit changes as a pull request against `main`. Explain the problem, the
behavioral effect, relevant test evidence, and any documentation or configuration
updates. Keep changes focused, preserve F1 protocol and privacy behavior, and
disclose known limitations. Do not include credentials or sensitive data.

Required checks must pass and the branch must be current with its base before merge.
While the project has one maintainer, no independent approval is available.
Once a second maintainer is active, one maintainer approval is required. All merge methods enabled by repository policy are permitted.

## Developer Certificate of Origin

Contributions must include a DCO 1.1 sign-off in each commit, using a line such
as:

<!-- example: manual; reason: sign-off format template is reviewed by a maintainer -->
```text
Signed-off-by: Full Name <email@example.com>
```

The sign-off is subject to manual review. There is no automated blocking sign-off check and no Contributor License Agreement (CLA).
