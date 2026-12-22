-module(necto_diameter_backend).
-moduledoc """
Backend callback contract for hosted Diameter applications.

Backend implementations are supplied by separate OTP applications and are
not dependencies of the OpenDSC core. Messages use OTP Diameter's map format:
`[MessageName | AvpMap]`. Grouped AVPs are maps, and AVPs whose dictionary
cardinality is optional or repeated are represented as lists.

## Configuration

This module reads no configuration.
""".

-export([validate/1]).
-export_type([message/0, result/0]).

%% opendsc_backend is the public name documented in docs/backends.md; kept until C2
-define(BACKEND_BEHAVIOURS, [necto_diameter_backend, opendsc_backend]).

-doc "An OTP Diameter map-format message: a message-name atom followed by an AVP map.".
-type message() :: nonempty_improper_list(atom(), map()).

-doc "A complete answer message, base Result-Code, or Experimental-Result outcome.".
-type result() ::
    {answer, message()}
    | {result, pos_integer()}
    | {experimental_result, non_neg_integer(), non_neg_integer()}.

-doc """
Handle one locally addressed request.

`Context` contains the selected local identity, application binding, backend
identifier, deadline and safe request metadata. Implementations must not retain
request state after returning.
""".
-callback handle_request(Command :: atom(), Message :: message(), Context :: map()) -> result().

-doc """
Verify that a loaded module declares this behavior and exports its callback.

The configured module name must already have been resolved without creating
an atom. Returns a reason-bearing error when the module cannot be used.
Introduced in 0.1.0.
""".
-spec validate(module()) -> ok | {error, term()}.
validate(Module) when is_atom(Module) ->
    case code:ensure_loaded(Module) of
        {module, Module} ->
            Attributes = Module:module_info(attributes),
            Behaviours = proplists:get_value(behaviour, Attributes, []),
            case
                lists:any(
                    fun(Behaviour) -> lists:member(Behaviour, Behaviours) end, ?BACKEND_BEHAVIOURS
                )
            of
                false ->
                    {error, missing_backend_behaviour};
                true ->
                    case erlang:function_exported(Module, handle_request, 3) of
                        true -> ok;
                        false -> {error, missing_handle_request}
                    end
            end;
        {error, Reason} ->
            {error, {module_unavailable, Reason}}
    end;
validate(_) ->
    {error, invalid_module}.
