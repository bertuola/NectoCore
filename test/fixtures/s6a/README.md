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
| Job-Type 1623 / Area-Scope 1624 | 7.3.137 / 7.3.138; 32.422 §5.9a / §5.10.2 | Wire-ID and Job-Type enum regression only; Area-Scope follows the project decision to use 1624 |
| Authorized-Discovery-Range 3708 | 29.344 §6.3.13; project mapping | Test-only Vendor-Id 10415 / Unsigned32 M,V codec case |
| SF-ULR-Timestamp 1729 | 7.2.3, 7.3.254 | Optional ULR Time AVP |
| SF-Provisional-Indication 1730 | 7.2.3, 7.3.255 | Optional ULR Enumerated AVP |
| Authentication-Info 1413 | 7.3.17 | Grouped E-UTRAN vector only |
| E-UTRAN-Vector 1414 | 7.3.18 | Required RAND, XRES, AUTN and KASME members |
| RAND 1447, XRES 1448, AUTN 1449, KASME 1450 | 7.3.53–7.3.56 | Synthetic octet-string payloads only |
| MSISDN 701 / Subscription-Data 1400 | 7.3.8 / 7.3.9 | Redaction tests only; synthetic values |
| Cell-Global-Identity 1604 | 7.3.79 | Redaction tests only; synthetic location marker |
| UE-IPv4-Address 30000 | Test-only synthetic AVP | Redaction tests only; synthetic address marker |

The fixture includes only the ULR/ULA and AIR/AIA subset needed for loopback
relay and redaction tests, plus an opaque unknown AVP. Its username, profile,
location, network-address and vector bytes are test markers, not subscriber
credentials or cryptographic vectors.
It imports the base Proxy-Host and Proxy-State members so grouped Proxy-Info
can be decoded as well as encoded.
The grouped Authentication-Info contains one E-UTRAN-Vector with the four
required octet-string members. No complete S6a/S6d dictionary, conformance
suite, application policy or production feature is implied.

`scripts/gen_s6a.escript` writes generated Erlang sources beneath this
fixture's `generated/` subdirectory; the test profile compiles them under
`_build/test`. Do not copy generated sources or beams into `src/` or the
production dictionary directory.
