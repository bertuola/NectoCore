#!/usr/bin/env escript
-mode(compile).

main(Args) ->
    try
        Forward = arguments(Args),
        Root = filename:absname(filename:join(filename:dirname(escript:script_name()), "..")),
        Base =
            case os:getenv("REBAR_BASE_DIR") of
                false -> filename:join(Root, "_build");
                Value -> filename:absname(Value)
            end,
        Asset = asset(Root, Base),
        Exe =
            case os:find_executable("escript") of
                false -> fail("escript is not available on PATH", []);
                Path -> Path
            end,
        Status = launch(Exe, [Asset | Forward], 300000),
        case Status of
            0 -> ok;
            _ -> io:format(standard_error, "Strict ExDoc child failed (exit ~p).~n", [Status])
        end,
        halt(Status)
    catch
        throw:{ex_doc_error, Message} ->
            io:format(standard_error, "Strict ExDoc error: ~ts~n", [Message]),
            halt(2)
    end.

arguments([Project, Version, Beams | Rest] = Args) ->
    check(lists:all(fun argument/1, [Project, Version, Beams]), "ExDoc project/version/beams"),
    options(Rest, []),
    Args ++ ["--warnings-as-errors"];
arguments(_) ->
    fail("Usage: ex_doc_strict.escript PROJECT VERSION BEAMS [ExDoc options]", []).

argument(Value) ->
    proper_list(Value) andalso Value =/= [] andalso hd(Value) =/= $- andalso
        not lists:member(0, Value).

options([], _) ->
    ok;
options(["--quiet" | Rest], Seen) ->
    check(not lists:member("--quiet", Seen), "duplicate ExDoc option --quiet"),
    options(Rest, ["--quiet" | Seen]);
options([Flag, Value | Rest], Seen) ->
    check(
        lists:member(Flag, [
            "--source-ref",
            "--config",
            "--output",
            "--package",
            "--paths",
            "--canonical",
            "--language",
            "--logo",
            "--formatter",
            "-f"
        ]),
        "unsupported ExDoc option"
    ),
    check(argument(Value), "missing/invalid ExDoc option value"),
    check(
        lists:member(Flag, ["--paths", "--formatter", "-f"]) orelse not lists:member(Flag, Seen),
        "duplicate ExDoc option"
    ),
    options(Rest, [Flag | Seen]);
options(_, _) ->
    fail("Unsupported ExDoc option or missing value", []).

asset(Root, Base) ->
    LockPath = filename:join([Root, "config", "tooling.lock"]),
    Lock =
        case file:consult(LockPath) of
            {ok, [#{format := 1, documentation := Doc}]} when is_map(Doc) -> Doc;
            Other -> fail("Cannot read documentation tooling lock ~ts: ~tp", [LockPath, Other])
        end,
    Selected = maps:get(selected_asset, Lock, undefined),
    Assets = maps:get(assets, Lock, undefined),
    check(
        is_list(Selected) andalso
            lists:member(Selected, [
                "ex_doc_otp_26", "ex_doc_otp_27", "ex_doc_otp_28"
            ]) andalso proper_list(Assets),
        "locked ExDoc asset selection"
    ),
    lists:foreach(
        fun
            (#{path := Path, sha256 := Digest}) ->
                check(
                    is_list(Path) andalso
                        lists:member(Path, [
                            "priv/ex_doc_otp_26", "priv/ex_doc_otp_27", "priv/ex_doc_otp_28"
                        ]) andalso digest_string(Digest),
                    "locked ExDoc asset metadata"
                );
            (_) ->
                fail("Invalid locked ExDoc asset metadata", [])
        end,
        Assets
    ),
    Relative = filename:join("priv", Selected),
    Matches = [
        A
     || #{path := Path} = A <- Assets, filename:split(Path) =:= filename:split(Relative)
    ],
    check(length(Matches) =:= 1, "missing/ambiguous locked ExDoc asset"),
    [#{sha256 := Digest}] = Matches,
    Path = filename:absname(filename:join([Base, "default", "plugins", "rebar3_ex_doc", Relative])),
    Bytes =
        case file:read_file(Path) of
            {ok, Data} ->
                Data;
            {error, Reason} ->
                fail("Cannot read locked ExDoc asset ~ts: ~ts", [Path, file:format_error(Reason)])
        end,
    check(
        binary:encode_hex(crypto:hash(sha256, Bytes), lowercase) =:= list_to_binary(Digest),
        "locked ExDoc asset digest mismatch"
    ),
    Path.

launch(Executable, Args, Timeout) ->
    Port =
        try
            open_port({spawn_executable, Executable}, [
                binary, exit_status, stderr_to_stdout, use_stdio, hide, {args, Args}
            ])
        catch
            error:Reason when
                Reason =:= enoent;
                Reason =:= eacces;
                Reason =:= enoexec;
                Reason =:= einval;
                Reason =:= enomem;
                Reason =:= eagain;
                Reason =:= system_limit
            ->
                fail("Cannot start ExDoc executable ~ts: ~tp", [Executable, Reason])
        end,
    relay(Port, erlang:monotonic_time(millisecond) + Timeout, 0).

relay(Port, Deadline, Size) ->
    receive
        {Port, {data, Data}} ->
            case Size + byte_size(Data) =< 16777216 of
                true ->
                    io:put_chars(Data),
                    relay(Port, Deadline, Size + byte_size(Data));
                false ->
                    port_close(Port),
                    fail("ExDoc output exceeded 16 MiB", [])
            end;
        {Port, {exit_status, Status}} ->
            Status
    after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
        port_close(Port),
        fail("ExDoc exceeded its execution deadline", [])
    end.

check(true, _) -> ok;
check(false, Message) -> fail("Invalid ~ts", [Message]).

proper_list([]) -> true;
proper_list([_ | Rest]) -> proper_list(Rest);
proper_list(_) -> false.

digest_string(Digest) ->
    proper_list(Digest) andalso length(Digest) =:= 64 andalso
        lists:all(
            fun(Char) ->
                is_integer(Char) andalso
                    ((Char >= $0 andalso Char =< $9) orelse (Char >= $a andalso Char =< $f))
            end,
            Digest
        ).

fail(Format, Args) ->
    throw({ex_doc_error, unicode:characters_to_binary(io_lib:format(Format, Args))}).
