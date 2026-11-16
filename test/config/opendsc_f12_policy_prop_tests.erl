-module(opendsc_f12_policy_prop_tests).
-include_lib("eunit/include/eunit.hrl").

peer_association_property_test() ->
    Generator = proper_types:resize(
        12, proper_types:list(proper_types:elements([<<"a">>, <<"b">>, <<"missing">>]))
    ),
    Property = proper:forall(Generator, fun(Associations) ->
        Partners = [
            #{
                <<"id">> => integer_to_binary(Index),
                <<"peer_ids">> => [Peer],
                <<"on_reject">> => #{<<"action">> => <<"discard">>}
            }
         || {Peer, Index} <- lists:zip(Associations, lists:seq(1, length(Associations)))
        ],
        Peers = [#{id => <<"a">>}, #{id => <<"b">>}],
        Valid =
            not lists:member(<<"missing">>, Associations) andalso
                length(Associations) =:= length(lists:usort(Associations)),
        case opendsc_config_schema:validate_f12_candidates(Partners, [], Peers) of
            {ok, _} -> Valid;
            {error, _} -> not Valid
        end
    end),
    ?assert(proper:quickcheck(Property, [{numtests, 1000}, quiet])).

role_mapping_property_test() ->
    Mapping = proper_types:tuple([
        proper_types:elements([<<"home.example">>, <<"HOME.EXAMPLE">>, <<"other.example">>]),
        proper_types:elements([0, 16777251, 16#FFFFFFFF]),
        proper_types:elements([<<"relay">>, <<"proxy">>])
    ]),
    Property = proper:forall(proper_types:resize(10, proper_types:list(Mapping)), fun(Mappings) ->
        Roles = [
            #{<<"realm">> => Realm, <<"application_id">> => App, <<"role">> => Role}
         || {Realm, App, Role} <- Mappings
        ],
        Keys = [{string:lowercase(Realm), App} || {Realm, App, _} <- Mappings],
        Valid =
            length(Keys) =:= length(lists:usort(Keys)) andalso
                lists:all(
                    fun({_, App, Role}) -> Role =:= <<"relay">> orelse App =:= 16777251 end,
                    Mappings
                ),
        case opendsc_config_schema:validate_f12_candidates([], Roles, []) of
            {ok, #{roles := Normalized}} ->
                {ok, Compiled} = opendsc_roles:compile(Normalized),
                Valid andalso lists:all(
                    fun({Realm, App, Role}) ->
                        Expected =
                            case Role of
                                <<"relay">> -> relay;
                                <<"proxy">> -> proxy
                            end,
                        opendsc_roles:select(string:uppercase(Realm), App, Compiled) =:= Expected
                    end,
                    Mappings
                );
            {error, _} ->
                not Valid
        end
    end),
    ?assert(proper:quickcheck(Property, [{numtests, 1000}, quiet])).
