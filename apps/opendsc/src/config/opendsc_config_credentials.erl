-module(opendsc_config_credentials).
-moduledoc """
Pure credential validation and transformations for the F10 authority.

## Configuration

This module reads no configuration. It validates records supplied by F10.

## Record constraints

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
|---|---|---|---|---|---|---|
| management_users | Operational schema 5 | Array of users | [] before provisioning | Unique UTF-8 IDs, 1-128 bytes; viewer/operator/administrator; boolean enabled | hot | document rejection |
| management_users[].tokens | Each user | Array of credentials | required | Globally unique IDs and lowercase SHA-256 digests; Unix-second creation/revocation metadata | hot | document rejection |

Empty authority is permitted before provisioning. Nonempty authority must
retain an enabled administrator with an unrevoked credential. Only the manager
commits transformations; this module owns no state and emits no secret-bearing
diagnostics. Raw 256-bit secrets exist only at generation and verification.
Introduced in 0.1.0. F15 addition.
""".

-include_lib("kernel/include/file.hrl").
-export([decode/1, valid/1, authenticate/2, actor/2, mutate/2, view/1, read_token_file/1]).
-export_type([role/0, user/0, actor/0]).

-doc "Management authorization role, distinct from Diameter application roles.".
-type role() :: viewer | operator | administrator.
-doc "Validated, sorted manager-private credential record.".
-type user() :: #{
    user_id := binary(),
    role := role(),
    enabled := boolean(),
    tokens := [credential()]
}.
-type credential() :: #{
    token_id := binary(),
    token_digest := binary(),
    created_at := non_neg_integer(),
    revoked_at => non_neg_integer()
}.
-doc "Trusted in-process identity; authority is resolved again for each mutation.".
-type actor() :: #{user_id := binary(), token_id := binary(), role := role()}.

-doc "Read a bounded 43-byte bearer token (optional trailing LF) from an owned mode-0600 single-link regular file, verifying descriptor/path identities. Errors never contain paths or credentials. Introduced in 0.1.0.".
-spec read_token_file(file:filename_all()) -> {ok, binary()} | {error, invalid_credentials}.
read_token_file(Path) when is_list(Path); is_binary(Path) ->
    case {file:read_file_info("/proc/self"), file:read_link_info(Path)} of
        {{ok, #file_info{uid = Uid}}, {ok, Before}} ->
            case protected_token_file(Before, Uid) of
                true -> open_token_file(Path, Before, Uid);
                false -> {error, invalid_credentials}
            end;
        _ ->
            {error, invalid_credentials}
    end;
read_token_file(_) ->
    {error, invalid_credentials}.

open_token_file(Path, Before, Uid) ->
    case file:open(Path, [read, raw, binary]) of
        {ok, File} ->
            Result = read_token_descriptor(File, Path, Before, Uid),
            case file:close(File) of
                ok -> Result;
                {error, _} -> {error, invalid_credentials}
            end;
        {error, _} ->
            {error, invalid_credentials}
    end.

read_token_descriptor(File, Path, Before, Uid) ->
    case file:read_file_info(File) of
        {ok, Opened} when Opened =:= Before ->
            case {file:read(File, 45), file:read_file_info(File), file:read_link_info(Path)} of
                {{ok, Bytes}, {ok, After}, {ok, Named}} ->
                    Stable = Before#file_info{atime = undefined},
                    case
                        protected_token_file(After, Uid) andalso
                            After#file_info{atime = undefined} =:= Stable andalso
                            Named#file_info{atime = undefined} =:= Stable
                    of
                        true -> token_bytes(Bytes);
                        false -> {error, invalid_credentials}
                    end;
                _ ->
                    {error, invalid_credentials}
            end;
        _ ->
            {error, invalid_credentials}
    end.

protected_token_file(
    #file_info{type = regular, uid = Uid, mode = Mode, links = 1, size = Size}, Uid
) ->
    Mode band 8#7777 =:= 8#600 andalso (Size =:= 43 orelse Size =:= 44);
protected_token_file(_, _) ->
    false.

token_bytes(<<Token:43/binary, "\n">>) ->
    token_bytes(Token);
token_bytes(Token) when byte_size(Token) =:= 43 ->
    case
        lists:all(
            fun(C) ->
                (C >= $A andalso C =< $Z) orelse (C >= $a andalso C =< $z) orelse
                    (C >= $0 andalso C =< $9) orelse C =:= $- orelse C =:= $_
            end,
            binary_to_list(Token)
        )
    of
        true -> {ok, Token};
        false -> {error, invalid_credentials}
    end;
token_bytes(_) ->
    {error, invalid_credentials}.

-doc "Validate JSON-keyed records; errors contain bounded categories, never supplied values. Introduced in 0.1.0.".
-spec decode(term()) -> {ok, [user()]} | {error, atom()}.
decode(Users) when is_list(Users) ->
    try
        Normalized = sort(user_id, [user(User) || User <- Users]),
        unique([maps:get(user_id, User) || User <- Normalized], duplicate_id),
        Tokens = lists:append([maps:get(tokens, User) || User <- Normalized]),
        unique([maps:get(token_id, Token) || Token <- Tokens], duplicate_id),
        unique([maps:get(token_digest, Token) || Token <- Tokens], duplicate_token_digest),
        require(
            Normalized =:= [] orelse lists:any(fun enabled_admin/1, Normalized),
            administrator_required
        ),
        {ok, Normalized}
    catch
        throw:{invalid_credentials, Reason} -> {error, Reason}
    end;
decode(_) ->
    {error, invalid_entry}.

-doc "Check normalized records supplied to the public snapshot compiler. Introduced in 0.1.0.".
-spec valid(term()) -> boolean().
valid(Users) when is_list(Users) ->
    case decode(json(Users)) of
        {ok, Users} -> true;
        _ -> false
    end;
valid(_) ->
    false.

-doc "Verify an opaque token with constant-time digest comparisons; return no credential material. Introduced in 0.1.0.".
-spec authenticate(term(), [user()]) -> {ok, actor()} | {error, authentication_failed}.
authenticate(Token, Users) when is_binary(Token), byte_size(Token) =:= 43 ->
    Digest = digest(Token),
    Matches = [
        identity(User, Credential)
     || User <- Users,
        maps:get(enabled, User),
        Credential <- maps:get(tokens, User),
        not maps:is_key(revoked_at, Credential),
        crypto:hash_equals(Digest, maps:get(token_digest, Credential))
    ],
    case Matches of
        [Actor] -> {ok, Actor};
        _ -> {error, authentication_failed}
    end;
authenticate(_, _) ->
    {error, authentication_failed}.

-doc "Resolve a previously authenticated identity against current enabled, unrevoked authority; ignore its cached role. Introduced in 0.1.0.".
-spec actor(term(), [user()]) -> {ok, actor()} | {error, authorization_denied}.
actor(#{user_id := UserId, token_id := TokenId}, Users) ->
    Matches = [
        identity(User, Token)
     || #{user_id := Id, enabled := true} = User <- Users,
        Id =:= UserId,
        #{token_id := IdToken} = Token <- maps:get(tokens, User),
        IdToken =:= TokenId,
        not maps:is_key(revoked_at, Token)
    ],
    case Matches of
        [Actor] -> {ok, Actor};
        _ -> {error, authorization_denied}
    end;
actor(_, _) ->
    {error, authorization_denied}.

-doc "Prepare a credential operation, returning any one-time secret separately from private records. The manager must validate and commit before releasing it. Introduced in 0.1.0.".
-spec mutate(term(), [user()]) -> {ok, [user()], map()} | {error, atom()}.
mutate(Operation, Users) ->
    try operation(Operation, Users) of
        {NewUsers, Delivery} -> {ok, NewUsers, Delivery}
    catch
        throw:{invalid_credentials, Reason} -> {error, Reason}
    end.

-doc "Project user identity, role and enabled state, omitting all token records. Introduced in 0.1.0.".
-spec view([user()]) -> [map()].
view(Users) ->
    [maps:with([user_id, role, enabled], User) || User <- Users].

user(User) when is_map(User) ->
    fields(User, [<<"user_id">>, <<"role">>, <<"enabled">>, <<"tokens">>]),
    Id = maps:get(<<"user_id">>, User, invalid),
    Role = maps:get(<<"role">>, User, invalid),
    Enabled = maps:get(<<"enabled">>, User, invalid),
    Tokens = maps:get(<<"tokens">>, User, invalid),
    require(identifier(Id), invalid_id),
    require(is_boolean(Enabled) andalso is_list(Tokens), invalid_entry),
    #{
        user_id => Id,
        role => role(Role),
        enabled => Enabled,
        tokens => sort(token_id, [credential(Token) || Token <- Tokens])
    };
user(_) ->
    invalid(invalid_entry).

credential(Token) when is_map(Token) ->
    fields(Token, [<<"token_id">>, <<"token_digest">>, <<"created_at">>, <<"revoked_at">>]),
    Id = maps:get(<<"token_id">>, Token, invalid),
    Digest = maps:get(<<"token_digest">>, Token, invalid),
    Created = maps:get(<<"created_at">>, Token, invalid),
    require(identifier(Id), invalid_id),
    require(valid_digest(Digest), invalid_digest),
    require(is_integer(Created) andalso Created >= 0, invalid_timestamp),
    Base = #{token_id => Id, token_digest => Digest, created_at => Created},
    case maps:find(<<"revoked_at">>, Token) of
        error ->
            Base;
        {ok, Revoked} ->
            require(is_integer(Revoked) andalso Revoked >= Created, invalid_timestamp),
            Base#{revoked_at => Revoked}
    end;
credential(_) ->
    invalid(invalid_entry).

role(<<"viewer">>) -> viewer;
role(<<"operator">>) -> operator;
role(<<"administrator">>) -> administrator;
role(_) -> invalid(invalid_role).

identifier(Id) when is_binary(Id), byte_size(Id) > 0, byte_size(Id) =< 128 ->
    case unicode:characters_to_list(Id, utf8) of
        Chars when is_list(Chars) -> lists:all(fun(C) -> C >= 32 andalso C =/= 127 end, Chars);
        _ -> false
    end;
identifier(_) ->
    false.

valid_digest(Digest) when is_binary(Digest), byte_size(Digest) =:= 64 ->
    lists:all(
        fun(C) -> (C >= $0 andalso C =< $9) orelse (C >= $a andalso C =< $f) end,
        binary_to_list(Digest)
    );
valid_digest(_) ->
    false.

enabled_admin(#{role := administrator, enabled := true, tokens := Tokens}) ->
    lists:any(fun(Token) -> not maps:is_key(revoked_at, Token) end, Tokens);
enabled_admin(_) ->
    false.

identity(User, Token) ->
    (maps:with([user_id, role], User))#{token_id => maps:get(token_id, Token)}.

operation({create_token, UserId, Role}, Users) ->
    require(identifier(UserId), invalid_id),
    require(lists:member(Role, [viewer, operator, administrator]), invalid_role),
    {Token, Secret} = new_token(),
    NewUsers =
        case [User || #{user_id := Id} = User <- Users, Id =:= UserId] of
            [] ->
                [#{user_id => UserId, role => Role, enabled => true, tokens => [Token]} | Users];
            [#{role := Role, enabled := true}] ->
                change_user(
                    UserId,
                    fun(User) -> User#{tokens => [Token | maps:get(tokens, User)]} end,
                    Users
                );
            [_] ->
                invalid(invalid_user)
        end,
    {NewUsers, delivery(UserId, Role, Token, Secret)};
operation({set_role, UserId, Role}, Users) ->
    require(lists:member(Role, [viewer, operator, administrator]), invalid_role),
    {change_user(UserId, fun(User) -> User#{role => Role} end, Users), #{}};
operation({set_enabled, UserId, Enabled}, Users) ->
    require(is_boolean(Enabled), invalid_entry),
    {change_user(UserId, fun(User) -> User#{enabled => Enabled} end, Users), #{}};
operation({revoke_token, TokenId}, Users) ->
    {User, _} = find_token(TokenId, Users),
    {revoke(User, TokenId, Users), #{}};
operation({rotate_token, TokenId}, Users) ->
    {User, _} = find_token(TokenId, Users),
    Revoked = revoke(User, TokenId, Users),
    {Token, Secret} = new_token(),
    UserId = maps:get(user_id, User),
    NewUsers = change_user(
        UserId,
        fun(Owner) -> Owner#{tokens => [Token | maps:get(tokens, Owner)]} end,
        Revoked
    ),
    {NewUsers, delivery(UserId, maps:get(role, User), Token, Secret)};
operation(_, _) ->
    invalid(unsupported_operation).

new_token() ->
    Secret = base64:encode(crypto:strong_rand_bytes(32), #{mode => urlsafe, padding => false}),
    {
        #{
            token_id => binary:encode_hex(crypto:strong_rand_bytes(16), lowercase),
            token_digest => digest(Secret),
            created_at => erlang:system_time(second)
        },
        Secret
    }.

delivery(UserId, Role, Token, Secret) ->
    #{user_id => UserId, role => Role, token_id => maps:get(token_id, Token), token => Secret}.

digest(Secret) ->
    binary:encode_hex(crypto:hash(sha256, Secret), lowercase).

find_token(TokenId, Users) ->
    case
        [
            {User, Token}
         || User <- Users,
            #{token_id := Id} = Token <- maps:get(tokens, User),
            Id =:= TokenId,
            not maps:is_key(revoked_at, Token)
        ]
    of
        [Found] -> Found;
        [] -> invalid(not_found)
    end.

revoke(#{user_id := UserId}, TokenId, Users) ->
    change_user(
        UserId,
        fun(User) ->
            User#{
                tokens => [
                    case maps:get(token_id, Token) of
                        TokenId ->
                            Token#{
                                revoked_at => max(
                                    maps:get(created_at, Token), erlang:system_time(second)
                                )
                            };
                        _ ->
                            Token
                    end
                 || Token <- maps:get(tokens, User)
                ]
            }
        end,
        Users
    ).

change_user(UserId, Fun, Users) ->
    require(lists:any(fun(User) -> maps:get(user_id, User) =:= UserId end, Users), not_found),
    [
        case maps:get(user_id, User) of
            UserId -> Fun(User);
            _ -> User
        end
     || User <- Users
    ].

fields(Map, Allowed) ->
    require(maps:keys(Map) -- Allowed =:= [], unknown_field).

unique(Values, Reason) ->
    require(length(Values) =:= length(lists:usort(Values)), Reason).

sort(Key, Values) ->
    lists:sort(fun(A, B) -> maps:get(Key, A) < maps:get(Key, B) end, Values).

json(Map) when is_map(Map) ->
    maps:from_list([{json_key(Key), json(Value)} || {Key, Value} <- maps:to_list(Map)]);
json(List) when is_list(List) ->
    [json(Value) || Value <- List];
json(Value) when is_boolean(Value) -> Value;
json(Value) when is_atom(Value) -> atom_to_binary(Value);
json(Value) ->
    Value.

json_key(Key) when is_atom(Key) -> atom_to_binary(Key);
json_key(Key) -> Key.

require(true, _) -> ok;
require(false, Reason) -> invalid(Reason).

-spec invalid(atom()) -> no_return().
invalid(Reason) -> throw({invalid_credentials, Reason}).
