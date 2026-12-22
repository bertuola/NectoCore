-module(opendsc_socket).
-moduledoc <<
    "Pinned OTP 29.1.2 socket delegation; never replaces TCP ownership or framing.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-export([
    listen/2, accept/1, connect/3, send/2, close/1, setopts/2, sockname/1, peername/1, getstat/1
]).

-doc "Call gen_tcp:listen/2 and synchronously report its bind result to the registry; return the original socket or error. Introduced in 0.1.0.".
listen(Port, Opts) ->
    ListenOpts = [
        {reuseaddr, true},
        {backlog, 32}
        | proplists:delete(backlog, proplists:delete(reuseaddr, Opts))
    ],
    Result = gen_tcp:listen(Port, ListenOpts),
    Ready =
        case Result of
            {ok, _} -> ok;
            {error, _} = Error -> Error
        end,
    ok = opendsc_registry:listener_result(Ready),
    Result.
-doc "Accept a TCP connection and record observed local/remote endpoints before returning the socket; propagate accept errors. Introduced in 0.1.0.".
accept(Socket) -> observed(gen_tcp:accept(Socket)).
-doc "Connect to the configured endpoint and record observed local/remote endpoints before returning the socket; propagate connect errors. Introduced in 0.1.0.".
connect(Address, Port, Opts) ->
    try gen_tcp:connect(Address, Port, Opts) of
        Result -> observed(Result)
    catch
        Class:badarg:Stack ->
            case lists:keyfind(bind_to_device, 1, Opts) of
                {bind_to_device, _} -> observed({error, badarg});
                false -> erlang:raise(Class, badarg, Stack)
            end
    end.
-doc "Delegate the supplied bytes to gen_tcp:send/2 and return its result unchanged. Introduced in 0.1.0.".
send(Socket, Data) -> gen_tcp:send(Socket, Data).
-doc "Close the supplied TCP socket through gen_tcp:close/1 and return its result. Introduced in 0.1.0.".
close(Socket) -> gen_tcp:close(Socket).
-doc "Apply the supplied socket options through inet:setopts/2 and return its result. Introduced in 0.1.0.".
setopts(Socket, Opts) -> inet:setopts(Socket, Opts).
-doc "Return the socket's actual local address and port using inet:sockname/1. Introduced in 0.1.0.".
sockname(Socket) -> inet:sockname(Socket).
-doc "Return the socket's actual remote address and port using inet:peername/1. Introduced in 0.1.0.".
peername(Socket) -> inet:peername(Socket).
-doc "Return the socket statistics from inet:getstat/1 unchanged. Introduced in 0.1.0.".
getstat(Socket) -> inet:getstat(Socket).

observed({ok, Socket}) ->
    case {inet:sockname(Socket), inet:peername(Socket)} of
        {{ok, {Local, LPort}}, {ok, {Remote, RPort}}} ->
            ok = opendsc_registry:endpoints(self(), Socket, Local, LPort, Remote, RPort),
            {ok, Socket};
        _ ->
            ok = gen_tcp:close(Socket),
            necto_core_log:emit(
                <<"diameter.integration.error">>,
                #{reason => endpoint_observation_failed}
            ),
            {error, endpoint_observation_failed}
    end;
observed({error, Reason} = Error) ->
    ok = opendsc_registry:socket_failed(self(), Reason),
    Error.
