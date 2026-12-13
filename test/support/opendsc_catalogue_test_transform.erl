-module(opendsc_catalogue_test_transform).
-export([parse_transform/2]).

parse_transform(Forms, _Options) ->
    {attribute, _, module, Module} = lists:keyfind(module, 3, Forms),
    case is_standalone_suite(Forms, Module) of
        true -> lists:flatmap(fun(Form) -> transform(Form, Module) end, Forms);
        false -> Forms
    end.

is_standalone_suite(Forms, Module) ->
    {attribute, _, file, {Path, _}} = lists:keyfind(file, 3, Forms),
    Parts = filename:split(Path),
    lists:suffix("_tests", atom_to_list(Module)) andalso
        lists:any(
            fun(Directory) -> contains_pair(Parts, "test", Directory) end,
            [
                "alarms",
                "logging",
                "config",
                "diameter",
                "peer",
                "routing",
                "transport",
                "observability",
                "lifecycle"
            ]
        ).

contains_pair([First, Second | _], First, Second) -> true;
contains_pair([_ | Rest], First, Second) -> contains_pair(Rest, First, Second);
contains_pair([], _, _) -> false.

transform({function, Line, stdout_probe, 0, Clauses}, opendsc_alarm_log_tests) ->
    Call = remote_call(Line, probe, []),
    [{function, Line, stdout_probe, 0, [prepend(Call, Clause) || Clause <- Clauses]}];
transform({function, Line, child_case, 2, Clauses}, opendsc_audit_tests) ->
    Call = remote_call(Line, probe, []),
    [{function, Line, child_case, 2, [prepend(Call, Clause) || Clause <- Clauses]}];
transform({function, Line, Name, 0, Clauses} = Form, Module) ->
    case test_kind(atom_to_list(Name)) of
        none ->
            [Form];
        Kind ->
            Original = list_to_atom(atom_to_list(Name) ++ "__catalogue_original"),
            Fun = {'fun', Line, {function, Original, 0}},
            Call = remote_call(Line, Kind, [{atom, Line, Module}, Fun]),
            Wrapper = {function, Line, Name, 0, [{clause, Line, [], [], [Call]}]},
            [Wrapper, {function, Line, Original, 0, Clauses}]
    end;
transform(Form, _) ->
    [Form].

prepend(Call, {clause, Line, Args, Guards, Body}) ->
    {clause, Line, Args, Guards, [Call | Body]}.

remote_call(Line, Function, Args) ->
    {call, Line,
        {remote, Line, {atom, Line, opendsc_catalogue_test_bootstrap}, {atom, Line, Function}},
        Args}.

test_kind(Name) ->
    case {lists:suffix("_test_", Name), lists:suffix("_test", Name)} of
        {true, _} -> generator;
        {false, true} -> run;
        _ -> none
    end.
