# Backend development

**Status:** Backend development is not implemented. F13 completes the
in-node backend guide; F16 completes the REST backend adapter guide.

F1 has no backend behavior or REST endpoint. Application requests are not
forwarded and receive `DIAMETER_UNABLE_TO_DELIVER` (3002). This page does not
describe future callbacks or payload formats as if they were available.

F13 will document how to implement an in-node backend without bypassing the
core edge, deadlines, duplicate policy, or privacy rules. F16 will document the
REST adapter and its versioned message representation after those contracts
exist.
