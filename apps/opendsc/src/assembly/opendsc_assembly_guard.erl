-module(opendsc_assembly_guard).
-moduledoc """
Quiesce configuration before a composed-supervisor restart reaches its guard.

The worker is ordered immediately after the configuration authority, so a
restart of a later runtime child does not quiesce configuration.
""".
-behaviour(gen_server).
-export([
    start_link/0, init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3
]).

-doc "Start the configuration shutdown coordinator. Introduced in 0.1.0. Unreleased P1 addition.".
-spec start_link() -> gen_server:start_ret().
start_link() ->
    gen_server:start_link(?MODULE, [], []).

-doc "Initialize the coordinator state. Introduced in 0.1.0. Unreleased P1 addition.".
init([]) ->
    process_flag(trap_exit, true),
    {ok, #{version => 1}}.

-doc "Reject unsupported synchronous calls. Introduced in 0.1.0. Unreleased P1 addition.".
handle_call(_, _, State) ->
    {reply, {error, unsupported}, State}.

-doc "Ignore casts. Introduced in 0.1.0. Unreleased P1 addition.".
handle_cast(_, State) ->
    {noreply, State}.

-doc "Ignore unrelated messages. Introduced in 0.1.0. Unreleased P1 addition.".
handle_info(_, State) ->
    {noreply, State}.

-doc "Quiesce configuration for an owner restart. Introduced in 0.1.0. Unreleased P1 addition.".
terminate(_, _) ->
    %% A live owner means the supervisor itself is stopping, not restarting it.
    case {whereis(opendsc_config), whereis(opendsc_config_guard), whereis(opendsc_diameter_sup)} of
        {Config, Guard, undefined} when is_pid(Config), is_pid(Guard) ->
            case opendsc_config_guard:status() of
                #{prepared := true} ->
                    ok;
                _ ->
                    case opendsc_config:prepare_stop() of
                        ok -> ok;
                        {error, _} -> exit(guard_quiesce_failed)
                    end
            end;
        _ ->
            ok
    end.

-doc "Preserve the versioned coordinator state. Introduced in 0.1.0. Unreleased P1 addition.".
code_change(_, #{version := 1} = State, _) ->
    {ok, State}.
