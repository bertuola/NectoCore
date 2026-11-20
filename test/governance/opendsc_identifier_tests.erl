-module(opendsc_identifier_tests).
-include_lib("eunit/include/eunit.hrl").

production_identifier_confusion_test_() ->
    {timeout, 60, fun production_identifier_confusion/0}.

production_identifier_confusion() ->
    Host = <<"Node.Example.Net">>,
    Realm = <<"EXAMPLE.NET">>,
    ?assertEqual(Host, opendsc_config:diameter_host(Host)),
    ?assertEqual(Realm, opendsc_config:diameter_realm(Realm)),
    ?assertEqual(<<"node.example.net">>, opendsc_config:identity_host(Host)),
    ?assertEqual(<<"example.net">>, opendsc_config:identity_realm(Realm)),
    Root = temporary_root(),
    try
        Source = filename:join(Root, "identifier_confusion.erl"),
        Beam = filename:join(Root, "identifier_confusion.beam"),
        ok = filelib:ensure_dir(Source),
        {ok, _} = file:copy(fixture(), Source),
        {ok, identifier_confusion, Binary} = compile:file(Source, [binary, debug_info]),
        ok = file:write_file(Beam, Binary),
        Ebin = filename:join([base_dir(), "test", "lib", "opendsc", "ebin"]),
        AppBeams = filelib:wildcard(filename:join(Ebin, "*.beam")),
        ?assert(AppBeams =/= []),
        PLT = filename:join([base_dir(), "default", "rebar3_29.1.2_plt"]),
        ?assert(filelib:is_regular(PLT)),
        Warnings = dialyzer:run([
            {files, AppBeams ++ [Beam]},
            {plts, [PLT]},
            {get_warnings, true}
        ]),
        Confusions = lists:sort([
            Function
         || {warn_contract_types, _, {invalid_contract, [identifier_confusion, Function | _]}} <-
                Warnings
        ]),
        ?assertEqual([peer_id_as_host, realm_as_host], Confusions)
    after
        remove_tree(Root),
        ?assertNot(filelib:is_dir(Root))
    end.

fixture() ->
    filename:absname("test/fixtures/quality/identifier_confusion.erl.src").

temporary_root() ->
    filename:absname(
        filename:join([
            base_dir(),
            "identifier-regressions",
            os:getpid() ++ "-" ++ integer_to_list(erlang:unique_integer([positive]))
        ])
    ).

base_dir() ->
    case os:getenv("REBAR_BASE_DIR") of
        false -> "_build";
        Value -> Value
    end.

remove_tree(Path) ->
    case file:list_dir(Path) of
        {ok, Names} ->
            lists:foreach(
                fun(Name) ->
                    Child = filename:join(Path, Name),
                    case filelib:is_dir(Child) of
                        true -> remove_tree(Child);
                        false -> ok = file:delete(Child)
                    end
                end,
                Names
            ),
            ok = file:del_dir(Path);
        {error, enoent} ->
            ok
    end.
