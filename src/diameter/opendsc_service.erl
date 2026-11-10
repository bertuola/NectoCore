-module(opendsc_service).
-behaviour(gen_server).
-moduledoc <<
    "Own the OTP Diameter service, configured transports, and bounded concurrent shutdown.\n\n",
    "## Configuration\n\n",
    "| Parameter | Source | Type | Default | Valid values | Change class | Effect |\n",
    "| --- | --- | --- | --- | --- | --- | --- |\n",
    "| origin_host | bootstrap | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | cold | startup failure |\n",
    "| origin_realm | bootstrap | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | cold | startup failure |\n",
    "| listen_address | bootstrap | Literal IP address | required | IPv4 or IPv6 accepted by inet:parse_address/1 | cold | startup failure |\n",
    "| listen_port | bootstrap | Integer | 3868 | 1 through 65535 | cold | startup failure |\n",
    "| listen_device | bootstrap | Linux interface or VRF device name | optional | 1 to 15 bytes, no slash or whitespace; binds the TCP listener to the device (SO_BINDTODEVICE) | cold | startup failure |\n",
    "| tcp_listeners | bootstrap | Array of listener maps | [] | Each map has addresses (one literal IP), port (default 3868) and optional device; extra TCP listeners | cold | startup failure |\n",
    "| sctp_listeners | bootstrap | Array of listener maps | [] | Each map has addresses (one or two literal IPs of one family), port (default 3868) and optional device; SCTP is off when empty | cold | startup failure |\n",
    "| vendor_id | bootstrap | Integer | 10415 | 0 through 4294967295 | cold | startup failure |\n",
    "| tc_ms | bootstrap | Positive integer (ms) | 30000 | Greater than zero | cold | startup failure |\n",
    "| tw_ms | bootstrap | Integer (ms) | 30000 | 6000 or greater | cold | startup failure |\n",
    "| capx_timeout_ms | bootstrap | Positive integer (ms) | 5000 | Greater than zero | cold | startup failure |\n",
    "| dpa_timeout_ms | bootstrap | Positive integer (ms) | 2000 | Greater than zero | cold | startup failure |\n",
    "| peers[].id | peer_file | Nonempty string | required | Unique within the file; duplicate ids and unknown fields reject only that entry | cold | skip log entry |\n",
    "| peers[].direction | peer_file | Enum | required | inbound or outbound; unknown JSON fields reject the entry | cold | skip log entry |\n",
    "| peers[].address | peer_file | Literal IP address | required | IPv4 or IPv6 accepted by inet:parse_address/1; exactly one of address or addresses | cold | skip log entry |\n",
    "| peers[].port | peer_file | Integer | required | Outbound only, 1 through 65535; forbidden for inbound peers | cold | skip log entry |\n",
    "| peers[].local_address | peer_file | Literal IP address | required | Required for every peer, inbound or outbound; exactly one of local_address or local_addresses; family must match address | cold | skip log entry |\n",
    "| peers[].addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with address; count must equal local_addresses | cold | skip log entry |\n",
    "| peers[].local_addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with local_address; inbound addresses must be listener addresses | cold | skip log entry |\n",
    "| peers[].transport | peer_file | Enum | tcp | tcp or sctp | cold | skip log entry |\n",
    "| peers[].bind_device | peer_file | Linux interface or VRF device name | optional | 1 to 15 bytes, no slash or whitespace; binds every socket of the peer to the device | cold | skip log entry |\n",
    "| routes | peer_file | Array | [] | Optional array; non-array fails whole-file validation | cold | startup failure |\n",
    "| default_route | peer_file | Route object | optional | Same peer, timeout and failover rules; uncapped candidate count; AVP match forbidden | cold | skip log entry |\n"
>>.
-include_lib("diameter/include/diameter.hrl").
%% OTP 29.1.2 incorrectly types the repeated Supported-Vendor-Id capability as scalar.
-dialyzer({no_return, [init_service/2]}).
-export([start_link/2, stop/0, shutdown_budget/1]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-doc "Start the locally registered gen_server with validated configuration and decoded peers. Returns the linked pid or a start error. Introduced in 0.1.0.".
-spec start_link(opendsc_config:config(), [opendsc_config:peer()]) ->
    {ok, pid()} | ignore | {error, term()}.
start_link(C, Peers) -> gen_server:start_link({local, ?MODULE}, ?MODULE, {C, Peers}, []).
%% S=1000ms, J=1000ms, outer teardown allowance=1000ms.
-doc "Return the complete bounded teardown budget derived from dpa_timeout_ms. Introduced in 0.1.0.".
-spec shutdown_budget(opendsc_config:config()) -> pos_integer().
shutdown_budget(C) -> maps:get(dpa_timeout_ms, C) + 3000.
-doc "Request graceful Diameter shutdown within the established deadline; return ok or the shutdown error. Repeated calls after completion return the recorded result. Introduced in 0.1.0.".
stop() ->
    try
        Deadline = gen_server:call(?MODULE, shutdown_deadline),
        gen_server:call(?MODULE, stop, remaining(Deadline))
    catch
        exit:Reason ->
            opendsc_log:emit(<<"diameter.integration.error">>, #{reason => shutdown_failed}),
            {error, Reason}
    end.
-doc "Initialize the gen_server, stop any previous Diameter service, and start the configured listener and outbound transports. Returns the OTP init result. Introduced in 0.1.0.".
-spec init({opendsc_config:config(), [opendsc_config:peer()]}) ->
    {ok, map()} | {stop, term()}.
init({C, Peers}) ->
    process_flag(trap_exit, true),
    case stop_diameter() of
        ok ->
            ok = opendsc_registry:service_event(stop),
            init_service(C, Peers);
        {error, R} ->
            {stop, R}
    end.
init_service(C, Peers) ->
    ok = opendsc_registry:prepare_listener(),
    true = diameter:subscribe(opendsc),
    Dictionaries = maps:get(application_dictionaries, C, #{
        0 => base_dictionary()
    }),
    Routes = opendsc_routing:compile(
        maps:get(routes, C, []),
        Peers,
        maps:get(default_route, C, undefined),
        Dictionaries
    ),
    lists:foreach(
        fun(D) ->
            opendsc_log:emit(
                maps:get(event, D),
                maps:merge(maps:with([origin_host, origin_realm], C), maps:remove(event, D))
            )
        end,
        maps:get(diagnostics, Routes)
    ),
    Options = [
        {'Origin-Host', maps:get(origin_host, C)},
        {'Origin-Realm', maps:get(origin_realm, C)},
        {'Vendor-Id', maps:get(vendor_id, C)},
        {'Product-Name', <<"OpenDSC">>},
        {'Supported-Vendor-Id', [10415]},
        {'Auth-Application-Id', [16#FFFFFFFF]},
        {restrict_connections, false},
        {monitor, self()},
        {application, [
            {alias, relay},
            {dictionary, diameter_gen_relay},
            {module, [
                opendsc_diameter_cb,
                Routes
            ]},
            {request_errors, callback}
        ]},
        {application, [
            {alias, base},
            {dictionary, diameter_gen_base_rfc6733},
            {module, opendsc_diameter_cb},
            {answer_errors, callback},
            {request_errors, callback}
        ]}
    ],
    case diameter:start_service(opendsc, Options) of
        ok ->
            ok = check_inbound_sctp(C, Peers),
            Transports = listeners(C) ++ peer_transports(Peers),
            case add_transports(Transports, C) of
                ok ->
                    {ok, #{config => C, stopping => false, stopped => false, waiters => []}};
                {error, R} ->
                    _ = stop_diameter(),
                    {stop, R}
            end;
        {error, R} ->
            {stop, R}
    end.

base_dictionary() ->
    Dictionary = diameter_gen_base_rfc6733,
    Types = proplists:get_value(avp_types, Dictionary:dict()),
    #{avps => [base_descriptor(Name, Type, Types, 0) || {Name, _, Type, _} <- Types]}.

base_descriptor(Name, Type, Types, Depth) ->
    Dictionary = diameter_gen_base_rfc6733,
    Atom = list_to_existing_atom(Name),
    {Code, _, _Vendor} = Dictionary:avp_header(Atom),
    Base = #{
        name => list_to_binary(Name),
        code => Code,
        vendor_id => 0,
        type => list_to_existing_atom(Type)
    },
    case {Type, Depth < 8} of
        {"Grouped", true} ->
            Base#{
                children => [
                    base_descriptor(N, T, Types, Depth + 1)
                 || {N, _, T, _} <- Types,
                    Dictionary:avp_arity(Atom, list_to_existing_atom(N)) =/= 0
                ]
            };
        {"Enumerated", _} ->
            Base#{
                enum => maps:from_list([
                    {list_to_binary(N), V}
                 || {N, V} <-
                        proplists:get_value(
                            Name,
                            proplists:get_value(enum, Dictionary:dict()),
                            []
                        )
                ])
            };
        _ ->
            Base
    end.
-doc "Handle bounded stop requests and reject unsupported calls with an error reply. This is the gen_server callback. Introduced in 0.1.0.".
handle_call(stop, _, #{stopped := true, result := Result} = S) ->
    {reply, Result, S};
handle_call(shutdown_deadline, _, S) ->
    Updated = ensure_deadline(S),
    {reply, maps:get(deadline, Updated) + 1000, Updated};
handle_call(stop, From, #{stopping := true, waiters := Ws} = S) ->
    {noreply, S#{waiters => [From | Ws]}};
handle_call(stop, From, S) ->
    Updated = ensure_deadline(S),
    Deadline = maps:get(deadline, Updated),
    ok = opendsc_registry:stopping(),
    Parent = self(),
    {Pid, M} = spawn_monitor(fun() ->
        Result = stop_and_join(Deadline),
        Parent ! {stop_result, self(), Result}
    end),
    Timer = erlang:send_after(remaining(Deadline), self(), stop_budget_exhausted),
    {noreply, Updated#{stopping => true, worker => {Pid, M}, timer => Timer, waiters => [From]}};
handle_call(Request, _, S) ->
    {reply, {error, {unsupported_call, Request}}, S}.
-doc "Ignore unsupported asynchronous casts without changing service state. This is the gen_server callback. Introduced in 0.1.0.".
handle_cast(_, S) -> {noreply, S}.
-doc "Process shutdown-worker results and Diameter service events; return updated state while preserving the bounded cleanup deadline. This is the gen_server callback. Introduced in 0.1.0.".
handle_info({stop_result, Pid, Result}, #{worker := {Pid, M}, timer := T, waiters := Ws} = S) ->
    _ = erlang:cancel_timer(T),
    erlang:demonitor(M, [flush]),
    case Result of
        ok -> ok;
        {error, _} -> force_cleanup(maps:get(deadline, S) + 900)
    end,
    lists:foreach(fun(F) -> gen_server:reply(F, Result) end, Ws),
    {noreply, maps:remove(worker, S#{stopped => true, result => Result, waiters => []})};
handle_info({'DOWN', M, process, Pid, R}, #{worker := {Pid, M}, timer := T, waiters := Ws} = S) ->
    _ = erlang:cancel_timer(T),
    opendsc_log:emit(<<"diameter.integration.error">>, #{reason => shutdown_worker_failed}),
    force_cleanup(maps:get(deadline, S) + 900),
    lists:foreach(fun(F) -> gen_server:reply(F, {error, R}) end, Ws),
    {noreply, maps:remove(worker, S#{stopped => true, result => {error, R}, waiters => []})};
handle_info(stop_budget_exhausted, #{stopped := false, worker := {Pid, M}, waiters := Ws} = S) ->
    opendsc_log:emit(<<"diameter.integration.error">>, #{reason => shutdown_budget_exhausted}),
    exit(Pid, kill),
    erlang:demonitor(M, [flush]),
    force_cleanup(maps:get(deadline, S) + 900),
    lists:foreach(fun(F) -> gen_server:reply(F, {error, shutdown_budget_exhausted}) end, Ws),
    {noreply,
        maps:remove(worker, S#{
            stopped => true,
            result => {error, shutdown_budget_exhausted},
            waiters => []
        })};
handle_info(#diameter_event{info = Info}, S) ->
    ok = opendsc_registry:service_event(Info),
    {noreply, S};
handle_info(_, S) ->
    {noreply, S}.
-doc "Finish bounded Diameter teardown and unsubscribe, reporting cleanup failures through structured diagnostics. Returns ok. This is the gen_server callback. Introduced in 0.1.0.".
terminate(_, #{stopped := true}) ->
    diameter:unsubscribe(opendsc),
    ok;
terminate(_, S) ->
    case whereis(opendsc_registry) of
        undefined ->
            opendsc_log:emit(
                <<"diameter.integration.error">>,
                #{reason => registry_unavailable_during_teardown}
            );
        _ ->
            ok = opendsc_registry:stopping()
    end,
    Updated = ensure_deadline(S),
    Deadline = maps:get(deadline, Updated),
    {Pid, M} =
        case maps:find(worker, S) of
            {ok, Worker} ->
                Worker;
            error ->
                Parent = self(),
                spawn_monitor(fun() ->
                    Parent ! {stop_result, self(), stop_and_join(Deadline)}
                end)
        end,
    case await_worker(stop_result, Pid, M, Deadline) of
        {result, Result} ->
            case Result of
                ok ->
                    ok;
                {error, _} ->
                    opendsc_log:emit(
                        <<"diameter.integration.error">>,
                        #{reason => shutdown_failed}
                    ),
                    force_cleanup(Deadline + 900)
            end;
        {down, _} ->
            opendsc_log:emit(
                <<"diameter.integration.error">>,
                #{reason => shutdown_worker_failed}
            ),
            force_cleanup(Deadline + 900);
        timeout ->
            opendsc_log:emit(
                <<"diameter.integration.error">>,
                #{reason => shutdown_budget_exhausted}
            ),
            exit(Pid, kill),
            erlang:demonitor(M, [flush]),
            force_cleanup(Deadline + 900)
    end,
    diameter:unsubscribe(opendsc),
    ok.
-doc "Preserve service state across a code change. This is the gen_server callback. Introduced in 0.1.0.".
code_change(_, S, _) -> {ok, S}.

ensure_deadline(#{deadline := _} = S) ->
    S;
ensure_deadline(#{config := C} = S) ->
    S#{deadline => erlang:monotonic_time(millisecond) + shutdown_budget(C) - 1000}.
remaining(Deadline) -> max(1, Deadline - erlang:monotonic_time(millisecond)).
force_cleanup(Deadline) ->
    Parent = self(),
    {Pid, M} = spawn_monitor(fun() ->
        ok = opendsc_registry:close_owned(),
        Parent ! {cleanup_result, self(), stop_and_join(Deadline)}
    end),
    case await_worker(cleanup_result, Pid, M, Deadline) of
        {result, ok} ->
            ok;
        {result, {error, _}} ->
            opendsc_log:emit(
                <<"diameter.integration.error">>,
                #{reason => shutdown_cleanup_failed}
            );
        {down, _} ->
            opendsc_log:emit(
                <<"diameter.integration.error">>,
                #{reason => shutdown_cleanup_failed}
            );
        timeout ->
            exit(Pid, kill),
            erlang:demonitor(M, [flush]),
            opendsc_log:emit(
                <<"diameter.integration.error">>,
                #{reason => shutdown_cleanup_timeout}
            )
    end.
await_worker(Tag, Pid, M, Deadline) ->
    receive
        {Tag, Pid, Result} ->
            erlang:demonitor(M, [flush]),
            {result, Result};
        {'DOWN', M, process, Pid, Reason} ->
            {down, Reason};
        #diameter_event{info = Info} ->
            case whereis(opendsc_registry) of
                undefined ->
                    opendsc_log:emit(
                        <<"diameter.integration.error">>,
                        #{reason => registry_unavailable_during_teardown}
                    );
                _ ->
                    ok = opendsc_registry:service_event(Info)
            end,
            await_worker(Tag, Pid, M, Deadline)
    after remaining(Deadline) -> timeout
    end.
stop_and_join(Deadline) ->
    case stop_diameter() of
        ok ->
            case whereis(opendsc_registry) of
                undefined -> {error, registry_unavailable_during_teardown};
                _ -> opendsc_registry:await_terminal(Deadline)
            end;
        {error, _} = Error ->
            Error
    end.

stop_diameter() ->
    ok = diameter:stop_service(opendsc),
    remove_owned_transports().

remove_owned_transports() ->
    case diameter:remove_transport(opendsc, true) of
        ok ->
            ok;
        {error, Reason} ->
            opendsc_log:emit(
                <<"diameter.integration.error">>,
                #{reason => transport_removal_failed}
            ),
            {error, Reason}
    end.

add_transports([], _) ->
    ok;
add_transports([{Type, Module, Config} | Rest], C) ->
    Opts = [
        {transport_module, Module},
        {transport_config, Config},
        {connect_timer, maps:get(tc_ms, C)},
        {watchdog_timer, maps:get(tw_ms, C)},
        {capx_timeout, maps:get(capx_timeout_ms, C)},
        {dpa_timeout, maps:get(dpa_timeout_ms, C)},
        {disconnect_cb, {opendsc_diameter_cb, disconnect, [maps:get(dpa_timeout_ms, C)]}},
        {capabilities_cb, {opendsc_diameter_cb, capabilities, []}}
    ],
    Type =:= listen andalso (ok = opendsc_registry:prepare_listener()),
    case diameter:add_transport(opendsc, {Type, Opts}) of
        {ok, _} ->
            case Type of
                connect ->
                    add_transports(Rest, C);
                listen ->
                    case opendsc_registry:await_listener() of
                        ok ->
                            add_transports(Rest, C);
                        {error, R} ->
                            opendsc_log:emit(
                                <<"diameter.integration.error">>,
                                #{reason => listener_start_failed}
                            ),
                            {error, R}
                    end
            end;
        {error, R} ->
            opendsc_log:emit(<<"diameter.integration.error">>, #{reason => transport_start_failed}),
            {error, R}
    end.
listeners(C) ->
    Device = maps:get(listen_device, C, undefined),
    Primary = [
        {listen, opendsc_transport,
            [
                {ip, maps:get(listen_address, C)},
                {port, maps:get(listen_port, C)},
                family(maps:get(listen_address, C))
            ] ++ device_options(Device)}
    ],
    Tcp = [
        {listen, opendsc_transport,
            [{ip, A}, {port, Port}, family(A)] ++ device_options(maps:get(device, L, undefined))}
     || #{addresses := [A], port := Port} = L <- maps:get(tcp_listeners, C, [])
    ],
    Sctp = [
        {listen, opendsc_sctp_transport,
            [{ip, A} || A <- As] ++
                [{port, Port}, family(hd(As)), {opendsc_device, maps:get(device, L, undefined)}] ++
                opendsc_sctp_params:socket_options(
                    opendsc_sctp_params:default(), maps:get(device, L, undefined)
                )}
     || #{addresses := As, port := Port} = L <- maps:get(sctp_listeners, C, [])
    ],
    Primary ++ Tcp ++ Sctp.

peer_transports(Peers) ->
    Available = opendsc_sctp_params:available(),
    ok = check_sctp_parameters(Peers),
    lists:filtermap(
        fun
            (#{direction := outbound, transport := sctp} = P) when not Available ->
                opendsc_log:emit(
                    <<"config.peer_invalid">>,
                    #{
                        reason => sctp_unavailable,
                        transport => sctp,
                        remote_address => maps:get(address, P)
                    }
                ),
                false;
            (#{direction := outbound, transport := sctp} = P) ->
                {true, {connect, opendsc_sctp_transport, peer_options(P)}};
            (#{direction := outbound} = P) ->
                {true, {connect, opendsc_transport, peer_options(P)}};
            (_) ->
                false
        end,
        Peers
    ).

check_inbound_sctp(C, Peers) ->
    Listeners = [maps:get(addresses, L) || L <- maps:get(sctp_listeners, C, [])],
    lists:foreach(
        fun
            (#{direction := inbound, transport := sctp, local_addresses := As} = P) ->
                case lists:member(As, Listeners) of
                    true ->
                        ok;
                    false ->
                        opendsc_log:emit(
                            <<"config.peer_invalid">>,
                            #{reason => no_matching_sctp_listener, transport_protocol => sctp}
                        ),
                        _ = P,
                        ok
                end;
            (_) ->
                ok
        end,
        Peers
    ).

check_sctp_parameters(Peers) ->
    lists:foreach(
        fun
            (#{transport := sctp, sctp_params := Params, id := Id} = P) ->
                Paths = length(maps:get(addresses, P, [])),
                case opendsc_sctp_params:consistent(Params, max(1, Paths)) of
                    true ->
                        _ = opendsc_alarm:clear(sctp_parameters_inconsistent, {peer, Id}),
                        ok;
                    false ->
                        opendsc_log:emit(
                            <<"diameter.sctp.parameters_inconsistent">>,
                            maps:put(peer_id, Id, #{reason => sctp_parameters_inconsistent})
                        ),
                        _ = opendsc_alarm:raise(
                            sctp_parameters_inconsistent,
                            {peer, Id},
                            warning,
                            #{reason => sctp_parameters_inconsistent}
                        ),
                        ok
                end;
            (_) ->
                ok
        end,
        Peers
    ).

device_options(undefined) -> [];
device_options(Device) -> [{bind_to_device, Device}].

-spec peer_options(opendsc_config:peer()) -> list().
peer_options(#{transport := sctp} = P) ->
    Device = maps:get(bind_device, P, undefined),
    [{opendsc_peer, P}, {opendsc_device, Device}] ++
        [{raddr, A} || A <- maps:get(addresses, P)] ++
        [{rport, maps:get(port, P)}] ++
        [{ip, L} || L <- maps:get(local_addresses, P)] ++
        [family(maps:get(address, P))] ++
        opendsc_sctp_params:socket_options(maps:get(sctp_params, P), Device);
peer_options(P) ->
    A = maps:get(address, P),
    [{opendsc_peer, P}, {raddr, A}, {rport, maps:get(port, P)}, family(A), {ip, maps:get(local_address, P)}] ++
        device_options(maps:get(bind_device, P, undefined)).
family(A) when tuple_size(A) =:= 4 -> inet;
family(A) when tuple_size(A) =:= 8 -> inet6.
