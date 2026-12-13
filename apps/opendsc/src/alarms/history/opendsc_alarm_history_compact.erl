-module(opendsc_alarm_history_compact).
-moduledoc <<
    "Copy the newest durable history records with bounded memory.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. The retained transition count is supplied by the caller.\n"
>>.
-export([copy/3]).
-define(HEADER_BYTES, 39).

-doc "Copy validated history to a distinct empty temporary file, retaining the newest transitions. Introduced in F5 (unreleased).".
-spec copy(file:io_device(), file:io_device(), non_neg_integer()) ->
    {ok, non_neg_integer()} | {error, term()}.
copy(Source, Destination, Retain) when
    is_integer(Retain), Retain >= 0, Retain =< 1000000
->
    case file:position(Source, bof) of
        {ok, 0} ->
            case opendsc_alarm_history_scan:scan(Source, 1) of
                {ok, Result} -> prepare_copy(Source, Destination, Retain, Result);
                {error, _} = Error -> Error
            end;
        {error, Reason} ->
            {error, {seek, Reason}}
    end;
copy(_, _, _) ->
    {error, invalid_limit}.

prepare_copy(Source, Destination, Retain, #{
    incarnation := Incarnation, count := Count, last_sequence := Last
}) ->
    Kept = min(Count, Retain),
    Header = <<"OpenDSC alarm history", 0, 1, Incarnation/binary>>,
    case file:write(Destination, Header) of
        ok when Kept =:= 0 ->
            write_checkpoint(Destination, Last);
        ok ->
            case file:position(Source, ?HEADER_BYTES) of
                {ok, ?HEADER_BYTES} ->
                    copy_frames(
                        Source,
                        Destination,
                        Count - Kept,
                        false,
                        0,
                        undefined,
                        Count,
                        Last,
                        undefined
                    );
                {error, Reason} ->
                    {error, {seek, Reason}}
            end;
        {error, Reason} ->
            {error, {write, Reason}}
    end.

write_checkpoint(_, undefined) ->
    {ok, 0};
write_checkpoint(Destination, Last) ->
    {ok, Payload} = opendsc_alarm_history_codec:encode_checkpoint(Last),
    case write_frame(Destination, Payload) of
        ok -> {ok, 0};
        {error, _} = Error -> Error
    end.

copy_frames(Source, Destination, Skip, Started, Seen, Last, ExpectedCount, ExpectedLast, Pending) ->
    case opendsc_alarm_history_frame:read(Source) of
        eof when Seen =:= ExpectedCount, Last =:= ExpectedLast ->
            case flush_gap(Destination, Pending) of
                ok -> {ok, Seen - Skip};
                {error, _} = Error -> Error
            end;
        eof ->
            {error, invalid_sequence};
        {ok, Payload} ->
            Decoded = opendsc_alarm_history_codec:decode(Payload),
            case next_record(Decoded, Last) of
                {ok, NextLast, IsTransition} ->
                    NextSeen =
                        Seen +
                            case IsTransition of
                                true -> 1;
                                false -> 0
                            end,
                    Copy = Started orelse (IsTransition andalso NextSeen > Skip),
                    case maybe_write(Copy, Destination, Payload, Decoded, Pending) of
                        {ok, NextPending} ->
                            copy_frames(
                                Source,
                                Destination,
                                Skip,
                                Copy,
                                NextSeen,
                                NextLast,
                                ExpectedCount,
                                ExpectedLast,
                                NextPending
                            );
                        {error, _} = Error ->
                            Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

next_record({checkpoint, Sequence}, undefined) ->
    {ok, Sequence, false};
next_record({ok, Sequence, _}, Last) ->
    next_sequence(Sequence, Sequence, Last, true);
next_record({gap, From, Until}, Last) ->
    next_sequence(From, Until, Last, false);
next_record({error, _} = Error, _) ->
    Error;
next_record(_, _) ->
    {error, invalid_sequence}.

next_sequence(From, Until, Last, IsTransition) when Last =:= undefined; From =:= Last + 1 ->
    {ok, Until, IsTransition};
next_sequence(_, _, _, _) ->
    {error, invalid_sequence}.

maybe_write(false, _, _, _, Pending) ->
    {ok, Pending};
maybe_write(true, _, _, {gap, From, Until}, undefined) ->
    {ok, {From, Until}};
maybe_write(true, _, _, {gap, _, Until}, {From, _}) ->
    {ok, {From, Until}};
maybe_write(true, Destination, Payload, _, Pending) ->
    case flush_gap(Destination, Pending) of
        ok ->
            case write_frame(Destination, Payload) of
                ok -> {ok, undefined};
                {error, _} = Error -> Error
            end;
        {error, _} = Error ->
            Error
    end.

flush_gap(_, undefined) ->
    ok;
flush_gap(Destination, {From, Until}) ->
    {ok, Payload} = opendsc_alarm_history_codec:encode_gap(From, Until),
    write_frame(Destination, Payload).

write_frame(Destination, Payload) ->
    {ok, Frame} = opendsc_alarm_history_frame:encode(Payload),
    case file:write(Destination, Frame) of
        ok -> ok;
        {error, Reason} -> {error, {write, Reason}}
    end.
