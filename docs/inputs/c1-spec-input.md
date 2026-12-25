# C1 — application manifest (Spec Kit input)

Two increments, each run through the behaviour workflow:

```sh
specify workflow run necto-behaviour -i spec="$(sed -n '/^## C1a/,/^## C1b/p' docs/inputs/c1-spec-input.md)"
```

## C1a — manifest and build validation

Every NectoCore application declares a static manifest, `priv/necto.manifest.json`,
validated by the build. The manifest replaces the application-environment
registrations added during M2 and M4, with the same runtime effect.

A manifest declares:

- `name`, `kind` (`core`, `stack` or `nf`), `version`, and for a network function
  its `function` group (the DRA's `opendsc` and `opendsc_diameter` share group `dra`).
- `redundancy`: the modes the application supports (`A`, `B`, `C`) and its default.
  The DRA declares `A`.
- `providers`: the modules that implement platform behaviours for this
  application: `config_provider` (today `necto_core.config_provider`),
  `catalogue_compat`, `event_providers`, `alarm_providers` (today the `owner`,
  `event_providers` and `alarm_providers` env keys of `opendsc` and
  `opendsc_diameter`), and `backup_items` (today `opendsc.backup_items`).
- `events` and `alarms`: the names it emits, as listed by its catalogue providers.
- `metrics`: the metric names it reports.
- `tables`: every ETS table or persistent store it owns, each with a class:
  `replicated`, `rebuildable` or `local`.
- `management`: the HTTP resources it contributes (method and path prefix),
  for the later platform-management split. The DRA lists its current routes.

Build rules (part of `scripts/check.sh quick` and CI):

- Every application under `apps/` has a manifest; a missing or invalid one fails.
- A manifest's JSON matches a JSON Schema kept in `necto_core`.
- Every event and alarm an application emits is declared in its manifest, and
  every declared one exists in its catalogue.
- Every ETS table an application creates (`ets:new` with a name) is declared
  with a class.
- `kind` and `function` replace the layer table in `check_layers.escript`; the
  layer rules themselves do not change.

Behaviour that must not change: startup order, catalogue contents, backup
contents, configuration loading, every operator-visible name, every test
outcome. The app-env keys stay readable for one release as a fallback, with a
warning event when used.

Also in C1a: a test configuration provider in `necto_core`'s test support, so
core tests run with the manifest's provider replaced and no DRA module loaded.

Done when: every application has a valid manifest; the build fails on an
undeclared event, alarm or named table; core tests pass with the DRA's modules
absent from the code path.

## C1b — application runtime from manifests

Core starts, drains and stops applications from their manifests instead of the
DRA's assembly modules (`opendsc_assembly_*`, `opendsc_catalogue_coordinator`
startup role).

- Start order: core applications, then stacks, then network functions; within a
  layer, by declared dependencies.
- Catalogue registration, backup-item registration and provider binding happen
  from the manifest before an application's supervisor starts.
- Drain: Core asks each network function to stop accepting new work, waits up to
  its declared drain time, then stops it; the DRA's current drain behaviour and
  timeouts stay the same.
- A function's failure to start is reported with its manifest name and does not
  leave a partial catalogue published (as today).

Done when: the DRA starts, drains and stops through the manifest runtime with
the full suite green; the assembly modules are reduced to the DRA's own
supervision; the release starts as in M4b.
