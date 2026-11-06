# Test-only S6a/S6d dictionary

`opendsc_s6a.dia` is a deliberately small synthetic endpoint dictionary. It
is compiled only by the test profile; it is not a production codec and does
not authorize, interpret, or validate application payloads in OpenDSC.

## Reviewed source

- ETSI TS 129 272 V19.6.0 (2026-10), Release 19, official PDF:
  <https://www.etsi.org/deliver/etsi_ts/129200_129299/129272/19.06.00_60/ts_129272v190600p.pdf>
- SHA-256 of the reviewed PDF:
  `f3b460c096ed2c7c91f4e878a4ce4c10163073532e208f48264d5b15b6667de2`

| Fixture item | Source in TS 29.272 V19.6.0 | Fixture scope |
| --- | --- | --- |
| S6a/S6d application id 16777251 | 7.1.8 | Application identifier only |
| ULR / ULA command 316 | 7.2.3 / 7.2.4 | Mandatory and common AVPs needed by fixtures |
| AIR / AIA command 318 | 7.2.5 / 7.2.6 | Mandatory and common AVPs needed by fixtures |
| Authentication-Info 1413 | 7.3.17 | Grouped E-UTRAN vector only |
| E-UTRAN-Vector 1414 | 7.3.18 | Required RAND, XRES, AUTN and KASME members |
| RAND 1447, XRES 1448, AUTN 1449, KASME 1450 | 7.3.53–7.3.56 | Synthetic octet-string payloads only |

The fixture includes only the ULR/ULA and AIR/AIA subset needed for loopback
relay tests, plus an opaque unknown AVP. Its synthetic username and vector
bytes are test markers, not subscriber credentials or cryptographic vectors.
The grouped Authentication-Info contains one E-UTRAN-Vector with the four
required octet-string members. No complete S6a/S6d dictionary, conformance
suite, application policy or production feature is implied.

`scripts/gen_s6a.escript` writes generated Erlang sources beneath this
fixture's `generated/` subdirectory; the test profile compiles them under
`_build/test`. Do not copy generated sources or beams into `src/` or the
production dictionary directory.
