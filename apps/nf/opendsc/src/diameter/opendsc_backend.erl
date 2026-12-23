-module(opendsc_backend).
-moduledoc """
Compatibility contract for hosted Diameter backends.

## Configuration

This module reads no configuration.
""".

-export([validate/1]).
-export_type([message/0, result/0]).

-doc "An OTP Diameter map-format message: a message-name atom followed by an AVP map.".
-type message() :: necto_diameter_backend:message().

-doc "A complete answer message, base Result-Code, or Experimental-Result outcome.".
-type result() :: necto_diameter_backend:result().

-doc """
Handle one locally addressed request.

`Context` contains the selected local identity, application binding, backend
identifier, deadline and safe request metadata. Implementations must not retain
request state after returning.
""".
-callback handle_request(Command :: atom(), Message :: message(), Context :: map()) -> result().

-doc "Validate a backend module using the Diameter stack contract.".
-spec validate(module()) -> ok | {error, term()}.
validate(Module) ->
    necto_diameter_backend:validate(Module).
