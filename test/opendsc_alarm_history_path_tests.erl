-module(opendsc_alarm_history_path_tests).
-include_lib("eunit/include/eunit.hrl").

unsupported_platform_is_explicit_test() ->
    case os:type() of
        {unix, linux} ->
            ok;
        _ ->
            ?assertEqual(
                {error, unsupported_platform},
                opendsc_alarm_history_path:validate("absolute-path", "release-path")
            ),
            ?assertMatch(
                {error, #{
                    event := <<"config.bootstrap_invalid">>,
                    setting := alarm_history_path,
                    reason := unsupported_platform
                }},
                opendsc_config:alarm_history(#{alarm_history_path => "/tmp/history"}, "/release")
            )
    end.

linux_path_validation_test_() ->
    case os:type() of
        {unix, linux} -> fun linux_path_validation/0;
        _ -> []
    end.

linux_path_validation() ->
    Base = filename:join(
        "/tmp", "history-path-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16)))
    ),
    Release = filename:join(Base, "release"),
    Outside = filename:join(Base, "private"),
    Alias = filename:join(Base, "release-alias"),
    FileAlias = filename:join(Outside, "history-alias"),
    ReleaseFile = filename:join(Release, "shipped"),
    Hardlink = filename:join(Outside, "history-hardlink"),
    PrivateFile = filename:join(Outside, "history"),
    ok = file:make_dir(Base),
    ok = file:change_mode(Base, 8#700),
    ok = file:make_dir(Release),
    ok = file:make_dir(Outside),
    ok = file:change_mode(Outside, 8#700),
    ok = file:write_file(PrivateFile, <<"corrupt-history">>),
    ok = file:change_mode(PrivateFile, 8#600),
    ok = file:write_file(ReleaseFile, <<"immutable-release-data">>),
    ok = file:make_symlink(Release, Alias),
    ok = file:make_symlink(filename:join(Release, "history"), FileAlias),
    ok = file:make_link(ReleaseFile, Hardlink),
    try
        ?assertEqual(
            ok,
            opendsc_alarm_history_path:validate(filename:join(Outside, "history"), Release)
        ),
        ?assertMatch(
            {error, #{event := <<"config.bootstrap_invalid">>, setting := alarm_history_path}},
            opendsc_config:alarm_history(#{}, Release)
        ),
        ?assertMatch(
            {error, #{setting := alarm_history_path, reason := invalid_path}},
            opendsc_config:alarm_history(#{alarm_history_path => "relative"}, Release)
        ),
        lists:foreach(
            fun(Invalid) ->
                ?assertMatch(
                    {error, #{setting := alarm_history_path, reason := invalid_path}},
                    opendsc_config:alarm_history(#{alarm_history_path => Invalid}, Release)
                )
            end,
            [<<>>, <<"/bad", 255>>, [$/, 0], [$/, 16#D800], [$/, 16#110000], false, 42]
        ),
        ?assertEqual(
            {ok, #{alarm_history_path => PrivateFile, alarm_history_release_root => Release}},
            opendsc_config:alarm_history(#{alarm_history_path => PrivateFile}, Release)
        ),
        ?assertEqual({ok, <<"corrupt-history">>}, file:read_file(PrivateFile)),
        ?assertMatch(
            {error, #{setting := alarm_history_path, reason := invalid_path}},
            opendsc_config:alarm_history(#{alarm_history_path => PrivateFile}, "relative-release")
        ),
        ?assertMatch(
            {error, #{setting := alarm_history_path, reason := inside_release}},
            opendsc_config:alarm_history(
                #{alarm_history_path => filename:join(Release, "history")}, Release
            )
        ),
        ?assertEqual(
            ok,
            opendsc_alarm_history_path:validate(filename:join(Outside, "new-history"), Release)
        ),
        ?assertEqual(
            {error, inside_release},
            opendsc_alarm_history_path:validate(filename:join(Release, "history"), Release)
        ),
        ?assertEqual(
            {error, symlink_path},
            opendsc_alarm_history_path:validate(filename:join(Alias, "history"), Release)
        ),
        ?assertEqual(
            {error, symlink_path},
            opendsc_alarm_history_path:validate(PrivateFile, Alias)
        ),
        ?assertEqual(
            {error, symlink_path},
            opendsc_alarm_history_path:validate(FileAlias, Release)
        ),
        ?assertEqual(
            {error, hardlink_path},
            opendsc_alarm_history_path:validate(Hardlink, Release)
        ),
        ?assertEqual(
            {error, inside_release},
            opendsc_alarm_history_path:validate(filename:join(Outside, "history"), "/")
        ),
        ?assertEqual(
            {error, invalid_path},
            opendsc_alarm_history_path:validate("relative-history", Release)
        ),
        ?assertEqual(
            {error, invalid_path},
            opendsc_alarm_history_path:validate(filename:join([Outside, "..", "history"]), Release)
        ),
        ?assertEqual(
            {error, invalid_path},
            opendsc_alarm_history_path:validate([$/, 16#110000], Release)
        ),
        ok = file:change_mode(Base, 8#777),
        ?assertEqual(
            {error, insecure_ancestor},
            opendsc_alarm_history_path:validate(PrivateFile, Release)
        ),
        ok = file:change_mode(Base, 8#700),
        ok = file:change_mode(Outside, 8#755),
        ?assertMatch(
            {error, #{setting := alarm_history_path, reason := insecure_permissions}},
            opendsc_config:alarm_history(#{alarm_history_path => PrivateFile}, Release)
        ),
        ?assertEqual(
            {error, insecure_permissions},
            opendsc_alarm_history_path:validate(PrivateFile, Release)
        ),
        ok = file:change_mode(Outside, 8#700),
        ok = file:write_file(PrivateFile, <<>>),
        ok = file:change_mode(PrivateFile, 8#644),
        ?assertEqual(
            {error, insecure_permissions},
            opendsc_alarm_history_path:validate(PrivateFile, Release)
        ),
        ok = file:change_mode(PrivateFile, 8#600),
        ?assertEqual(ok, opendsc_alarm_history_path:validate(PrivateFile, Release))
    after
        ok = file:delete(PrivateFile),
        ok = file:delete(FileAlias),
        ok = file:delete(Hardlink),
        ok = file:delete(ReleaseFile),
        ok = file:delete(Alias),
        ok = file:del_dir(Outside),
        ok = file:del_dir(Release),
        ok = file:del_dir(Base)
    end.
