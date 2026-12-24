# F16 REST backend v1 design contract

This is the planning contract, not a live API. Implementation publishes the
versioned OpenAPI 3.1 JSON at `docs/api/backends.openapi.json`; until then its
status placeholder remains unchanged. Contract tests must check both paths
and both credential configurations against that document.

| Direction | Request | Success |
|---|---|---|
| Node to configured instance | `POST {base_url}/v1/{application}/{command}`, JSON `context` and `message` | `200` with exactly one of `answer`, `result_code`, `experimental_result` |
| Backend to node | `POST /v1/requests`, valid `Idempotency-Key`, JSON `local_identity`, `application`, `command`, `message` | `200` with `answer`, including a valid Diameter error answer |

Context exposes only the contract allowlist: `request_id`, `local_identity`,
application alias, optional `session_id`, optional configured peer ID and
peer Origin-Host when available and permitted by the edge policy, and
`deadline_ms` as remaining milliseconds. Request ID combines normalized
Origin-Host and unsigned End-to-End ID in the section 9.4 form. Full answers
are AVP objects using the corresponding dictionary answer command; core
validates endpoint origin and correlation. `experimental_result` contains
`vendor_id` and `code`; base and experimental outcomes are distinct.

## Dictionary keys and values

- Message and grouped fields are dictionary names, with nested objects.
  A field with maximum occurrence one is a scalar or grouped object;
  optional values can be absent, not `null`. A repeatable field is an
  array, including when it has just one value. Check minimum and maximum
  occurrence and preserve array order. OTP encodes fixed-position AVPs.
- Signed and unsigned 32-bit values and finite floats are JSON numbers;
  signed/unsigned 64-bit integers are canonical decimal strings. The
  nonfinite float tokens are `NaN`, `Infinity`, `-Infinity` for supported
  values. Normalize NaN to a semantic value, not payload bits. Use
  standard padded base64 for OctetString and raw AVP data, text for
  UTF8String, DiameterIdentity and DiameterURI, IP literals for Address,
  and RFC 3339 UTC text for Time. Additional types present in a supported
  dictionary must receive explicit representations and lossless tests
  before it can be enabled.
- Enumerated uses an object with integer `value` and dictionary `name`
  only when defined. The number is authoritative; a supplied name does not
  alter it. Unknown enum values are preserved where the dictionary/protocol
  admits them; do not broaden core acceptance to make them reach REST.
- `unknown_avps` is an ordered list at the message or containing group,
  each object with `code`, `vendor_id` (`null` for no vendor header),
  `flags` (unsigned octet), and base64 `data`. Validate code/vendor/flags
  consistency. Do not use this channel to bypass validation of known AVPs
  or add an unsupported mandatory AVP. Apply RFC 6733 §4.4 for grouped
  handling and §7.1.5 for 5001/5009.
- Ignore unrecognized additive envelope fields, not unknown dictionary
  keys inside an AVP object. Reject ambiguous duplicate JSON keys,
  invalid values and unsupported encodings. Keep major path versions,
  additive-only changes within a major and at least one minor-release
  deprecation notice.

## Origination problems

Require exactly one `Idempotency-Key` header, 1–128 printable non-space
ASCII characters (excluding comma); do not normalize it. Use a sanitized
RFC 9457 `application/problem+json` response with stable problem type and
status, safe title, and optional bounded retry guidance. Do not echo
request bodies, key, credential or raw provider errors.

| HTTP | Condition |
|---|---|
| 400 | Missing/invalid key, malformed/ambiguous JSON or malformed envelope |
| 401 / 403 | Missing/invalid bearer credentials / authenticated caller outside its scope; invalid mTLS fails the handshake |
| 409 | Matching replay still pending, or conflicting reuse (distinct problem types) |
| 413 / 415 | Body too large / unsupported content type or encoding |
| 422 | Authorized request violates the selected dictionary or Diameter command contract |
| 502 | No eligible route or a definitive peer delivery failure |
| 503 | Unavailable or fenced state, capacity exhausted, or core unavailable |
| 504 | Deadline exceeded or previous dispatch outcome uncertain (distinct problem types); no implicit retry or second dispatch |

For adapter-to-backend exchanges, do not follow redirects or accept
unverified transport. HTTP error, invalid outcome or exhausted deadline maps
through F13; a backend-provided valid Diameter failure result is not a
failed HTTP exchange.
