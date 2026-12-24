# Monitoring

**F17 is in progress.** The Prometheus scrape and core capture lifecycle are
implemented, and tracing spans/context propagation are being integrated.
Native pcap dissection and ordered F17 acceptance remain open; this is not a
release or production-readiness claim.

## Metrics

The management application serves Prometheus text at `GET /v1/metrics` on the
existing HTTPS listener. Requests require an authenticated viewer identity;
operator and administrator identities are denied. Scrapes do not require audit
admission. The response is plaintext
Prometheus exposition, not JSON.

Traffic counters and answer latency use configured peer IDs, configured
application aliases, dictionary command names, and fixed result-code classes.
Peer-state, active-alarm-severity, and committed-configuration-version gauges
are rendered from version-consistent core snapshots. Unknown traffic is
aggregated under `unknown`; retired configuration dimensions are filtered from
scrapes. Subscriber identifiers, Session-Id, payloads, endpoints and
network-supplied host names are not metric labels.

## Packet capture

The F15 management API delegates start/stop to the core capture provider.
Capture files and sidecars are stored only in the protected
`capture_directory`; the service account must own the directory and files.
`capture_storage_quota_bytes` is a required finite positive limit, and
`capture_retention_ms` defaults to 86,400,000 ms (maximum 604,800,000 ms).
Capture duration is finite and provider-enforced; active captures are failed
and removed rather than resumed after restart. Files are mode `0600` in a
mode `0700` directory. There is no HTTP or CLI download path.

Masked capture is the default. Only administrators may request the explicit,
bounded unmasked-subscriber mode, and F15 records audit admission before
starting it. Authentication material is always zeroed with its original
length. Capture handoff is bounded and asynchronous; writer, queue, redaction
or storage failures stop capture without changing Diameter callback results.
Only explicitly classified AVP code, vendor, name and type combinations are
accepted. Other AVPs, even if known to the active dictionary, stop the capture
without writing that message; additional dictionary coverage requires review.
See [configuration](../installation.md#configuration-reference) and the [threat model](../security/threat-model.md)
for operational safeguards.

F18's S13 ECR redaction is stricter than the general unmasked-subscriber
option: Terminal-Information (including IMEI and Software-Version), User-Name
and any encountered MEID remain masked in both modes. Unknown, malformed or
unclassifiable ECR packets are not persisted. Synthetic capture tests verify
that these markers are absent from pcapng while the live Diameter packet is
unchanged; emitted log/span checks and bounded metric dimensions likewise
exclude the markers. Verify the behavior with synthetic markers before
enabling a deployment, and inspect only protected artifacts. Middleware
failures use the existing F13 backend-health alarm; F18 adds no alarm.
F18 remains gated on its dependency and acceptance work.

## Tracing

The core creates always-sampled request spans and child spans for validation,
screening, route decisions, relay attempts, proxy handling and in-node backend
execution. Attributes are manually allowlisted: configured peer/application/
command values, fixed outcomes/result classes and the SHA-256 Session-Id hash.
Subscriber identifiers, raw Session-Id, AVP values, payloads, endpoint addresses
and credentials are excluded.

Configure both `otlp_endpoint` (HTTPS only) and
`otlp_authorization_secret_ref` in protected bootstrap configuration to enable
OTLP/HTTP export. The reference names an environment variable; its value is
used only for the exporter authorization header and is not included in
configuration snapshots or diagnostics. Export uses a bounded asynchronous
batch queue and cannot block Diameter routing. Collector/exporter failures
produce a bounded integration diagnostic and may lose spans. With no valid
export configuration, local spans remain no-op/export-disabled.

Related structured log events carry lowercase hexadecimal `trace_id` and
current `span_id` metadata while a valid span is active. These identifiers are
correlation data and are not metric labels. Restrict access to traces and logs;
the Session-Id hash is not anonymization.

## Validation status

Focused metrics, capture lifecycle, management authorization/provider and
tracing tests are maintained under `test/observability` and
`apps/nf/opendsc_management/test`. The capture Common Test suite includes required native
TCP/SCTP decoding; it fails explicitly when `tshark` is unavailable. F17 must
not be marked accepted until native decoding and the ordered repository
acceptance sequence pass.
