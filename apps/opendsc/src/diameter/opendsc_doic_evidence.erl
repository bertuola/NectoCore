-module(opendsc_doic_evidence).
-moduledoc """
Validate the bounded version-1 DOIC sequence-authority response format.

Parsing does not authenticate a response or establish fencing: callers must
obtain the response over the configured mutually authenticated connection and
verify that the live authority satisfies the independent deployment contract.

## Configuration

This module reads no configuration.
""".

-export([decode_response/2, new_request/3, valid_writer_identity/1]).

-define(MAX_SEQUENCE, 16#FFFFFFFFFFFFFFFF).
-define(MAX_RESPONSE_BYTES, 65536).

-doc """
Encode a version-1 authority request with a fresh cryptographic nonce. A
reserve request requires a caller-generated cryptographically random 128-bit
operation identifier, reused on retries; this function generates a new nonce,
not a new operation identifier.
Introduced in 0.1.0.
""".
-spec new_request(atom(), binary(), map()) ->
    {ok, #{nonce := binary(), body := binary()}} | {error, invalid_request}.
new_request(Operation, Identity, Parameters) when is_binary(Identity), is_map(Parameters) ->
    case {canonical_identity(Identity), request_fields(Operation, Parameters)} of
        {true, {ok, Name, Fields}} ->
            Nonce = binary:encode_hex(crypto:strong_rand_bytes(16), lowercase),
            Request = maps:merge(Fields, #{
                <<"version">> => 1,
                <<"operation">> => Name,
                <<"identity">> => Identity,
                <<"nonce">> => Nonce
            }),
            {ok, #{nonce => Nonce, body => iolist_to_binary(json:encode(Request))}};
        _ ->
            {error, invalid_request}
    end;
new_request(_, _, _) ->
    {error, invalid_request}.

request_fields(inspect, Parameters) when map_size(Parameters) =:= 0 ->
    {ok, <<"inspect">>, #{}};
request_fields(claim_fresh, Parameters) when map_size(Parameters) =:= 0 ->
    {ok, <<"claim_fresh">>, #{}};
request_fields(recover, Parameters) when map_size(Parameters) =:= 0 ->
    {ok, <<"recover">>, #{}};
request_fields(
    reserve,
    #{
        expected_generation := Generation,
        application_id := Application,
        sequence := Sequence,
        operation_id := OperationId
    } = Parameters
) when
    map_size(Parameters) =:= 4,
    is_integer(Generation, 0, ?MAX_SEQUENCE),
    is_integer(Application, 0, 16#FFFFFFFF),
    is_integer(Sequence, 0, ?MAX_SEQUENCE)
->
    case valid_nonce(OperationId) of
        true ->
            {ok, <<"reserve">>, #{
                <<"expected_generation">> => integer_to_binary(Generation),
                <<"application_id">> => Application,
                <<"report_type">> => <<"peer">>,
                <<"sequence">> => integer_to_binary(Sequence),
                <<"operation_id">> => OperationId
            }};
        false ->
            error
    end;
request_fields(_, _) ->
    error.

-doc """
Validate an authority response against the operation, canonical identity,
request nonce and authenticated writer identifier expected by the caller.
Returns only bounded error classifications, never raw response data.
Introduced in 0.1.0.
""".
-spec decode_response(binary(), map()) ->
    {ok, map()} | {error, invalid_expected | invalid_response | {authority_result, atom()}}.
decode_response(Bytes, Expected) when is_binary(Bytes), is_map(Expected) ->
    case valid_expected(Expected) of
        false ->
            {error, invalid_expected};
        true when byte_size(Bytes) > ?MAX_RESPONSE_BYTES ->
            {error, invalid_response};
        true ->
            case opendsc_config_schema:decode_json(Bytes) of
                {ok, Document} -> response(Document, Expected);
                {error, _} -> {error, invalid_response}
            end
    end;
decode_response(_, _) ->
    {error, invalid_expected}.

valid_expected(#{
    operation := Operation, identity := Identity, nonce := Nonce, owner := Owner
}) when is_binary(Identity) ->
    lists:member(Operation, [<<"inspect">>, <<"claim_fresh">>, <<"reserve">>, <<"recover">>]) andalso
        canonical_identity(Identity) andalso valid_nonce(Nonce) andalso
        valid_writer_identity(Owner);
valid_expected(_) ->
    false.

canonical_identity(Identity) ->
    opendsc_config_schema:valid_identity(Identity) andalso
        Identity =:= string:lowercase(Identity).

-doc """
Check the canonical lowercase SHA-256 leaf-certificate identifier used by
the version-1 authority protocol. This does not authenticate a credential.
Introduced in 0.1.0.
""".
-spec valid_writer_identity(term()) -> boolean().
valid_writer_identity(Value) ->
    valid_hex(Value, 64).

valid_nonce(Nonce) ->
    valid_hex(Nonce, 32).

valid_hex(Value, Size) when is_binary(Value), byte_size(Value) =:= Size ->
    lists:all(
        fun(C) -> (C >= $0 andalso C =< $9) orelse (C >= $a andalso C =< $f) end,
        binary_to_list(Value)
    );
valid_hex(_, _) ->
    false.

response(
    #{
        <<"version">> := 1,
        <<"operation">> := Operation,
        <<"identity">> := Identity,
        <<"nonce">> := Nonce,
        <<"result">> := Result
    } = Document,
    #{operation := Operation, identity := Identity, nonce := Nonce} = Expected
) ->
    result(Result, Document, Expected);
response(_, _) ->
    {error, invalid_response}.

result(
    <<"ok">>,
    #{
        <<"generation">> := Generation,
        <<"owner">> := Owner,
        <<"marks">> := Marks
    } = Document,
    #{owner := Owner, operation := Operation}
) ->
    case
        {
            exact_keys(Document, [
                <<"version">>,
                <<"operation">>,
                <<"identity">>,
                <<"nonce">>,
                <<"result">>,
                <<"generation">>,
                <<"owner">>,
                <<"marks">>
            ]),
            unsigned64(Generation),
            marks(Marks, -1, [])
        }
    of
        {true, {ok, Number}, {ok, Decoded}} when Operation =/= <<"claim_fresh">>; Decoded =:= [] ->
            {ok, #{generation => Number, owner => Owner, marks => Decoded}};
        _ ->
            {error, invalid_response}
    end;
result(Result, Document, _) when
    Result =:= <<"denied">>; Result =:= <<"conflict">>; Result =:= <<"unavailable">>
->
    case
        exact_keys(Document, [
            <<"version">>, <<"operation">>, <<"identity">>, <<"nonce">>, <<"result">>
        ])
    of
        true ->
            {error, {authority_result, result_atom(Result)}};
        false ->
            {error, invalid_response}
    end;
result(_, _, _) ->
    {error, invalid_response}.

result_atom(<<"denied">>) -> denied;
result_atom(<<"conflict">>) -> conflict;
result_atom(<<"unavailable">>) -> unavailable.

marks([], _, Acc) ->
    {ok, lists:reverse(Acc)};
marks(
    [
        #{
            <<"application_id">> := Application,
            <<"report_type">> := <<"peer">>,
            <<"sequence">> := Sequence
        } = Mark
        | Rest
    ],
    Previous,
    Acc
) when
    is_integer(Application), Application > Previous, Application =< 16#FFFFFFFF
->
    case
        {
            exact_keys(Mark, [<<"application_id">>, <<"report_type">>, <<"sequence">>]),
            unsigned64(Sequence)
        }
    of
        {true, {ok, Number}} ->
            marks(Rest, Application, [
                #{application_id => Application, report_type => peer, sequence => Number} | Acc
            ]);
        _ ->
            error
    end;
marks(_, _, _) ->
    error.

unsigned64(<<"0">>) ->
    {ok, 0};
unsigned64(<<First, _/binary>> = Value) when
    First >= $1, First =< $9, byte_size(Value) =< 20
->
    case lists:all(fun(C) -> C >= $0 andalso C =< $9 end, binary_to_list(Value)) of
        true ->
            Number = binary_to_integer(Value),
            case Number =< ?MAX_SEQUENCE of
                true -> {ok, Number};
                false -> error
            end;
        false ->
            error
    end;
unsigned64(_) ->
    error.

exact_keys(Map, Keys) ->
    map_size(Map) =:= length(Keys) andalso lists:all(fun(Key) -> maps:is_key(Key, Map) end, Keys).
