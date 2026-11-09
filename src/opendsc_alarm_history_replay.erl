-module(opendsc_alarm_history_replay).
-moduledoc <<
    "Stream an opened history snapshot to a synchronously acknowledged output.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. Its owner supplies the output and retry interval.\n"
>>.
-export([start_link/4, start_link/5]).

-doc "Prepare a linked snapshot reader and wait for an explicit start signal. Introduced in F5 (unreleased).".
-spec start_link(
    file:filename_all(), pid(), fun((iolist()) -> ok | {error, term()}), pos_integer()
) ->
    pid().
start_link(Path, Owner, Sink, RetryMs) ->
    start_link(Path, Owner, Sink, RetryMs, atomics:new(1, [])).

-doc "Prepare replay with a shared control flag for yielding to history I/O. Introduced in F5 (unreleased).".
-spec start_link(
    file:filename_all(),
    pid(),
    fun((iolist()) -> ok | {error, term()}),
    pos_integer(),
    atomics:atomics_ref()
) -> pid().
start_link(Path, Owner, Sink, RetryMs, Control) ->
    Parent = self(),
    spawn_link(fun() ->
        Monitor = monitor(process, Parent),
        case file:open(Path, [read, raw, binary]) of
            {ok, File} ->
                try
                    case opendsc_alarm_history_stream:open(File) of
                        {ok, Stream} ->
                            Parent ! {replay_prepared, self(), ok},
                            receive
                                start -> replay(Stream, Owner, Sink, RetryMs, Monitor, Control);
                                {'DOWN', Monitor, process, Parent, _} -> ok
                            end;
                        {error, _} = Error ->
                            Parent ! {replay_prepared, self(), Error}
                    end
                after
                    ok = file:close(File)
                end;
            {error, Reason} ->
                Parent ! {replay_prepared, self(), {error, {open_history, Reason}}}
        end
    end).

replay(Stream, Owner, Sink, RetryMs, Monitor, Control) ->
    receive
        {'DOWN', Monitor, process, _, _} -> ok
    after 0 ->
        case atomics:get(Control, 1) of
            1 ->
                receive
                    {'DOWN', Monitor, process, _, _} -> ok
                after 10 ->
                    replay(Stream, Owner, Sink, RetryMs, Monitor, Control)
                end;
            0 ->
                next_frame(Stream, Owner, Sink, RetryMs, Monitor, Control)
        end
    end.

next_frame(Stream, Owner, Sink, RetryMs, Monitor, Control) ->
    case opendsc_alarm_history_stream:next(Stream) of
        done ->
            Owner ! {history_replay, self(), complete};
        {transition, _, Record, Next} ->
            deliver(Record, Next, Owner, Sink, RetryMs, Monitor, Control);
        {gap, _, _, Next} ->
            replay(Next, Owner, Sink, RetryMs, Monitor, Control);
        {checkpoint, _, Next} ->
            replay(Next, Owner, Sink, RetryMs, Monitor, Control);
        {error, Reason} ->
            Owner ! {history_replay, self(), {error, {history_read, Reason}}},
            exit({history_replay_read, Reason})
    end.

deliver(Record, Next, Owner, Sink, RetryMs, Monitor, Control) ->
    case opendsc_alarm_log:replay(Record, Sink) of
        ok ->
            replay(Next, Owner, Sink, RetryMs, Monitor, Control);
        {error, Reason} ->
            Owner ! {history_replay, self(), {error, Reason}},
            receive
                {'DOWN', Monitor, process, _, _} -> ok
            after RetryMs ->
                deliver(Record, Next, Owner, Sink, RetryMs, Monitor, Control)
            end
    end.
