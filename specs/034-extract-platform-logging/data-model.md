# Data Model: Reusable Platform Logging

These are internal runtime data contracts, not durable formats or operator
settings. Existing OpenDSC public representations and errors remain unchanged.

## Event contribution and table

An owner contribution identifies an owner and contains provider-defined
events, permitted fields, sensitivities and level policies in plain data.
Generic compilation receives an explicit owner set rather than assuming
OpenDSC's owner names. It validates metadata, duplicates and incompatible
definitions before producing a sealed, immutable event table; failure returns
an explicit error and publishes nothing. OpenDSC composition additionally
enforces P1's exact required-owner and provider rules.

## Owner policy and normalized event

Trusted owner code supplies identity, per-field validation, context and
masking decisions to generic mechanisms. Event input cannot choose policy
callbacks. The resulting structured event includes only permitted validated
fields; the OpenDSC adapter preserves its existing private normalization
marker, verification and sensitivity rules. Synthetic policy and events use
different owner identities and do not require OpenDSC code.

## Coordinated snapshot

OpenDSC's published snapshot contains the sealed P1 staging handoff and event
and alarm tables. For normal startup and owner replacement both tables are
derived from the same handoff. The legacy `publish_table/2` path instead
preserves its caller-supplied sealed event table unchanged, even if it was not
derived from the supplied staging; alarms still derive from that staging.
A single atomic replacement publishes the whole value in either path.
Readers take the relevant projection from a
snapshot; individual operations requiring a consistent pair must use the
same retrieved snapshot. Before publication or after cleanup the registered
view returns its existing explicit absence result.

Transitions: absent → validated complete snapshot → atomically replaced
complete snapshot → absent on cleanup. An invalid initial staging leaves the
snapshot absent; invalid replacement leaves the prior snapshot unchanged.
Preserve existing startup, owner restart and stop ordering. No callback funs
are stored in project-owned ETS, `persistent_term` or replicated state.

## Logger lifecycle evidence

The existing boot state records the prior default formatter, filters and
primary level and the native audit-handler restoration information. It is
restored using the existing ownership and error rules, not a presumed
process-owned Logger lifecycle. Changed server state or ETS records carry a
version and applicable `code_change/3` conversion.

## Parity evidence

Record representative synthetic input, baseline API result or formatted
event, level and relevant lifecycle/error outcome. Normalize only values that
are inherently variable, such as timestamps or runtime identifiers, while
still asserting timestamp format and all meaningful fields. Compare against
post-extraction results and keep evidence free of secrets and payloads.
