-module(opendsc_assembly_ready).
-moduledoc """
Confirm platform readiness after the registration owner restarts its dependants.
""".
-behaviour(gen_server).
-export([
    start_link/0, init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3
]).

-doc "Start the post-restart readiness coordinator. Introduced in 0.1.0. Unreleased P1 addition.".
-spec start_link() -> gen_server:start_ret().
start_link() ->
    gen_server:start_link(?MODULE, [], []).

-doc "Confirm readiness after owner restart. Introduced in 0.1.0. Unreleased P1 addition.".
init([]) ->
    case opendsc_assembly_app:was_started() of
        true ->
            case opendsc_lifecycle:status() of
                #{phase := starting} ->
                    case opendsc_app:resume_boot() of
                        ok -> {ok, #{version => 1}};
                        {error, Reason} -> {stop, Reason}
                    end;
                #{phase := ready} ->
                    {ok, #{version => 1}};
                #{phase := stopping} ->
                    {ok, #{version => 1}};
                _ ->
                    {stop, lifecycle_not_ready}
            end;
        false ->
            {ok, #{version => 1}}
    end.

-doc "Reject unsupported synchronous calls. Introduced in 0.1.0. Unreleased P1 addition.".
handle_call(_, _, State) -> {reply, {error, unsupported}, State}.
-doc "Ignore casts. Introduced in 0.1.0. Unreleased P1 addition.".
handle_cast(_, State) -> {noreply, State}.
-doc "Ignore unrelated messages. Introduced in 0.1.0. Unreleased P1 addition.".
handle_info(_, State) -> {noreply, State}.
-doc "Finish coordinator shutdown. Introduced in 0.1.0. Unreleased P1 addition.".
terminate(_, _) -> ok.
-doc "Preserve the versioned coordinator state. Introduced in 0.1.0. Unreleased P1 addition.".
code_change(_, #{version := 1} = State, _) -> {ok, State}.
