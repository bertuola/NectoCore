# Alarms

**Status:** Alarm management is not implemented. F5 completes this page and
the generated alarm catalogue.

## Current behavior

The F1 release includes SASL and `os_mon`, but OpenDSC has no supervised alarm
manager or operator alarm interface. Conditions that may become alarms are
currently represented by the existing structured log events; this does not
create or imply an alarm.

## Deferred to F5

F5 will define alarm identity, severity, event type, probable cause, specific
problem, timestamps, acknowledgement, transition logging, and operator action.
The catalogue will be generated from the code-owned alarm definitions.
