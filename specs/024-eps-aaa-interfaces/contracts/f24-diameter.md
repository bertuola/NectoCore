# F24 Diameter Contract

This is a planning profile, not standards conformance evidence.

| Procedure | Application-Id | Command |
|---|---:|---:|
| SWx MAR/MAA | `16777265` | `303` |
| SWm DER/DEA | `16777264` | `268` |
| S6b AAR/AAA | `16777272` | `265` |

SWd has no separate application ID.

## Dictionary inheritance

- Prefer the pinned OTP/base and repository RFC 4072/NAS dictionaries.
- Use `indirect_inherits` or explicit inheritance only for allowlisted names.
- Verify code, Vendor-Id, type, M/V flags and grouped closure before use.
- Reject missing or conflicting shared metadata during generation.
- Never infer RFC 5779 or RFC 5778 application/command additions.

## Privacy

Mark `EAP-Payload`, `EAP-Reissued-Payload`, `EAP-Master-Session-Key`,
`EAP-Key-Name`, SWx vector/authentication-data AVPs and nested occurrences as
`authentication_material`. They remain redacted in every capture mode.

## Border

Protected SWd routes use underlying SWm or S6b applications and require
independently verified role-compatible screening/hiding. Relay preserves
`Origin-Host` and transparency. Proxy and middleware changes require
standards-reviewed AVP and role rules. Unsafe `Session-Id`, newly appended
`Route-Record` identity and recognized internal infrastructure addresses
produce payload-free rejection.
