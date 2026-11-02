-module(opendsc_socket).
-moduledoc "Pinned OTP 29.1.2 socket delegation; never replaces TCP ownership or framing.".
-export([listen/2,accept/1,connect/3,send/2,close/1,setopts/2,sockname/1,peername/1,getstat/1]).

-doc "Delegate listening and synchronously report the bind result.".
listen(Port,Opts) ->
    Result = gen_tcp:listen(Port,Opts),
    Ready = case Result of {ok,_} -> ok; {error,_} = Error -> Error end,
    ok = opendsc_registry:listener_result(Ready),
    Result.
-doc "Accept and record actual endpoints before returning the original socket.".
accept(Socket) -> observed(gen_tcp:accept(Socket)).
-doc "Connect and record actual endpoints before returning the original socket.".
connect(Address,Port,Opts) -> observed(gen_tcp:connect(Address,Port,Opts)).
-doc "Delegate send unchanged; Diameter acknowledges successful transmission.".
send(Socket,Data) -> gen_tcp:send(Socket,Data).
-doc "Close the original socket through gen_tcp.".
close(Socket) -> gen_tcp:close(Socket).
-doc "Apply inet socket options unchanged.".
setopts(Socket,Opts) -> inet:setopts(Socket,Opts).
-doc "Return inet's actual local endpoint.".
sockname(Socket) -> inet:sockname(Socket).
-doc "Return inet's actual remote endpoint.".
peername(Socket) -> inet:peername(Socket).
-doc "Return inet socket statistics unchanged.".
getstat(Socket) -> inet:getstat(Socket).

observed({ok,Socket}) ->
    case {inet:sockname(Socket),inet:peername(Socket)} of
        {{ok,{Local,LPort}},{ok,{Remote,RPort}}} ->
            ok = opendsc_registry:endpoints(self(),Socket,Local,LPort,Remote,RPort),
            {ok,Socket};
        _ ->
            ok = gen_tcp:close(Socket),
            opendsc_log:emit(<<"diameter.integration.error">>,
                             #{reason => endpoint_observation_failed}),
            {error,endpoint_observation_failed}
    end;
observed({error,Reason} = Error) ->
    ok = opendsc_registry:socket_failed(self(),Reason),
    Error.
