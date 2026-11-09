-module(opendsc_alarm_history_page).
-moduledoc <<
    "Read validated, bounded pages from a serialized history stream.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. The caller supplies a private cursor authentication key.\n"
>>.
-export([query/3]).
-define(HEADER_BYTES, 39).

-doc "Query a serialized history file using a cursor key stable for the lifetime of issued cursors. Introduced in F5 (unreleased).".
-spec query(file:io_device(), term(), binary()) -> {ok, map()} | {error, atom()}.
query(File, Options, Key) when is_binary(Key), byte_size(Key) =:= 32 ->
    case validate_options(Options) of
        {ok, Query} -> scan(File, Query, Key);
        error -> {error, invalid_query}
    end;
query(_, _, _) ->
    {error, invalid_query}.

validate_options(#{from := From, until := Until, limit := Limit} = Options) when
    is_integer(From),
    From >= 0,
    is_integer(Until),
    Until > From,
    is_integer(Limit),
    Limit >= 1,
    Limit =< 1000
->
    Filters = maps:get(filters, Options, #{}),
    Keys = maps:keys(Options),
    case
        lists:all(fun(K) -> lists:member(K, [from, until, limit, filters, cursor]) end, Keys) andalso
            opendsc_alarm_query:valid_filters(Filters)
    of
        true ->
            Normalized = normalize_filters(Filters),
            {ok, #{
                from => From,
                until => Until,
                limit => Limit,
                filters => Normalized,
                cursor => maps:get(cursor, Options, undefined),
                criteria => crypto:hash(
                    sha256, term_to_binary({From, Until, Normalized}, [deterministic])
                )
            }};
        false ->
            error
    end;
validate_options(_) ->
    error.

normalize_filters(#{object := {node, Node}} = Filters) when is_atom(Node) ->
    Filters#{object => {node, atom_to_binary(Node, utf8)}};
normalize_filters(Filters) ->
    Filters.

scan(File, Query, Key) ->
    case file:position(File, bof) of
        {ok, 0} ->
            case opendsc_alarm_history_scan:scan(File, 1) of
                {ok, State} -> query_cursor(File, Query, Key, State);
                {error, _} -> {error, history_unavailable}
            end;
        _ ->
            {error, history_unavailable}
    end.

query_cursor(File, Query, Key, State) ->
    #{incarnation := Incarnation, first_sequence := First, last_sequence := Last} = State,
    case decode_cursor(maps:get(cursor, Query), Incarnation, maps:get(criteria, Query), Key) of
        {ok, Start} when
            Start =:= undefined;
            First =/= undefined, Start >= First, Start =< Last
        ->
            case file:position(File, ?HEADER_BYTES) of
                {ok, ?HEADER_BYTES} ->
                    read_page(File, Query, Key, State, Start, [], 0, 0, false);
                _ ->
                    {error, history_unavailable}
            end;
        {ok, _} ->
            {error, history_evicted};
        error ->
            {error, invalid_query}
    end.

decode_cursor(undefined, _, _, _) ->
    {ok, undefined};
decode_cursor(
    <<1, Incarnation:16/binary, Sequence:64/unsigned-big, Criteria:32/binary, Mac:32/binary>> =
        Cursor,
    Incarnation,
    Criteria,
    Key
) when Sequence > 0 ->
    Payload = binary:part(Cursor, 0, byte_size(Cursor) - 32),
    case crypto:hash_equals(Mac, crypto:mac(hmac, sha256, Key, Payload)) of
        true -> {ok, Sequence};
        false -> error
    end;
decode_cursor(_, _, _, _) ->
    error.

read_page(File, Query, Key, State, Start, Items, Count, Last, More) ->
    case opendsc_alarm_history_frame:read(File) of
        eof ->
            Next =
                case More of
                    true -> encode_cursor(State, Query, Key, Last);
                    false -> undefined
                end,
            {ok, #{
                items => lists:reverse(Items),
                next_cursor => Next,
                history_incomplete => maps:get(history_incomplete, State),
                gaps => maps:get(gaps, State),
                gaps_truncated => maps:get(gaps_truncated, State)
            }};
        {ok, Payload} ->
            case opendsc_alarm_history_codec:decode(Payload) of
                {ok, Sequence, Record} ->
                    match_record(
                        File, Query, Key, State, Start, Items, Count, Last, More, Sequence, Record
                    );
                {gap, _, _} ->
                    read_page(File, Query, Key, State, Start, Items, Count, Last, More);
                {checkpoint, _} ->
                    read_page(File, Query, Key, State, Start, Items, Count, Last, More);
                {error, _} ->
                    {error, history_unavailable}
            end;
        {error, _} ->
            {error, history_unavailable}
    end.

match_record(File, Query, Key, State, Start, Items, Count, Last, More, Sequence, Record) ->
    #{from := From, until := Until, filters := Filters, limit := Limit} = Query,
    case
        (Start =:= undefined orelse Sequence > Start) andalso
            opendsc_alarm_query:matches(Record, From, Until, Filters)
    of
        true when Count < Limit ->
            read_page(File, Query, Key, State, Start, [Record | Items], Count + 1, Sequence, More);
        true ->
            read_page(File, Query, Key, State, Start, Items, Count, Last, true);
        false ->
            read_page(File, Query, Key, State, Start, Items, Count, Last, More)
    end.

encode_cursor(#{incarnation := Incarnation}, #{criteria := Criteria}, Key, Sequence) ->
    Payload = <<1, Incarnation/binary, Sequence:64/unsigned-big, Criteria/binary>>,
    Mac = crypto:mac(hmac, sha256, Key, Payload),
    <<Payload/binary, Mac/binary>>.
