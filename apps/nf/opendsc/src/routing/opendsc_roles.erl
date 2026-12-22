-module(opendsc_roles).
-moduledoc """
Pure realm and Application-Id role selection independent of peer routing.

## Configuration

This module reads no configuration. Callers supply validated role data.
""".

-export([compile/1, select/3, proxy_applications/0]).
-export_type([roles/0, role/0]).

-define(S6A, 16777251).
-define(S13, 16777252).
-define(SLG, 16777255).
-define(CX, 16777216).
-define(SH, 16777217).

-doc "The selected Diameter agent role.".
-type role() :: relay | proxy.
-doc "Immutable normalized realm and application role mappings.".
-type roles() :: #{{binary(), 0..16#FFFFFFFF} => role()}.

-doc """
Compile validated role entries, rejecting duplicate normalized keys and
proxy mappings outside Cx, S6a/S6d, S13/S13', Sh and SLg.
Introduced in 0.1.0. Unreleased F12 addition.
""".
-spec compile([map()]) ->
    {ok, roles()} | {error, duplicate_mapping | unsupported_proxy_application}.
compile(Entries) when is_list(Entries) ->
    compile(Entries, #{}).

compile([], Roles) ->
    {ok, Roles};
compile(
    [#{realm := Realm, application_id := App, role := Role} | Rest],
    Roles
) when
    is_binary(Realm),
    byte_size(Realm) > 0,
    is_integer(App, 0, 16#FFFFFFFF),
    (Role =:= relay orelse Role =:= proxy)
->
    case Role =:= proxy andalso not lists:member(App, proxy_applications()) of
        true ->
            {error, unsupported_proxy_application};
        false ->
            Key = {opendsc_routing:identity_key(Realm), App},
            case maps:is_key(Key, Roles) of
                true -> {error, duplicate_mapping};
                false -> compile(Rest, Roles#{Key => Role})
            end
    end.

-doc """
Return the Application-Ids that may be handled in the proxy role: Cx, Sh,
S6a/S6d, S13/S13' and SLg, in ascending order.
Introduced in 0.1.0. Unreleased F12 addition.
""".
-spec proxy_applications() -> [0..16#FFFFFFFF, ...].
proxy_applications() ->
    [?CX, ?SH, ?S6A, ?S13, ?SLG].

-doc """
Select the mapped role for an exact realm and application, defaulting to
relay. This lookup neither selects a route nor authorizes traffic.
Introduced in 0.1.0. Unreleased F12 addition.
""".
-spec select(binary(), 0..16#FFFFFFFF, roles()) -> role().
select(Realm, App, Roles) when
    is_binary(Realm), byte_size(Realm) > 0, is_integer(App, 0, 16#FFFFFFFF), is_map(Roles)
->
    maps:get({opendsc_routing:identity_key(Realm), App}, Roles, relay).
