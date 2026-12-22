-module(necto_log_event).
-moduledoc """
Apply a caller-supplied trusted policy to allowlisted event data.
The policy module is selected by composition, never by event fields. The
caller owns event identity, context and sensitivity decisions.
""".
-export([filter/3, mask_digits/2]).

-doc "Process a single allowlisted field, either returning its safe value or dropping it. Introduced in 1.0.0.".
-callback process_field(atom(), term()) -> {ok, term()} | drop.

-doc "Apply only the supplied policy module to fields in the caller's allowlist. Introduced in 1.0.0.".
-spec filter(map(), [atom()], module()) -> map().
filter(Fields, Allowed, Policy) when is_map(Fields), is_list(Allowed), is_atom(Policy) ->
    maps:fold(
        fun(Field, Value, Acc) ->
            case Policy:process_field(Field, Value) of
                {ok, Safe} -> Acc#{Field => Safe};
                drop -> Acc
            end
        end,
        #{},
        maps:with(Allowed, Fields)
    ).

-doc "Mask all but the requested digit prefix, retaining an optional leading plus sign. Invalid inputs return null. Introduced in 1.0.0.".
-spec mask_digits(term(), term()) -> binary() | null.
mask_digits(Value, PrefixLength) when
    is_binary(Value), is_integer(PrefixLength), PrefixLength >= 0
->
    {Sign, Digits} =
        case Value of
            <<"+", Rest/binary>> -> {<<"+">>, Rest};
            _ -> {<<>>, Value}
        end,
    case byte_size(Digits) > PrefixLength andalso all_digits(Digits) of
        true ->
            <<Prefix:PrefixLength/binary, Tail/binary>> = Digits,
            <<Sign/binary, Prefix/binary, (binary:copy(<<"x">>, byte_size(Tail)))/binary>>;
        false ->
            null
    end;
mask_digits(_, _) ->
    null.

all_digits(Digits) ->
    lists:all(fun(C) -> C >= $0 andalso C =< $9 end, binary_to_list(Digits)).
