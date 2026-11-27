-module(opendsc_pseudonym).
-moduledoc """
Partner-scoped HMAC-SHA-256 pseudonym generation and resolution.

## Configuration

This module does not read application environment or files directly. It
consumes validated topology policy and a protected key ring.
""".

-export([
    issue/5,
    resolve/4,
    valid_identity/1,
    canonical_host/1,
    hmac_verify/4
]).

-doc "Loaded pseudonym key ring used to issue and resolve partner-scoped identities. Introduced in 0.1.0.".
-type ring() :: map().

-doc "Issue a stable pseudonym and persist its durable reverse mapping. Introduced in 0.1.0.".
-spec issue(binary(), binary(), binary(), binary(), integer()) ->
    {ok, binary()} | {error, term()}.
issue(PartnerId, InternalHost, Realm, Ring, RetentionDays)
  when is_binary(PartnerId), is_binary(InternalHost),
       is_binary(Realm), is_integer(RetentionDays), RetentionDays > 0 ->
    Canonical = canonical_host(InternalHost),
    case opendsc_pseudonym_store:forward(PartnerId, Canonical) of
        {ok, #{expires_at := Expires, pseudonym := Existing}} ->
            case Expires >= erlang:system_time(second) of
                true -> {ok, Existing};
                false -> issue_new(PartnerId, InternalHost, Canonical, Realm, Ring,
                                   RetentionDays)
            end;
        not_found ->
            issue_new(PartnerId, InternalHost, Canonical, Realm, Ring, RetentionDays);
        {error, _} = Error ->
            Error
    end;
issue(_, _, _, _, _) -> {error, invalid_options}.

issue_new(PartnerId, InternalHost, Canonical, Realm, Ring, RetentionDays) ->
    case opendsc_pseudonym_keys:active_key(Ring) of
        {ok, KeyId, Key} ->
            Context = crypto:mac_init(hmac, sha256, Key),
            Context1 = crypto:mac_update(Context, <<"opendsc-f14-pseudonym-v1\0">>),
            Context2 = crypto:mac_update(Context1, PartnerId),
            Context3 = crypto:mac_update(Context2, <<0>>),
            Context4 = crypto:mac_update(Context3, Canonical),
            <<Digest:16/binary, _/binary>> = crypto:mac_final(Context4),
            Token = base32(Digest),
            Pseudonym = iolist_to_binary([KeyId, <<".">>, Token, <<".">>, Realm]),
            case valid_identity(Pseudonym) of
                true ->
                    Now = erlang:system_time(second),
                    Record = #{
                        format_version => 1,
                        partner_id => PartnerId,
                        canonical_host => Canonical,
                        original_host => InternalHost,
                        key_id => KeyId,
                        token => Token,
                        pseudonym => Pseudonym,
                        issued_at => Now,
                        expires_at => Now + RetentionDays * 86400
                    },
                    case opendsc_pseudonym_store:put(Record) of
                        ok -> {ok, Pseudonym};
                        {error, collision} -> {error, token_collision};
                        {error, _} = Error -> Error
                    end;
                false -> {error, invalid_pseudonym_identity}
            end;
        Error -> Error
    end.

-doc "Resolve a pseudonym only after exact partner/realm/key/map/HMAC checks. Introduced in 0.1.0.".
-spec resolve(binary(), binary(), binary(), ring()) ->
    {ok, binary()} | {error, term()}.
resolve(PartnerId, Pseudonym, Realm, Ring) ->
    case split_identity(Pseudonym) of
        {ok, KeyId, Token, Realm} ->
            case opendsc_pseudonym_store:reverse(PartnerId, KeyId, Token) of
                {ok, #{canonical_host := Canonical,
                       original_host := Original,
                       pseudonym := Pseudonym}} ->
                    case opendsc_pseudonym_keys:lookup_key(Ring, KeyId) of
                        {ok, Key} ->
                            case hmac_verify(Key, PartnerId, Canonical, Token) of
                                true -> {ok, Original};
                                false -> {error, hmac_mismatch}
                            end;
                        {error, unknown_key_id} -> {error, unavailable_key}
                    end;
                not_found -> {error, unknown_pseudonym};
                {error, expired} -> {error, expired_pseudonym};
                {error, _} = Error -> Error
            end;
        {ok, _, _, _} -> {error, wrong_realm};
        {error, malformed_identity} -> {error, malformed_pseudonym}
    end.

-doc "Validate pseudonym name length and DNS-style labels. Introduced in 0.1.0.".
-spec valid_identity(binary()) -> boolean().
valid_identity(Id) when is_binary(Id), byte_size(Id) > 0, byte_size(Id) =< 255 ->
    Labels = binary:split(Id, <<".">>, [global]),
    lists:all(fun valid_label/1, Labels);
valid_identity(_) -> false.

valid_label(Label) ->
    Size = byte_size(Label),
    Size > 0 andalso Size =< 63 andalso
        case re:run(Label, <<"^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$">>, [{capture, none}]) of
            nomatch -> false;
            match -> true
        end.

-doc "Canonicalize a Diameter host for lookup without changing original bytes. Introduced in 0.1.0.".
-spec canonical_host(binary()) -> binary().
canonical_host(Host) when is_binary(Host) ->
    lower_strip_trailing_dot(Host).

lower_strip_trailing_dot(Host) ->
    Lower = string:lowercase(Host),
    case binary:last(Lower) of
        $. -> binary:part(Lower, 0, byte_size(Lower) - 1);
        _ -> Lower
    end.

-doc "Constant-time HMAC token verification. Introduced in 0.1.0.".
-spec hmac_verify(binary(), binary(), binary(), binary()) -> boolean().
hmac_verify(Key, PartnerId, Canonical, Token) ->
    Context0 = crypto:mac_init(hmac, sha256, Key),
    Context1 = crypto:mac_update(Context0, <<"opendsc-f14-pseudonym-v1\0">>),
    Context2 = crypto:mac_update(Context1, PartnerId),
    Context3 = crypto:mac_update(Context2, <<0>>),
    Context4 = crypto:mac_update(Context3, Canonical),
    <<Digest:16/binary, _/binary>> = crypto:mac_final(Context4),
    Expected = base32(Digest),
    constant_time_equal(Expected, Token).

constant_time_equal(Left, Right) when is_binary(Left), is_binary(Right),
                                     byte_size(Left) =:= byte_size(Right) ->
    Acc =
        lists:foldl(
            fun({L, R}, Diff) -> Diff bor (L bxor R) end,
            0,
            lists:zip(binary_to_list(Left), binary_to_list(Right))
        ),
    Acc =:= 0;
constant_time_equal(_, _) -> false.

split_identity(Pseudonym) ->
    case binary:split(Pseudonym, <<".">>, [global]) of
        [KeyId, Token | RealmLabels] when
          byte_size(KeyId) > 0, byte_size(Token) =:= 26 ->
            case valid_identity(Pseudonym) of
                true ->
                    RealmBinary = join(RealmLabels),
                    {ok, KeyId, Token, RealmBinary};
                false -> {error, malformed_identity}
            end;
        _ -> {error, malformed_identity}
    end.

join([Only]) -> Only;
join(Labels) -> binary:join(Labels, <<".">>).

base32(Data) ->
    Alphabet = <<"abcdefghijklmnopqrstuvwxyz234567">>,
    base32_bits(<<Data/binary, 0:2>>, Alphabet, <<>>).

base32_bits(<<>>, _Alphabet, Out) ->
    Out;
base32_bits(<<Index:5, Rest/bitstring>>, Alphabet, Out) ->
    base32_bits(Rest, Alphabet,
                <<Out/binary, (binary:at(Alphabet, Index))>>).
