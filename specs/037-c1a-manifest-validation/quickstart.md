# C1a Manifest and Build Validation Quickstart

## Prerequisites

- Erlang/OTP 29.1.2 and rebar3 3.28.0 are active.
- The repository is on the feature branch.
- All application directories under `apps/` contain `priv/necto.manifest.json`.

## Validation

Run the quick tier:

```sh
scripts/check.sh quick
```

Expected result: OTP and locked validator checks pass, formatting and compilation pass, xref and layer validation pass, and the manifest validator reports every application as present and consistent.

Run the focused test tier:

```sh
scripts/check.sh
```

Expected result: existing EUnit and Common Test outcomes remain unchanged and manifest validation failure fixtures are covered.

## Negative validation scenarios

From a disposable worktree or test fixture:

1. Remove one application manifest.
   - Expected: build failure names the application and reports a missing manifest.
2. Change `kind` to an unsupported value or remove `redundancy.default`.
   - Expected: build failure names the manifest field or validation rule.
3. Add an emitted event/alarm name to source or provider data without adding it to the manifest.
   - Expected: build failure names the undeclared event or alarm.
4. Remove a manifest event/alarm while its provider catalogue still contains it.
   - Expected: build failure names the missing manifest declaration.
5. Add a named production `ets:new` or DETS store without a manifest table entry.
   - Expected: build failure names the undeclared store.
6. Declare a store with a missing or invalid ownership class.
   - Expected: build failure names the invalid table entry.

## Compatibility validation

Run core tests with DRA application modules absent from the loaded code path. Expected result: core configuration, catalogue and backup behavior use the test provider and pass without a DRA module dependency.
