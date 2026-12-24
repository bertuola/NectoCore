# F9 Certificate Rotation Contract

## Trigger and candidate set

Rotation is initiated by replacing the configured certificate, private-key,
or trust-anchor file contents. The running node detects content changes
automatically; F9 adds no remote reload endpoint and does not reload peer or
bootstrap configuration.

Certificate/key/trust paths and `tls_allow_tls12` remain startup-only
bootstrap settings. F9 does not implement the future config manager. Once
F10 exists, coordinate credential activation as a warm, compensated change
through that manager, not a parallel reload implementation.

For each detected change, read and validate the complete configured file set
as one candidate. Validate readability and encoding, certificate/key
consistency, the local certificate validity period and exact local
Origin-Host DNS SAN, and trust-anchor usability. Candidate file contents and
paths must not appear in logs.

## Activation and failure behavior

1. Keep the active credential set in use while validating the candidate.
2. Prepare replacement TLS transport/listener state using the candidate.
3. Activate only after the candidate passes validation and the required
   transport operation succeeds.
4. Record activation with `diameter.tls.certificate_reloaded`; do not report
   success before activation.
5. On any failure, retain the previous active credential set and report a
   bounded failure reason. A later file-content change may be retried.

No node restart is required. Existing inbound TLS sessions stay established.
New inbound handshakes use the active replacement. Outbound TLS peers perform
bounded graceful DPR/DPA teardown and reconnect using the replacement. Do not
create overlapping connections for one peer. These transport guarantees are
blocked on the pinned-OTP public-API integration spike; if they cannot be
proven, stop and revise the design rather than substituting global service
shutdown.

Disable TLS 1.2 session reuse and TLS 1.3 tickets for F9 in both roles.
Existing inbound sessions may retain the prior generation until disconnect,
but a new connection must authenticate using the active generation and trust
bundle; it must not resume a cached pre-rotation security association.

## Timing and serialization

These are fixed F9 contract values, not new tuning settings:

| Operation | Bound |
| --- | --- |
| Monitor cadence | Schedule a check every 5000 ms while idle; never overlap checks |
| Stable candidate | Two complete matching reads of all three files, 250 ms apart; otherwise reject/retry, never activate a partial set |
| Candidate read/validation | One worker, 2000 ms maximum; timeout is an explicit failed attempt |
| Unchanged rejected candidate | Retry no more often than every 30000 ms and report each failed retry with a bounded reason |
| Changed candidate | Eligible at the next monitor check; serialize with any active attempt |
| Outbound teardown | Concurrent DPR cause 2 and independent `dpa_timeout_ms` under the existing shared monotonic shutdown budget |
| Activation phase | One shared deadline of `opendsc_service:shutdown_budget(Config) + 2000` ms, not multiplied by peer count |
| Compensation phase | A fresh deadline of the same size, with explicit failure if restoration cannot finish |
| Active-certificate expiry | Evaluate at activation and at least every 60000 ms thereafter using the active certificate's UTC validity |

Activation succeeds only when the candidate is active and the required
listener and outbound transport operations have succeeded. Subsequent peer
capabilities exchange retains its existing `capx_timeout_ms`; do not
misrepresent an installed transport as an authenticated peer. Compensation
uses retained valid credentials, not overwritten source files. A compensation
failure is visible and must not claim restoration or successful activation.
Serialize reload with stop, cancel monitoring/workers during teardown, and
never stop unrelated plaintext transports or the Diameter service.

## Alarm interaction

The local certificate expiry alarm follows the active credential set, not a
rejected candidate. On successful activation, clear the prior certificate's
alarm and evaluate the replacement's validity. Invalid replacement does not
clear or alter the active certificate's alarm.

## Platform

TLS rotation is supported only on Linux in F9. If TLS is configured on
Windows, its peer entry is rejected explicitly and valid plaintext entries
remain supported even in mixed files. No monitor starts for rejected TLS
entries.
