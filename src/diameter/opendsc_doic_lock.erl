-module(opendsc_doic_lock).
-moduledoc """
Hold an exclusive local advisory lock on the protected configuration directory.

The lock is a local writer-exclusion primitive, not evidence of remote fencing,
authority compliance, credential protection, or permission to serve Diameter.
Its linked owner must stop using the ledger if the lock process exits or
`check/1` fails. The directory must remain private and must not be renamed or
replaced while in use.

## Configuration

This module reads no configuration.
The caller supplies the protected state directory and release root. Linux
util-linux `flock`, `/bin/sh`, and `/bin/cat` are required.
""".
-behaviour(gen_server).

-include_lib("kernel/include/file.hrl").

-export([start_link/2, check/1]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3, format_status/1]).

-define(START_TIMEOUT_MS, 2000).
-define(CONFLICT_EXIT, 73).

-doc """
Acquire the local writer lock without waiting for another holder. The linked
owner must keep this process alive throughout all ledger operations and
recheck it before use. Introduced in 0.1.0.
""".
-spec start_link(file:filename_all(), file:filename_all()) ->
    {ok, pid()} | {error, term()}.
start_link(Directory, ReleaseRoot) ->
    gen_server:start_link(?MODULE, {Directory, ReleaseRoot}, []).

-doc "Check that the lock helper and the original protected directory still exist. Introduced in 0.1.0.".
-spec check(pid()) -> ok | {error, term()}.
check(Pid) ->
    try gen_server:call(Pid, check) of
        Result -> Result
    catch
        exit:{Reason, {gen_server, call, _}} -> {error, {lock_unavailable, Reason}}
    end.

-doc "gen_server init/1 callback: validate the directory and acquire the lock. Introduced in 0.1.0.".
-spec init(term()) -> {ok, map()} | {stop, term()}.
init({Directory, ReleaseRoot}) ->
    case directory_identity(Directory, ReleaseRoot) of
        {ok, Identity} ->
            acquire(Directory, ReleaseRoot, Identity);
        {error, Reason} ->
            {stop, Reason}
    end.

acquire(Directory, ReleaseRoot, Identity) ->
    case {filelib:is_regular("/usr/bin/flock"), filelib:is_regular("/bin/sh"), filelib:is_regular("/bin/cat")} of
        {false, _, _} ->
            {stop, flock_unavailable};
        {_, false, _} ->
            {stop, shell_unavailable};
        {_, _, false} ->
            {stop, cat_unavailable};
        {true, true, true} ->
            start_helper("/usr/bin/flock", Directory, ReleaseRoot, Identity)
    end.

start_helper(Flock, Directory, ReleaseRoot, Identity) ->
    try
        open_port(
            {spawn_executable, Flock},
            [
                binary,
                {line, 64},
                exit_status,
                use_stdio,
                stderr_to_stdout,
                {args, [
                    "-F", "-n", "-E", integer_to_list(?CONFLICT_EXIT), Directory,
                    "/bin/sh", "-c", "printf 'LOCKED\\n'; exec /bin/cat"
                ]}
            ]
        )
    of
        Port ->
            await_helper(Port, Directory, ReleaseRoot, Identity)
    catch
        error:Reason -> {stop, {lock_helper_start_failed, Reason}}
    end.

await_helper(Port, Directory, ReleaseRoot, Identity) ->
    receive
        {Port, {data, {eol, <<"LOCKED">>}}} ->
            case directory_identity(Directory, ReleaseRoot) of
                {ok, Identity} ->
                    {ok, #{
                        state_version => 1,
                        port => Port,
                        port_monitor => monitor(port, Port),
                        directory => Directory,
                        release_root => ReleaseRoot,
                        identity => Identity
                    }};
                _ ->
                    close_helper(Port),
                    {stop, directory_changed}
            end;
        {Port, {exit_status, ?CONFLICT_EXIT}} ->
            {stop, locked};
        {Port, {exit_status, Status}} ->
            {stop, {lock_helper_failed, Status}};
        {Port, {data, _}} ->
            close_helper(Port),
            {stop, invalid_lock_helper_response}
    after ?START_TIMEOUT_MS ->
        close_helper(Port),
        {stop, lock_helper_timeout}
    end.

-doc "gen_server handle_call/3 callback: verify the protected lock context. Introduced in 0.1.0.".
-spec handle_call(term(), gen_server:from(), map()) -> {reply, term(), map()}.
handle_call(check, _From, #{
    port := Port, directory := Directory, release_root := Release, identity := Identity
} = State) ->
    Reply =
        case {erlang:port_info(Port), directory_identity(Directory, Release)} of
            {undefined, _} -> {error, lock_unavailable};
            {_, {ok, Identity}} -> ok;
            _ -> {error, directory_changed}
        end,
    {reply, Reply, State}.

-doc "gen_server handle_cast/2 callback. Introduced in 0.1.0.".
-spec handle_cast(term(), map()) -> {noreply, map()}.
handle_cast(_Message, State) ->
    {noreply, State}.

-doc "gen_server handle_info/2 callback: stop if the lock helper exits. Introduced in 0.1.0.".
-spec handle_info(term(), map()) -> {noreply, map()} | {stop, term(), map()}.
handle_info({Port, {exit_status, Status}}, #{port := Port} = State) ->
    {stop, {lock_lost, Status}, State};
handle_info({'DOWN', Monitor, port, Port, Reason}, #{
    port := Port, port_monitor := Monitor
} = State) ->
    {stop, {lock_lost, Reason}, State};
handle_info({Port, {data, _}}, #{port := Port} = State) ->
    {stop, invalid_lock_helper_response, State};
handle_info(_Message, State) ->
    {noreply, State}.

-doc "gen_server terminate/2 callback: release the helper and its lock. Introduced in 0.1.0.".
-spec terminate(term(), map()) -> ok.
terminate(_Reason, #{port := Port}) ->
    close_helper(Port).

-doc "gen_server code_change/3 callback: retain the versioned lock state. Introduced in 0.1.0.".
-spec code_change(term(), map(), term()) -> {ok, map()} | {error, term()}.
code_change(_OldVersion, #{state_version := 1} = State, _Extra) ->
    {ok, State};
code_change(_OldVersion, _State, _Extra) ->
    {error, unsupported_state_version}.

-doc "Redact filesystem paths and lock details from status and crash reports. Introduced in 0.1.0.".
-spec format_status(map()) -> map().
format_status(#{state := State} = Status) ->
    (maps:with([status, parent, module], Status))#{
        state => maps:with([state_version], State),
        message => redacted,
        reason => redacted,
        log => []
    }.

directory_identity(Directory, ReleaseRoot) ->
    Probe = filename:join(Directory, ".opendsc-doic-lock-probe"),
    case opendsc_alarm_history_path:validate(Probe, ReleaseRoot) of
        ok ->
            case file:read_link_info(Directory) of
                {ok, #file_info{
                    type = directory, mode = Mode, major_device = Major,
                    minor_device = Minor, inode = Inode, uid = Uid, gid = Gid
                }} when Mode band 8#7777 =:= 8#700 ->
                    {ok, {Major, Minor, Inode, Uid, Gid, Mode}};
                _ ->
                    {error, invalid_directory}
            end;
        {error, Reason} ->
            {error, Reason}
    end.

close_helper(Port) ->
    try erlang:port_close(Port) of
        true -> ok
    catch
        error:badarg -> ok
    end.
