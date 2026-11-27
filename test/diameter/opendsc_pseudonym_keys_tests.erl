-module(opendsc_pseudonym_keys_tests).
-include_lib("eunit/include/eunit.hrl").

missing_and_invalid_key_test() ->
    ?assertEqual(
        {error, missing_key_file},
        opendsc_pseudonym_keys:validate_key(
            <<"k1">>,
            <<"/definitely/missing/opendsc-f14-key">>
        )
    ),
    Dir = filename:join(
        "/tmp",
        "opendsc-f14-" ++ integer_to_list(erlang:unique_integer([positive]))
    ),
    ok = filelib:ensure_dir(filename:join(Dir, "key")),
    ok = file:change_mode(Dir, 8#700),
    Path = filename:join(Dir, "key"),
    ok = file:write_file(Path, <<"short">>),
    ok = file:change_mode(Path, 8#600),
    ?assertEqual(
        {error, invalid_key_length},
        opendsc_pseudonym_keys:validate_key(<<"k1">>, Path)
    ),
    ok = file:change_mode(Path, 8#644),
    ?assertEqual(
        {error, unsafe_key_permissions},
        opendsc_pseudonym_keys:validate_key(<<"k1">>, Path)
    ),
    ok = file:write_file(Path, <<0:256>>),
    ok = file:change_mode(Path, 8#600),
    ok = file:change_mode(Path, 8#400),
    ?assertEqual(
        {error, unsafe_key_permissions},
        opendsc_pseudonym_keys:validate_key(<<"k1">>, Path)
    ),
    ok = file:change_mode(Path, 8#600),
    ok = file:change_mode(Dir, 8#500),
    ?assertEqual(
        {error, unsafe_key_directory_permissions},
        opendsc_pseudonym_keys:validate_key(<<"k1">>, Path)
    ),
    ok = file:change_mode(Dir, 8#700),
    ok = file:del_dir_r(Dir).

rotation_and_lookup_test() ->
    Ring = #{
        active_key_id => <<"k1">>,
        keys => #{<<"k1">> => crypto:strong_rand_bytes(32)}
    },
    ?assertMatch({ok, <<"k1">>, _}, opendsc_pseudonym_keys:active_key(Ring)),
    Key2 = crypto:strong_rand_bytes(32),
    Ring2 = Ring#{keys => (maps:get(keys, Ring))#{<<"k2">> => Key2}},
    {ok, Rotated} = opendsc_pseudonym_keys:rotate(Ring2, <<"k2">>),
    ?assertMatch(
        {ok, <<"k2">>, _},
        opendsc_pseudonym_keys:active_key(Rotated)
    ),
    ?assertEqual(
        {ok, Key2},
        opendsc_pseudonym_keys:lookup_key(Rotated, <<"k2">>)
    ).

startup_loads_active_and_retained_key_files_test() ->
    Dir = filename:join(
        "/tmp",
        "opendsc-f14-ring-" ++ integer_to_list(erlang:unique_integer([positive]))
    ),
    ok = filelib:ensure_dir(filename:join(Dir, "placeholder")),
    ok = file:change_mode(Dir, 8#700),
    ActivePath = filename:join(Dir, "active.key"),
    RetainedPath = filename:join(Dir, "retained.key"),
    ActiveKey = crypto:strong_rand_bytes(32),
    RetainedKey = crypto:strong_rand_bytes(32),
    ok = file:write_file(ActivePath, ActiveKey),
    ok = file:change_mode(ActivePath, 8#600),
    ok = file:write_file(RetainedPath, RetainedKey),
    ok = file:change_mode(RetainedPath, 8#600),
    PersistentKey = {opendsc, pseudonym_key_ring},
    PreviousRing = persistent_term:get(PersistentKey, undefined),
    try
        ?assertMatch(
            {ok, #{version := 1, ring := #{active_key_id := <<"k2">>}}},
            opendsc_pseudonym_keys:init(#{
                pseudonym_active_key_id => <<"k2">>,
                pseudonym_key_file => list_to_binary(ActivePath),
                pseudonym_key_files => #{
                    <<"k1">> => list_to_binary(RetainedPath),
                    <<"k2">> => list_to_binary(ActivePath)
                }
            })
        ),
        {ok, Ring} = opendsc_pseudonym_keys:current_ring(),
        ?assertEqual({ok, ActiveKey}, opendsc_pseudonym_keys:lookup_key(Ring, <<"k2">>)),
        ?assertEqual({ok, RetainedKey}, opendsc_pseudonym_keys:lookup_key(Ring, <<"k1">>))
    after
        case PreviousRing of
            undefined -> persistent_term:erase(PersistentKey);
            _ -> persistent_term:put(PersistentKey, PreviousRing)
        end,
        ok = file:del_dir_r(Dir)
    end.

supervised_missing_key_stops_visibly_test() ->
    Dir = filename:join([
        "/tmp",
        "opendsc-f14-missing-" ++
            integer_to_list(erlang:unique_integer([positive]))
    ]),
    Missing = list_to_binary(filename:join(Dir, "missing.key")),
    ?assertMatch(
        {stop, {pseudonym_key_invalid, missing_key_file}},
        opendsc_pseudonym_keys:init(#{
            pseudonym_key_file => Missing,
            pseudonym_active_key_id => <<"k1">>
        })
    ).

topology_hiding_key_requirement_test() ->
    Disabled = #{topology_hiding => #{partners => #{}}},
    Enabled = #{
        topology_hiding => #{
            partners => #{
                <<"partner-a">> => #{
                    applications => #{
                        16777251 => #{ingress => true, egress => false}
                    }
                }
            }
        }
    },
    Unsupported = #{
        topology_hiding => #{
            partners => #{
                <<"partner-a">> => #{
                    applications => #{
                        16777252 => #{ingress => true, egress => false}
                    }
                }
            }
        }
    },
    ?assertNot(opendsc_pseudonym_keys:test_topology_hiding_enabled(Disabled)),
    ?assert(opendsc_pseudonym_keys:test_topology_hiding_enabled(Enabled)),
    ?assertNot(opendsc_pseudonym_keys:test_topology_hiding_enabled(Unsupported)).

startup_requires_a_key_when_topology_hiding_is_enabled_test() ->
    Operational = #{
        topology_hiding => #{
            partners => #{
                <<"partner-a">> => #{
                    applications => #{
                        16777251 => #{ingress => true, egress => false}
                    }
                }
            }
        }
    },
    with_config_snapshot(Operational, fun() ->
        ?assertEqual(
            {stop, pseudonym_key_ring_required},
            opendsc_pseudonym_keys:init(#{})
        )
    end).

startup_allows_no_key_when_topology_hiding_is_disabled_test() ->
    Operational = #{topology_hiding => #{partners => #{}}},
    with_config_snapshot(Operational, fun() ->
        ?assertEqual(
            {ok, #{version => 1, ring => undefined}},
            opendsc_pseudonym_keys:init(#{})
        ),
        ?assertEqual(ok, opendsc_pseudonym_keys:validate_configuration())
    end).

startup_defers_policy_check_until_configuration_is_ready_test() ->
    with_config_not_ready(fun() ->
        ?assertEqual(
            {ok, #{version => 1, ring => undefined}},
            opendsc_pseudonym_keys:init(#{})
        ),
        ?assertEqual(
            {error, {topology_policy_unavailable, not_ready}},
            opendsc_pseudonym_keys:validate_configuration()
        )
    end).

startup_requires_a_key_after_configuration_commit_test() ->
    Operational = #{
        topology_hiding => #{
            partners => #{
                <<"partner-a">> => #{
                    applications => #{
                        16777251 => #{ingress => true, egress => false}
                    }
                }
            }
        }
    },
    with_config_snapshot(Operational, fun() ->
        ?assertEqual(
            {error, pseudonym_key_ring_required},
            opendsc_pseudonym_keys:validate_configuration()
        )
    end).

versioned_key_state_converts_legacy_state_test() ->
    ?assertEqual(
        {ok, #{version => 1, ring => undefined}},
        opendsc_pseudonym_keys:code_change(old, #{}, undefined)
    ),
    Ring = #{active_key_id => <<"k1">>, keys => #{<<"k1">> => <<0:256>>}},
    ?assertEqual(
        {ok, #{version => 1, ring => Ring}},
        opendsc_pseudonym_keys:code_change(old, Ring, undefined)
    ).

with_config_snapshot(Operational, Fun) ->
    ?assertEqual(undefined, whereis(opendsc_config)),
    Key = {opendsc, pseudonym_key_ring},
    PreviousRing = persistent_term:get(Key, undefined),
    Parent = self(),
    Pid = spawn(fun() ->
        true = register(opendsc_config, self()),
        Parent ! {config_ready, self()},
        config_snapshot_loop(Operational)
    end),
    receive
        {config_ready, Pid} -> ok
    after 1000 ->
        erlang:error(config_snapshot_test_server_not_ready)
    end,
    try
        Fun()
    after
        Pid ! stop,
        case PreviousRing of
            undefined -> persistent_term:erase(Key);
            _ -> persistent_term:put(Key, PreviousRing)
        end
    end.

with_config_not_ready(Fun) ->
    ?assertEqual(undefined, whereis(opendsc_config)),
    Key = {opendsc, pseudonym_key_ring},
    PreviousRing = persistent_term:get(Key, undefined),
    Parent = self(),
    Pid = spawn(fun() ->
        true = register(opendsc_config, self()),
        Parent ! {config_ready, self()},
        config_not_ready_loop()
    end),
    receive
        {config_ready, Pid} -> ok
    after 1000 ->
        erlang:error(config_snapshot_test_server_not_ready)
    end,
    try
        Fun()
    after
        Pid ! stop,
        case PreviousRing of
            undefined -> persistent_term:erase(Key);
            _ -> persistent_term:put(Key, PreviousRing)
        end
    end.

config_snapshot_loop(Operational) ->
    receive
        {'$gen_call', From, snapshot} ->
            gen_server:reply(From, {ok, #{operational => Operational}}),
            config_snapshot_loop(Operational);
        stop ->
            ok
    end.

config_not_ready_loop() ->
    receive
        {'$gen_call', From, snapshot} ->
            gen_server:reply(From, {error, not_ready}),
            config_not_ready_loop();
        stop ->
            ok
    end.
