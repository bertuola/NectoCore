-module(opendsc_alarm).
-moduledoc <<
    "In-node API for OpenDSC alarm conditions and transition history.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-behaviour(gen_server).
-export([start_link/0, raise/4, clear/2, condition/2, active/0, history/1, history_query/1, ack/2]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-doc "Start the linked in-node alarm API process. Introduced in F5 (unreleased).".
start_link() -> gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

-doc "Submit a supported alarm condition through SASL; ok means the notification was accepted. Introduced in F5 (unreleased).".
-spec raise(atom(), term(), atom(), map()) -> ok | {error, atom()}.
raise(Type, Object, Severity, Details) ->
    try
        case nexgen_alarm_catalogue:valid_details(Details) of
            true ->
                submit(
                    Type,
                    Object,
                    Severity,
                    {set_alarm,
                        {{opendsc_alarm, Type, Object}, #{
                            severity => Severity, details => Details
                        }}}
                );
            false ->
                {error, invalid_alarm}
        end
    catch
        error:catalogue_not_registered ->
            case whereis(?MODULE) of
                undefined -> {error, unavailable};
                _ -> error(catalogue_not_registered)
            end
    end.

-doc "Submit a clear notification through SASL; ok means it was accepted. Introduced in F5 (unreleased).".
-spec clear(atom(), term()) -> ok | {error, atom()}.
clear(Type, Object) ->
    submit(Type, Object, major, {clear_alarm, {opendsc_alarm, Type, Object}}).

-doc """
Submit a peer or realm condition transition only if the given committed
configuration version is still current. Returns `stale_configuration` on a
version mismatch and `not_found` when clearing an absent retired condition.
Introduced in 0.1.0. Unreleased F10 addition.
""".
-spec condition(non_neg_integer(), tuple()) -> ok | {error, atom()}.
condition(Version, Action) ->
    available_call(fun() -> gen_server:call(?MODULE, {condition, Version, Action}) end).

-doc "Return the current volatile active alarm records. Introduced in F5 (unreleased).".
-spec active() -> [map()] | {error, unavailable}.
active() -> available_call(fun() -> gen_server:call(?MODULE, active) end).

-doc "Return at most N newest history records in chronological order, or an invalid-limit error. Introduced in F5 (unreleased).".
-spec history(term()) -> [map()] | {error, invalid_limit | unavailable}.
history(N) -> available_call(fun() -> gen_server:call(?MODULE, {history, N}) end).

-doc """
Query retained durable history with bounded filters and pagination. A positive
limit is required. With no time bounds, return newest transitions first;
otherwise return oldest transitions first within the half-open interval.
Supplying from alone fixes until to the current time, preserved in authenticated
continuation cursors. Introduced in F5 (unreleased).
""".
-spec history_query(term()) -> {ok, map()} | {error, atom()}.
history_query(Options) ->
    case whereis(?MODULE) of
        undefined -> {error, unavailable};
        _ -> available_call(fun() -> opendsc_alarm_store:history_query(Options) end)
    end.

-doc "Acknowledge an active alarm without clearing it; repeat acknowledgement is idempotent. Introduced in F5 (unreleased).".
-spec ack(term(), term()) -> ok | {error, atom()}.
ack(Key, Operator) ->
    case valid_operator(Operator) of
        true -> available_call(fun() -> gen_server:call(?MODULE, {ack, Key, Operator}) end);
        false -> {error, invalid_operator}
    end.

-doc "Initialize the alarm API process. Introduced in F5 (unreleased).".
init([]) -> {ok, #{}}.
-doc "Handle a synchronous request to the alarm API process. Introduced in F5 (unreleased).".
handle_call({submit, Type, Object, Severity, Event}, _, State) ->
    {reply, available_call(fun() -> opendsc_alarm_store:submit(Type, Object, Severity, Event) end),
        State};
handle_call({condition, Version, Action}, _, State) ->
    {reply, available_call(fun() -> opendsc_alarm_store:condition(Version, Action) end), State};
handle_call(active, _, State) ->
    {reply, available_call(fun opendsc_alarm_store:active/0), State};
handle_call({history, N}, _, State) ->
    {reply, available_call(fun() -> opendsc_alarm_store:history(N) end), State};
handle_call({ack, Key, Operator}, _, State) ->
    {reply, available_call(fun() -> opendsc_alarm_store:ack(Key, Operator) end), State};
handle_call(_, _, State) ->
    {reply, {error, unsupported}, State}.
-doc "Handle an asynchronous notification to the alarm API process. Introduced in F5 (unreleased).".
handle_cast(_, State) -> {noreply, State}.
-doc "Handle an ordinary message delivered to the alarm API process. Introduced in F5 (unreleased).".
handle_info(_, State) -> {noreply, State}.
-doc "Terminate the alarm API process. Introduced in F5 (unreleased).".
terminate(_, _) -> ok.
-doc "Preserve the alarm API process state during a code change. Introduced in F5 (unreleased).".
code_change(_, State, _) -> {ok, State}.

submit(Type, Object, Severity, Event) ->
    available_call(fun() ->
        gen_server:call(?MODULE, {submit, Type, Object, Severity, Event})
    end).

available_call(Fun) ->
    try
        Fun()
    catch
        exit:{noproc, _} -> {error, unavailable};
        exit:{normal, _} -> {error, unavailable};
        exit:{shutdown, _} -> {error, unavailable};
        exit:{{shutdown, _}, _} -> {error, unavailable}
    end.

valid_operator(Operator) when
    is_binary(Operator), byte_size(Operator) > 0, byte_size(Operator) =< 128
->
    case unicode:characters_to_list(Operator) of
        Characters when is_list(Characters) ->
            lists:all(fun(C) -> C >= 32 andalso (C < 127 orelse C > 159) end, Characters);
        _ ->
            false
    end;
valid_operator(_) ->
    false.
