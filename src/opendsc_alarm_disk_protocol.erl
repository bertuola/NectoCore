-module(opendsc_alarm_disk_protocol).
-moduledoc <<
    "Bounded binary protocol for the independently supervised disk sampler.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-export([encode_request/2, decode_request/1, encode_response/1, decode_header/1]).

-define(MAX_OUTPUT, 1048576).
-define(MAX_TIMEOUT, 60000).

-doc "Encode a sampler request with a bounded millisecond deadline. Introduced in F5 (unreleased).".
-spec encode_request(term(), term()) -> {ok, binary()} | {error, invalid_request}.
encode_request(Kind, Timeout) when
    (Kind =:= probe orelse Kind =:= sample),
    is_integer(Timeout),
    Timeout > 0,
    Timeout =< ?MAX_TIMEOUT
->
    Code =
        case Kind of
            probe -> 1;
            sample -> 2
        end,
    SentAt = erlang:system_time(millisecond),
    {ok, <<"F5DS", 1, Code, Timeout:32, SentAt:64>>};
encode_request(_, _) ->
    {error, invalid_request}.

-doc "Decode an exact-size bounded sampler request. Introduced in F5 (unreleased).".
-spec decode_request(term()) ->
    {ok, {probe | sample, pos_integer(), pos_integer()}} | {error, invalid_request}.
decode_request(<<"F5DS", 1, Code, Timeout:32, SentAt:64>>) when
    (Code =:= 1 orelse Code =:= 2),
    Timeout > 0,
    Timeout =< ?MAX_TIMEOUT,
    SentAt > 0
->
    Kind =
        case Code of
            1 -> probe;
            2 -> sample
        end,
    {ok, {Kind, Timeout, SentAt}};
decode_request(_) ->
    {error, invalid_request}.

-doc "Encode a bounded sampler response header and payload. Introduced in F5 (unreleased).".
-spec encode_response(term()) -> {ok, binary(), binary()} | {error, invalid_response}.
encode_response({ok, Payload}) when is_binary(Payload), byte_size(Payload) =< ?MAX_OUTPUT ->
    {ok, <<"F5DR", 1, 0, (byte_size(Payload)):32>>, Payload};
encode_response({error, Reason}) ->
    case error_code(Reason) of
        undefined -> {error, invalid_response};
        Code -> {ok, <<"F5DR", 1, Code, 0:32>>, <<>>}
    end;
encode_response(_) ->
    {error, invalid_response}.

-doc "Validate a response header before allocating or reading its bounded payload. Introduced in F5 (unreleased).".
-spec decode_header(term()) ->
    {ok, {ok | {error, atom()}, non_neg_integer()}} | {error, invalid_response}.
decode_header(<<"F5DR", 1, 0, Size:32>>) when Size =< ?MAX_OUTPUT ->
    {ok, {ok, Size}};
decode_header(<<"F5DR", 1, Code, 0:32>>) ->
    case error_reason(Code) of
        undefined -> {error, invalid_response};
        Reason -> {ok, {{error, Reason}, 0}}
    end;
decode_header(_) ->
    {error, invalid_response}.

error_code(command_busy) -> 1;
error_code(command_timeout) -> 2;
error_code(command_failed) -> 3;
error_code(output_too_large) -> 4;
error_code(unsafe_service_configuration) -> 5;
error_code(service_timeout) -> 6;
error_code(_) -> undefined.

error_reason(1) -> command_busy;
error_reason(2) -> command_timeout;
error_reason(3) -> command_failed;
error_reason(4) -> output_too_large;
error_reason(5) -> unsafe_service_configuration;
error_reason(6) -> service_timeout;
error_reason(_) -> undefined.
