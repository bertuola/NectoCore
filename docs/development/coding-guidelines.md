# Coding guidelines

- Preserve Diameter protocol behavior, payload privacy, and the explicit F1
  T051 waiver.
- Keep changes focused and retain exact dependency and toolchain pins.
- Add or update tests before changing behavior. Exercise failure paths and
  restore any deliberately mutated fixture or state.
- Keep production errors visible. Do not replace unsupported inputs, missing
  evidence, or failed external services with success-shaped defaults.
- Preserve ownership boundaries: OTP Diameter owns peer state machines and
  protocol timers, `opendsc_service` owns service lifecycle, and
  `opendsc_registry` serializes peer state over private ETS. Do not expose the
  registry table or treat internal exports as supported operator APIs.
- F1 does not route application requests: valid requests remain rejected with
  3002 and mandatory protocol errors retain their protocol results. Build
  events through the existing allowlist and never add AVP values or application
  payloads to diagnostics.
- Document public modules, functions, types, and callbacks with the code; keep
  generated catalogues deterministic and checked against their definitions.
- Use the repository's exact local validation commands in
  [testing guidance](testing.md). Do not report a partial inventory as complete
  or a failed audit as clean.

The repository is adopting `erlfmt`; until its isolated formatting/history
prerequisite is completed, avoid broad formatting rewrites mixed with functional
changes. A future formatting-only change must retain its actual merged history
hash in `.git-blame-ignore-revs`; never invent or predict that hash.
