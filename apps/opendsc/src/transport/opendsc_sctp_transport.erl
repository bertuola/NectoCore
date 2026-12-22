-module(opendsc_sctp_transport).
-moduledoc <<
    "Diameter transport-start callback for SCTP on pinned OTP.\n\n",
    "It wraps `diameter_sctp`, registers the owner like `opendsc_transport`, and reports the\n",
    "actual association address sets to the registry before the first Diameter message.\n\n",
    "A transport-owned monitor polls path state every second. Initialization and query\n",
    "failures are reported once per failure episode and retried on the next poll, without\n",
    "inventing path state or clearing alarms on a failed read. Owner death clears alarms.\n\n",
    "## Configuration\n\n",
    "The early endpoint observer reads the staged peer definition below; it does not\n",
    "decode the operational file. It retries endpoint discovery every 20 ms until ready\n",
    "or transport death. Accepted associations are recorded before endpoint publication\n",
    "so an early close remains anonymous and unknown endpoint fields stay null; this does\n",
    "not change the one-second path-state polling interval.\n\n",
    "| Parameter | Source | Type | Default | Valid values | Change class | Effect |\n",
    "|---|---|---|---|---|---|---|\n",
    "| peers[].direction | peer_file | Enum | required | inbound or outbound; unknown JSON fields reject the complete document | warm | document rejection |\n",
    "| peers[].port | peer_file | Integer | required | Outbound only, 1 through 65535; forbidden for inbound peers | warm | document rejection |\n",
    "| peers[].addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with address; count must equal local_addresses | warm | document rejection |\n\n",
    "It fixes `sender` to `false` and `packet` to `raw`\n",
    "so the receive callback can retain the SCTP association ID, then restores the usual\n",
    "Diameter packet and stream metadata before forwarding to OTP.\n"
>>.
-include_lib("kernel/include/inet_sctp.hrl").
-include_lib("diameter/include/diameter.hrl").
-export([start/3, message/3, path_transition/4]).
-ifdef(TEST).
-export([clear_all/1, start_poller/3, observe/6, test_query/1, test_endpoint_observer/1]).
-endif.
-define(POLL_MS, 1000).

-doc "Diameter transport start/3 callback for SCTP: register the owner, start diameter_sctp with the observing message callback, publish listener readiness, and attach the transport pid. Introduced in 0.1.0.".
start(Transport, Service, Config) ->
    case necto_diameter_sctp_params:runtime_eligible() of
        ok ->
            start_eligible(Transport, Service, Config);
        {error, Reason} = Error ->
            necto_core_log:emit(<<"diameter.integration.error">>, #{reason => Reason}),
            Error
    end.

start_eligible({Type, Ref} = Transport, Service, Config) ->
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
                    {packet, raw},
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
            _ = spawn(fun() ->
                Monitor = erlang:monitor(process, Pid),
                initial_endpoints(Pid, Type, Device, Peer, Monitor, false)
            end),
            Type =:= connect andalso (ok = opendsc_registry:local_socket_started(self())),
            listener_ready(Type),
            Result;
        {error, Error} = Failure ->
            case Type of
                accept ->
                    listener_failed(Error);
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

-doc "Diameter message callback: use received SCTP ancillary metadata for association-specific endpoint observation, preserve stream metadata, then delegate to the shared message observer. Introduced in 0.1.0.".
message(recv, {[#sctp_sndrcvinfo{assoc_id = Assoc, stream = Stream}], Bin}, Device) ->
    ok = opendsc_registry:sctp_accepted(self()),
    ok = observe_endpoints(Device, Assoc),
    opendsc_transport:message(recv, #diameter_packet{bin = Bin, transport_data = {stream, Stream}});
message(Direction, Msg, _Device) ->
    opendsc_transport:message(Direction, Msg).

listener_ready(accept) -> ok = opendsc_registry:listener_result(ok);
listener_ready(connect) -> ok.

listener_failed(Reason) -> ok = opendsc_registry:listener_result({error, Reason}).

observe_endpoints(Device, Assoc) ->
    case erlang:get(opendsc_sctp_endpoints) of
        {_Socket, _Association} ->
            ok;
        undefined ->
            case socket() of
                undefined ->
                    ok;
                Socket ->
                    ok = record(Socket, Device, Assoc),
                    erlang:put(opendsc_sctp_endpoints, {Socket, Assoc}),
                    start_poller(self(), Socket, Assoc)
            end
    end.

socket() ->
    {links, Links} = erlang:process_info(self(), links),
    case [P || P <- Links, is_port(P)] of
        [Socket | _] -> Socket;
        [] -> undefined
    end.

initial_endpoints(Pid, Type, Device, Peer, Ref, Reported) ->
    receive
        {'DOWN', Ref, process, Pid, _} -> ok
    after 20 ->
        Context = opendsc_registry:transport_context(Pid),
        case maps:is_key(sctp_remote_addresses, Context) of
            true ->
                ok;
            false ->
                case process_info(Pid, links) of
                    undefined ->
                        ok;
                    {links, Links} ->
                        case [Port || Port <- Links, is_port(Port)] of
                            [] ->
                                initial_endpoints(Pid, Type, Device, Peer, Ref, Reported);
                            [Socket | _] ->
                                case initial_endpoint_record(Pid, Socket, Device, Peer, Type) of
                                    ok ->
                                        ok;
                                    {error, closed_owner} ->
                                        ok;
                                    {error, missing_sctp_accept_owner} ->
                                        ok;
                                    pending ->
                                        case Reported of
                                            true -> ok;
                                            false ->
                                                necto_core_log:emit(
                                                    <<"diameter.integration.error">>,
                                                    Context#{
                                                        reason => endpoint_observation_failed,
                                                        transport_protocol => sctp
                                                    }
                                                )
                                        end,
                                        initial_endpoints(Pid, Type, Device, Peer, Ref, true)
                                end
                        end
                end
        end
    end.

initial_endpoint_record(Pid, Socket, Device, Peer, Type) ->
    case initial_association(Socket, Peer) of
        {ok, Assoc} ->
            case sctp_accepted(Pid, Type) of
                ok ->
                    endpoint_observer(Pid),
                    record_initial_endpoints(Pid, Socket, Device, Assoc);
                {error, missing_sctp_accept_owner} = Error -> Error
            end;
        pending -> pending
    end.

sctp_accepted(_, connect) -> ok;
sctp_accepted(Transport, accept) -> opendsc_registry:sctp_accepted(Transport).

-ifdef(TEST).
endpoint_observer(Transport) ->
    case persistent_term:get({?MODULE, endpoint_observer}, undefined) of
        undefined -> ok;
        Fun -> Fun(Transport)
    end.
-else.
endpoint_observer(_) -> ok.
-endif.

initial_association(Socket, #{direction := outbound, addresses := Remotes} = Peer) ->
    initial_association(Socket, Remotes, maps:get(port, Peer, 3868));
initial_association(_, _) ->
    {ok, 0}.

initial_association(_, [], _) ->
    pending;
initial_association(Socket, [Address | Rest], Port) ->
    Opt = {sctp_get_peer_addr_info, #sctp_paddrinfo{address = {Address, Port}}},
    case query(Socket, {getopts, Opt}) of
        {ok, [{sctp_get_peer_addr_info, #sctp_paddrinfo{assoc_id = Assoc}}]} when Assoc > 0 ->
            {ok, Assoc};
        _ ->
            initial_association(Socket, Rest, Port)
    end.

record_initial_endpoints(Pid, Socket, Device, Assoc) ->
    case {inet:socknames(Socket, Assoc), inet:peernames(Socket, Assoc)} of
        {{ok, [{_, LPort} | _] = Locals}, {ok, [{_, RPort} | _] = Remotes}} when
            LPort > 0, RPort > 0
        ->
            opendsc_registry:sctp_endpoints(
                Pid, Socket, [A || {A, _} <- Locals], LPort,
                [A || {A, _} <- Remotes], RPort, Device
            );
        _ ->
            pending
    end.

record(Socket, Device, Assoc) ->
    case {inet:socknames(Socket, Assoc), inet:peernames(Socket, Assoc)} of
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
            necto_core_log:emit(
                <<"diameter.integration.error">>,
                #{reason => endpoint_observation_failed}
            ),
            error(endpoint_observation_failed)
    end.

-doc "Start an owner-monitored path poller even when initialization needs retry. Exported only in test builds. Introduced in 0.1.0.".
start_poller(Owner, Socket, Assoc) ->
    _ = spawn(fun() ->
        Ref = erlang:monitor(process, Owner),
        poll(Owner, Socket, Assoc, Ref, undefined, #{}, #{})
    end),
    ok.

poll(Owner, Socket, Assoc, Ref, Remotes, States, Failures) ->
    receive
        {'DOWN', Ref, process, Owner, _} -> clear_all(States)
    after ?POLL_MS ->
        case remote_paths(Socket, Assoc, Remotes) of
            {ok, Paths} ->
                {NextStates, NextFailures} = observe(
                    Owner, Socket, Assoc, Paths, States, maps:remove(initialization, Failures)
                ),
                poll(Owner, Socket, Assoc, Ref, Paths, NextStates, NextFailures);
            error ->
                NextFailures = observation_failed(
                    Owner, #{}, sctp_monitor_initialization_failed, initialization, Failures
                ),
                poll(Owner, Socket, Assoc, Ref, undefined, States, NextFailures)
        end
    end.

remote_paths(_, _, [_ | _] = Remotes) ->
    {ok, Remotes};
remote_paths(Socket, Assoc, undefined) ->
    case query(Socket, {peernames, Assoc}) of
        {ok, [_ | _] = Remotes} ->
            case query(Socket, {getopts, {sctp_status, #sctp_status{assoc_id = Assoc}}}) of
                {ok, [{sctp_status, #sctp_status{}}]} -> {ok, Remotes};
                _ -> error
            end;
        _ ->
            error
    end.

-ifdef(TEST).
-doc "Override socket queries for deterministic failure/recovery tests; undefined restores native queries. Exported only in test builds. Introduced in 0.1.0.".
test_query(undefined) ->
    persistent_term:erase({?MODULE, query}),
    ok;
test_query(Fun) when is_function(Fun, 2) ->
    persistent_term:put({?MODULE, query}, Fun),
    ok.

-doc "Install an endpoint-observer callback for deterministic race tests; undefined removes it. The callback runs after an inbound association is accepted and before its endpoints are published. Exported only in test builds. Introduced in 0.1.0.".
-spec test_endpoint_observer(undefined | fun((pid()) -> term())) -> ok.
test_endpoint_observer(undefined) ->
    persistent_term:erase({?MODULE, endpoint_observer}),
    ok;
test_endpoint_observer(Fun) when is_function(Fun, 1) ->
    persistent_term:put({?MODULE, endpoint_observer}, Fun),
    ok.

query(Socket, Operation) ->
    case persistent_term:get({?MODULE, query}, undefined) of
        undefined -> native_query(Socket, Operation);
        Fun -> Fun(Socket, Operation)
    end.
-else.
query(Socket, Operation) ->
    native_query(Socket, Operation).
-endif.

native_query(Socket, Operation) ->
    try
        case Operation of
            {peernames, Assoc} -> inet:peernames(Socket, Assoc);
            {getopts, Opt} -> inet:getopts(Socket, [Opt])
        end
    catch
        error:badarg -> {error, invalid_socket};
        error:function_clause -> {error, invalid_socket};
        exit:{noproc, _} -> {error, socket_unavailable}
    end.

-doc "Read paths without changing transition/alarm state on failed queries; deduplicate diagnostics until reads recover. Exported only in test builds. Introduced in 0.1.0.".
observe(Owner, Socket, Assoc, Remotes, States, Failures) ->
    lists:foldl(
        fun({Addr, Port}, {Acc, Failed}) ->
            Opt =
                {sctp_get_peer_addr_info, #sctp_paddrinfo{assoc_id = Assoc, address = {Addr, Port}}},
            case query(Socket, {getopts, Opt}) of
                {ok, [{sctp_get_peer_addr_info, #sctp_paddrinfo{state = State}}]} when
                    State =:= active; State =:= inactive; State =:= unconfirmed
                ->
                    {transition(Owner, Addr, State =:= active, Acc), maps:remove(Addr, Failed)};
                _ ->
                    {Acc, observation_failed(Owner, fields(Addr), sctp_path_query_failed, Addr, Failed)}
            end
        end,
        {States, Failures},
        Remotes
    ).

observation_failed(Owner, Fields, Reason, Key, Failures) ->
    case maps:is_key(Key, Failures) of
        true ->
            ok;
        false ->
            Context =
                try
                    opendsc_registry:transport_context(Owner)
                catch
                    exit:{RegistryReason, _} when
                        RegistryReason =:= noproc;
                        RegistryReason =:= normal;
                        RegistryReason =:= shutdown
                    ->
                        #{}
                end,
            necto_core_log:emit(
                <<"diameter.integration.error">>,
                (maps:merge(Context, Fields))#{reason => Reason, transport_protocol => sctp}
            )
    end,
    Failures#{Key => true}.

-doc "Apply a path state only for a live admitted SCTP peer; retain ignored observations and prior alarm state without emitting normal transitions. Introduced in 0.1.0.".
-spec path_transition(pid(), inet:ip_address(), boolean(), map()) -> map().
path_transition(Owner, Addr, Active, States) -> transition(Owner, Addr, Active, States).

transition(Owner, Addr, Active, States) ->
    Previous = maps:find(Addr, States),
    case context(Owner, Addr) of
        {ok, Context} ->
            live_transition(Context, Addr, Active, observed_previous(Previous), States);
        {ignore, Reason, Context} ->
            ignored_transition(Context, Addr, Reason, Previous, States)
    end.

live_transition(Context, Addr, Active, Previous, States) ->
    case {Active, Previous} of
        {true, {ok, {true, undefined}}} ->
            States#{Addr => {true, undefined}};
        _ ->
            path_event(Context, Addr, Active, Previous),
            Id =
                case Previous of
                    {ok, {_, Existing}} -> Existing;
                    error -> path_object(Context, Addr)
                end,
            case Active of
                false ->
                    Raised = raise_path(Context, Addr),
                    Retained =
                        case {Raised, Previous} of
                            {Failed, {ok, {_, RetainedId}}} when
                                (Failed =:= pending orelse Failed =:= undefined),
                                RetainedId =/= undefined,
                                RetainedId =/= pending
                            ->
                                RetainedId;
                            _ ->
                                Raised
                        end,
                    States#{Addr => {false, Retained}};
                true ->
                    case clear_path(Id) of
                        ok -> States#{Addr => {true, undefined}};
                        error -> States#{Addr => {true, Id}}
                    end
            end
    end.

observed_previous({ok, {ignored, undefined, _}}) -> error;
observed_previous({ok, {ignored, Previous, _}}) -> {ok, Previous};
observed_previous(Previous) -> Previous.

ignored_transition(Context, Addr, Reason, Previous, States) ->
    case Previous of
        {ok, {ignored, _, Reason}} ->
            ok;
        _ ->
            necto_core_log:emit(
                <<"diameter.sctp.path_ignored">>,
                (maps:merge(Context, fields(Addr)))#{reason => Reason}
            )
    end,
    Retained =
        case observed_previous(Previous) of
            error ->
                undefined;
            {ok, Prior} when Reason =:= path_peer_not_up ->
                Prior;
            {ok, {Active, Id} = Prior} ->
                case clear_path(Id) of
                    ok -> {Active, undefined};
                    error -> Prior
                end
        end,
    States#{Addr => {ignored, Retained, Reason}}.

fields(Addr) -> #{remote_address => Addr, transport_protocol => sctp}.

path_event(_, _, Active, {ok, {Active, _}}) ->
    ok;
path_event(_, _, true, error) ->
    ok;
path_event(Context, Addr, false, _) ->
    necto_core_log:emit(
        <<"diameter.sctp.path_down">>,
        (maps:merge(Context, fields(Addr)))#{reason => path_inactive}
    );
path_event(Context, Addr, true, _) ->
    necto_core_log:emit(<<"diameter.sctp.path_up">>, maps:merge(Context, fields(Addr))).

raise_path(Context, Addr) ->
    Id = path_object(Context, Addr),
    case Id of
        undefined ->
            undefined;
        _ ->
            case
                alarm_result(
                    necto_alarm:raise(sctp_path_down, Id, minor, #{reason => sctp_path_down})
                )
            of
                ok -> Id;
                error -> pending
            end
    end.

clear_path(undefined) -> ok;
clear_path(pending) -> ok;
clear_path(Id) -> alarm_result(necto_alarm:clear(sctp_path_down, Id)).

alarm_result(ok) ->
    ok;
alarm_result({error, Reason}) ->
    necto_core_log:emit(
        <<"diameter.integration.error">>,
        #{reason => sctp_alarm_submission_failed, reason_detail => Reason}
    ),
    error.

context(Owner, Addr) ->
    try
        opendsc_registry:path_context(Owner, Addr)
    catch
        exit:{Reason, _} when Reason =:= noproc; Reason =:= normal; Reason =:= shutdown ->
            {ignore, path_registry_unavailable, #{}}
    end.

path_object(Context, Addr) ->
    case lists:keyfind(peer_id, 1, maps:to_list(Context)) of
        {_, PeerId} when is_binary(PeerId) ->
            {peer, <<PeerId/binary, "/", (list_to_binary(inet:ntoa(Addr)))/binary>>};
        _ ->
            undefined
    end.

-doc "Retain failed association-down alarm clears for retry while their volatile store exists. Exported only in test builds. Introduced in 0.1.0.".
clear_all(States) ->
    Store = whereis(necto_alarm_store),
    Remaining = maps:filter(
        fun(_, State) -> clear_path(state_alarm(State)) =:= error end,
        States
    ),
    case map_size(Remaining) of
        0 ->
            ok;
        _ when is_pid(Store) ->
            Ref = erlang:monitor(process, Store),
            receive
                {'DOWN', Ref, process, Store, _} ->
                    cleanup_retired()
            after ?POLL_MS ->
                erlang:demonitor(Ref, [flush]),
                clear_all(Remaining)
            end;
        _ ->
            cleanup_retired()
    end.

state_alarm({ignored, Previous, _}) -> state_alarm(Previous);
state_alarm({_, Id}) -> Id;
state_alarm(undefined) -> undefined.

cleanup_retired() ->
    necto_core_log:emit(
        <<"diameter.integration.error">>,
        #{reason => sctp_alarm_cleanup_store_lost}
    ),
    {error, alarm_store_unavailable}.
