-module(opendsc_registry).
-behaviour(gen_server).
-moduledoc <<
    "Serialized connection associations, inbound reservations, and terminal lifecycle events. The registry owns connection state in a private ETS table and emits only allowlisted diagnostics.\n\n",
    "## Configuration\n\n",
    "| Parameter | Source | Type | Default | Valid values | Change class | Effect |\n",
    "| --- | --- | --- | --- | --- | --- | --- |\n",
    "| origin_host | bootstrap | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | cold | startup failure |\n",
    "| origin_realm | bootstrap | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | cold | startup failure |\n",
    "| tc_ms | bootstrap | Positive integer (ms) | 30000 | Greater than zero | cold | startup failure |\n",
    "| tw_ms | bootstrap | Integer (ms) | 30000 | 6000 or greater | cold | startup failure |\n",
    "| capx_timeout_ms | bootstrap | Positive integer (ms) | 5000 | Greater than zero | cold | startup failure |\n",
    "| dpa_timeout_ms | bootstrap | Positive integer (ms) | 2000 | Greater than zero | cold | startup failure |\n",
    "| peers[].id | peer_file | Nonempty string | required | Unique within the file; duplicate ids and unknown fields reject only that entry | cold | skip log entry |\n",
    "| peers[].origin_host | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot; duplicate hosts are case-insensitive | cold | skip log entry |\n",
    "| peers[].origin_realm | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | cold | skip log entry |\n",
    "| peers[].direction | peer_file | Enum | required | inbound or outbound; unknown JSON fields reject the entry | cold | skip log entry |\n",
    "| peers[].address | peer_file | Literal IP address | required | IPv4 or IPv6 accepted by inet:parse_address/1; exactly one of address or addresses | cold | skip log entry |\n",
    "| peers[].port | peer_file | Integer | required | Outbound only, 1 through 65535; forbidden for inbound peers | cold | skip log entry |\n",
    "| peers[].local_address | peer_file | Literal IP address | required | Required for every peer, inbound or outbound; exactly one of local_address or local_addresses; family must match address | cold | skip log entry |\n",
    "| peers[].addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with address; count must equal local_addresses | cold | skip log entry |\n",
    "| peers[].local_addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with local_address; inbound addresses must be listener addresses | cold | skip log entry |\n",
    "| peers[].transport | peer_file | Enum | tcp | tcp or sctp | cold | skip log entry |\n",
    "| routes | peer_file | Array | [] | Optional array; non-array fails whole-file validation | cold | startup failure |\n",
    "| routes[].realm | peer_file | Diameter identity | required | Case-insensitive realm key; same Application-Id may have distinct ordered match expressions | cold | skip log entry |\n",
    "| routes[].peer_id | peer_file | Nonempty string | optional | Legacy alternative to peers; exact id of a retained valid peer | cold | skip log entry |\n",
    "| routes[].peers | peer_file | Array of candidates | required with peer id alternative | Nonempty; at most four named-route candidates; unique exact retained peer IDs | cold | skip log entry |\n"
>>.
-type identifier_context() :: #{
    peer_id := opendsc_config:peer_id(),
    peer_origin_host := opendsc_config:host(),
    peer_origin_realm := opendsc_config:realm(),
    configured_origin_host := opendsc_config:host(),
    configured_origin_realm := opendsc_config:realm()
}.
-export([start_link/1, begin_owner/3, begin_owner/4, attach/2, endpoints/6, sctp_endpoints/7, admit/3, disconnect/6]).
-export([stopping/0, service_event/1, peer_up/1, request_rejected/3, request_rejected/4]).
-export([metadata/2, socket_failed/2, close_owned/0, await_terminal/1]).
-export([routing_peer/2, routing_owners/1, routing_context/1, routing_event/3]).
-export([prepare_listener/0, listener_result/1, await_listener/0]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-doc "Start the locally registered gen_server with decoded peers and optional validated configuration. Returns the linked server pid or start error. Introduced in 0.1.0.".
-spec start_link(
    [opendsc_config:peer()]
    | {opendsc_config:config(), [opendsc_config:peer()]}
) -> {ok, pid()} | ignore | {error, term()}.
start_link(Peers) -> gen_server:start_link({local, ?MODULE}, ?MODULE, Peers, []).
-doc "Associate an owner process with a transport reference and accept/connect role. Returns ok or a stopping error. Introduced in 0.1.0.".
begin_owner(Owner, Ref, Type) -> begin_owner(Owner, Ref, Type, undefined).
-doc "Associate an owner process with a transport and optional configured peer entry; returns the registry call result. Introduced in 0.1.0.".
begin_owner(Owner, Ref, Type, Peer) ->
    gen_server:call(?MODULE, {begin_owner, Owner, Ref, Type, Peer}).
-doc "Attach the TCP process to its previously registered owner and return ok. Introduced in 0.1.0.".
attach(Owner, Tcp) -> gen_server:call(?MODULE, {attach, Owner, Tcp}).
-doc "Record the accepted socket and actual local/remote endpoints for a TCP process. Returns ok. Introduced in 0.1.0.".
endpoints(Tcp, Socket, Local, LPort, Remote, RPort) ->
    gen_server:call(?MODULE, {endpoints, Tcp, Socket, Local, LPort, Remote, RPort}).
-doc "Record the actual local and remote address sets of an SCTP association for its transport process. Returns ok. Introduced in 0.1.0.".
sctp_endpoints(Pid, Socket, Locals, LPort, Remotes, RPort, Device) ->
    gen_server:call(
        ?MODULE, {sctp_endpoints, Pid, Socket, Locals, LPort, Remotes, RPort, Device}
    ).
-doc "Evaluate observed peer identity and endpoint against configured peers; returns ok, discard, or Diameter result code 3010. Introduced in 0.1.0.".
-spec admit(pid(), opendsc_config:host(), opendsc_config:realm()) ->
    ok | discard | 3010.
admit(Owner, Host, Realm) -> gen_server:call(?MODULE, {admit, Owner, Host, Realm}).
-doc "Observe a sent or received base-protocol disconnect message and update connection lifecycle state. Returns ok. Introduced in 0.1.0.".
disconnect(Tcp, Direction, Request, Hop, End, Cause) ->
    gen_server:call(?MODULE, {disconnect, Tcp, Direction, Request, Hop, End, Cause}).
-doc "Reject new connection associations and return ok. Introduced in 0.1.0.".
stopping() -> gen_server:call(?MODULE, stopping).
-doc "Process a Diameter service event and update peer lifecycle state; unknown events are ignored. Returns ok. Introduced in 0.1.0.".
service_event(Info) -> gen_server:call(?MODULE, {service_event, Info}).
-doc "Record successful peer admission and return ok. Introduced in 0.1.0.".
peer_up(Owner) -> gen_server:call(?MODULE, {peer_up, Owner}).
-doc "Record a rejected request using default result 3002. Returns ok. Introduced in 0.1.0.".
request_rejected(Owner, Command, App) -> request_rejected(Owner, Command, App, 3002).
-doc "Record a rejected request with its command, application, and result code. Returns ok. Introduced in 0.1.0.".
request_rejected(Owner, Command, App, Result) ->
    gen_server:call(?MODULE, {request_rejected, Owner, Command, App, Result}).
-doc "Attach allowlisted capability metadata to an associated owner; returns ok even if the association is missing, after emitting an integration diagnostic. Introduced in 0.1.0.".
metadata(Owner, Fields) -> gen_server:call(?MODULE, {metadata, Owner, Fields}).
-doc "Check that an OTP candidate belongs to the exact admitted configured peer. The caller must additionally check public Diameter connection watchdog state and exchanged application capabilities. Introduced in 0.1.0. Unreleased F3 addition.".
-spec routing_peer(diameter:peer_ref(), opendsc_config:peer_id()) -> boolean().
routing_peer(Owner, PeerId) ->
    gen_server:call(?MODULE, {routing_peer, Owner, PeerId}).
-doc "Return admitted owners for a configured route; explicit candidates still require caller checks of public Diameter connection watchdog state and exchanged application capabilities. Introduced in 0.1.0. Unreleased F3 addition.".
-spec routing_owners(opendsc_config:peer_id()) -> [diameter:peer_ref()].
routing_owners(Id) -> gen_server:call(?MODULE, {routing_owners, Id}).
-doc "Snapshot only allowlisted ingress diagnostics for request-local late-failure observations; never return connectivity or payload state. Introduced in 0.1.0. Unreleased F3 addition.".
-spec routing_context(diameter:peer_ref()) -> map().
routing_context(Owner) -> gen_server:call(?MODULE, {routing_context, Owner}).
-doc "Emit a routing observation with the actual ingress connection context and safe message fields. Introduced in 0.1.0. Unreleased F3 addition.".
-spec routing_event(diameter:peer_ref(), binary(), map()) -> ok.
routing_event(Owner, Event, Fields) ->
    gen_server:call(?MODULE, {routing_event, Owner, Event, Fields}).
-doc "Record a socket startup failure and return ok. Introduced in 0.1.0.".
socket_failed(Tcp, Reason) -> gen_server:call(?MODULE, {socket_failed, Tcp, Reason}).
-doc "Close owned sockets and owner processes during bounded forced teardown. Returns ok. Introduced in 0.1.0.".
close_owned() -> gen_server:call(?MODULE, close_owned).
-doc "Wait for terminal connection observations until the monotonic deadline; returns ok or a terminal-join timeout. Introduced in 0.1.0.".
await_terminal(Deadline) ->
    gen_server:call(
        ?MODULE,
        {await_terminal, Deadline},
        max(1, Deadline - erlang:monotonic_time(millisecond)) + 100
    ).
-doc "Prepare the listener startup handshake and clear stopping state. Returns ok. Introduced in 0.1.0.".
prepare_listener() -> gen_server:call(?MODULE, prepare_listener).
-doc "Publish the listener startup result to any waiter and return ok. Introduced in 0.1.0.".
listener_result(Result) -> gen_server:call(?MODULE, {listener_result, Result}).
-doc "Wait up to six seconds for listener startup and return its result or timeout. Introduced in 0.1.0.".
await_listener() -> gen_server:call(?MODULE, await_listener, 6000).

-doc "Initialize private registry state from decoded peers, or from validated configuration and peers. This is the gen_server callback. Introduced in 0.1.0.".
-spec init(
    [opendsc_config:peer()]
    | {opendsc_config:config(), [opendsc_config:peer()]}
) -> {ok, map()}.
init({C, Peers}) ->
    {ok, S} = init(Peers),
    T = maps:get(table, S),
    lists:foreach(
        fun({Realm, Route}) ->
            true = ets:insert(T, {{route, Realm}, Route})
        end,
        configured_realm_routes(maps:get(routes, C, []))
    ),
    {ok, condition_init(C, Peers, S#{config => C})};
init(Peers) ->
    {ok, #{
        table => ets:new(?MODULE, [set, private]),
        peers => Peers,
        config => #{},
        stopping => false,
        service_active => false,
        attempts => #{},
        recovery_refs => #{},
        reservations => #{},
        monitors => #{},
        conditions => undefined,
        condition_timer => undefined,
        condition_pending => #{}
    }}.

-doc "Handle registry requests, serialize connection/admission state, and return the corresponding reply or deferred waiter state. This is the gen_server callback. Introduced in 0.1.0.".
handle_call(stopping, _, S) ->
    {reply, ok, S#{stopping => true}};
handle_call({routing_peer, Owner, PeerId}, _, S) ->
    C = lookup(maps:get(table, S), {owner, Owner}),
    Eligible =
        not maps:get(stopping, S) andalso
            maps:get(admission_accepted, C, false) andalso
            maps:get(peer_id, C, undefined) =:= PeerId,
    {reply, Eligible, S};
handle_call({routing_owners, Id}, _, S) ->
    Owners = [
        Owner
     || {{owner, Owner}, C} <- ets:tab2list(maps:get(table, S)),
        maps:get(peer_id, C, undefined) =:= Id,
        maps:get(admission_accepted, C, false)
    ],
    {reply, Owners, S};
handle_call({routing_event, Owner, Event, Fields}, _, S) ->
    C = lookup(maps:get(table, S), {owner, Owner}),
    opendsc_log:emit(Event, maps:merge(C, Fields)),
    {reply, ok, S};
handle_call({routing_context, Owner}, _, S) ->
    C = lookup(maps:get(table, S), {owner, Owner}),
    {reply, maps:with(opendsc_log_events:common_fields(), C), S};
handle_call({await_terminal, _}, _, #{monitors := Ms, service_active := false} = S) when
    map_size(Ms) =:= 0
->
    {reply, ok, S};
handle_call({await_terminal, Deadline}, From, S) ->
    Timer = erlang:send_after(
        max(0, Deadline - erlang:monotonic_time(millisecond)),
        self(),
        terminal_join_timeout
    ),
    {noreply, S#{terminal_waiter => {From, Timer}}};
handle_call(prepare_listener, _, S) ->
    {reply, ok, S#{listener => pending, stopping => false}};
handle_call({listener_result, Result}, _, S) ->
    case maps:get(listener, S, pending) of
        {waiting, From, Timer} ->
            _ = erlang:cancel_timer(Timer),
            gen_server:reply(From, Result);
        _ ->
            ok
    end,
    {reply, ok, S#{listener => Result}};
handle_call(await_listener, From, #{listener := pending} = S) ->
    Timer = erlang:send_after(5000, self(), listener_timeout),
    {noreply, S#{listener => {waiting, From, Timer}}};
handle_call(await_listener, _, #{listener := Result} = S) ->
    {reply, Result, S};
handle_call(close_owned, _, S) ->
    lists:foreach(
        fun
            ({{tcp, _}, #{socket := Socket}}) -> gen_tcp:close(Socket);
            ({{owner, Owner}, _}) -> exit(Owner, {shutdown, forced_close});
            (_) -> ok
        end,
        ets:tab2list(maps:get(table, S))
    ),
    {reply, ok, S};
handle_call({begin_owner, _, _, _, _}, _, #{stopping := true} = S) ->
    {reply, {error, stopping}, S};
handle_call({begin_owner, Owner, Ref, Type, Peer}, _, S) ->
    T = maps:get(table, S),
    Role =
        case Type of
            accept -> responder;
            connect -> initiator
        end,
    Direction =
        case Type of
            accept -> inbound;
            connect -> outbound
        end,
    C = maps:with([origin_host, origin_realm], maps:get(config, S)),
    Attempts = maps:get(attempts, S),
    Attempt = maps:get(Ref, Attempts, 0) + 1,
    Record = peer_context(
        maps:merge(C, #{
            ref => Ref,
            type => Type,
            owner => Owner,
            peer => Peer,
            attempt => Attempt,
            role => Role,
            direction => Direction,
            recovery => maps:get(Ref, maps:get(recovery_refs, S), false),
            started => erlang:monotonic_time(millisecond)
        }),
        Peer
    ),
    true = ets:insert(T, {{owner, Owner}, Record}),
    case Type of
        connect -> opendsc_log:emit(<<"diameter.peer.connecting">>, peer_context(Record, Peer));
        accept -> ok
    end,
    {reply, ok, monitor_pid(Owner, S#{attempts => Attempts#{Ref => Attempt}})};
handle_call({attach, Owner, Tcp}, _, S) ->
    T = maps:get(table, S),
    O = lookup(T, {owner, Owner}),
    P = lookup(T, {tcp, Tcp}),
    C = maps:merge(
        maps:merge(P, O#{tcp => Tcp}),
        maps:with([socket, local_address, local_port, remote_address, remote_port], P)
    ),
    true = ets:insert(T, [{{owner, Owner}, C}, {{tcp, Tcp}, C}]),
    log_connect_failure(C),
    {reply, ok, monitor_pid(Tcp, S)};
handle_call({socket_failed, Tcp, R}, _, S) ->
    T = maps:get(table, S),
    C = (lookup(T, {tcp, Tcp}))#{connect_error => R},
    true = ets:insert(T, {{tcp, Tcp}, C}),
    case C of
        #{owner := _} ->
            save(T, C),
            log_connect_failure(C);
        _ ->
            ok
    end,
    {reply, ok, monitor_pid(Tcp, S)};
handle_call({metadata, Owner, Fields}, _, S) ->
    T = maps:get(table, S),
    C = lookup(T, {owner, Owner}),
    case C of
        #{tcp := _} -> save(T, maps:merge(C, Fields));
        _ -> opendsc_log:emit(<<"diameter.integration.error">>, #{reason => missing_metadata_owner})
    end,
    {reply, ok, S};
handle_call({endpoints, Tcp, Socket, Local, LPort, Remote, RPort}, _, S) ->
    T = maps:get(table, S),
    C = (lookup(T, {tcp, Tcp}))#{
        tcp => Tcp,
        socket => Socket,
        local_address => Local,
        local_port => LPort,
        remote_address => Remote,
        remote_port => RPort
    },
    true = ets:insert(T, {{tcp, Tcp}, C}),
    case maps:find(owner, C) of
        {ok, Owner} -> true = ets:insert(T, {{owner, Owner}, C});
        error -> ok
    end,
    {reply, ok, monitor_pid(Tcp, S)};
handle_call({sctp_endpoints, Pid, Socket, Locals, LPort, Remotes, RPort, Device}, _, S) ->
    T = maps:get(table, S),
    C = (lookup(T, {tcp, Pid}))#{
        tcp => Pid,
        socket => Socket,
        transport => sctp,
        transport_protocol => sctp,
        local_address => hd(Locals),
        local_addresses => Locals,
        local_port => LPort,
        remote_address => hd(Remotes),
        remote_addresses => Remotes,
        remote_port => RPort,
        bound_device => Device
    },
    true = ets:insert(T, {{tcp, Pid}, C}),
    case maps:find(owner, C) of
        {ok, Owner} -> true = ets:insert(T, {{owner, Owner}, C});
        error -> ok
    end,
    opendsc_log:emit(<<"diameter.sctp.association_up">>, sctp_log_fields(C)),
    {reply, ok, monitor_pid(Pid, S)};
handle_call({admit, _, _, _}, _, #{stopping := true} = S) ->
    {reply, discard, S};
handle_call({admit, Owner, Host, Realm}, _, S) ->
    C = (lookup(maps:get(table, S), {owner, Owner}))#{
        peer_origin_host => Host,
        peer_origin_realm => Realm
    },
    case C of
        #{type := accept, remote_address := _, tcp := Tcp} ->
            Matches = [
                P
             || P <- maps:get(peers, S),
                matches(P, Host, Realm, C)
            ],
            case [P || #{direction := inbound} = P <- Matches] of
                [P] ->
                    reserve(P, Owner, Tcp, C, S);
                [] ->
                    Reason =
                        case Matches of
                            [_ | _] ->
                                wrong_direction;
                            [] ->
                                case
                                    lists:any(
                                        fun(P) -> known_address(P, C) end,
                                        maps:get(peers, S)
                                    )
                                of
                                    true -> identity_mismatch;
                                    false -> unknown_address
                                end
                        end,
                    Known =
                        case Matches of
                            [Matched] ->
                                peer_context(C, Matched);
                            [] ->
                                case
                                    [P || P <- maps:get(peers, S), known_address(P, C)]
                                of
                                    [Matched] -> peer_context(C, Matched);
                                    _ -> C
                                end
                        end,
                    reject(3010, Reason, Host, Realm, Known, S)
            end;
        #{type := connect, peer := P, remote_address := _} when is_map(P) ->
            case matches(P, Host, Realm, C) of
                true ->
                    save(maps:get(table, S), (peer_context(C, P))#{
                        identity_source => cea,
                        admission_accepted => true,
                        peer_origin_host => Host,
                        peer_origin_realm => Realm
                    }),
                    {reply, ok, S};
                false ->
                    reject(3010, identity_mismatch, Host, Realm, C, S)
            end;
        _ ->
            opendsc_log:emit(
                <<"diameter.integration.error">>,
                #{reason => missing_association}
            ),
            {reply, 3010, S}
    end;
handle_call({disconnect, Tcp, Direction, Request, Hop, End, Cause}, _, S) ->
    T = maps:get(table, S),
    C = lookup(T, {tcp, Tcp}),
    Updated =
        case {Direction, Request} of
            {ack, true} ->
                case maps:get(outgoing_dpr, C, undefined) of
                    {Hop, End, _} ->
                        C;
                    _ ->
                        opendsc_log:emit(
                            <<"diameter.peer.dpr_sent">>,
                            C#{disconnect_cause => Cause}
                        ),
                        C#{outgoing_dpr => {Hop, End, erlang:monotonic_time(millisecond)}}
                end;
            {recv, true} ->
                opendsc_log:emit(<<"diameter.peer.dpr_received">>, C#{disconnect_cause => Cause}),
                C#{incoming_dpr => true};
            {recv, false} ->
                case maps:get(outgoing_dpr, C, undefined) of
                    {Hop, End, _} -> C#{dpa_received => true};
                    _ -> C
                end;
            _ ->
                C
        end,
    true = ets:insert(T, {{tcp, Tcp}, Updated}),
    case maps:find(owner, Updated) of
        {ok, Owner} -> true = ets:insert(T, {{owner, Owner}, Updated});
        error -> ok
    end,
    {reply, ok, S};
handle_call({peer_up, Owner}, _, S) ->
    T = maps:get(table, S),
    C = lookup(T, {owner, Owner}),
    UpAt = maps:get(up_at, C, erlang:monotonic_time(millisecond)),
    case maps:get(up_reported, C, false) of
        true ->
            ok;
        false ->
            opendsc_log:emit(
                <<"diameter.peer.up">>,
                C#{
                    previous_state => maps:get(watchdog_state, C, initial),
                    new_state => okay,
                    uptime_ms => max(0, UpAt - maps:get(started, C, UpAt))
                }
            )
    end,
    set_route_usability(T, maps:get(peer_id, C, undefined), true),
    save(
        T,
        complete_terminal(
            C#{
                admitted => true,
                up_reported => true,
                up_at => UpAt
            },
            S
        )
    ),
    Recovery = maps:get(recovery_refs, S),
    Next = condition_observe(
        {peer, maps:get(peer_id, C, undefined)},
        capabilities_ok,
        condition_observe(
            {peer, maps:get(peer_id, C, undefined)},
            up,
            S#{recovery_refs => Recovery#{maps:get(ref, C) => true}}
        )
    ),
    {reply, ok, Next};
handle_call({request_rejected, Owner, Command, App, Result}, _, S) ->
    C = lookup(maps:get(table, S), {owner, Owner}),
    {Event, Reason} =
        case Result of
            3002 -> {<<"diameter.request.rejected">>, forwarding_disabled};
            _ -> {<<"diameter.request.invalid">>, protocol_validation_failed}
        end,
    opendsc_log:emit(
        Event,
        C#{
            command_code => Command,
            application_id => App,
            result_code => Result,
            reason => Reason
        }
    ),
    {reply, ok, S};
handle_call({service_event, {watchdog, _, Owner, {From, To}, _}}, _, S) ->
    T = maps:get(table, S),
    C = lookup(T, {owner, Owner}),
    case C of
        #{tcp := _} ->
            case maps:get(watchdog_state, C, undefined) of
                To ->
                    ok;
                _ ->
                    opendsc_log:emit(
                        <<"diameter.peer.watchdog">>,
                        C#{previous_state => From, new_state => To}
                    )
            end,
            Updated = C#{watchdog_state => To},
            case To of
                down ->
                    emit_unreachable_routes(
                        Updated,
                        S,
                        erlang:monotonic_time(millisecond)
                    );
                _ ->
                    ok
            end,
            save(
                T,
                complete_terminal(
                    case To of
                        down ->
                            terminal_observed(Updated#{
                                terminal_previous_state => From,
                                up_reported => false
                            });
                        suspect ->
                            Updated#{up_reported => false};
                        _ ->
                            Updated
                    end,
                    S
                )
            );
        _ ->
            opendsc_log:emit(
                <<"diameter.integration.error">>,
                #{reason => missing_watchdog_owner}
            )
    end,
    Next =
        case {C, To} of
            {#{peer_id := PeerId}, down} ->
                condition_observe({peer, PeerId}, down, S);
            _ ->
                S
        end,
    {reply, ok, Next};
handle_call({service_event, {closed, Ref, Reason, _}}, _, S) ->
    T = maps:get(table, S),
    Owners = [
        C
     || {{owner, _}, #{ref := R, tcp := _} = C} <- ets:tab2list(T),
        R =:= Ref
    ],
    lists:foreach(
        fun(C) ->
            case maps:get(admitted, C, false) of
                false ->
                    case is_process_alive(maps:get(owner, C)) of
                        false -> save(T, complete_terminal(terminal_observed(C), S));
                        true -> ok
                    end;
                true ->
                    ok
            end
        end,
        Owners
    ),
    Next = lists:foldl(
        fun(C, Acc) ->
            Failed =
                case capability_failure_kind(Reason) of
                    rejected -> capability_failure(Reason, C, Acc);
                    _ -> Acc
                end,
            case maps:get(admitted, C, false) of
                true -> condition_observe({peer, maps:get(peer_id, C, undefined)}, down, Failed);
                false -> Failed
            end
        end,
        S,
        Owners
    ),
    {reply, ok, Next};
handle_call({service_event, start}, _, S) ->
    {reply, ok, S#{service_active => true}};
handle_call({service_event, stop}, _, S) ->
    T = maps:get(table, S),
    lists:foreach(
        fun
            ({{owner, _}, #{tcp := _} = C}) ->
                save(T, complete_terminal(terminal_observed(C), S));
            (_) ->
                ok
        end,
        ets:tab2list(T)
    ),
    Down = lists:foldl(
        fun
            ({{owner, _}, #{tcp := _, admitted := true, peer_id := PeerId}}, Acc) ->
                condition_observe({peer, PeerId}, down, Acc);
            (_, Acc) ->
                Acc
        end,
        S,
        ets:tab2list(T)
    ),
    {reply, ok, finish_join(Down#{service_active => false})};
handle_call({service_event, {peer_down, Owner}}, _, S) ->
    case lookup(maps:get(table, S), {owner, Owner}) of
        #{admitted := true, peer_id := PeerId} ->
            {reply, ok, condition_observe({peer, PeerId}, down, S)};
        _ ->
            {reply, ok, S}
    end;
handle_call({service_event, _}, _, S) ->
    {reply, ok, S};
handle_call(Request, _, S) ->
    opendsc_log:emit(<<"diameter.integration.error">>, #{reason => invalid_registry_call}),
    {reply, {error, {invalid_registry_call, Request}}, S}.

-doc "Ignore unsupported asynchronous casts without changing registry state. This is the gen_server callback. Introduced in 0.1.0.".
handle_cast(_, S) -> {noreply, S}.
-doc "Handle process monitors, bounded listener/terminal timeouts, and deferred ETS eviction; return updated registry state. This is the gen_server callback. Introduced in 0.1.0.".
handle_info({'DOWN', M, process, Pid, Reason}, S) ->
    case maps:find(Pid, maps:get(monitors, S)) of
        {ok, M} ->
            T = maps:get(table, S),
            C =
                case lookup(T, {owner, Pid}) of
                    #{} = O when map_size(O) > 0 -> O;
                    _ -> lookup(T, {tcp, Pid})
                end,
            ok = sctp_down(Pid, Reason, C),
            S1 =
                case maps:get(owner, C, undefined) of
                    Pid ->
                        Terminal = C#{
                            terminal_reason => Reason,
                            terminal_at => erlang:monotonic_time(millisecond)
                        },
                        TerminalRecord =
                            case Reason of
                                {shutdown, watchdog_timeout} ->
                                    Terminal#{
                                        subscription_terminal =>
                                            maps:get(watchdog_state, C, undefined) =:= down
                                    };
                                _ ->
                                    Terminal
                            end,
                        case C of
                            #{tcp := _} ->
                                save(
                                    T, complete_disconnect(complete_terminal(TerminalRecord, S), S)
                                );
                            _ ->
                                _ = complete_terminal(TerminalRecord, S),
                                ok
                        end,
                        capability_failure(Reason, C, S);
                    _ ->
                        S
                end,
            S2 =
                case C of
                    #{admitted := true, peer_id := PeerId} ->
                        condition_observe({peer, PeerId}, down, S1);
                    _ ->
                        S1
                end,
            case C of
                #{tcp := Pid, owner := Owner} ->
                    Current = lookup(T, {owner, Owner}),
                    save(T, complete_disconnect(Current#{tcp_terminated => true}, S));
                _ ->
                    ok
            end,
            _ =
                case C of
                    #{owner := _Owner, tcp := _Tcp} ->
                        _ = erlang:send_after(1000, self(), {evict, C});
                    #{connect_error := _} ->
                        _ = erlang:send_after(1000, self(), {evict_tcp, Pid});
                    _ ->
                        ets:delete(T, {owner, Pid}),
                        ets:delete(T, {tcp, Pid})
                end,
            Rs = maps:filter(
                fun(_, #{tcp := TcpPid}) ->
                    TcpPid =/= Pid andalso is_process_alive(TcpPid)
                end,
                maps:get(reservations, S2)
            ),
            Recovery =
                case maps:get(incoming_dpr, C, false) orelse maps:is_key(outgoing_dpr, C) of
                    true -> maps:remove(maps:get(ref, C), maps:get(recovery_refs, S2));
                    false -> maps:get(recovery_refs, S2)
                end,
            Joined = finish_join(S2#{
                reservations => Rs,
                recovery_refs => Recovery,
                monitors => maps:remove(Pid, maps:get(monitors, S2))
            }),
            {noreply, Joined};
        _ ->
            {noreply, S}
    end;
handle_info(listener_timeout, #{listener := {waiting, From, _}} = S) ->
    gen_server:reply(From, {error, listener_timeout}),
    {noreply, S#{listener => {error, listener_timeout}}};
handle_info(terminal_join_timeout, #{terminal_waiter := {From, _}} = S) ->
    opendsc_log:emit(<<"diameter.integration.error">>, #{reason => terminal_join_timeout}),
    gen_server:reply(From, {error, terminal_join_timeout}),
    {noreply, maps:remove(terminal_waiter, S)};
handle_info({evict, C}, S) ->
    T = maps:get(table, S),
    Owner = maps:get(owner, C),
    Tcp = maps:get(tcp, C),
    Current = lookup(T, {owner, Owner}),
    NeedsJoin =
        maps:get(admission_accepted, Current, false) orelse
            maps:get(recovery, Current, false) orelse
            maps:get(admitted, Current, false),
    case
        not is_process_alive(Owner) andalso not is_process_alive(Tcp) andalso
            (not NeedsJoin orelse maps:get(subscription_terminal, Current, false))
    of
        false ->
            ok;
        true ->
            ets:delete(T, {owner, Owner}),
            ets:delete(T, {tcp, Tcp})
    end,
    {noreply, S};
handle_info({evict_tcp, Tcp}, S) ->
    T = maps:get(table, S),
    case lookup(T, {tcp, Tcp}) of
        #{owner := _} -> ok;
        _ -> ets:delete(T, {tcp, Tcp})
    end,
    {noreply, S};
handle_info(
    {timeout, Ref, alarm_condition_tick},
    #{conditions := Conditions, condition_timer := Ref} = S
) when is_map(Conditions) ->
    {NextConditions, Actions} = opendsc_alarm_conditions:advance(
        erlang:monotonic_time(millisecond), Conditions
    ),
    {noreply, condition_schedule(condition_actions(S#{conditions => NextConditions}, Actions))};
handle_info(_, S) ->
    {noreply, S}.
-doc "Terminate without introducing a second cleanup path; the service coordinates socket teardown. Returns ok. This is the gen_server callback. Introduced in 0.1.0.".
terminate(_, _) -> ok.
-doc "Preserve registry state across a code change. This is the gen_server callback. Introduced in 0.1.0.".
code_change(_, S, _) -> {ok, S}.

terminal_observed(#{owner := _, tcp := _} = C) ->
    _ = erlang:send_after(1000, self(), {evict, C}),
    C#{subscription_terminal => true};
terminal_observed(C) ->
    C.

complete_terminal(#{terminal_at := At} = C, S) ->
    NeedsJoin =
        maps:get(admission_accepted, C, false) orelse
            maps:get(recovery, C, false) orelse maps:get(admitted, C, false),
    case
        not maps:get(terminal_logged, C, false) andalso
            (not NeedsJoin orelse maps:get(subscription_terminal, C, false))
    of
        true ->
            schedule_retry(C, S),
            case maps:get(admitted, C, false) of
                true ->
                    opendsc_log:emit(
                        <<"diameter.peer.down">>,
                        C#{
                            reason => connection_closed,
                            previous_state => maps:get(
                                terminal_previous_state,
                                C,
                                maps:get(watchdog_state, C, okay)
                            ),
                            new_state => down,
                            uptime_ms => max(0, At - maps:get(up_at, C, maps:get(started, C)))
                        }
                    ),
                    emit_unreachable_routes(C, S, At);
                false ->
                    ok
            end,
            C#{terminal_logged => true};
        false ->
            C
    end;
complete_terminal(C, _) ->
    C.

complete_disconnect(
    #{
        terminal_reason := {shutdown, dpa_timeout},
        tcp_terminated := true,
        outgoing_dpr := {_, _, _}
    } = C,
    S
) ->
    case maps:get(dpa_received, C, false) orelse maps:get(dpa_timeout_logged, C, false) of
        true ->
            C;
        false ->
            opendsc_log:emit(
                <<"diameter.peer.dpa_timeout">>,
                C#{deadline_ms => maps:get(dpa_timeout_ms, maps:get(config, S), 2000)}
            ),
            C#{dpa_timeout_logged => true}
    end;
complete_disconnect(C, _) ->
    C.

finish_join(#{monitors := Ms, terminal_waiter := {From, Timer}} = S) when
    map_size(Ms) =:= 0
->
    case maps:get(service_active, S, false) of
        false ->
            _ = erlang:cancel_timer(Timer),
            gen_server:reply(From, ok),
            maps:remove(terminal_waiter, S);
        true ->
            S
    end;
finish_join(S) ->
    S.

monitor_pid(Pid, #{monitors := Ms} = S) ->
    case maps:is_key(Pid, Ms) of
        true -> S;
        false -> S#{monitors => Ms#{Pid => erlang:monitor(process, Pid)}}
    end.
lookup(T, K) ->
    case ets:lookup(T, K) of
        [{_, C}] -> C;
        [] -> #{}
    end.
-spec matches(
    opendsc_config:peer(),
    opendsc_config:host(),
    opendsc_config:realm(),
    map()
) -> boolean().
matches(P, H, R, C) ->
    path_match(P, C) andalso
        opendsc_config:identity_host(maps:get(origin_host, P)) =:=
            opendsc_config:identity_host(H) andalso
        opendsc_config:identity_realm(maps:get(origin_realm, P)) =:=
            opendsc_config:identity_realm(R).
sctp_down(Pid, Reason, #{transport := sctp, tcp := Pid} = C) ->
    opendsc_log:emit(
        <<"diameter.sctp.association_down">>, (sctp_log_fields(C))#{reason => down_reason(Reason)}
    );
sctp_down(_, _, _) ->
    ok.
sctp_log_fields(C) ->
    C#{
        sctp_local_addresses => maps:get(local_addresses, C, null),
        sctp_remote_addresses => maps:get(remote_addresses, C, null),
        bound_device => maps:get(bound_device, C, null)
    }.
down_reason({shutdown, R}) when is_atom(R) -> R;
down_reason(R) when is_atom(R) -> R;
down_reason(_) -> transport_down.
path_match(P, #{transport := sctp, remote_addresses := Rs, local_addresses := Ls}) ->
    maps:get(transport, P, tcp) =:= sctp andalso
        lists:all(fun(A) -> lists:member(A, maps:get(addresses, P)) end, Rs) andalso
        lists:all(fun(A) -> lists:member(A, maps:get(local_addresses, P)) end, Ls);
path_match(P, #{remote_address := Remote} = C) ->
    maps:get(transport, P, tcp) =:= tcp andalso maps:get(address, P) =:= Remote andalso
        case maps:find(local_address, P) of
            error -> true;
            {ok, Local} -> wildcard(Local) orelse Local =:= maps:get(local_address, C, Local)
        end.
wildcard({0, 0, 0, 0}) -> true;
wildcard({0, 0, 0, 0, 0, 0, 0, 0}) -> true;
wildcard(_) -> false.
known_address(P, #{transport := sctp, remote_addresses := Rs}) ->
    lists:any(fun(A) -> lists:member(A, maps:get(addresses, P, [])) end, Rs);
known_address(P, #{remote_address := Remote}) ->
    maps:get(address, P) =:= Remote.
reserve(P, Owner, Tcp, C, #{reservations := Rs} = S) ->
    Id = maps:get(id, P),
    case maps:find(Id, Rs) of
        {ok, #{owner := Owner}} ->
            {reply, ok, S};
        {ok, #{owner := Other, tcp := OtherTcp}} ->
            case is_process_alive(Other) orelse is_process_alive(OtherTcp) of
                true ->
                    {reply, Result, Rejected} = reject(
                        discard,
                        duplicate_connection,
                        maps:get(peer_origin_host, C),
                        maps:get(peer_origin_realm, C),
                        peer_context(C, P),
                        S
                    ),
                    {reply, Result, condition_observe({peer, Id}, duplicate, Rejected)};
                false ->
                    reserve(P, Owner, Tcp, C, S#{reservations => maps:remove(Id, Rs)})
            end;
        error ->
            save(maps:get(table, S), (peer_context(C, P))#{
                identity_source => cer,
                admission_accepted => true,
                peer_origin_host => maps:get(peer_origin_host, C),
                peer_origin_realm => maps:get(peer_origin_realm, C)
            }),
            {reply, ok, S#{reservations => Rs#{Id => #{owner => Owner, tcp => Tcp}}}}
    end.

set_route_usability(T, PeerId, Usable) ->
    lists:foreach(
        fun
            ({{route, Realm}, #{peer_ids := PeerIds, peer_states := States} = Route}) ->
                case lists:member(PeerId, PeerIds) of
                    true ->
                        UpdatedStates = States#{PeerId => Usable},
                        IsUsable = lists:any(
                            fun({_Id, State}) -> State end,
                            maps:to_list(UpdatedStates)
                        ),
                        true = ets:insert(
                            T,
                            {{route, Realm}, Route#{
                                peer_states => UpdatedStates, usable => IsUsable
                            }}
                        );
                    false ->
                        ok
                end;
            (_) ->
                ok
        end,
        ets:tab2list(T)
    ).

emit_unreachable_routes(C, S, At) ->
    T = maps:get(table, S),
    PeerId = maps:get(peer_id, C, undefined),
    lists:foreach(
        fun
            (
                {
                    {route, Realm},
                    #{peer_ids := PeerIds, peer_states := States, usable := true} = Route
                }
            ) ->
                case lists:member(PeerId, PeerIds) of
                    true ->
                        UpdatedStates = States#{PeerId => false},
                        IsUsable = lists:any(
                            fun({_Id, State}) -> State end,
                            maps:to_list(UpdatedStates)
                        ),
                        true = ets:insert(
                            T,
                            {{route, Realm}, Route#{
                                peer_states => UpdatedStates, usable => IsUsable
                            }}
                        ),
                        case IsUsable of
                            true ->
                                ok;
                            false ->
                                DisplayRealm = maps:get(realm, Route, Realm),
                                opendsc_log:emit(
                                    <<"diameter.realm.unreachable">>,
                                    C#{
                                        destination_realm => DisplayRealm,
                                        realms_without_route => [DisplayRealm],
                                        uptime_ms => max(
                                            0, At - maps:get(up_at, C, maps:get(started, C, At))
                                        )
                                    }
                                )
                        end;
                    false ->
                        ok
                end;
            (_) ->
                ok
        end,
        ets:tab2list(T)
    ).

configured_realm_routes(Routes) ->
    Grouped = lists:foldl(
        fun(#{realm := Realm} = Route, Acc) ->
            Key = opendsc_config:identity_realm(Realm),
            PeerIds = lists:usort(route_peer_ids(Route)),
            Existing = maps:get(Key, Acc, #{
                realm => Realm,
                peer_ids => [],
                peer_states => #{},
                usable => false
            }),
            AllIds = lists:usort(maps:get(peer_ids, Existing) ++ PeerIds),
            States = maps:merge(
                maps:from_list([{Id, false} || Id <- AllIds]),
                maps:get(peer_states, Existing)
            ),
            Acc#{Key => Existing#{peer_ids => AllIds, peer_states => States}}
        end,
        #{},
        Routes
    ),
    maps:to_list(Grouped).

route_peer_ids(#{peers := Peers}) ->
    [maps:get(peer_id, Peer) || Peer <- Peers];
route_peer_ids(#{peer_id := PeerId}) ->
    [PeerId].

reject(Result, Reason, H, R, C, S) ->
    {Role, Source} =
        case maps:get(type, C, accept) of
            connect -> {initiator, cea};
            accept -> {responder, cer}
        end,
    opendsc_log:emit(
        <<"diameter.peer.admission_rejected">>,
        C#{
            reason => Reason,
            peer_origin_host => H,
            peer_origin_realm => R,
            identity_source => Source,
            role => Role
        }
    ),
    {reply, Result, S}.

save(T, #{owner := Owner, tcp := Tcp} = C) ->
    true = ets:insert(T, [{{owner, Owner}, C}, {{tcp, Tcp}, C}]),
    ok.
-spec peer_identity_context(opendsc_config:peer()) -> identifier_context().
peer_identity_context(P) ->
    #{
        peer_id => maps:get(id, P),
        peer_origin_host => maps:get(origin_host, P),
        peer_origin_realm => maps:get(origin_realm, P),
        configured_origin_host => maps:get(origin_host, P),
        configured_origin_realm => maps:get(origin_realm, P)
    }.

-spec peer_context
    (map(), opendsc_config:peer()) -> map();
    (map(), term()) -> map().
peer_context(C, P) when is_map(P) ->
    Known = maps:merge(
        #{
            remote_address => maps:get(address, P),
            remote_port => maps:get(port, P, null),
            local_address => maps:get(local_address, P, null)
        },
        C
    ),
    maps:merge(
        Known,
        (peer_identity_context(P))#{identity_source => configuration}
    );
peer_context(C, _) ->
    C.

log_connect_failure(#{type := connect, connect_error := R, peer := P} = C) ->
    opendsc_log:emit(<<"diameter.peer.connect_failed">>, (peer_context(C, P))#{reason => R});
log_connect_failure(_) ->
    ok.
capability_failure(Reason, C, S) ->
    case capability_failure_kind(Reason) of
        {timeout, Direction} ->
            capability_timeout(Direction, C, S);
        rejected ->
            case maps:get(peer_id, C, undefined) of
                undefined ->
                    opendsc_log:emit(<<"diameter.integration.error">>, #{
                        reason => unattributed_capabilities_failure
                    }),
                    S;
                PeerId ->
                    condition_observe({peer, PeerId}, capabilities_failed, S)
            end;
        none ->
            S
    end.

capability_failure_kind({shutdown, Reason}) ->
    capability_failure_kind(Reason);
capability_failure_kind({Direction, timeout}) when
    Direction =:= 'CER'; Direction =:= 'CEA'
->
    {timeout, Direction};
capability_failure_kind({'CER', timeout}) ->
    {timeout, 'CER'};
capability_failure_kind({'CEA', timeout}) ->
    {timeout, 'CEA'};
capability_failure_kind({'CER', _, _, _}) ->
    rejected;
capability_failure_kind({'CER', _, {_, _}}) ->
    rejected;
capability_failure_kind({'CEA', _, _, _}) ->
    rejected;
capability_failure_kind({'CEA', _, _}) ->
    rejected;
capability_failure_kind(_) ->
    none.

capability_timeout(Direction, C, S) ->
    ConnectionDirection =
        case Direction of
            'CER' -> inbound;
            'CEA' -> outbound
        end,
    opendsc_log:emit(
        <<"diameter.peer.capx_timeout">>,
        C#{
            reason => capabilities_timeout,
            direction => ConnectionDirection,
            deadline_ms => maps:get(capx_timeout_ms, maps:get(config, S), 5000)
        }
    ),
    case maps:get(peer_id, C, undefined) of
        undefined -> S;
        PeerId -> condition_observe({peer, PeerId}, capabilities_failed, S)
    end.

condition_init(Config, Peers, State) ->
    case os:type() of
        {unix, linux} ->
            Defaults = #{
                alarm_startup_grace_ms => 60000,
                alarm_raise_debounce_ms => 30000,
                alarm_clear_debounce_ms => 30000,
                alarm_duplicate_quiet_ms => 300000
            },
            ConditionConfig = maps:merge(Defaults, maps:with(maps:keys(Defaults), Config)),
            Conditions = opendsc_alarm_conditions:new(
                ConditionConfig,
                [maps:get(id, Peer) || Peer <- Peers],
                maps:get(routes, Config, []),
                erlang:monotonic_time(millisecond)
            ),
            condition_schedule(State#{conditions => Conditions});
        _ ->
            State
    end.

condition_observe(_, _, #{conditions := undefined} = State) ->
    State;
condition_observe({peer, undefined}, _, State) ->
    State;
condition_observe(Key, Observation, #{conditions := Conditions} = State) ->
    case
        opendsc_alarm_conditions:observe(
            Key, Observation, erlang:monotonic_time(millisecond), Conditions
        )
    of
        {error, _} ->
            State;
        {NextConditions, Actions} ->
            condition_schedule(condition_actions(State#{conditions => NextConditions}, Actions))
    end.

condition_actions(State, []) ->
    condition_flush(State);
condition_actions(#{condition_pending := Pending} = State, Actions) ->
    Next = lists:foldl(
        fun
            ({raise, Type, Object, _} = Action, Acc) ->
                Acc#{{Type, Object} => #{action => Action, reported => false}};
            ({clear, Type, Object} = Action, Acc) ->
                Acc#{{Type, Object} => #{action => Action, reported => false}}
        end,
        Pending,
        Actions
    ),
    condition_flush(State#{condition_pending => Next}).

condition_flush(#{condition_pending := Pending} = State) ->
    Remaining = maps:fold(
        fun(Key, #{action := Action, reported := Reported} = Entry, Acc) ->
            case condition_submit(Action) of
                ok ->
                    Acc;
                {error, _} = Error ->
                    case Reported of
                        true ->
                            ok;
                        false ->
                            opendsc_log:emit(<<"diameter.integration.error">>, #{
                                reason => alarm_condition_delivery_failed,
                                reason_detail => Error
                            })
                    end,
                    Acc#{Key => Entry#{reported => true}}
            end
        end,
        #{},
        Pending
    ),
    State#{condition_pending => Remaining}.

condition_submit({raise, Type, Object, Severity}) ->
    opendsc_alarm:raise(Type, Object, Severity, #{});
condition_submit({clear, Type, Object}) ->
    opendsc_alarm:clear(Type, Object).

condition_schedule(#{conditions := Conditions, condition_pending := Pending} = State) ->
    cancel_condition_timer(maps:get(condition_timer, State, undefined)),
    Now = erlang:monotonic_time(millisecond),
    Deadline =
        case map_size(Pending) of
            0 -> opendsc_alarm_conditions:next_deadline(Conditions);
            _ -> Now + 1000
        end,
    Timer =
        case Deadline of
            infinity -> undefined;
            _ -> erlang:start_timer(max(0, Deadline - Now), self(), alarm_condition_tick)
        end,
    State#{condition_timer => Timer}.

cancel_condition_timer(Ref) when is_reference(Ref) ->
    _ = erlang:cancel_timer(Ref),
    ok;
cancel_condition_timer(_) ->
    ok.

schedule_retry(#{type := connect} = C, #{stopping := false, config := Config}) ->
    TwRecovery =
        (maps:get(admitted, C, false) orelse maps:get(recovery, C, false)) andalso
            not maps:get(incoming_dpr, C, false) andalso
            not maps:is_key(outgoing_dpr, C),
    {Kind, Timing, Min, Max} =
        case TwRecovery of
            true ->
                Tw = maps:get(tw_ms, Config, 30000),
                {tw, bounded, Tw - 2000, Tw + 2000};
            false ->
                Tc = maps:get(tc_ms, Config, 30000),
                case Tc >= 1000 of
                    true -> {tc, exact, Tc, Tc};
                    false -> {tc, bounded, Tc, 1000}
                end
        end,
    opendsc_log:emit(
        <<"diameter.peer.reconnect_scheduled">>,
        C#{
            timer_kind => Kind,
            timing_kind => Timing,
            delay_min_ms => Min,
            delay_max_ms => Max,
            scheduling_anchor => null,
            observed_at_ms => erlang:monotonic_time(millisecond)
        }
    );
schedule_retry(_, _) ->
    ok.
