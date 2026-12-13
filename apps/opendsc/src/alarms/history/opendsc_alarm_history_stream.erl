-module(opendsc_alarm_history_stream).
-moduledoc <<
    "Read a bounded snapshot of alarm history one frame at a time.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-export([open/1, next/1]).
-define(HEADER_BYTES, 39).

-doc "Capture the extent and incarnation of an opened history file. Introduced in F5 (unreleased).".
-spec open(file:io_device()) -> {ok, map()} | {error, term()}.
open(File) ->
    case file:position(File, eof) of
        {ok, End} when End >= ?HEADER_BYTES ->
            case file:position(File, bof) of
                {ok, 0} ->
                    case file:read(File, ?HEADER_BYTES) of
                        {ok, <<"OpenDSC alarm history", 0, 1, Incarnation:16/binary>>} ->
                            {ok, #{
                                file => File,
                                offset => ?HEADER_BYTES,
                                end_offset => End,
                                incarnation => Incarnation,
                                last => undefined
                            }};
                        {error, Reason} ->
                            {error, {read, Reason}};
                        _ ->
                            {error, invalid_header}
                    end;
                {error, Reason} ->
                    {error, {seek, Reason}}
            end;
        {ok, _} ->
            {error, invalid_header};
        {error, Reason} ->
            {error, {seek, Reason}}
    end.

-doc "Read one validated frame without consuming records appended after the snapshot. Introduced in F5 (unreleased).".
-spec next(map()) ->
    done
    | {transition, pos_integer(), map(), map()}
    | {gap, pos_integer(), pos_integer(), map()}
    | {checkpoint, pos_integer(), map()}
    | {error, term()}.
next(#{offset := Offset, end_offset := Offset}) ->
    done;
next(#{offset := Offset, end_offset := End}) when End - Offset < 4 ->
    {error, truncated};
next(#{file := File, offset := Offset, end_offset := End} = State) when Offset < End ->
    case file:position(File, Offset) of
        {ok, Offset} ->
            case file:read(File, 4) of
                {ok, <<Size:32/unsigned-big>>} when Size > 0, Size =< 65536 ->
                    case Offset + 4 + Size + 32 =< End of
                        true -> read_frame(State, Offset, File);
                        false -> {error, truncated}
                    end;
                {ok, <<0:32>>} ->
                    {error, invalid_record};
                {ok, <<_:32>>} ->
                    {error, record_too_large};
                {error, Reason} ->
                    {error, {read, Reason}};
                _ ->
                    {error, truncated}
            end;
        {error, Reason} ->
            {error, {seek, Reason}}
    end.

read_frame(State, Offset, File) ->
    case file:position(File, Offset) of
        {ok, Offset} ->
            case opendsc_alarm_history_frame:read(File) of
                {ok, Payload} ->
                    case file:position(File, cur) of
                        {ok, Next} ->
                            decoded(opendsc_alarm_history_codec:decode(Payload), State#{
                                offset => Next
                            });
                        {error, Reason} ->
                            {error, {seek, Reason}}
                    end;
                eof ->
                    {error, truncated};
                {error, _} = Error ->
                    Error
            end;
        {error, Reason} ->
            {error, {seek, Reason}}
    end.

decoded({checkpoint, Sequence}, #{last := undefined} = State) ->
    {checkpoint, Sequence, State#{last => Sequence}};
decoded({ok, Sequence, Record}, #{last := Last, incarnation := Incarnation} = State) when
    Last =:= undefined; Sequence =:= Last + 1
->
    Id = opendsc_alarm_history_record:replay_id(Incarnation, Sequence, Record),
    {transition, Sequence, Record#{transition_id => Id}, State#{last => Sequence}};
decoded({gap, From, Until}, #{last := Last} = State) when
    Last =:= undefined; From =:= Last + 1
->
    {gap, From, Until, State#{last => Until}};
decoded({error, _} = Error, _) ->
    Error;
decoded(_, _) ->
    {error, invalid_sequence}.
