-module(opendsc_audit_reader).
-moduledoc """
Bounded audit pagination and recovery over a trusted persistent-journal adapter.

The startup-owned query callback receives selectors and the unchanged absolute
deadline, and returns bounded journalctl JSON lines. It must check persistent
store readability and integrity and perform required synchronization barriers.
A callback or an empty result alone does not prove a healthy journal.
This module validates every returned record with the shared native codec.
No malformed or untrusted row is silently skipped.

An opaque cursor is first sought inclusively and compared for exact equality.
A missing or vacuumed cursor is rejected rather than accepting journalctl's
nearest seek as complete history. Recovery never replays effects or infers
completion from configuration versions.

## Configuration

This module reads no configuration. Page options are `limit` (1-100, default
50) and optional `cursor` (1-4096 printable ASCII bytes). Each query is capped
at 1048576 bytes and 101 records including lookahead. Recovery accepts at most
10000 retained records, fails explicitly on excess, and uses the caller's
single deadline. The callback must itself enforce that deadline while blocked.
Introduced in 0.1.0. F15 addition.
""".
-export([page/4, recover/3, validate_options/1]).

-doc "Read one allowlisted page with exact cursor validation; callbacks are trusted startup dependencies, never request inputs. Missing cursors return invalid_request. Introduced in 0.1.0.".
-spec page(term(), term(), term(), term()) -> {ok, map()} | {error, atom()}.
page(Query, Sender, Options, Deadline) when is_function(Query, 2) ->
    case {validate_options(Options), valid_sender(Sender)} of
        {{ok, #{limit := Limit} = Valid}, true} ->
            read_page(Query, Sender, Limit, maps:get(cursor, Valid, none), Deadline);
        _ ->
            {error, invalid_request}
    end;
page(_, _, _, _) ->
    {error, invalid_request}.

-doc "Validate and normalize bounded page options without opening a transport or invoking callbacks. Introduced in 0.1.0.".
-spec validate_options(term()) -> {ok, map()} | {error, invalid_request}.
validate_options(Options) when is_map(Options), map_size(Options) =< 2 ->
    Limit = maps:get(limit, Options, 50),
    Cursor = maps:get(cursor, Options, none),
    case
        is_integer(Limit) andalso Limit >= 1 andalso Limit =< 100 andalso
            maps:without([limit, cursor], Options) =:= #{} andalso
            (not maps:is_key(cursor, Options) orelse valid_cursor(Cursor))
    of
        true -> {ok, Options#{limit => Limit}};
        false -> {error, invalid_request}
    end;
validate_options(_) ->
    {error, invalid_request}.

-doc "Read at most 10000 chronological retained records under one deadline and reconstruct only allowlisted owner metadata; excess or repeated cursors fail explicitly. The adapter supplies synchronization and store checks. Introduced in 0.1.0.".
-spec recover(term(), term(), term()) -> {ok, [{binary(), map()}]} | {error, atom()}.
recover(Query, Sender, Deadline) when is_function(Query, 2) ->
    case valid_sender(Sender) of
        true -> recover_pages(Query, Sender, none, Deadline, [], #{}, 0);
        false -> {error, invalid_request}
    end;
recover(_, _, _) ->
    {error, invalid_request}.

read_page(Query, Sender, Limit, Cursor, Deadline) ->
    case anchor(Query, Sender, Cursor, Deadline) of
        ok ->
            Selectors =
                case Cursor of
                    none -> #{limit => Limit + 1};
                    _ -> #{limit => Limit + 1, after_cursor => Cursor}
                end,
            case continued_batch(Query, Sender, Selectors, Cursor, Deadline) of
                {ok, Rows} ->
                    Visible = lists:sublist(Rows, Limit),
                    Next =
                        case length(Rows) > Limit of
                            true -> element(2, lists:last(Visible));
                            false -> null
                        end,
                    {ok, #{items => [View || {View, _} <- Visible], next_cursor => Next}};
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

anchor(_, _, none, Deadline) ->
    budget(Deadline);
anchor(Query, Sender, Cursor, Deadline) ->
    case batch(Query, Sender, #{limit => 1, cursor => Cursor}, Deadline) of
        {ok, [{_, Cursor}]} -> ok;
        {ok, _} -> {error, invalid_request};
        {error, _} = Error -> Error
    end.

continued_batch(Query, Sender, Selectors, Cursor, Deadline) ->
    case batch(Query, Sender, Selectors, Deadline) of
        {ok, Rows} ->
            case anchor(Query, Sender, Cursor, Deadline) of
                ok -> {ok, Rows};
                {error, _} = Error -> Error
            end;
        {error, _} = Error ->
            Error
    end.

batch(Query, Sender, Selectors, Deadline) ->
    case budget(Deadline) of
        ok ->
            Result = Query(Selectors, Deadline),
            case budget(Deadline) of
                ok ->
                    Decoded = decode_result(Result, Sender, maps:get(limit, Selectors)),
                    case budget(Deadline) of
                        ok -> Decoded;
                        {error, _} = Error -> Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

decode_result({ok, <<>>}, _, _) ->
    {ok, []};
decode_result({ok, Bytes}, Sender, Limit) when
    is_binary(Bytes), byte_size(Bytes) =< 1048576
->
    case binary:split(Bytes, <<"\n">>, [global]) of
        Lines when length(Lines) =< Limit + 1 ->
            case lists:last(Lines) of
                <<>> -> decode_lines(lists:droplast(Lines), Sender, [], #{});
                _ -> {error, audit_failure}
            end;
        _ ->
            {error, audit_failure}
    end;
decode_result({error, audit_timeout}, _, _) ->
    {error, audit_timeout};
decode_result(_, _, _) ->
    {error, audit_failure}.

decode_lines([], _, Acc, _) ->
    {ok, lists:reverse(Acc)};
decode_lines([Line | Rest], Sender, Acc, Seen) ->
    case opendsc_audit_codec:decode_journal(Line, Sender) of
        {ok, View, Cursor} when not is_map_key(Cursor, Seen) ->
            decode_lines(Rest, Sender, [{View, Cursor} | Acc], Seen#{Cursor => true});
        _ ->
            {error, audit_failure}
    end.

recover_pages(Query, Sender, Cursor, Deadline, Acc, Seen, Count) ->
    case anchor(Query, Sender, Cursor, Deadline) of
        ok ->
            Selectors =
                case Cursor of
                    none -> #{limit => 101};
                    _ -> #{limit => 101, after_cursor => Cursor}
                end,
            case continued_batch(Query, Sender, Selectors, Cursor, Deadline) of
                {ok, Rows} when Count + length(Rows) =< 10000 ->
                    case append_rows(Rows, Acc, Seen) of
                        {ok, NextAcc, NextSeen} when length(Rows) =:= 101 ->
                            {_, NextCursor} = lists:last(Rows),
                            recover_pages(
                                Query,
                                Sender,
                                NextCursor,
                                Deadline,
                                NextAcc,
                                NextSeen,
                                Count + length(Rows)
                            );
                        {ok, NextAcc, _} ->
                            {ok, lists:reverse(NextAcc)};
                        error ->
                            {error, audit_failure}
                    end;
                {ok, _} ->
                    {error, audit_capacity};
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

append_rows([], Acc, Seen) ->
    {ok, Acc, Seen};
append_rows([{View, Cursor} | Rest], Acc, Seen) ->
    case maps:is_key(Cursor, Seen) of
        true -> error;
        false -> append_rows(Rest, [owner_record(View) | Acc], Seen#{Cursor => true})
    end.

owner_record(View) ->
    Name =
        case maps:get(stage, View) of
            <<"intent">> -> <<"audit.intent">>;
            <<"outcome">> -> <<"audit.outcome">>;
            <<"reconciliation">> -> <<"audit.reconciled">>
        end,
    Role =
        case maps:get(role, View) of
            <<"administrator">> -> administrator;
            <<"operator">> -> operator;
            <<"viewer">> -> viewer;
            null -> null
        end,
    Result =
        case maps:get(result, View) of
            <<"pending">> -> pending;
            <<"uncertain">> -> uncertain;
            <<"success">> -> success;
            <<"failed">> -> failed;
            <<"denied">> -> denied
        end,
    Operation =
        case maps:get(operation, View) of
            <<"unknown_operation">> -> unknown_operation;
            Value -> Value
        end,
    Record = #{
        actor_id => maps:get(actor_id, View),
        actor_role => Role,
        operation => Operation,
        result => Result,
        version => maps:get(configuration_version, View),
        operation_id => maps:get(operation_id, View),
        event_id => maps:get(event_id, View)
    },
    Context =
        case
            {maps:find(target, View), maps:find(source, View), maps:find(sequence, View)}
        of
            {{ok, Target}, {ok, Source}, {ok, Sequence}} ->
                #{target => Target, source => Source, sequence => Sequence};
            _ -> #{}
        end,
    {Name, maps:merge(Record, Context)}.

valid_cursor(Cursor) when is_binary(Cursor), byte_size(Cursor) > 0, byte_size(Cursor) =< 4096 ->
    lists:all(fun(C) -> C >= 32 andalso C =< 126 end, binary_to_list(Cursor));
valid_cursor(_) ->
    false.

valid_sender(#{uid := Uid, unit := Unit} = Sender) ->
    map_size(Sender) =:= 2 andalso
        is_integer(Uid) andalso Uid >= 0 andalso Uid =< 16#FFFFFFFF andalso
        is_binary(Unit) andalso byte_size(Unit) > 0 andalso byte_size(Unit) =< 128;
valid_sender(_) ->
    false.

budget(Deadline) when is_integer(Deadline) ->
    case Deadline - erlang:monotonic_time(millisecond) of
        Wait when Wait > 0, Wait =< 300000 -> ok;
        Wait when Wait =< 0 -> {error, audit_timeout};
        _ -> {error, invalid_request}
    end;
budget(_) ->
    {error, invalid_request}.
