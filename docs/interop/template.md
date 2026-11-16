# <Feature> independent interoperability report

This template records optional external interoperability evidence only; it
does not define feature acceptance. Required protocol acceptance uses local
synthetic/loopback tests and repository gates. Synthetic results must never be
presented as proof of independent interoperability.

**Status:** blocked / in progress / accepted
**Scope:** Independent protocol scenarios for `<feature>`; repository-level
governance checks are recorded in the repository acceptance results, not as
peer scenarios.

Each run is a separate record. Do not replace earlier feature evidence.
Use placeholders for real addresses, Diameter identities, realms, subscriber
data, and credentials. Do not attach full-payload captures or raw journals.

## Run metadata

| Field | Value |
| --- | --- |
| Run ID and start time (UTC) | `<run-id>`, `<timestamp>` |
| Independent MME vendor/product/build | `<vendor>`, `<product>`, `<build>` |
| MME Diameter stack version | `<version>` |
| MME observed Origin-Host / Origin-Realm | `<MME Origin-Host>` / `<MME Origin-Realm>` |
| MME address and port plan | `<OpenDSC-IP>:<port>` ↔ `<MME-IP>:<port>` |
| MME CER and CEA capabilities and applications | `<observed Vendor-Id and application IDs>` |
| Independent HSS vendor/product/build | `<vendor>`, `<product>`, `<build>` |
| HSS Diameter stack version | `<version>` |
| HSS observed Origin-Host / Origin-Realm | `<HSS Origin-Host>` / `<HSS Origin-Realm>` |
| HSS address and port plan | `<OpenDSC-IP>:<port>` ↔ `<HSS-IP>:<port>` |
| HSS CER and CEA capabilities and applications | `<observed Vendor-Id and application IDs>` |
| Alternate HSS vendor/product/build and stack version | `<vendor>`, `<product>`, `<build>`, `<version>` |
| Alternate HSS observed Origin-Host / Origin-Realm | `<HSS alternate Origin-Host>` / `<HSS alternate Origin-Realm>` |
| Alternate HSS address and port plan | `<OpenDSC-IP>:<port>` ↔ `<HSS-alternate-IP>:<port>` |
| Alternate HSS CER and CEA capabilities and applications | `<observed Vendor-Id and application IDs>` |
| OpenDSC Tc / Tw | `<configured milliseconds>` |
| OpenDSC version, commit, worktree state | `<version>`, `<commit>`, `<clean-or-dirty>` |
| OTP and rebar3 versions | `<version>`, `<version>` |
| Transport and topology | `<TCP-or-single-homed-SCTP>`, `<placeholder-only topology>` |
| Executor and run date | `<name>`, `<date>` |

Record observed implementation and build versions separately for each peer.
Do not infer a version from a configured endpoint or another peer.
Populate identity, address/port, capabilities, application, and timer fields
from observed exchanges and active configuration. Replace real addresses and
Diameter identities with the role-specific placeholders shown above.

## Scenario results

| Scenario ID and feature | Expected wire/OpenDSC outcome | Observed outcome | Status | Reason if failed, blocked, or not run | Capture reference and SHA-256 | Sanitized log/alarm reference |
| --- | --- | --- | --- | --- | --- | --- |
| `<scenario-id>` — `<feature>` | `<message, flags, and expected event>` | `<observed result>` | `<passed/failed/blocked/not_run>` | `<reason or n/a>` | `<artifact/path>`, `<sha256>` | `<sanitized reference or n/a>` |

A scenario passes only when its required independent wire evidence, OpenDSC
event/alarm/routing evidence, capture privacy verification, and manifest checks
all pass. A blocked or not-run scenario has a reason and is not acceptance
evidence. Record only safe protocol observations; never paste AVP values or
subscriber/authentication data.

## Deferred and blocked scope

- `<scenario or transport>` — `<reason and prerequisite>`

## Sign-off

| Executor | Reviewer | Date | Overall result |
| --- | --- | --- | --- |
| `<name>` | `<name>` | `<date>` | `<accepted/blocked/in progress>` |

## Runbook case skeleton

### `<scenario-id>` — `<case name>`

- Prerequisites: `<independent peer, configuration, and transport>`
- Steps: `<bounded trigger procedure>`
- Expected wire result: `<commands, flags, and result>`
- Expected OpenDSC log/alarm/routing result: `<sanitized event expectations>`
- Capture reference and SHA-256: `<header-only artifact>`
- Status and reason: `<passed/failed/blocked/not_run>`; `<reason or n/a>`
