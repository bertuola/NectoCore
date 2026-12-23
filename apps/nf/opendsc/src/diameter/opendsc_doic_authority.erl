-module(opendsc_doic_authority).
-moduledoc """
Bounded version-1 DOIC authority requests over authenticated TLS.

The caller supplies the canonical local identity and expected writer identifier.
The identifier must match the fingerprint of the exact client certificate used
on the connection. This does not establish that the authority authenticated
that certificate, binds it to the Diameter identity, protects the credential,
or enforces verified fencing. This module does not provision, persist or
enable Diameter.

## Configuration

The supplied cold settings are the validated authority endpoint, CA, server
identity, client credential and bounded connection and request timeouts from
`opendsc_config`.

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
| --- | --- | --- | --- | --- | --- | --- |
| doic_authority_endpoint | bootstrap settings | HTTPS URI | required | Absolute HTTPS URI with host and path; no userinfo or fragment | cold | Invalid settings reject the request |
| doic_authority_connect_timeout_ms | bootstrap settings | Integer (ms) | 3000 | 100 through 30000 | cold | Invalid settings reject the request |
| doic_authority_request_timeout_ms | bootstrap settings | Integer (ms) | 5000 | 100 through 30000 and not less than connect timeout | cold | Bounds the request; invalid settings reject it |
""".

-export([request/5]).

-define(MAX_BODY, 65536).
-define(MAX_LINE, 8192).
-define(MAX_HEADERS, 64).
-define(MAX_HEADER_BYTES, 16384).

-doc """
Send one version-1 request on a fresh verified TLS connection and validate
the echoed nonce, identity, operation and expected certificate fingerprint. A
reserve caller must treat transport failures or timeouts as uncertain and reuse
its operation identifier when retrying the same request; a worker failure or
caller death can also leave a reservation uncertain. The caller must verify the
authority's credential-to-identity binding and fencing independently; a
successful response alone is not permission to change the ledger or enable Diameter.
Errors contain no request or response payload. Introduced in 0.1.0.
""".
-spec request(map(), binary(), atom(), map(), binary()) ->
    {ok, map()} | {error, term()}.
request(
    #{
        doic_authority_endpoint := Endpoint,
        doic_authority_connect_timeout_ms := ConnectTimeout,
        doic_authority_request_timeout_ms := RequestTimeout
    } = Settings,
    Identity,
    Operation,
    Parameters,
    Owner
) when
    is_binary(Owner),
    byte_size(Owner) > 0,
    is_integer(ConnectTimeout, 100, 30000),
    is_integer(RequestTimeout, ConnectTimeout, 30000)
->
    case opendsc_doic_evidence:valid_writer_identity(Owner) of
        true ->
            Deadline = erlang:monotonic_time(millisecond) + RequestTimeout,
            bounded_request(Settings, Endpoint, Identity, Operation, Parameters, Owner, Deadline);
        false ->
            {error, invalid_settings}
    end;
request(_, _, _, _, _) ->
    {error, invalid_settings}.

bounded_request(Settings, Endpoint, Identity, Operation, Parameters, Owner, Deadline) ->
    Caller = self(),
    Reply = erlang:alias(),
    {Worker, Monitor} = spawn_monitor(fun() ->
        Result =
            try
                request_once(Settings, Endpoint, Identity, Operation, Parameters, Owner, Deadline)
            catch
                _:_ ->
                    necto_core_log:emit(<<"diameter.integration.error">>, #{
                        reason => doic_authority_client_failed
                    }),
                    {error, authority_client_failed}
            end,
        Reply ! {Reply, Result}
    end),
    _ = spawn(fun() -> guard_request(Caller, Worker, Deadline) end),
    Remaining = max(0, Deadline - erlang:monotonic_time(millisecond)),
    receive
        {Reply, Result} ->
            erlang:unalias(Reply),
            demonitor(Monitor, [flush]),
            case erlang:monotonic_time(millisecond) < Deadline of
                true -> Result;
                false -> {error, authority_timeout}
            end;
        {'DOWN', Monitor, process, Worker, _} ->
            erlang:unalias(Reply),
            case erlang:monotonic_time(millisecond) >= Deadline of
                true -> {error, authority_timeout};
                false -> {error, authority_client_failed}
            end
    after Remaining ->
        erlang:unalias(Reply),
        exit(Worker, kill),
        demonitor(Monitor, [flush]),
        receive
            {Reply, _} -> ok
        after 0 -> ok
        end,
        {error, authority_timeout}
    end.

guard_request(Caller, Worker, Deadline) ->
    CallerMonitor = monitor(process, Caller),
    WorkerMonitor = monitor(process, Worker),
    Remaining = max(0, Deadline - erlang:monotonic_time(millisecond)),
    receive
        {'DOWN', CallerMonitor, process, Caller, _} -> exit(Worker, kill);
        {'DOWN', WorkerMonitor, process, Worker, _} -> ok
    after Remaining ->
        exit(Worker, kill)
    end.

request_once(Settings, Endpoint, Identity, Operation, Parameters, Owner, Deadline) ->
    case opendsc_doic_evidence:new_request(Operation, Identity, Parameters) of
        {ok, #{nonce := Nonce, body := Body}} ->
            case opendsc_doic_tls:connect_bound(Settings, Deadline) of
                {ok, Socket, Owner} ->
                    Result = exchange(Socket, Endpoint, Body, Deadline),
                    Close = ssl:close(Socket),
                    case {Result, Close} of
                        {{ok, Bytes}, ok} ->
                            case unicode:characters_to_binary(Bytes, utf8, utf8) of
                                Bytes ->
                                    opendsc_doic_evidence:decode_response(Bytes, #{
                                        operation => atom_to_binary(Operation),
                                        identity => Identity,
                                        nonce => Nonce,
                                        owner => Owner
                                    });
                                _ ->
                                    {error, invalid_response}
                            end;
                        {{error, _} = Error, _} ->
                            Error;
                        {_, {error, _}} ->
                            {error, tls_close_failed}
                    end;
                {ok, Socket, _DifferentOwner} ->
                    case ssl:close(Socket) of
                        ok -> {error, writer_mismatch};
                        {error, _} -> {error, tls_close_failed}
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

exchange(Socket, Endpoint, Body, Deadline) ->
    Timeout = Deadline - erlang:monotonic_time(millisecond),
    case Timeout > 0 of
        true -> send_request(Socket, Endpoint, Body, Deadline, Timeout);
        false -> {error, authority_timeout}
    end.

send_request(Socket, Endpoint, Body, Deadline, Timeout) ->
    case
        ssl:setopts(Socket, [
            {packet, line},
            {packet_size, ?MAX_LINE},
            {send_timeout, Timeout},
            {send_timeout_close, true}
        ])
    of
        ok ->
            case ssl:send(Socket, http_request(Endpoint, Body)) of
                ok -> response(Socket, Deadline);
                {error, timeout} -> {error, authority_timeout};
                {error, _} -> {error, tls_unavailable}
            end;
        {error, _} ->
            {error, tls_unavailable}
    end.

http_request(Endpoint, Body) ->
    #{host := Host, path := Path} = Uri = uri_string:parse(Endpoint),
    Target =
        case maps:find(query, Uri) of
            {ok, Query} -> [Path, <<"?">>, Query];
            error -> Path
        end,
    HostName =
        case binary:match(Host, <<":">>) of
            nomatch -> Host;
            _ -> [<<"[">>, Host, <<"]">>]
        end,
    HostHeader =
        case maps:find(port, Uri) of
            {ok, Port} -> [HostName, <<":">>, integer_to_binary(Port)];
            error -> HostName
        end,
    [
        <<"POST ">>,
        Target,
        <<" HTTP/1.1\r\nHost: ">>,
        HostHeader,
        <<"\r\nContent-Type: application/json\r\nAccept: application/json\r\n",
            "Connection: close\r\nContent-Length: ">>,
        integer_to_binary(byte_size(Body)),
        <<"\r\n\r\n">>,
        Body
    ].

response(Socket, Deadline) ->
    case read_line(Socket, Deadline) of
        {ok, Line} ->
            case erlang:decode_packet(http_bin, Line, []) of
                {ok, {http_response, Version, 200, _}, <<>>} when
                    Version =:= {1, 0}; Version =:= {1, 1}
                ->
                    case headers(Socket, Deadline, 0, 0, #{}) of
                        {ok, Headers} -> response_body(Socket, Deadline, Headers);
                        {error, _} = Error -> Error
                    end;
                _ ->
                    {error, invalid_http_response}
            end;
        {error, _} = Error ->
            Error
    end.

headers(_, _, Count, Size, _) when Count > ?MAX_HEADERS; Size > ?MAX_HEADER_BYTES ->
    {error, invalid_http_response};
headers(Socket, Deadline, Count, Size, Acc) ->
    case read_line(Socket, Deadline) of
        {ok, <<"\r\n">>} ->
            {ok, Acc};
        {ok, <<First, _/binary>> = Line} when First =/= $\s, First =/= $\t ->
            case erlang:decode_packet(httph_bin, <<Line/binary, "x">>, []) of
                {ok, {http_header, _, _, Name, Value}, <<"x">>} when
                    is_binary(Name), is_binary(Value)
                ->
                    case ascii_header(Name) of
                        true ->
                            case store_header(string:lowercase(Name), Value, Acc) of
                                {ok, Next} ->
                                    headers(
                                        Socket, Deadline, Count + 1, Size + byte_size(Line), Next
                                    );
                                {error, _} = Error ->
                                    Error
                            end;
                        false ->
                            {error, invalid_http_response}
                    end;
                _ ->
                    {error, invalid_http_response}
            end;
        {ok, _} ->
            {error, invalid_http_response};
        {error, _} = Error ->
            Error
    end.

ascii_header(Value) ->
    lists:all(
        fun(C) -> C =:= $\t orelse (C >= 32 andalso C =< 126) end,
        binary_to_list(Value)
    ).

store_header(Name, Value, Acc) when
    Name =:= <<"content-type">>;
    Name =:= <<"content-length">>;
    Name =:= <<"transfer-encoding">>;
    Name =:= <<"content-encoding">>
->
    case maps:is_key(Name, Acc) orelse not ascii_header(Value) of
        true -> {error, invalid_http_response};
        false -> {ok, Acc#{Name => string:trim(Value)}}
    end;
store_header(_, _, Acc) ->
    {ok, Acc}.

response_body(Socket, Deadline, Headers) ->
    Type = string:lowercase(maps:get(<<"content-type">>, Headers, <<>>)),
    Encoding = string:lowercase(maps:get(<<"content-encoding">>, Headers, <<"identity">>)),
    case
        {
            json_type(Type),
            Encoding,
            maps:find(<<"content-length">>, Headers),
            maps:find(<<"transfer-encoding">>, Headers)
        }
    of
        {true, <<"identity">>, {ok, Length}, error} ->
            case decimal_size(Length) of
                {ok, Size} -> read_raw(Socket, Deadline, Size);
                error -> {error, invalid_http_response}
            end;
        {true, <<"identity">>, error, {ok, Transfer}} ->
            case string:lowercase(Transfer) of
                <<"chunked">> -> chunks(Socket, Deadline, 0, []);
                _ -> {error, invalid_http_response}
            end;
        {true, <<"identity">>, error, error} ->
            close_body(Socket, Deadline, 0, []);
        _ ->
            {error, invalid_http_response}
    end.

json_type(Type) ->
    case binary:split(Type, <<";">>, [global]) of
        [Media | Parameters] ->
            string:trim(Media) =:= <<"application/json">> andalso
                json_parameters(Parameters, false);
        _ ->
            false
    end.

json_parameters([], _) ->
    true;
json_parameters([Parameter | Rest], SeenCharset) ->
    case binary:split(Parameter, <<"=">>) of
        [Name, Value] ->
            case string:trim(Name) of
                <<"charset">> ->
                    not SeenCharset andalso
                        lists:member(string:trim(Value), [<<"utf-8">>, <<"\"utf-8\"">>]) andalso
                        json_parameters(Rest, true);
                <<>> ->
                    false;
                _ ->
                    json_parameters(Rest, SeenCharset)
            end;
        _ ->
            false
    end.

decimal_size(Value) when byte_size(Value) > 0 ->
    case lists:all(fun(C) -> C >= $0 andalso C =< $9 end, binary_to_list(Value)) of
        true ->
            significant_decimal(drop_leading_zeroes(Value));
        false ->
            error
    end;
decimal_size(_) ->
    error.

drop_leading_zeroes(<<$0, Rest/binary>>) -> drop_leading_zeroes(Rest);
drop_leading_zeroes(Value) -> Value.

significant_decimal(<<>>) ->
    {ok, 0};
significant_decimal(Value) when byte_size(Value) =< 5 ->
    Number = binary_to_integer(Value),
    case Number =< ?MAX_BODY of
        true -> {ok, Number};
        false -> error
    end;
significant_decimal(_) ->
    error.

chunks(Socket, Deadline, Size, Acc) ->
    case read_line(Socket, Deadline) of
        {ok, Line} ->
            case chunk_size(Line) of
                {ok, 0} ->
                    case headers(Socket, Deadline, 0, 0, #{}) of
                        {ok, Trailers} when map_size(Trailers) =:= 0 ->
                            {ok, iolist_to_binary(lists:reverse(Acc))};
                        {ok, _} ->
                            {error, invalid_http_response};
                        {error, _} = Error ->
                            Error
                    end;
                {ok, N} when Size + N =< ?MAX_BODY ->
                    case read_raw(Socket, Deadline, N + 2) of
                        {ok, <<Chunk:N/binary, "\r\n">>} ->
                            case ssl:setopts(Socket, [{packet, line}]) of
                                ok -> chunks(Socket, Deadline, Size + N, [Chunk | Acc]);
                                {error, _} -> {error, tls_unavailable}
                            end;
                        {ok, _} ->
                            {error, invalid_http_response};
                        {error, _} = Error ->
                            Error
                    end;
                _ ->
                    {error, invalid_http_response}
            end;
        {error, _} = Error ->
            Error
    end.

chunk_size(Line) ->
    case Line of
        <<Content:(byte_size(Line) - 2)/binary, "\r\n">> ->
            {Hex, Extensions} = take_hex(Content, <<>>),
            case
                byte_size(Hex) > 0 andalso byte_size(Hex) =< 8 andalso
                    valid_chunk_extensions(Extensions)
            of
                true -> {ok, binary_to_integer(Hex, 16)};
                false -> error
            end;
        _ ->
            error
    end.

is_hex(C) ->
    (C >= $0 andalso C =< $9) orelse (C >= $a andalso C =< $f) orelse
        (C >= $A andalso C =< $F).

take_hex(Input, Acc) when byte_size(Acc) > 8 ->
    {Acc, Input};
take_hex(<<C, Rest/binary>> = Input, Acc) ->
    case is_hex(C) of
        true -> take_hex(Rest, <<Acc/binary, C>>);
        false -> {Acc, Input}
    end;
take_hex(<<>>, Acc) ->
    {Acc, <<>>}.

valid_chunk_extensions(Input) ->
    case skip_http_space(Input) of
        <<>> ->
            true;
        <<$;, Rest/binary>> ->
            case take_token(skip_http_space(Rest), false) of
                {true, Tail} -> chunk_extension_value(skip_http_space(Tail));
                {false, _} -> false
            end;
        _ ->
            false
    end.

chunk_extension_value(<<$=, Rest/binary>>) ->
    case skip_http_space(Rest) of
        <<$", Tail/binary>> ->
            case quoted_chunk_value(Tail) of
                {ok, Remaining} -> valid_chunk_extensions(Remaining);
                error -> false
            end;
        Input ->
            case take_token(Input, false) of
                {true, Remaining} -> valid_chunk_extensions(Remaining);
                {false, _} -> false
            end
    end;
chunk_extension_value(Rest) ->
    valid_chunk_extensions(Rest).

quoted_chunk_value(<<$", Rest/binary>>) ->
    {ok, Rest};
quoted_chunk_value(<<$\\, C, Rest/binary>>) when
    C =:= $\t; C >= 32, C =/= 127
->
    quoted_chunk_value(Rest);
quoted_chunk_value(<<C, Rest/binary>>) when
    C =:= $\t; C =:= 32; C =:= 33; C >= 35, C =< 91; C >= 93, C =/= 127
->
    quoted_chunk_value(Rest);
quoted_chunk_value(_) ->
    error.

take_token(<<C, Rest/binary>> = Input, Seen) ->
    case is_http_token(C) of
        true -> take_token(Rest, true);
        false -> {Seen, Input}
    end;
take_token(<<>>, Seen) ->
    {Seen, <<>>}.

is_http_token(C) ->
    (C >= $0 andalso C =< $9) orelse (C >= $a andalso C =< $z) orelse
        (C >= $A andalso C =< $Z) orelse
        lists:member(C, "!#$%&'*+-.^_`|~").

skip_http_space(<<C, Rest/binary>>) when C =:= $\s; C =:= $\t ->
    skip_http_space(Rest);
skip_http_space(Input) ->
    Input.

read_raw(Socket, Deadline, Size) ->
    case ssl:setopts(Socket, [{packet, raw}]) of
        ok when Size =:= 0 -> {ok, <<>>};
        ok -> recv(Socket, Size, Deadline);
        {error, _} -> {error, tls_unavailable}
    end.

close_body(Socket, Deadline, Size, Acc) ->
    case ssl:setopts(Socket, [{packet, raw}]) of
        ok -> close_body_read(Socket, Deadline, Size, Acc);
        {error, _} -> {error, tls_unavailable}
    end.

close_body_read(Socket, Deadline, Size, Acc) ->
    case recv(Socket, 0, Deadline) of
        {ok, Bytes} when Size + byte_size(Bytes) =< ?MAX_BODY ->
            close_body_read(Socket, Deadline, Size + byte_size(Bytes), [Bytes | Acc]);
        {ok, _} ->
            {error, invalid_http_response};
        {error, closed} ->
            {ok, iolist_to_binary(lists:reverse(Acc))};
        {error, _} = Error ->
            Error
    end.

read_line(Socket, Deadline) ->
    case recv(Socket, 0, Deadline) of
        {ok, Line} when byte_size(Line) >= 2 ->
            case binary:part(Line, byte_size(Line) - 2, 2) of
                <<"\r\n">> -> {ok, Line};
                _ -> {error, invalid_http_response}
            end;
        {ok, _} ->
            {error, invalid_http_response};
        {error, _} = Error ->
            Error
    end.

recv(Socket, Length, Deadline) ->
    Remaining = Deadline - erlang:monotonic_time(millisecond),
    case Remaining > 0 of
        false ->
            {error, authority_timeout};
        true ->
            case ssl:recv(Socket, Length, Remaining) of
                {ok, Bytes} -> {ok, Bytes};
                {error, timeout} -> {error, authority_timeout};
                {error, closed} -> {error, closed};
                {error, emsgsize} -> {error, invalid_http_response};
                {error, _} -> {error, tls_unavailable}
            end
    end.
