#!/usr/bin/env escript
%%! -noshell
%% Run from the repository root after `rebar3 as test compile`.
-mode(compile).

main([]) ->
    Files = lists:sort(filelib:wildcard("test/**/*.erl")),
    true = Files =/= [],
    Owners = owners(),
    TestModules = test_modules(Files, Owners),
    {ok, _} = xref:start(test_classifier),
    ok = xref:set_default(test_classifier, [{warnings, false}, {verbose, false}]),
    lists:foreach(fun add_beam/1, Files),
    {ok, Edges} = xref:q(test_classifier, "ME"),
    stopped = xref:stop(test_classifier),
    Info = maps:from_list([{F, info(F, Owners, TestModules, Edges)} || F <- Files]),
    Initial = maps:map(fun(_, I) -> direct(I) end, Info),
    Result = resolve(Info, TestModules, Initial),
    Rows = [
        [F, "\t", atom_to_list(Dest), "\t", reason(Dest, Reason), "\n"]
     || F <- Files, {Dest, Reason} <- [maps:get(F, Result)]
    ],
    ok = file:write_file(
        "docs/inputs/m2-8-test-map.tsv",
        ["file\tdestination\treason\n", Rows]
    ),
    [
        io:format("~s\t~B~n", [D, length([ok || {D1, _} <- maps:values(Result), D1 =:= D])])
     || D <- [core, log, stack, root]
    ],
    ok;
main(_) ->
    io:format(standard_error, "Usage: scripts/classify_tests.escript~n", []),
    halt(1).

owners() ->
    Specs = [
        {"necto_log", log},
        {"necto_core", core},
        {"necto_diameter", stack},
        {"opendsc", root},
        {"opendsc_diameter", root}
    ],
    Project = lists:foldl(
        fun({App, Dest}, Acc) ->
            Beams = filelib:wildcard("_build/test/lib/" ++ App ++ "/ebin/*.beam"),
            true = Beams =/= [],
            lists:foldl(
                fun(B, M) ->
                    Name = filename:basename(B, ".beam"),
                    Owner =
                        case lists:prefix("opendsc", Name) of
                            true -> root;
                            false -> Dest
                        end,
                    M#{list_to_atom(Name) => Owner}
                end,
                Acc#{list_to_atom(App) => Dest},
                Beams
            )
        end,
        #{},
        Specs
    ),
    Synthetic =
        filelib:wildcard("test_apps/*/src/**/*.erl") ++
            filelib:wildcard("test_apps/*/src/*.app.src"),
    lists:foldl(
        fun(Path, Acc) ->
            Name =
                case filename:extension(Path) of
                    ".erl" -> filename:basename(Path, ".erl");
                    ".src" -> filename:basename(Path, ".app.src")
                end,
            Acc#{list_to_atom(Name) => root}
        end,
        Project,
        Synthetic
    ).

test_modules(Files, Owners) ->
    lists:foldl(
        fun(F, Acc) ->
            %% Fixture copies can intentionally duplicate production modules.
            M = list_to_atom(filename:basename(F, ".erl")),
            case lists:prefix("test/fixtures/", F) andalso maps:is_key(M, Owners) of
                true ->
                    Acc;
                false ->
                    case maps:is_key(M, Acc) of
                        true -> error({duplicate_test_module, M});
                        false -> Acc#{M => F}
                    end
            end
        end,
        #{},
        Files
    ).

add_beam(F) ->
    Beam = filename:join("_build/test/extras", filename:rootname(F) ++ ".beam"),
    case filelib:is_regular(Beam) of
        true ->
            case xref:add_module(test_classifier, Beam) of
                {ok, _} -> ok;
                Error -> error({xref, F, Error})
            end;
        false ->
            case lists:prefix("test/fixtures/", F) of
                true -> ok;
                false -> error({missing_test_beam, F, 'run rebar3 as test compile'})
            end
    end.

info(F, Owners, Tests, Edges) ->
    Mod = list_to_atom(filename:basename(F, ".erl")),
    {ok, Source} = file:read_file(F),
    {ok, Tokens, _} = erl_scan:string(unicode:characters_to_list(Source)),
    Atoms = [A || {atom, _, A} <- Tokens, A =/= Mod],
    Calls = [To || {From, To} <- Edges, From =:= Mod, To =/= Mod],
    References = lists:uniq(Atoms ++ Calls),
    Deps = [maps:get(M, Tests) || M <- References, maps:is_key(M, Tests)],
    Modules = [
        {maps:get(M, Owners), atom_to_list(M)}
     || M <- References, maps:is_key(M, Owners), not maps:is_key(M, Tests)
    ],
    Special = special(F, Tokens, Source),
    #{
        deps => lists:usort(Deps),
        constraints => Modules ++ Special,
        support => is_support(F)
    }.

special(F, Tokens, Source) ->
    Fixed =
        case filename:split(F) of
            ["test", "fixtures" | _] -> [{root, "test/fixtures"}];
            ["test", "governance" | _] -> [{root, "governance"}];
            ["test", "fuzz" | _] -> [{root, "fuzz"}];
            _ -> []
        end,
    Data =
        case
            lists:any(
                fun(T) ->
                    element(1, T) =:= atom andalso
                        element(3, T) =:= data_dir
                end,
                Tokens
            )
        of
            true -> [{root, "data_dir"}];
            false -> []
        end,
    Name = filename:basename(F, ".erl"),
    Peer =
        case lists:suffix("_peer", Name) of
            true -> [{root, "synthetic peer " ++ Name}];
            false -> []
        end,
    Fuzz =
        case string:find(Name, "_fuzz") of
            nomatch -> [];
            _ -> [{root, "fuzz"}]
        end,
    %% Root-relative test/fixtures paths survive a move. Other fixture-relative
    %% paths depend on the suite's location and need investigation.
    Fixture =
        case
            lists:any(fun fixture_relative/1, Tokens) orelse
                re:run(Source, <<
                    "filename\\s*:\\s*join\\s*\\(\\s*"
                    "(?:\\[\\s*)?\"(?:\\.\\./)?fixtures\""
                >>) =/=
                    nomatch
        of
            true -> [{root, "relative fixture path"}];
            false -> []
        end,
    Fixed ++ Data ++ Peer ++ Fuzz ++ Fixture ++ headers(F, Tokens).

fixture_relative({string, _, S}) ->
    not lists:prefix("test/fixtures", S) andalso
        filename:pathtype(S) =/= absolute andalso
        (lists:prefix("fixtures/", S) orelse lists:prefix("../fixtures/", S) orelse
            string:find(S, "test/fixtures") =/= nomatch);
fixture_relative(_) ->
    false.

headers(F, [{'-', _}, {atom, _, Kind}, {'(', _}, {string, _, H} | Rest]) when
    Kind =:= include; Kind =:= include_lib
->
    header(F, Kind, H) ++ headers(F, Rest);
headers(F, [_ | Rest]) ->
    headers(F, Rest);
headers(_, []) ->
    [].

header(F, Kind, H) ->
    App = hd(filename:split(H)),
    ProjectApps = ["necto_core", "necto_log", "necto_diameter", "opendsc", "opendsc_diameter"],
    ExternalLib =
        Kind =:= include_lib andalso not lists:member(App, ProjectApps) andalso
            (filelib:is_dir(filename:join("_build/test/lib", App)) orelse
                code:lib_dir(list_to_atom(App)) =/= {error, bad_name}),
    Candidates = lists:usort(
        [
            P
         || P <-
                [filename:join(filename:dirname(F), H), H] ++
                    filelib:wildcard("apps/**/" ++ filename:basename(H)) ++
                    filelib:wildcard("test/**/" ++ filename:basename(H)) ++
                    filelib:wildcard("scripts/" ++ filename:basename(H)),
            filelib:is_regular(P),
            not ExternalLib,
            Kind =/= include_lib orelse not lists:member(App, ProjectApps) orelse
                lists:member(App, filename:split(P))
        ]
    ),
    [{header_owner(P), "include " ++ H} || P <- Candidates].

header_owner(P) ->
    case filename:split(filename:absname(P)) of
        Parts ->
            case
                lists:dropwhile(
                    fun(X) ->
                        X =/= "apps" andalso X =/= "test" andalso
                            X =/= "scripts"
                    end,
                    Parts
                )
            of
                ["apps", "core", "necto_log" | _] -> log;
                ["apps", "core" | _] -> core;
                ["apps", "stacks" | _] -> stack;
                _ -> root
            end
    end.

direct(#{constraints := Constraints, support := Support}) ->
    Default =
        case lists:any(fun({D, _}) -> D =:= log end, Constraints) of
            true -> {log, "only core modules"};
            false when Support, Constraints =:= [] -> {log, "only core modules"};
            false -> {core, "only core modules"}
        end,
    choose([Default | Constraints]).

rank(log) -> 0;
rank(core) -> 1;
rank(stack) -> 2;
rank(root) -> 3.

reason(core, _) -> "only core modules";
reason(_, Reason) -> Reason.

choose(Items) ->
    lists:foldl(
        fun({D, _} = Item, {Best, _} = Acc) ->
            case rank(D) > rank(Best) of
                true -> Item;
                false -> Acc
            end
        end,
        hd(Items),
        tl(Items)
    ).

resolve(Info, Tests, Current) ->
    Stable = forward(Info, Current),
    Next = maps:map(
        fun(F, _) ->
            choose([maps:get(F, Stable) | support_users(F, Info, Stable, Tests)])
        end,
        Info
    ),
    case Next =:= Current of
        true -> Next;
        false -> resolve(Info, Tests, Next)
    end.

forward(Info, Current) ->
    Next = maps:map(
        fun(F, I) ->
            choose([
                maps:get(F, Current)
                | [maps:get(D, Current) || D <- maps:get(deps, I)]
            ])
        end,
        Info
    ),
    case Next =:= Current of
        true -> Next;
        false -> forward(Info, Next)
    end.

support_users(F, Info, Current, Tests) ->
    case is_support(F) of
        false ->
            [];
        true ->
            Users = [
                U
             || {U, I} <- maps:to_list(Info),
                not is_support(U),
                reaches(F, maps:get(deps, I), Info, #{})
            ],
            Dests = lists:usort([element(1, maps:get(U, Current)) || U <- Users]),
            case Dests of
                [] ->
                    [
                        {root,
                            "unused support " ++
                                atom_to_list(module_for_file(F, Tests))}
                    ];
                [_] ->
                    [maps:get(hd(lists:sort(Users)), Current)];
                _ ->
                    [
                        {root,
                            "shared support " ++
                                atom_to_list(module_for_file(F, Tests))}
                    ]
            end
    end.

is_support(F) ->
    Base = filename:basename(F, ".erl"),
    not (lists:suffix("_tests", Base) orelse lists:suffix("_SUITE", Base)).

module_for_file(F, Tests) ->
    case [M || {M, P} <- maps:to_list(Tests), P =:= F] of
        [M] -> M;
        [] -> list_to_atom(filename:basename(F, ".erl"))
    end.

reaches(_, [], _, _) ->
    false;
reaches(Target, [Target | _], _, _) ->
    true;
reaches(Target, [F | Rest], Info, Seen) ->
    case maps:is_key(F, Seen) of
        true ->
            reaches(Target, Rest, Info, Seen);
        false ->
            reaches(
                Target,
                maps:get(deps, maps:get(F, Info)) ++ Rest,
                Info,
                Seen#{F => true}
            )
    end.
