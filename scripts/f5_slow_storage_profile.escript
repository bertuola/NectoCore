#!/usr/bin/env escript
-mode(compile).

-define(WORKERS, 4).
-define(DURATION_MS, 30000).
-define(BLOCK_BYTES, 4096).
-define(EXTENT_BYTES, 2 * 1024 * 1024).

main(Args) ->
    try
        case Args of
            [] ->
                case os:type() of
                    {unix, linux} -> run_profile();
                    Platform -> fail("Linux is required; found ~tp", [Platform])
                end;
            _ ->
                fail("Usage: f5_slow_storage_profile.escript", [])
        end
    catch
        throw:{profile_failure, Format, FailureArgs} ->
            io:format(standard_error, "F5 storage profile failed: " ++ Format ++ "~n", FailureArgs),
            halt(1)
    end.

run_profile() ->
    Base = profile_directory(),
    case file:make_dir(Base) of
        ok -> ok;
        {error, Reason} -> fail("Cannot create ~ts: ~ts", [Base, file:format_error(Reason)])
    end,
    try
        ok = file:change_mode(Base, 8#700),
        Parent = self(),
        Block = <<0:(?BLOCK_BYTES * 8)>>,
        Workers = [
            spawn(fun() ->
                writer(Parent, Index, filename:join(Base, integer_to_list(Index)), Block)
            end)
         || Index <- lists:seq(1, ?WORKERS)
        ],
        try
            await_profile(),
            lists:foreach(fun(Pid) -> Pid ! stop end, Workers),
            Samples = collect(?WORKERS, []),
            report(Samples)
        after
            lists:foreach(fun(Pid) -> exit(Pid, kill) end, Workers)
        end
    after
        cleanup(Base)
    end.

profile_directory() ->
    Name = "opendsc-f5-slow-storage-" ++ os:getpid() ++ "-" ++
        integer_to_list(erlang:unique_integer([positive, monotonic])),
    filename:join("/tmp", Name).

writer(Parent, Index, Path, Block) ->
    case file:open(Path, [write, raw, binary, exclusive]) of
        {ok, File} -> writer_loop(Parent, Index, File, Block, 0, []);
        {error, Reason} -> Parent ! {profile_error, Index, open, Reason}
    end.

writer_loop(Parent, Index, File, Block, Offset, Samples) ->
    receive
        stop ->
            case file:close(File) of
                ok -> Parent ! {profile_done, Index, Samples};
                {error, Reason} -> Parent ! {profile_error, Index, close, Reason}
            end
    after 0 ->
        case file:pwrite(File, Offset, Block) of
            ok ->
                Started = erlang:monotonic_time(microsecond),
                case file:sync(File) of
                    ok ->
                        Elapsed = erlang:monotonic_time(microsecond) - Started,
                        NextOffset = (Offset + ?BLOCK_BYTES) rem ?EXTENT_BYTES,
                        writer_loop(Parent, Index, File, Block, NextOffset, [Elapsed | Samples]);
                    {error, Reason} ->
                        close_after_error(Parent, Index, sync, Reason, File)
                end;
            {error, Reason} ->
                close_after_error(Parent, Index, write, Reason, File)
        end
    end.

close_after_error(Parent, Index, Step, Reason, File) ->
    _ = file:close(File),
    Parent ! {profile_error, Index, Step, Reason}.

await_profile() ->
    receive
        {profile_error, Index, Step, Reason} ->
            fail("Worker ~B failed during ~ts: ~ts", [
                Index, atom_to_list(Step), file:format_error(Reason)
            ])
    after ?DURATION_MS ->
        ok
    end.

collect(0, Acc) ->
    lists:append(Acc);
collect(Remaining, Acc) ->
    receive
        {profile_done, _Index, Samples} ->
            collect(Remaining - 1, [Samples | Acc]);
        {profile_error, Index, Step, Reason} ->
            fail("Worker ~B failed during ~ts: ~ts", [
                Index, atom_to_list(Step), file:format_error(Reason)
            ])
    after 60000 ->
        fail("Timed out waiting for storage workers to stop", [])
    end.

report(Samples) ->
    Values = lists:sort(Samples),
    case Values of
        [] ->
            fail("No storage sync samples were recorded", []);
        _ ->
            io:format(
                "profile=4x4KiB-write+fsync workers; duration_ms=~B; extent_per_worker_bytes=~B; "
                "syncs=~B; p50_ms=~.3f; p95_ms=~.3f; p99_ms=~.3f; max_ms=~.3f~n",
                [
                    ?DURATION_MS,
                    ?EXTENT_BYTES,
                    length(Values),
                    percentile(50, Values) / 1000,
                    percentile(95, Values) / 1000,
                    percentile(99, Values) / 1000,
                    lists:last(Values) / 1000
                ]
            )
    end.

percentile(Percent, Values) ->
    Index = (length(Values) * Percent + 99) div 100,
    lists:nth(Index, Values).

cleanup(Base) ->
    case file:list_dir(Base) of
        {ok, Names} ->
            lists:foreach(
                fun(Name) ->
                    Path = filename:join(Base, Name),
                    case file:delete(Path) of
                        ok -> ok;
                        {error, Reason} ->
                            fail("Cannot remove ~ts: ~ts", [Path, file:format_error(Reason)])
                    end
                end,
                Names
            ),
            case file:del_dir(Base) of
                ok -> ok;
                {error, Reason} -> fail("Cannot remove ~ts: ~ts", [Base, file:format_error(Reason)])
            end;
        {error, Reason} ->
            fail("Cannot inspect ~ts: ~ts", [Base, file:format_error(Reason)])
    end.

fail(Format, Args) ->
    throw({profile_failure, Format, Args}).
