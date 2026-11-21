# ADR 0021: F20 Sh application-server interface

Status: Accepted for implementation; acceptance pending synthetic peer, capture,
and external-gate evidence.

F20 adds Sh Application-Id `16777217` to the existing application binding,
routing, validation, backend, and privacy owners. It does not add a
subscription, recipient, notification, or event/alarm owner.

The generated Sh dictionary keeps Sh `User-Data` at AVP 702 separate from Cx
`User-Data` at AVP 606. Compatible Cx definitions may be inherited explicitly,
while PNR remains bound to the named `Destination-Host` and cannot fall back to
another application server.

Local UDR, PUR, and SNR delivery uses the existing F13 backend path. PNR uses
the existing request API and Diameter correlation. Subscriber profile data,
identifiers, and authentication material use the existing sensitivity and
capture controls.
