-module(necto_alarm_conditions).
-moduledoc <<
    "Pure monotonic state machine for configured peer and realm alarm conditions.\n\n",
    "## Configuration\n\n",
    "| Parameter | Source | Type | Default | Valid values | Change class | Effect |\n",
    "| --- | --- | --- | --- | --- | --- | --- |\n",
    "| alarm_startup_grace_ms | bootstrap | Integer (ms) | 60000 | 0 through 86400000 | cold | startup failure |\n",
    "| alarm_raise_debounce_ms | bootstrap | Integer (ms) | 30000 | 0 through 86400000 | cold | startup failure |\n",
    "| alarm_clear_debounce_ms | bootstrap | Integer (ms) | 30000 | 0 through 86400000 | cold | startup failure |\n",
    "| alarm_duplicate_quiet_ms | bootstrap | Integer (ms) | 300000 | 1 through 86400000 | cold | startup failure |\n",
    "| routes | peer_file | Array | [] | Optional array; non-array fails whole-file validation | hot | document rejection |\n",
    "| routes[].realm | peer_file | Diameter identity | required | Case-insensitive realm key; same Application-Id may have distinct ordered match expressions | hot | document rejection |\n",
    "| routes[].peer_id | peer_file | Nonempty string | optional | Legacy alternative to peers; exact id of a retained valid peer | hot | document rejection |\n",
    "| routes[].peers | peer_file | Array of candidates | required with peer id alternative | Nonempty; at most four named-route candidates; unique exact retained peer IDs | hot | document rejection |\n"
>>.
-export([new/4, reconfigure/4, observe/4, advance/2, raised/1, next_deadline/1]).

-doc "Create the condition state at a monotonic millisecond timestamp. Introduced in F5 (unreleased).".
-spec new(map(), [binary()], [map()], integer()) -> map().
new(Config, Peers, Routes, Now) ->
    Provider = necto_config_provider:configured_provider(),
    Availability = maps:from_list([
        {Id, #{up => false, since => Now, raised => false}}
     || Id <- Peers
    ]),
    Realms = maps:from_list([
        {Provider:identity_realm(Realm), #{up => false, since => Now, raised => false}}
     || #{realm := Realm} <- Routes
    ]),
    #{
        config => Config,
        grace_end => Now + maps:get(alarm_startup_grace_ms, Config),
        now => Now,
        peers => Availability,
        peer_revisions => #{},
        routes => Routes,
        realms => Realms,
        duplicates => #{},
        capabilities => #{}
    }.

-doc """
Reconcile committed peer revisions, current availability and routes without
resetting unaffected grace or debounce deadlines. Retired and replaced
generation-specific conditions return clear transitions.
Introduced in 0.1.0. Unreleased F10 addition.
""".
-spec reconfigure(#{binary() => {term(), boolean()}}, [map()], integer(), map()) ->
    {map(), [tuple()]} | {error, invalid_time}.
reconfigure(PeerStates, Routes, Now, #{now := Previous} = State) when
    is_map(PeerStates), is_list(Routes), is_integer(Now), Now >= Previous
->
    Provider = necto_config_provider:configured_provider(),
    PreviousPeers = maps:get(peers, State),
    PreviousRevisions = maps:get(peer_revisions, State),
    Removed = maps:keys(PreviousPeers) -- maps:keys(PeerStates),
    Replaced = [
        Id
     || {Id, {Revision, _}} <- maps:to_list(PeerStates),
        maps:is_key(Id, PreviousRevisions),
        maps:get(Id, PreviousRevisions) =/= Revision
    ],
    Peers = maps:map(
        fun(Id, {_, Up}) ->
            Current = maps:get(Id, PreviousPeers, #{up => false, since => Now, raised => false}),
            availability(Current, Up, Now)
        end,
        PeerStates
    ),
    RealmIds = lists:usort([
        Provider:identity_realm(Realm)
     || #{realm := Realm} <- Routes
    ]),
    PreviousRealms = maps:get(realms, State),
    RemovedRealms = maps:keys(PreviousRealms) -- RealmIds,
    Realms = maps:from_list([
        begin
            Current = maps:get(
                Realm, PreviousRealms, #{up => false, since => Now, raised => false}
            ),
            {Realm, availability(Current, realm_up(Realm, Routes, Peers), Now)}
        end
     || Realm <- RealmIds
    ]),
    Retired = Removed ++ Replaced,
    Duplicates = maps:get(duplicates, State),
    Capabilities = maps:get(capabilities, State),
    RetiredActions =
        clear_objects(Removed, peer_down, peer) ++
            clear_objects(RemovedRealms, realm_unreachable, realm) ++
            clear_objects(Retired, duplicate_peer_connection, peer) ++
            clear_objects(Retired, capabilities_exchange_failed, peer),
    Revisions = maps:map(fun(_, {Revision, _}) -> Revision end, PeerStates),
    {Next, Actions} = evaluate(State#{
        now => Now,
        peers => Peers,
        peer_revisions => Revisions,
        routes => Routes,
        realms => Realms,
        duplicates => maps:without(Retired, Duplicates),
        capabilities => maps:without(Retired, Capabilities)
    }),
    {Next, RetiredActions ++ Actions};
reconfigure(_, _, _, _) ->
    {error, invalid_time}.

clear_objects(Ids, Type, Kind) ->
    [{clear, Type, {Kind, Id}} || Id <- Ids].

-doc "Observe a configured peer state or peer-scoped condition at monotonic time. Introduced in F5 (unreleased).".
-spec observe(term(), atom(), integer(), map()) ->
    {map(), [tuple()]} | {error, invalid_observation | invalid_time}.
observe({peer, Id}, Observation, Now, #{peers := Peers} = State) when is_integer(Now) ->
    case
        {
            maps:is_key(Id, Peers),
            lists:member(Observation, [up, down, duplicate, capabilities_failed, capabilities_ok])
        }
    of
        {true, true} ->
            case advance(Now, State) of
                {error, _} = Error ->
                    Error;
                {Before, Prior} ->
                    Changed = update(Id, Observation, Now, Before),
                    {After, Current} = evaluate(Changed),
                    {After, Prior ++ Current}
            end;
        _ ->
            {error, invalid_observation}
    end;
observe(_, _, _, _) ->
    {error, invalid_observation}.

-doc "Advance monotonic time and return only newly due transitions. Introduced in F5 (unreleased).".
-spec advance(integer(), map()) -> {map(), [tuple()]} | {error, invalid_time}.
advance(Now, #{now := Previous} = State) when is_integer(Now), Now >= Previous ->
    evaluate(State#{now => Now});
advance(_, _) ->
    {error, invalid_time}.

-doc "Return the current raised conditions for reassertion after an alarm state-owner restart. Introduced in 0.1.0. Unreleased F10 addition.".
-spec raised(map()) -> [tuple()].
raised(State) ->
    raised_actions(maps:get(peers, State), peer_down, peer, major) ++
        raised_actions(maps:get(realms, State), realm_unreachable, realm, critical) ++
        raised_actions(maps:get(duplicates, State), duplicate_peer_connection, peer, minor) ++
        raised_actions(maps:get(capabilities, State), capabilities_exchange_failed, peer, major).

raised_actions(Values, Type, Kind, Severity) ->
    [
        {raise, Type, {Kind, Id}, Severity}
     || {Id, #{raised := true}} <- maps:to_list(Values)
    ].

-doc "Return the next pending monotonic deadline, or infinity if none is pending. Introduced in F5 (unreleased).".
-spec next_deadline(map()) -> integer() | infinity.
next_deadline(#{now := Now, config := Config, grace_end := Grace} = State) ->
    Raise = maps:get(alarm_raise_debounce_ms, Config),
    Clear = maps:get(alarm_clear_debounce_ms, Config),
    Availability = maps:values(maps:get(peers, State)) ++ maps:values(maps:get(realms, State)),
    Times0 = [
        case {maps:get(up, C), maps:get(raised, C)} of
            {false, false} -> max(Grace, maps:get(since, C) + Raise);
            {true, true} -> max(Grace, maps:get(since, C) + Clear);
            _ -> infinity
        end
     || C <- Availability
    ],
    Duplicates = maps:values(maps:get(duplicates, State)),
    Times1 = lists:flatmap(
        fun(#{until := Until, raised := Raised}) ->
            case {Raised, Now < Grace, Until > Grace} of
                {false, true, true} -> [Grace, Until];
                _ -> [Until]
            end
        end,
        Duplicates
    ),
    Caps = [
        Grace
     || #{failed := true, raised := false} <- maps:values(maps:get(capabilities, State)),
        Now < Grace
    ],
    case [max(Now, T) || T <- Times0 ++ Times1 ++ Caps, is_integer(T)] of
        [] -> infinity;
        Times -> lists:min(Times)
    end.

update(Id, Observation, Now, #{peers := Peers} = State) when
    Observation =:= up; Observation =:= down
->
    Current = maps:get(Id, Peers),
    Peers1 = Peers#{Id => availability(Current, Observation =:= up, Now)},
    Routes = maps:get(routes, State),
    Realms = maps:map(
        fun(Realm, Value) ->
            availability(Value, realm_up(Realm, Routes, Peers1), Now)
        end,
        maps:get(realms, State)
    ),
    State#{peers => Peers1, realms => Realms};
update(Id, duplicate, Now, #{duplicates := Duplicates, config := Config} = State) ->
    Existing = maps:get(Id, Duplicates, #{raised => false}),
    State#{
        duplicates => Duplicates#{
            Id => Existing#{until => Now + maps:get(alarm_duplicate_quiet_ms, Config)}
        }
    };
update(Id, Observation, _, #{capabilities := Capabilities} = State) ->
    Existing = maps:get(Id, Capabilities, #{raised => false}),
    State#{
        capabilities => Capabilities#{
            Id => Existing#{failed => Observation =:= capabilities_failed}
        }
    }.

realm_up(Realm, Routes, Peers) ->
    Provider = necto_config_provider:configured_provider(),
    lists:any(
        fun(#{realm := R} = Route) ->
            Provider:identity_realm(R) =:= Realm andalso
                lists:any(
                    fun(PeerId) ->
                        maps:get(up, maps:get(PeerId, Peers, #{up => false}))
                    end,
                    route_peer_ids(Route)
                )
        end,
        Routes
    ).

route_peer_ids(#{peers := Peers}) ->
    [maps:get(peer_id, Peer) || Peer <- Peers];
route_peer_ids(#{peer_id := PeerId}) ->
    [PeerId].

availability(#{up := Up} = Current, Up, _) -> Current;
availability(Current, Up, Now) -> Current#{up => Up, since => Now}.

evaluate(#{now := Now, grace_end := Grace, config := Config} = State) ->
    {Peers, PeerActions} = evaluate_availability(
        maps:get(peers, State), peer_down, peer, major, Now, Grace, Config
    ),
    {Realms, RealmActions} = evaluate_availability(
        maps:get(realms, State), realm_unreachable, realm, critical, Now, Grace, Config
    ),
    {Duplicates, DuplicateActions} = evaluate_duplicates(maps:get(duplicates, State), Now, Grace),
    {Caps, CapActions} = evaluate_capabilities(maps:get(capabilities, State), Now, Grace),
    {
        State#{peers => Peers, realms => Realms, duplicates => Duplicates, capabilities => Caps},
        PeerActions ++ RealmActions ++ DuplicateActions ++ CapActions
    }.

evaluate_availability(Values, Type, Kind, Severity, Now, Grace, Config) ->
    maps:fold(
        fun(Id, #{up := Up, since := Since, raised := Raised} = Value, {Acc, Actions}) ->
            Delay = maps:get(
                case Up of
                    true -> alarm_clear_debounce_ms;
                    false -> alarm_raise_debounce_ms
                end,
                Config
            ),
            Due = Now >= Grace andalso Now >= Since + Delay,
            Action =
                case {Up, Raised, Due} of
                    {false, false, true} -> {raise, Type, {Kind, Id}, Severity};
                    {true, true, true} -> {clear, Type, {Kind, Id}};
                    _ -> none
                end,
            NewValue =
                case Action of
                    {raise, _, _, _} -> Value#{raised => true};
                    {clear, _, _} -> Value#{raised => false};
                    none -> Value
                end,
            {Acc#{Id => NewValue}, add_action(Action, Actions)}
        end,
        {#{}, []},
        Values
    ).

evaluate_duplicates(Values, Now, Grace) ->
    maps:fold(
        fun(Id, #{until := Until, raised := Raised} = Value, {Acc, Actions}) ->
            if
                Now >= Until ->
                    Action =
                        case Raised of
                            true -> {clear, duplicate_peer_connection, {peer, Id}};
                            false -> none
                        end,
                    {Acc, add_action(Action, Actions)};
                Now >= Grace, not Raised ->
                    {Acc#{Id => Value#{raised => true}}, [
                        {raise, duplicate_peer_connection, {peer, Id}, minor} | Actions
                    ]};
                true ->
                    {Acc#{Id => Value}, Actions}
            end
        end,
        {#{}, []},
        Values
    ).

evaluate_capabilities(Values, Now, Grace) ->
    maps:fold(
        fun(Id, #{failed := Failed, raised := Raised} = Value, {Acc, Actions}) ->
            case {Failed, Raised, Now >= Grace} of
                {true, false, true} ->
                    {Acc#{Id => Value#{raised => true}}, [
                        {raise, capabilities_exchange_failed, {peer, Id}, major} | Actions
                    ]};
                {false, true, true} ->
                    {Acc, [{clear, capabilities_exchange_failed, {peer, Id}} | Actions]};
                {false, false, _} ->
                    {Acc, Actions};
                _ ->
                    {Acc#{Id => Value}, Actions}
            end
        end,
        {#{}, []},
        Values
    ).

add_action(none, Actions) -> Actions;
add_action(Action, Actions) -> [Action | Actions].
