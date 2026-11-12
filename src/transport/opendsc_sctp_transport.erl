-module(opendsc_sctp_transport).
-moduledoc <<
    "Diameter transport-start callback for SCTP on pinned OTP.\n\n",
    "It wraps `diameter_sctp`, registers the owner like `opendsc_transport`, and reports the\n",
    "actual association address sets to the registry before the first Diameter message.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-include_lib("kernel/include/inet_sctp.hrl").
-export([start/3, message/3, path_transition/4]).
-define(POLL_MS, 1000).
%% routing_context/1 is typed with the opaque diameter peer reference; the owner pid is that reference.
-dialyzer({nowarn_function, [context/1]}).

-doc "Diameter transport start/3 callback for SCTP: register the owner, start diameter_sctp with the observing message callback, publish listener readiness, and attach the transport pid. Introduced in 0.1.0.".
start({Type, Ref} = Transport, Service, Config) ->
    Peer = proplists:get_value(opendsc_peer, Config),
    Metadata = proplists:get_value(opendsc_generation, Config, Peer),
    Device = proplists:get_value(opendsc_device, Config, undefined),
    Rest = proplists:delete(
        opendsc_generation, proplists:delete(opendsc_device, proplists:delete(opendsc_peer, Config))
    ),
    ok = opendsc_registry:begin_owner(self(), Ref, Type, Metadata),
    Result =
        try
            diameter_sctp:start(
                Transport,
                Service,
                [
                    {sender, false},
                    {message_cb, {?MODULE, message, [Device]}}
                    | Rest
                ]
            )
        catch
            Class:Reason -> {error, {Class, Reason}}
        end,
    case Result of
        {ok, Pid, _Addresses} ->
            ok = opendsc_registry:attach(self(), Pid),
            Type =:= connect andalso (ok = opendsc_registry:local_socket_started(self())),
            listener_ready(Type),
            Result;
        {error, Error} = Failure ->
            case Type of
                accept -> listener_failed(Error);
                connect ->
                    ok = opendsc_registry:connect_start_failed(
                        self(), connect_start_error(Error)
                    )
            end,
            Failure
    end.

connect_start_error({Class, Reason}) when Class =:= error; Class =:= exit ->
    connect_start_error(Reason);
connect_start_error(Reason) when is_atom(Reason); is_binary(Reason); is_integer(Reason) ->
    Reason;
connect_start_error(_) ->
    sctp_connect_start_failed.

-doc "Diameter message callback: record the association endpoints once, then delegate to the shared message observer. Introduced in 0.1.0.".
message(Direction, Msg, Device) ->
    ok = observe_endpoints(Device),
    opendsc_transport:message(Direction, Msg).

listener_ready(accept) -> ok = opendsc_registry:listener_result(ok);
listener_ready(connect) -> ok.

listener_failed(Reason) -> ok = opendsc_registry:listener_result({error, Reason}).

observe_endpoints(Device) ->
    case erlang:get(opendsc_sctp_endpoints) of
        true ->
            ok;
        undefined ->
            erlang:put(opendsc_sctp_endpoints, true),
            case socket() of
                undefined -> ok;
                Socket ->
                    record(Socket, Device),
                    start_poller(self(), Socket)
            end
    end.

socket() ->
    {links, Links} = erlang:process_info(self(), links),
    case [P || P <- Links, is_port(P)] of
        [Socket | _] -> Socket;
        [] -> undefined
    end.

record(Socket, Device) ->
    case {inet:socknames(Socket), inet:peernames(Socket)} of
        {{ok, [{_, LPort} | _] = Locals}, {ok, [{_, RPort} | _] = Remotes}} ->
            ok = opendsc_registry:sctp_endpoints(
                self(),
                Socket,
                [A || {A, _} <- Locals],
                LPort,
                [A || {A, _} <- Remotes],
                RPort,
                Device
            );
        _ ->
            opendsc_log:emit(
                <<"diameter.integration.error">>,
                #{reason => endpoint_observation_failed}
            )
    end.

start_poller(Owner, Socket) ->
    case {inet:peernames(Socket), inet:getopts(Socket, [{sctp_status, #sctp_status{assoc_id = 0}}])} of
        {{ok, Remotes}, {ok, _}} ->
            _ = spawn(fun() ->
                Ref = erlang:monitor(process, Owner),
                poll(Owner, Socket, Ref, Remotes, #{})
            end),
            ok;
        _ ->
            ok
    end.

poll(Owner, Socket, Ref, Remotes, States) ->
    receive
        {'DOWN', Ref, process, Owner, _} -> clear_all(States)
    after ?POLL_MS ->
        poll(Owner, Socket, Ref, Remotes, observe(Owner, Socket, Remotes, States))
    end.

getopt(Socket, Opt) ->
    try
        inet:getopts(Socket, [Opt])
    catch
        _:_ -> error
    end.

observe(Owner, Socket, Remotes, States) ->
    lists:foldl(
        fun({Addr, Port}, Acc) ->
            Opt = {sctp_get_peer_addr_info, #sctp_paddrinfo{assoc_id = 0, address = {Addr, Port}}},
            case getopt(Socket, Opt) of
                {ok, [{_, #sctp_paddrinfo{state = State}}]} ->
                    transition(Owner, Addr, State =:= active, Acc);
                _ ->
                    Acc
            end
        end,
        States,
        Remotes
    ).

-doc "Apply one observed path state to the per-address state map, emitting path_down or path_up and raising or clearing the alarm on a change; returns the updated map. Introduced in 0.1.0.".
-spec path_transition(pid(), inet:ip_address(), boolean(), map()) -> map().
path_transition(Owner, Addr, Active, States) -> transition(Owner, Addr, Active, States).

transition(Owner, Addr, Active, States) ->
    case maps:find(Addr, States) of
        {ok, {Active, _}} ->
            States;
        {ok, {true, _}} ->
            States#{Addr => {false, path_down(Owner, Addr)}};
        {ok, {false, Id}} ->
            path_up(Addr, Id),
            States#{Addr => {true, undefined}};
        error when Active ->
            States#{Addr => {true, undefined}};
        error ->
            States#{Addr => {false, path_down(Owner, Addr)}}
    end.

fields(Addr) -> #{remote_address => Addr, transport_protocol => sctp}.

path_down(Owner, Addr) ->
    opendsc_log:emit(<<"diameter.sctp.path_down">>, (fields(Addr))#{reason => path_inactive}),
    Id = path_object(context(Owner), Addr),
    _ = Id =/= undefined andalso
        opendsc_alarm:raise(sctp_path_down, Id, minor, #{reason => sctp_path_down}),
    Id.

path_up(Addr, Id) ->
    opendsc_log:emit(<<"diameter.sctp.path_up">>, fields(Addr)),
    _ = Id =/= undefined andalso opendsc_alarm:clear(sctp_path_down, Id),
    ok.

context(Owner) ->
    try
        opendsc_registry:routing_context(Owner)
    catch
        _:_ -> #{}
    end.

path_object(Context, Addr) ->
    case lists:keyfind(peer_id, 1, maps:to_list(Context)) of
        {_, PeerId} when is_binary(PeerId) ->
            {peer, <<PeerId/binary, "/", (list_to_binary(inet:ntoa(Addr)))/binary>>};
        _ ->
            undefined
    end.

clear_all(States) ->
    maps:foreach(
        fun
            (_, {false, Id}) when Id =/= undefined -> opendsc_alarm:clear(sctp_path_down, Id);
            (_, _) -> ok
        end,
        States
    ).
