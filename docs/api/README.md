# API status

The generated Erlang API reference is built from source documentation; it is
not itself the management HTTP API.

The management document is an OpenAPI 3.1 contract for F15. Its implementation
is in progress; operations whose core provider is not available remain explicit
unsupported boundaries and the contract does not claim full feature acceptance.
The backend document remains a JSON metadata placeholder, not an OpenAPI
contract:

- [Management API](https://github.com/bertuola/OpenDSC/blob/main/docs/api/management.openapi.json):
  F15 OpenAPI contract; see the management application and feature status.
- [Backend API reservation](https://github.com/bertuola/OpenDSC/blob/main/docs/api/backends.openapi.json):
  not implemented; F16 completes it.

Do not infer provider availability from the contract alone.

The running management listener serves Swagger UI at `/docs`, the read-only
ReDoc reference at `/redoc`, and the OpenAPI document at `/openapi.json`.
These public pages do not grant access to protected operations. ReDoc loads its
pinned JavaScript from jsDelivr and requires browser access to that CDN.
