-module(opendsc_docs_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").

-export([all/0, module_docs/1, configuration_docs/1, module_references/1, checker_controls/1]).

all() ->
    [checker_controls, module_docs, configuration_docs, module_references].

checker_controls(Config) ->
    ?assert(product_source("apps/core/necto_core/src/alarms/necto_alarm.erl")),
    ?assertNot(product_source("apps/core/necto_core/test/alarms/example.erl")),
    ?assertNot(product_source("apps/stacks/necto_diameter/src/generated/dict/example.erl")),
    ?assert(product_source("/work/apps/repo/apps/nf/opendsc/src/config/example.erl")),
    ?assert(product_source("apps/nf/opendsc/src/config/generated/example.erl")),
    ?assertEqual([<<"known">>], configuration_keys(<<"## Configuration\n| known | value |\n">>)),
    ?assertEqual([], missing_keys([<<"known">>], [<<"known">>])),
    ?assertEqual([], missing_keys([<<"origin_host">>], [<<"global.origin_host">>])),
    ?assertEqual([<<"missing">>], missing_keys([<<"missing">>], [<<"known">>])),
    ?assertNot(bootstrap_variable({var, 1, 'BootstrapRecord'})),
    ?assertEqual(
        [<<"lists">>, <<"necto_missing">>, <<"opendsc_config">>],
        module_mentions(<<"`opendsc_config`, `necto_missing` and lists:map/2">>)
    ),
    ?assertEqual(
        [{dynamic, 2}, {key, <<"config_provider">>}],
        environment_reads([
            {call, 1, {remote, 1, {atom, 1, application}, {atom, 1, get_env}}, [
                {atom, 1, necto_core}, {atom, 1, config_provider}
            ]},
            {call, 2, {remote, 2, {atom, 2, application}, {atom, 2, get_env}}, [
                {atom, 2, opendsc}, {var, 2, 'Key'}
            ]}
        ])
    ),
    ?assertEqual(
        [<<"configured">>, <<"unlisted">>],
        bootstrap_reads(
            [
                {call, 1, {remote, 1, {atom, 1, maps}, {atom, 1, get}}, [
                    {atom, 1, configured}, {var, 1, 'Settings'}
                ]},
                {call, 2, {remote, 2, {atom, 2, maps}, {atom, 2, get}}, [
                    {atom, 2, unlisted}, {var, 2, 'Bootstrap'}
                ]}
            ],
            [<<"configured">>]
        )
    ),
    scope_controls(Config).

scope_controls(Config) ->
    Root = filename:join(?config(priv_dir, Config), "scope_fixture"),
    Files = [
        "core/ordinary/src/ordinary.erl",
        "nf/mix_project/mix.exs",
        "nf/mix_project/src/ignored.erl",
        "nf/hybrid/mix.exs",
        "nf/hybrid/src/hybrid.app.src",
        "nf/hybrid/src/hybrid.erl",
        "core/ordinary/_build/ignored.erl",
        "core/ordinary/src/deps/ignored.erl",
        "core/ordinary/test/tmp/ignored.erl"
    ],
    lists:foreach(
        fun(Relative) ->
            Path = filename:join(Root, Relative),
            ok = filelib:ensure_dir(Path),
            ok = file:write_file(Path, <<>>)
        end,
        Files
    ),
    ?assertEqual(
        lists:sort([
            filename:join(Root, "core/ordinary/src/ordinary.erl"),
            filename:join(Root, "nf/hybrid/src/hybrid.erl")
        ]),
        lists:sort(source_paths(Root))
    ).

module_docs(_Config) ->
    Missing = [
        Path
     || {Path, Forms} <- sources(),
        product_source(Path),
        module_doc(Forms) =:= <<>>
    ],
    report(missing_module_documentation, Missing).

product_source(Path) ->
    product_source_parts(filename:split(Path)).

product_source_parts(["apps", _Layer, _Application, "src", "generated" | _]) ->
    false;
product_source_parts(["apps", _Layer, _Application, "src" | _]) ->
    true;
product_source_parts([_ | Rest]) ->
    product_source_parts(Rest);
product_source_parts([]) ->
    false.

configuration_docs(_Config) ->
    {module, opendsc_config} = code:ensure_loaded(opendsc_config),
    Bootstrap = lists:usort([
        atom_to_binary(Key)
     || #{source := bootstrap, parameter := Key} <- opendsc_config:schema(),
        is_atom(Key)
    ]),
    Problems = lists:append([
        configuration_problems(Path, Forms, Bootstrap)
     || {Path, Forms} <- sources()
    ]),
    report(configuration_documentation, Problems).

module_references(_Config) ->
    Sources = sources(),
    Modules = lists:usort([
        atom_to_binary(Module)
     || {_Path, Forms} <- Sources,
        {attribute, _, module, Module} <- Forms,
        is_atom(Module)
    ]),
    Missing = lists:usort([
        {Path, Name}
     || {Path, Forms} <- Sources,
        Text <- documentation(Forms),
        Name <- module_mentions(Text),
        not lists:member(Name, Modules),
        code:where_is_file(binary_to_list(Name) ++ ".beam") =:= non_existing,
        code:where_is_file(binary_to_list(Name) ++ ".app") =:= non_existing
    ]),
    report(unknown_documented_modules, Missing).

configuration_problems(Path, Forms, Bootstrap) ->
    Nodes = syntax_nodes(Forms),
    Environment = environment_reads(Nodes),
    Keys = lists:usort(
        [Key || {key, Key} <- Environment] ++ bootstrap_reads(Nodes, Bootstrap)
    ),
    Dynamic = [Line || {dynamic, Line} <- Environment],
    case Dynamic of
        [] -> ok;
        _ -> ct:pal("Could not resolve dynamic environment reads in ~s:~w", [Path, Dynamic])
    end,
    [{Path, Key} || Key <- missing_keys(Keys, configuration_keys(module_doc(Forms)))].

environment_reads(Nodes) ->
    lists:usort(
        lists:filtermap(
            fun
                ({call, Line, {remote, _, {atom, _, application}, {atom, _, get_env}}, Args}) ->
                    Key =
                        case Args of
                            [One] -> One;
                            [_, Two | _] -> Two;
                            _ -> dynamic
                        end,
                    case Key of
                        {atom, _, Value} -> {true, {key, atom_to_binary(Value)}};
                        _ -> {true, {dynamic, erl_anno:line(Line)}}
                    end;
                ({call, Line, {remote, _, {atom, _, application}, {atom, _, get_all_env}}, _}) ->
                    {true, {dynamic, erl_anno:line(Line)}};
                (_) ->
                    false
            end,
            Nodes
        )
    ).

bootstrap_reads(Nodes, Bootstrap) ->
    lists:usort([
        Key
     || Node <- Nodes,
        Key <- field_read(Node),
        lists:member(Key, Bootstrap) orelse reads_bootstrap_variable(Node)
    ]).

reads_bootstrap_variable(
    {call, _, {remote, _, {atom, _, maps}, {atom, _, Function}}, [_, Variable | _]}
) when Function =:= get; Function =:= find; Function =:= is_key; Function =:= with ->
    bootstrap_variable(Variable);
reads_bootstrap_variable(_) ->
    false.

bootstrap_variable({var, _, Name}) ->
    re:run(atom_to_list(Name), "^Bootstrap[0-9]*$", [{capture, none}]) =:= match;
bootstrap_variable(_) ->
    false.

field_read({call, _, {remote, _, {atom, _, maps}, {atom, _, Function}}, [Key, _ | _]}) when
    Function =:= get; Function =:= find; Function =:= is_key
->
    literal_key(Key);
field_read({call, _, {remote, _, {atom, _, maps}, {atom, _, with}}, [Keys, _]}) ->
    literal_list(Keys);
field_read({call, _, {atom, _, required}, [Key, _ | _]}) ->
    literal_key(Key);
field_read({map_field_exact, _, Key, _}) ->
    literal_key(Key);
field_read(_) ->
    [].

literal_key({atom, _, Value}) ->
    [atom_to_binary(Value)];
literal_key({bin, _, [{bin_element, _, {string, _, Value}, default, default}]}) ->
    [unicode:characters_to_binary(Value)];
literal_key(_) ->
    [].

literal_list({cons, _, Head, Tail}) ->
    literal_key(Head) ++ literal_list(Tail);
literal_list(_) ->
    [].

configuration_keys(Doc) ->
    case binary:split(Doc, <<"## Configuration">>) of
        [_, Rest] ->
            Section = hd(binary:split(Rest, <<"\n## ">>)),
            [
                string:trim(Key)
             || Line <- binary:split(Section, <<"\n">>, [global]),
                [<<>>, Key | _] <- [binary:split(string:trim(Line), <<"|">>, [global])]
            ];
        _ ->
            []
    end.

missing_keys(Keys, Documented) ->
    [
        Key
     || Key <- Keys,
        not lists:any(
            fun(DocumentedKey) ->
                DocumentedKey =:= Key orelse
                    lists:last(binary:split(DocumentedKey, <<".">>, [global])) =:= Key
            end,
            Documented
        )
    ].

module_mentions(Text) ->
    Patterns = [
        <<"`((?:necto|opendsc)_[a-zA-Z0-9_]+)`">>,
        <<"\\b([a-z][a-zA-Z0-9_]*):[a-z][a-zA-Z0-9_]*(?:/[0-9]+|\\()">>,
        <<"\\]\\(m:([a-z][a-zA-Z0-9_]*)\\)">>
    ],
    lists:usort(
        lists:append([
            case re:run(Text, Pattern, [global, {capture, [1], binary}]) of
                {match, Matches} -> [Name || [Name] <- Matches];
                nomatch -> []
            end
         || Pattern <- Patterns
        ])
    ).

module_doc(Forms) ->
    case [Text || {attribute, _, moduledoc, Text} <- Forms, is_list(Text) orelse is_binary(Text)] of
        [Text | _] -> unicode:characters_to_binary(Text);
        [] -> <<>>
    end.

documentation(Forms) ->
    [
        unicode:characters_to_binary(Text)
     || {attribute, _, Kind, Text} <- Forms,
        Kind =:= doc orelse Kind =:= moduledoc,
        is_list(Text) orelse is_binary(Text)
    ].

syntax_nodes(Term) when is_tuple(Term) ->
    [Term | lists:append([syntax_nodes(Element) || Element <- tuple_to_list(Term)])];
syntax_nodes([Head | Tail]) ->
    syntax_nodes(Head) ++ syntax_nodes(Tail);
syntax_nodes(_) ->
    [].

sources() ->
    Root = opendsc_config_test_support:repository_root(),
    Paths = lists:sort(source_paths(filename:join(Root, "apps"))),
    [
        begin
            {ok, Syntax} = epp_dodger:parse_file(Path),
            {filename:absname(Path), [revert_form(Form) || Form <- Syntax]}
        end
     || Path <- Paths
    ].

source_paths(Dir) ->
    case
        filelib:is_regular(filename:join(Dir, "mix.exs")) andalso
            filelib:wildcard(filename:join([Dir, "src", "*.app.src"])) =:= []
    of
        true ->
            %% Mix projects are documented and checked from C1
            [];
        false ->
            case file:list_dir(Dir) of
                {ok, Names} ->
                    lists:flatmap(
                        fun(Name) -> source_entry(Dir, Name) end,
                        Names
                    );
                {error, _} ->
                    []
            end
    end.

source_entry(_Dir, Name) when Name =:= "_build"; Name =:= "deps"; Name =:= "tmp" ->
    [];
source_entry(Dir, Name) ->
    Path = filename:join(Dir, Name),
    case filelib:is_dir(Path) of
        true ->
            source_paths(Path);
        false ->
            case filename:extension(Name) of
                ".erl" -> [Path];
                _ -> []
            end
    end.

revert_form(Form) ->
    try
        erl_syntax:revert(Form)
    catch
        error:badarg -> Form;
        error:{badarg, _} -> Form
    end.

report(_Kind, []) ->
    ok;
report(Kind, Problems) ->
    ct:fail({Kind, Problems}).
