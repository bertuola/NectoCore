-module(opendsc_alarm_history_scan).
-moduledoc <<
    "Validate and scan a versioned alarm history stream with bounded memory.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. The maximum retained in-memory window is supplied by the caller.\n"
>>.
-export([scan/2]).
-define(MAGIC, <<"OpenDSC alarm history", 0, 1>>).
-define(MAX_GAPS, 1000).

-doc "Scan a raw binary file with a bounded transition window and gap metadata. Introduced in F5 (unreleased).".
-spec scan(file:io_device(), pos_integer()) -> {ok, map()} | {error, term()}.
scan(File, Limit) when is_integer(Limit), Limit > 0, Limit =< 100000 ->
    case file:read(File, byte_size(?MAGIC) + 16) of
        {ok, <<"OpenDSC alarm history", 0, 1, Incarnation:16/binary>>} ->
            scan_records(File, Limit, #{
                incarnation => Incarnation,
                count => 0,
                first_sequence => undefined,
                last_sequence => undefined,
                last_record => undefined,
                window => queue:new(),
                gaps => queue:new(),
                history_incomplete => false,
                gaps_truncated => false,
                previous_gap => false
            });
        {error, Reason} ->
            {error, {read, Reason}};
        _ ->
            {error, invalid_header}
    end;
scan(_, _) ->
    {error, invalid_limit}.

scan_records(File, Limit, State) ->
    case opendsc_alarm_history_frame:read(File) of
        eof ->
            {ok,
                maps:remove(previous_gap, State#{
                    window => queue:to_list(maps:get(window, State)),
                    gaps => queue:to_list(maps:get(gaps, State))
                })};
        {ok, Payload} ->
            case opendsc_alarm_history_codec:decode(Payload) of
                {checkpoint, Sequence} ->
                    case State of
                        #{last_sequence := undefined} ->
                            scan_records(File, Limit, State#{
                                last_sequence => Sequence, last_record => {checkpoint, Sequence}
                            });
                        _ ->
                            {error, invalid_sequence}
                    end;
                {ok, Sequence, Record} ->
                    case advance(Sequence, Sequence, State) of
                        {ok, Next} ->
                            Window = bounded_in(
                                {Sequence, Record}, maps:get(window, Next), Limit
                            ),
                            scan_records(File, Limit, Next#{
                                count => maps:get(count, Next) + 1,
                                window => Window,
                                last_record => {transition, Sequence, Record},
                                previous_gap => false
                            });
                        {error, _} = Error ->
                            Error
                    end;
                {gap, From, Until} ->
                    case advance(From, Until, State) of
                        {ok, Next} ->
                            scan_records(
                                File, Limit, (add_gap(From, Until, Next))#{
                                    last_record => {gap, From, Until}
                                }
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

add_gap(
    From,
    Until,
    #{
        gaps := Gaps, previous_gap := Previous, gaps_truncated := Truncated
    } = State
) ->
    {NewGaps, NewTruncated} =
        case {Previous, Truncated, queue:len(Gaps) < ?MAX_GAPS} of
            {true, false, _} ->
                {{value, {First, _}}, Rest} = queue:out_r(Gaps),
                {queue:in({First, Until}, Rest), false};
            {true, true, _} ->
                {Gaps, true};
            {false, _, true} ->
                {queue:in({From, Until}, Gaps), Truncated};
            {false, _, false} ->
                {Gaps, true}
        end,
    State#{
        gaps => NewGaps,
        history_incomplete => true,
        gaps_truncated => NewTruncated,
        previous_gap => true
    }.

advance(From, Until, #{first_sequence := First, last_sequence := Last} = State) ->
    case Last =:= undefined orelse From =:= Last + 1 of
        true ->
            {ok, State#{
                first_sequence =>
                    case First of
                        undefined -> From;
                        _ -> First
                    end,
                last_sequence => Until
            }};
        false ->
            {error, invalid_sequence}
    end.

bounded_in(Item, Queue, Limit) ->
    Added = queue:in(Item, Queue),
    case queue:len(Added) > Limit of
        true -> element(2, queue:out(Added));
        false -> Added
    end.
