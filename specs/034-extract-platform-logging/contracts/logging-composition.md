# Contract: Logging and Composition

This is an internal implementation contract; it adds no operator setting.

## Standalone `plat_log`

- The application and its `plat_log_` modules have no dependency on OpenDSC,
  Diameter or alarm implementation. A caller supplies plain event
  contributions, the required owner set, trusted owner policy and any
  context/table needed for processing; owner names are not hardcoded.
- Registration validates before publishing or returning a usable table.
  Invalid, duplicate or conflicting input produces an explicit error, never a
  partially registered success. Generic standalone registration does not
  require alarm providers.
- Generic mechanisms enforce the supplied allowlist, validation and masking
  policy and encode permitted values as JSON. Policy/module references come
  only from trusted composition, not event input. Do not place funs in
  project-owned ETS, `persistent_term` or replicated state.

## OpenDSC compatibility

- Keep all exported `opendsc_log` functions and
  `opendsc_json_formatter:format/2`, with existing signatures, return values,
  errors and pre-start views. OpenDSC supplies its identity, trace context,
  event-specific validation and masking; no platform-to-Diameter call is
  introduced. Preserve formatter and filter identities observed by existing
  alarm and audit integrations.
- Preserve `'$opendsc_normalized'` trust verification, the sensitive-key
  filter and the authorized session hash behavior. Forged markers do not
  authorize a report. A missing runtime catalogue yields the existing
  `catalogue_unavailable` diagnostic and is not silently treated as success.
- Preserve current output structure, levels, permitted values, redaction and
  RFC 3339 UTC microsecond timestamps. Caller APIs do not expose new event
  types or configuration.

## P1 coordinated publication

- The composition coordinator retains P1 owner/provider loading, validation,
  sealed staging and required `platform`/`diameter` ownership. For normal
  startup and owner replacement it builds both tables from that staging before
  publishing one complete `#{staging, events, alarms}` snapshot in a single
  atomic write. The generic logging application neither invokes alarm code nor
  owns this combined snapshot.
- Existing `publish_table/2`, `registered_snapshot/0`, `registered/0`,
  `replace_owner/2`, `clear_table/0` and `build_table/1` compatibility behavior
  remains available through the OpenDSC facade. In particular,
  `publish_table/2` uses the caller-supplied sealed event table unchanged and
  derives alarms from the supplied sealed staging; it does not require the
  event table to have been built from that staging. Preserve the existing
  argument guards, results and failure behavior. This legacy path still
  publishes one complete snapshot atomically. Readers obtain their event or
  alarm table from that snapshot; a reader requiring both uses one retrieved
  value. A failed build/replacement does not publish partially updated data.
- Startup rejects missing, duplicate, malformed and conflicting required
  registrations before readiness. Owner restart uses validated replacement;
  normal stop and failed startup clear/restore state under existing rules.
  Preserve exact return and failure behavior rather than substituting defaults.

## Acceptance boundary

A separate runtime with OTP, `plat_log` and a synthetic owner only must emit a
permitted owner-specific event, enforce its privacy policy and explicitly
reject invalid/conflicting registration. The code path must not make
OpenDSC, Diameter or alarm implementation available, and these applications
must not be started. Existing OpenDSC parity, lifecycle, management and
release tests remain required.
