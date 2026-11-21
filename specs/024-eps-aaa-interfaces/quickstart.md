# F24 Synthetic Validation Quickstart

## Primitives

- HSS
- 3GPP AAA server
- Existing 3GPP AAA proxy
- PGW
- ePDG
- Optional middleware test backend
- Loopback OTP `diameter` peers

## Validation

1. Verify SWx MAR/MAA 303 and SWx application ID `16777265`.
2. Verify S6b PMIPv6 and GTPv2 AAR/AAA 265 and application ID `16777272`.
3. Verify SWm DER/DEA 268 and application ID `16777264` across at least two
   EAP rounds.
4. Exercise protected SWd through the synthetic AAA proxy and AAA server.
   Confirm forbidden paths deliver zero requests.
5. Inspect logs, traces, metrics and persisted captures for synthetic
   vectors, EAP payloads, keys and reissued-payload markers.
6. Fill the redirect cache and verify pre-send capacity failure without
   evicting live entries.

No quickstart result establishes standards conformance unless the F24
dictionary, border and dependency gates also pass.
