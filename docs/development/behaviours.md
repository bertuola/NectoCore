# Behaviours

**Status:** The in-node backend behavior is not implemented. F13 completes this
guide.

F1 does not expose a backend callback contract. Its core currently rejects
valid application requests with `DIAMETER_UNABLE_TO_DELIVER` (3002); it does
not invoke an in-node handler.

F13 will define the `opendsc_backend` behavior alongside the request API,
including callback types, answer construction, deadlines, duplicate handling,
and error semantics. Until that work is accepted, this page documents no
implementable callback contract.
