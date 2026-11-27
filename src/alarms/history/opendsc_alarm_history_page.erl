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

validate_options(#{limit := Limit} = Options) when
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
        true -> normalize_query(Options, Filters, Limit);
        false -> error
    end;
validate_options(_) ->
    error.

normalize_query(Options, Filters, Limit) ->
    case query_bounds(Options) of
        {ok, From, Until, DefaultUntil} ->
            Normalized = normalize_filters(Filters),
            {ok, #{
                from => From,
                until => Until,
                default_until => DefaultUntil,
                limit => Limit,
                filters => Normalized,
                cursor => maps:get(cursor, Options, undefined),
                criteria => crypto:hash(
                    sha256, term_to_binary({From, Until, Normalized}, [deterministic])
                )
            }};
        error ->
            error
    end.

query_bounds(#{from := From, until := Until}) when
    is_integer(From), From >= 0, is_integer(Until), Until > From
->
    {ok, From, Until, false};
query_bounds(#{from := From} = Options) when
    is_integer(From), From >= 0, not is_map_key(until, Options)
->
    case default_until(maps:get(cursor, Options, undefined)) of
        {ok, Until} when Until > From -> {ok, From, Until, true};
        _ -> error
    end;
query_bounds(Options) when not is_map_key(from, Options), not is_map_key(until, Options) ->
    {ok, undefined, undefined, false};
query_bounds(_) ->
    error.

default_until(undefined) ->
    {ok, erlang:system_time(microsecond)};
default_until(<<2, _:16/binary, _:64, Until:64, _:32/binary, _:32/binary>>) ->
    {ok, Until};
default_until(_) ->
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
                    read_page(File, Query, Key, State, Start, queue:new(), 0, false);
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
    authenticate_cursor(Cursor, Mac, Sequence, Key);
decode_cursor(
    <<2, Incarnation:16/binary, Sequence:64/unsigned-big, _Until:64, Criteria:32/binary,
        Mac:32/binary>> = Cursor,
    Incarnation,
    Criteria,
    Key
) when Sequence > 0 ->
    authenticate_cursor(Cursor, Mac, Sequence, Key);
decode_cursor(_, _, _, _) ->
    error.

authenticate_cursor(Cursor, Mac, Sequence, Key) ->
    Payload = binary:part(Cursor, 0, byte_size(Cursor) - 32),
    case crypto:hash_equals(Mac, crypto:mac(hmac, sha256, Key, Payload)) of
        true -> {ok, Sequence};
        false -> error
    end.

read_page(File, Query, Key, State, Start, Items, Count, More) ->
    case opendsc_alarm_history_frame:read(File) of
        eof ->
            Ordered =
                case maps:get(from, Query) of
                    undefined -> lists:reverse(queue:to_list(Items));
                    _ -> queue:to_list(Items)
                end,
            Next =
                case {More, Ordered} of
                    {true, [_ | _]} ->
                        {Last, _} = lists:last(Ordered),
                        encode_cursor(State, Query, Key, Last);
                    _ ->
                        undefined
                end,
            {ok, #{
                items => [Record || {_, Record} <- Ordered],
                next_cursor => Next,
                history_incomplete => maps:get(history_incomplete, State),
                gaps => maps:get(gaps, State),
                gaps_truncated => maps:get(gaps_truncated, State)
            }};
        {ok, Payload} ->
            case opendsc_alarm_history_codec:decode(Payload) of
                {ok, Sequence, Record} ->
                    match_record(
                        File, Query, Key, State, Start, Items, Count, More, Sequence, Record
                    );
                {gap, _, _} ->
                    read_page(File, Query, Key, State, Start, Items, Count, More);
                {checkpoint, _} ->
                    read_page(File, Query, Key, State, Start, Items, Count, More);
                {error, _} ->
                    {error, history_unavailable}
            end;
        {error, _} ->
            {error, history_unavailable}
    end.

match_record(File, Query, Key, State, Start, Items, Count, More, Sequence, Record) ->
    #{from := From, until := Until, filters := Filters, limit := Limit} = Query,
    case
        after_cursor(Sequence, Start, From) andalso
            opendsc_alarm_query:matches(Record, From, Until, Filters)
    of
        true when Count < Limit ->
            read_page(
                File,
                Query,
                Key,
                State,
                Start,
                queue:in({Sequence, Record}, Items),
                Count + 1,
                More
            );
        true when From =:= undefined ->
            {{value, _}, Remaining} = queue:out(Items),
            read_page(
                File,
                Query,
                Key,
                State,
                Start,
                queue:in({Sequence, Record}, Remaining),
                Count,
                true
            );
        true ->
            read_page(File, Query, Key, State, Start, Items, Count, true);
        false ->
            read_page(File, Query, Key, State, Start, Items, Count, More)
    end.

after_cursor(_, undefined, _) -> true;
after_cursor(Sequence, Start, undefined) -> Sequence < Start;
after_cursor(Sequence, Start, _) -> Sequence > Start.

encode_cursor(
    #{incarnation := Incarnation},
    #{criteria := Criteria, until := Until, default_until := true},
    Key,
    Sequence
) ->
    sign_cursor(
        <<2, Incarnation/binary, Sequence:64/unsigned-big, Until:64, Criteria/binary>>, Key
    );
encode_cursor(#{incarnation := Incarnation}, #{criteria := Criteria}, Key, Sequence) ->
    sign_cursor(<<1, Incarnation/binary, Sequence:64/unsigned-big, Criteria/binary>>, Key).

sign_cursor(Payload, Key) ->
    Mac = crypto:mac(hmac, sha256, Key, Payload),
    <<Payload/binary, Mac/binary>>.
