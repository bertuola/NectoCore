# API status

The generated Erlang API reference is built from source documentation; it is
not a management HTTP API. The project currently has no management API or
backend REST contract.

The JSON files in this directory reserve future paths only. They are valid
JSON metadata placeholders, **not OpenAPI documents** and not implemented API
contracts:

- [Management API reservation](https://github.com/bertuola/OpenDSC/blob/main/docs/api/management.openapi.json):
  not implemented; F15 completes it.
- [Backend API reservation](https://github.com/bertuola/OpenDSC/blob/main/docs/api/backends.openapi.json):
  not implemented; F16 completes it.

Do not generate clients or infer working endpoints from these files.
