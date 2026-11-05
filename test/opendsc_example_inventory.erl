-module(opendsc_example_inventory).

-export([markdown/1]).

-type example() :: #{
    language := binary(),
    classification := markdown | shell | illustrative | manual,
    reason := binary() | undefined,
    line := pos_integer(),
    source := binary()
}.

-spec markdown(file:filename()) -> {ok, [example()]} | {error, term()}.
markdown(Path) ->
    case file:read_file(Path) of
        {ok, Contents} ->
            Lines = binary:split(Contents, <<"\n">>, [global]),
            scan(Lines, 1, undefined, []);
        {error, Reason} ->
            {error, {read_failed, Path, Reason}}
    end.

scan([], _Line, _Marker, Acc) ->
    {ok, lists:reverse(Acc)};
scan([Line | Rest], Number, Marker, Acc) ->
    case marker(Line) of
        {ok, Class, Reason} ->
            scan(Rest, Number + 1, {Class, Reason}, Acc);
        none ->
            case opening_fence(Line) of
                {ok, Language} ->
                    case take_fence(Rest, Number + 1, []) of
                        {ok, Body, Tail, NextLine} ->
                            case classify(Language, Marker, Number, Body) of
                                {ok, Example} ->
                                    scan(Tail, NextLine, undefined, [Example | Acc]);
                                Error ->
                                    Error
                            end;
                        error ->
                            {error, {unclosed_fence, Number}}
                    end;
                {error, Reason} ->
                    {error, {invalid_fence, Number, Reason}};
                no ->
                    NextMarker =
                        case string:trim(Line) of
                            <<>> -> Marker;
                            _ -> undefined
                        end,
                    scan(Rest, Number + 1, NextMarker, Acc)
            end
    end.

take_fence([], _Line, _Acc) ->
    error;
take_fence([Line | Rest], Number, Acc) ->
    case string:trim(Line) of
        <<"```">> -> {ok, lists:reverse(Acc), Rest, Number + 1};
        _ -> take_fence(Rest, Number + 1, [Line | Acc])
    end.

opening_fence(Line) ->
    case re:run(Line, <<"^\\s*```([A-Za-z0-9_+.-]*)\\s*$">>, [{capture, [1], binary}]) of
        {match, [Language]} when Language =/= <<>> ->
            {ok, string:lowercase(Language)};
        {match, [_]} ->
            {error, missing_language};
        nomatch ->
            no
    end.

marker(Line) ->
    case
        re:run(
            Line,
            <<"^\\s*<!--\\s*example:\\s*(runnable|shell|illustrative|manual)(?:;\\s*reason:\\s*([^>]+))?\\s*-->\\s*$">>,
            [{capture, [1, 2], binary}]
        )
    of
        {match, [Class, Reason]} ->
            {ok, class_atom(Class), nonempty_reason(Reason)};
        nomatch ->
            none
    end.

class_atom(<<"runnable">>) -> runnable;
class_atom(<<"shell">>) -> shell;
class_atom(<<"illustrative">>) -> illustrative;
class_atom(<<"manual">>) -> manual.

nonempty_reason(<<>>) ->
    undefined;
nonempty_reason(Reason) ->
    case string:trim(Reason) of
        <<>> -> undefined;
        Value -> Value
    end.

classify(Language, Marker, Number, Body) ->
    case {Language, Marker} of
        {<<"erlang">>, undefined} ->
            {ok, example(Language, markdown, undefined, Number, Body)};
        {<<"erlang">>, {runnable, _}} ->
            {ok, example(Language, markdown, undefined, Number, Body)};
        {<<"erlang">>, {illustrative, Reason}} when Reason =/= undefined ->
            {ok, example(Language, illustrative, Reason, Number, Body)};
        {<<"erlang">>, {manual, Reason}} when Reason =/= undefined ->
            {ok, example(Language, manual, Reason, Number, Body)};
        {Shell, {shell, Reason}} when
            (Shell =:= <<"bash">> orelse Shell =:= <<"sh">> orelse Shell =:= <<"shell">>),
            Reason =/= undefined
        ->
            {ok, example(Language, shell, Reason, Number, Body)};
        {Shell, {manual, Reason}} when
            (Shell =:= <<"bash">> orelse Shell =:= <<"sh">> orelse Shell =:= <<"shell">>),
            Reason =/= undefined
        ->
            {ok, example(Language, manual, Reason, Number, Body)};
        {<<"powershell">>, {manual, Reason}} when Reason =/= undefined ->
            {ok, example(Language, manual, Reason, Number, Body)};
        {Language, {illustrative, Reason}} when
            Reason =/= undefined,
            (Language =:= <<"text">> orelse Language =:= <<"json">> orelse
                Language =:= <<"yaml">> orelse Language =:= <<"mermaid">>)
        ->
            {ok, example(Language, illustrative, Reason, Number, Body)};
        {Language, {manual, Reason}} when
            Reason =/= undefined,
            (Language =:= <<"text">> orelse Language =:= <<"console">>)
        ->
            {ok, example(Language, manual, Reason, Number, Body)};
        {Language, undefined} when
            Language =:= <<"bash">>; Language =:= <<"sh">>; Language =:= <<"shell">>
        ->
            {error, {unclassified_runnable_block, Number, Language}};
        {Language, undefined} when
            Language =:= <<"text">>; Language =:= <<"json">>; Language =:= <<"yaml">>
        ->
            {error, {unclassified_illustrative_block, Number, Language}};
        {Language, _} ->
            {error, {unsupported_or_misclassified_block, Number, Language}}
    end.

example(Language, Classification, Reason, Number, Body) ->
    #{
        language => Language,
        classification => Classification,
        reason => Reason,
        line => Number,
        source => iolist_to_binary(lists:join(<<"\n">>, Body))
    }.
