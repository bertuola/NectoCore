# F16 quickstart: acceptance validation

This guide is for the implementation phase. The planned app and REST
fixtures do not exist yet; gate execution is not evidence from planning.

## Prerequisites and setup

- Use the exact `.tool-versions` pins and a Linux test runner for alarm,
  release and power-loss/durable-state cases.
- Use a private test directory, synthetic subscriber fixtures, a local
  private CA and distinct node/backend leaf certificates; generate secrets
  during setup and do not commit them. Configure a separate loopback HTTPS
  port, two backend instances and a loopback Diameter peer. Use the
  [contract](./contracts/rest-backend-v1.md) and [data model](./data-model.md)
  for request and fixture expectations.
- The planned ExUnit/CT fixture owns startup and cleanup; enable caller
  scope for the local hosted identity, S6a and CLR. Run both credential
  configurations separately; never turn off TLS to debug a failure.

## Run

Run the existing F13 baseline from the root, then the planned wire suite
once added. The new suite owns the standalone HTTPS HSS process. These
PowerShell examples use existing rebar conventions:

<!-- example: manual; reason: F16 suite is a planned implementation artifact -->
```powershell
escript scripts\check_otp.escript
rebar3 ct --suite=test\diameter\opendsc_backend_SUITE
rebar3 ct --suite=test\diameter\opendsc_rest_backend_SUITE
```

In the planned app directory run the adapter checks with the locked
dependencies, then return to the root for the repository's full ordered
[testing gates](../../docs/development/testing.md).

<!-- example: manual; reason: app and tests are implementation artifacts -->
```powershell
Push-Location rest_backend
try {
    mix deps.get
    mix format --check-formatted
    mix compile --warnings-as-errors
    mix test --cover --warnings-as-errors
} finally {
    Pop-Location
}
```

## Expected results

| Scenario | Evidence |
|---|---|
| F13/F16 parity | ULR and AIR return correlated answers; unknown subscriber returns Experimental-Result 5001/10415; backend-originated CLR returns CLA. Existing module, relay and proxy regressions pass. |
| JSON and Diameter boundaries | Exact integers, enum known/unknown shape, repeat order, grouped scopes, fixed positions and opaque optional AVPs round trip. Excess singleton and unsupported mandatory AVPs never reach the backend. |
| Deadline and affinity | Default failure adds zero alternate attempts. Opt-in uses one alternate under the original ID/deadline; only a valid answer moves the assignment. Membership restart retains assignments until idle expiry. Late responses never complete the Diameter request twice. |
| Origination barriers | Missing/invalid keys or scope failures send zero requests. Concurrent replays send one logical request. Restore pending and completed records after restart and fence on loss; no uncertain dispatch is retried implicitly. |
| Security and alarms | Valid mTLS and bearer flows pass separately; plaintext and untrusted or unauthorized peers are denied. All-down/one-healthy raises/clears once. No fixture secrets or payloads appear in diagnostics. |
