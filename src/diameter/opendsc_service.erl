-module(opendsc_service).
-behaviour(gen_server).
-moduledoc <<
    "Own the OTP Diameter service, configured transports, and bounded concurrent shutdown.\n\n",
    "## Configuration\n\n",
    "| Parameter | Source | Type | Default | Valid values | Change class | Effect |\n",
    "| --- | --- | --- | --- | --- | --- | --- |\n",
    "| origin_host | bootstrap | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | cold | startup failure |\n",
    "| origin_realm | bootstrap | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | cold | startup failure |\n",
    "| vendor_id | bootstrap | Integer | 10415 | 0 through 4294967295 | cold | startup failure |\n",
    "| tc_ms | bootstrap | Positive integer (ms) | 30000 | Greater than zero | cold | startup failure |\n",
    "| tw_ms | bootstrap | Integer (ms) | 30000 | 6000 or greater | cold | startup failure |\n",
    "| capx_timeout_ms | bootstrap | Positive integer (ms) | 5000 | Greater than zero | cold | startup failure |\n",
    "| dpa_timeout_ms | bootstrap | Positive integer (ms) | 2000 | Greater than zero | cold | startup failure |\n",
    "| incoming_maxlen | bootstrap | Integer (bytes) | 4194304 | 20 through 16777215 | cold | startup failure |\n",
    "| drain_timeout_ms | bootstrap | Integer (ms) | 30000 | 1000 through 300000 | cold | startup failure |\n",
    "| peers[].listener_id | peer_file | Nonempty string | required inbound | Required inbound, forbidden outbound; compatible exclusive bootstrap catalogue reference | warm | document rejection |\n",
    "| peers[].id | peer_file | Nonempty string | required | Unique within the file; duplicates and unknown fields reject the complete document | warm | document rejection |\n",
    "| peers[].direction | peer_file | Enum | required | inbound or outbound; unknown JSON fields reject the complete document | warm | document rejection |\n",
    "| peers[].address | peer_file | Literal IP address | required | IPv4 or IPv6 accepted by inet:parse_address/1; exactly one of address or addresses | warm | document rejection |\n",
    "| peers[].port | peer_file | Integer | required | Outbound only, 1 through 65535; forbidden for inbound peers | warm | document rejection |\n",
    "| peers[].local_address | peer_file | Literal IP address | required | Required for every peer, inbound or outbound; exactly one of local_address or local_addresses; family must match address | warm | document rejection |\n",
    "| peers[].addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with address; count must equal local_addresses | warm | document rejection |\n",
    "| peers[].local_addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with local_address; inbound addresses must be listener addresses | warm | document rejection |\n",
    "| peers[].transport | peer_file | Enum | tcp | tcp or sctp | warm | document rejection |\n",
    "| peers[].bind_device | peer_file | Linux interface or VRF device name | optional | 1 to 15 bytes, no slash or whitespace; binds every socket of the peer to the device | warm | document rejection |\n",
    "| routes | peer_file | Array | [] | Optional array; non-array fails whole-file validation | hot | document rejection |\n",
    "| default_route | peer_file | Route object | optional | Same peer, timeout and failover rules; uncapped candidate count; AVP match forbidden | hot | document rejection |\n"
>>.
-include_lib("diameter/include/diameter.hrl").
%% OTP 29.1.2 incorrectly types the repeated Supported-Vendor-Id capability as scalar.
-dialyzer({no_return, [init_service/4]}).
-export([
    start_link/0,
    start_link/2,
    start_link/3,
    stop/0,
    prepare_shutdown/0,
    shutdown_budget/1
]).
-export([
    add_peer/4,
    remove_peer/2,
    remove_peer/3,
    sctp_parameter_conditions/1,
    check_transport_availability/1
]).
-ifdef(TEST).
-export([test_transport/1]).
-endif.

-define(TEST_TRANSPORT_KEY, {?MODULE, test_transport}).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-doc "Start the locally registered gen_server from the latest manager-owned configuration snapshot. Returns the linked pid or a start error. Introduced in 0.1.0. Unreleased F10 addition.".
-spec start_link() -> {ok, pid()} | ignore | {error, term()}.
start_link() ->
    case opendsc_config:runtime_config() of
        {ok, Config, Operational, PeerRevisions} ->
            start_link(Config, maps:get(peers, Operational), PeerRevisions);
        {error, _} = Error ->
            Error
    end.

-doc "Start the locally registered gen_server with validated configuration and decoded peers, assigning initial revisions for compatibility. Runtime snapshot owners should use start_link/3. Returns the linked pid or a start error. Introduced in 0.1.0.".
-spec start_link(opendsc_config:config(), [opendsc_config:peer()]) ->
    {ok, pid()} | ignore | {error, term()}.
start_link(C, Peers) -> start_link(C, Peers, initial_peer_revisions(Peers)).
-doc "Start the locally registered gen_server with validated configuration, peers and the snapshot's immutable peer revisions. Returns the linked pid or a start error. Introduced in 0.1.0. Unreleased F10 addition.".
-spec start_link(
    opendsc_config:config(),
    [opendsc_config:peer()],
    #{opendsc_config:peer_id() => opendsc_config:peer_revision()}
) -> {ok, pid()} | ignore | {error, term()}.
start_link(C, Peers, PeerRevisions) ->
    ChangeId = make_ref(),
    Result =
        try
            gen_server:start_link(
                {local, ?MODULE},
                ?MODULE,
                {C, Peers, PeerRevisions, ChangeId},
                []
            )
        of
            {ok, _} = Started -> Started;
            ignore -> ignore;
            {error, _} = StartError -> StartError
        catch
            exit:StartExitReason -> {startup_exit, StartExitReason}
        end,
    case Result of
        {startup_exit, ExitReason} ->
            case cleanup_startup(C, ChangeId) of
                ok ->
                    {error, ExitReason};
                {error, CleanupReason} ->
                    {error, {startup_cleanup_failed, ExitReason, CleanupReason}}
            end;
        {error, {startup_resource_failure, Reason}} ->
            case opendsc_config:fallback_startup() of
                {ok, FallbackConfig, Operational, FallbackRevisions} ->
                    start_link(
                        FallbackConfig,
                        maps:get(peers, Operational),
                        FallbackRevisions
                    );
                {error, startup_fallback_not_available} ->
                    {error, {startup_resource_failure, Reason}};
                {error, FallbackReason} ->
                    {error, {startup_fallback_failed, Reason, FallbackReason}}
            end;
        OtherResult ->
            OtherResult
    end.
%% Includes the configured request drain, DPA wait, and fixed cleanup allowance.
-doc "Return the complete bounded shutdown budget derived from drain_timeout_ms and dpa_timeout_ms. Introduced in 0.1.0.".
-spec shutdown_budget(opendsc_config:config()) -> pos_integer().
shutdown_budget(C) ->
    maps:get(drain_timeout_ms, C, 30000) + maps:get(dpa_timeout_ms, C) + 3000.

-doc """
Return inconsistent SCTP peer conditions without changing alarms.

<!-- example: illustrative; reason: this API example is also exercised by ct_doctest -->
```erlang
1> Params = (opendsc_sctp_params:default())#{assoc_max_retrans => 10}.
2> Identity = #{id => <<"p">>, origin_host => <<"p.example">>, origin_realm => <<"example">>}.
3> Endpoints = #{address => {127,0,0,2}, addresses => [{127,0,0,2}], local_address => {127,0,0,1}, local_addresses => [{127,0,0,1}]}.
4> Peer = maps:merge(Identity, Endpoints#{direction => inbound, listener_id => <<"sctp1">>, transport => sctp, sctp_params => Params}).
5> opendsc_service:sctp_parameter_conditions([Peer]).
#{<<"p">> => {10,5,1}}
```

Introduced in 0.1.0. Unreleased F10 addition.
""".
-spec sctp_parameter_conditions([opendsc_config:peer()]) ->
    #{opendsc_config:peer_id() => {pos_integer(), pos_integer(), pos_integer()}}.
sctp_parameter_conditions(Peers) ->
    maps:from_list([
        {Id, {maps:get(assoc_max_retrans, Params), maps:get(path_max_retrans, Params), Paths}}
     || #{transport := sctp, sctp_params := Params, id := Id, addresses := Addresses} <- Peers,
        Paths <- [max(1, length(Addresses))],
        not opendsc_sctp_params:consistent(Params, Paths)
    ]).

-doc "Start one peer's transport under a fresh generation and return its exact transport Ref. Failures after a Ref exists are discarded before returning; {uncertain, Reason} means the outcome cannot be proven and the caller must fail closed. Introduced in 0.1.0. Unreleased F10 addition.".
-spec add_peer(
    opendsc_config:peer(), opendsc_config:peer_revision(), reference(), integer()
) -> {ok, term()} | {error, term()}.
add_peer(Peer, Revision, ChangeId, Deadline) ->
    peer_call({add_peer, Peer, Revision, ChangeId, Deadline}, Deadline).
-doc "Retire, remove and join every transport owned by a configured peer within the absolute monotonic deadline. Returns the removed Refs; {uncertain, Reason} means the caller must fail closed. Introduced in 0.1.0. Unreleased F10 addition.".
-spec remove_peer(opendsc_config:peer_id(), integer()) -> {ok, [term()]} | {error, term()}.
remove_peer(PeerId, Deadline) ->
    peer_call({remove_peer, PeerId, Deadline}, Deadline).
-doc "Remove a peer only when its owned Ref inventory matches the recorded action exactly, then join all terminal owners. Inventory mismatch returns an uncertain outcome without removing any transport. Introduced in 0.1.0. Unreleased F10 addition.".
-spec remove_peer(opendsc_config:peer_id(), [term()], integer()) ->
    {ok, [term()]} | {error, term()}.
remove_peer(PeerId, ExpectedRefs, Deadline) ->
    peer_call({remove_peer, PeerId, ExpectedRefs, Deadline}, Deadline).
peer_call(Request, Deadline) ->
    Timeout = Deadline - erlang:monotonic_time(millisecond),
    case Timeout > 0 of
        false ->
            {error, action_deadline_expired};
        true ->
            try gen_server:call(?MODULE, Request, Timeout) of
                Reply ->
                    case erlang:monotonic_time(millisecond) < Deadline of
                        true -> Reply;
                        false -> {error, {uncertain, service_reply_after_deadline}}
                    end
            catch
                exit:Reason -> {error, {uncertain, {service_call_failed, Reason}}}
            end
    end.
-ifdef(TEST).
-doc "Test-build-only: route subsequent warm transport starts through an owned fault controller. Introduced in 0.1.0. Unreleased F10 addition.".
-spec test_transport(pid()) -> ok.
test_transport(Controller) when is_pid(Controller) ->
    persistent_term:put(?TEST_TRANSPORT_KEY, Controller).
-endif.
-doc "Request graceful Diameter shutdown within the established deadline; return ok or the shutdown error. Repeated calls after completion return the recorded result. Introduced in 0.1.0.".
stop() ->
    try
        case prepare_shutdown() of
            ok ->
                Deadline = gen_server:call(?MODULE, shutdown_deadline),
                gen_server:call(?MODULE, stop, remaining(Deadline));
            {error, _} = Error ->
                Error
        end
    catch
        exit:Reason ->
            opendsc_log:emit(<<"diameter.integration.error">>, #{reason => shutdown_failed}),
            {error, Reason}
    end.

-doc "Withdraw readiness, notify systemd, fence registry admission, and emit the bounded shutdown-start event. Repeated calls are idempotent. Introduced in 0.1.0.".
-spec prepare_shutdown() -> ok | {error, term()}.
prepare_shutdown() ->
    case whereis(opendsc_lifecycle) of
        undefined ->
            {error, lifecycle_unavailable};
        _ ->
            case opendsc_lifecycle:status() of
                #{phase := Phase} when Phase =:= starting; Phase =:= ready ->
                    ok = opendsc_lifecycle:mark_stopping(),
                    ok = opendsc_systemd:stopping(),
                    ok = opendsc_registry:stopping(),
                    opendsc_log:emit(<<"node.shutdown_started">>, #{
                        phase => quiescing,
                        outcome => started
                    }),
                    ok;
                #{phase := stopping} ->
                    ok = opendsc_registry:stopping(),
                    ok;
                #{phase := stopped} ->
                    ok;
                {error, Reason} ->
                    {error, {lifecycle_unavailable, Reason}}
            end
    end.
-doc "Initialize the gen_server, stop any previous Diameter service, then start only assigned inbound endpoints and configured outbound transports with registered peer revisions. Returns the OTP init result. Introduced in 0.1.0.".
-spec init(
    {opendsc_config:config(), [opendsc_config:peer()]}
    | {
        opendsc_config:config(),
        [opendsc_config:peer()],
        #{opendsc_config:peer_id() => opendsc_config:peer_revision()},
        reference()
    }
) ->
    {ok, map()} | {stop, term()}.
init({C, Peers}) ->
    init({C, Peers, initial_peer_revisions(Peers), make_ref()});
init({C, Peers, PeerRevisions, ChangeId}) ->
    process_flag(trap_exit, true),
    case stop_diameter() of
        ok ->
            ok = opendsc_registry:service_event(stop),
            init_service(C, Peers, PeerRevisions, ChangeId);
        {error, R} ->
            {stop, R}
    end.
init_service(C, Peers, PeerRevisions, ChangeId) ->
    ok = opendsc_registry:prepare_listener(),
    true = diameter:subscribe(opendsc),
    Dictionaries = maps:get(application_dictionaries, C, #{
        0 => opendsc_routing:base_dictionary()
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
        {'Auth-Application-Id', [16777251, 16#FFFFFFFF]},
        {restrict_connections, false},
        {string_decode, false},
        {incoming_maxlen, maps:get(incoming_maxlen, C, 4194304)},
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
            {alias, s6a},
            {dictionary, opendsc_s6a_r19},
            {module, [
                opendsc_diameter_cb,
                Routes
            ]},
            {answer_errors, callback},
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
            case transport_plan(C, Peers, PeerRevisions, ChangeId) of
                {ok, Transports} ->
                    case add_transports(Transports, C) of
                        {ok, Inventory} ->
                            ListenerRefs = maps:from_list([
                                {ListenerId, Ref}
                             || #{listener_id := ListenerId, ref := Ref} <- Inventory,
                                ListenerId =/= undefined
                            ]),
                            {ok, #{
                                config => C,
                                stopping => false,
                                stopped => false,
                                waiters => [],
                                transport_refs => maps:from_list([
                                    {maps:get(ref, Entry), Entry}
                                 || Entry <- Inventory
                                ]),
                                listener_refs => ListenerRefs
                            }};
                        {error, R} ->
                            failed_start(C, ChangeId, R)
                    end;
                {error, R} ->
                    failed_start(C, ChangeId, R)
            end;
        {error, R} ->
            failed_start(C, ChangeId, R)
    end.

failed_start(C, ChangeId, Reason) ->
    case cleanup_startup(C, ChangeId) of
        ok -> {stop, {startup_resource_failure, Reason}};
        {error, CleanupReason} -> {stop, {startup_cleanup_failed, Reason, CleanupReason}}
    end.

cleanup_startup(C, ChangeId) ->
    case stop_diameter() of
        ok ->
            ok = opendsc_registry:service_event(stop),
            Deadline = erlang:monotonic_time(millisecond) + shutdown_budget(C),
            case opendsc_registry:await_terminal(Deadline) of
                ok -> opendsc_registry:abort_change(ChangeId);
                {error, _} = Error -> Error
            end;
        {error, _} = Error ->
            Error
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
        Result = managed_shutdown(maps:get(config, Updated), Deadline),
        Parent ! {stop_result, self(), Result}
    end),
    Timer = erlang:send_after(remaining(Deadline), self(), stop_budget_exhausted),
    {noreply, Updated#{stopping => true, worker => {Pid, M}, timer => Timer, waiters => [From]}};
handle_call(
    {add_peer, Peer, Revision, ChangeId, Deadline}, _, #{stopping := false, stopped := false} = S
) ->
    peer_action(Deadline, S, fun() -> do_add_peer(Peer, Revision, ChangeId, Deadline, S) end);
handle_call({remove_peer, PeerId, Deadline}, _, #{stopping := false, stopped := false} = S) ->
    peer_action(Deadline, S, fun() -> do_remove_peer(PeerId, Deadline, S) end);
handle_call(
    {remove_peer, PeerId, ExpectedRefs, Deadline}, _, #{stopping := false, stopped := false} = S
) ->
    peer_action(Deadline, S, fun() ->
        case lists:sort(peer_refs(PeerId, S)) =:= lists:sort(ExpectedRefs) of
            true -> do_remove_peer(PeerId, Deadline, S);
            false -> {{error, {uncertain, transport_inventory_mismatch}}, S}
        end
    end);
handle_call(Request, _, S) when
    element(1, Request) =:= add_peer; element(1, Request) =:= remove_peer
->
    {reply, {error, stopping}, S};
handle_call(Request, _, S) ->
    {reply, {error, {unsupported_call, Request}}, S}.

peer_action(Deadline, S, Action) ->
    case erlang:monotonic_time(millisecond) < Deadline of
        true ->
            {Reply, Next} = Action(),
            {reply, Reply, Next};
        false ->
            {reply, {error, action_deadline_expired}, S}
    end.

-doc "Ignore unsupported asynchronous casts without changing service state. This is the gen_server callback. Introduced in 0.1.0.".
handle_cast(_, S) -> {noreply, S}.
-doc "Process shutdown-worker results and Diameter service events; return updated state while preserving the bounded cleanup deadline. This is the gen_server callback. Introduced in 0.1.0.".
handle_info(
    {stop_result, Pid, {DrainOutcome, Result}},
    #{worker := {Pid, M}, timer := T, waiters := Ws} = S
) ->
    _ = erlang:cancel_timer(T),
    erlang:demonitor(M, [flush]),
    case Result of
        ok -> ok;
        {error, _} -> force_cleanup(maps:get(deadline, S) + 900)
    end,
    FinalOutcome =
        case Result of
            ok -> DrainOutcome;
            _ -> teardown_failed
        end,
    ok = opendsc_lifecycle:finish_shutdown(FinalOutcome),
    opendsc_log:emit(<<"node.drain_completed">>, #{
        phase =>
            case FinalOutcome of
                drained -> complete;
                deadline_expired -> complete;
                _ -> failed
            end,
        outcome => FinalOutcome
    }),
    lists:foreach(fun(F) -> gen_server:reply(F, Result) end, Ws),
    {noreply, maps:remove(worker, S#{stopped => true, result => Result, waiters => []})};
handle_info({'DOWN', M, process, Pid, R}, #{worker := {Pid, M}, timer := T, waiters := Ws} = S) ->
    _ = erlang:cancel_timer(T),
    opendsc_log:emit(<<"diameter.integration.error">>, #{reason => shutdown_worker_failed}),
    force_cleanup(maps:get(deadline, S) + 900),
    record_shutdown_failure(teardown_failed),
    lists:foreach(fun(F) -> gen_server:reply(F, {error, R}) end, Ws),
    {noreply, maps:remove(worker, S#{stopped => true, result => {error, R}, waiters => []})};
handle_info(stop_budget_exhausted, #{stopped := false, worker := {Pid, M}, waiters := Ws} = S) ->
    opendsc_log:emit(<<"diameter.integration.error">>, #{reason => shutdown_budget_exhausted}),
    exit(Pid, kill),
    erlang:demonitor(M, [flush]),
    force_cleanup(maps:get(deadline, S) + 900),
    record_shutdown_failure(teardown_failed),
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
record_shutdown_failure(Outcome) ->
    case opendsc_lifecycle:finish_shutdown(Outcome) of
        ok ->
            ok;
        {error, _Reason} ->
            opendsc_log:emit(
                <<"diameter.integration.error">>,
                #{reason => shutdown_lifecycle_update_failed}
            )
    end,
    opendsc_log:emit(<<"node.drain_completed">>, #{phase => failed, outcome => Outcome}).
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

managed_shutdown(Config, Deadline) ->
    DrainOutcome = drain_requests(Config, Deadline),
    StopResult = stop_and_join(Deadline),
    {shutdown_outcome(DrainOutcome, StopResult), StopResult}.

shutdown_outcome(_DrainOutcome, {error, _}) ->
    teardown_failed;
shutdown_outcome(deadline_expired, ok) ->
    deadline_expired;
shutdown_outcome(drained, ok) ->
    case opendsc_lifecycle:drain_status() of
        #{peer_disconnects := Disconnects} ->
            case
                lists:any(
                    fun(#{dpa := Dpa, terminal := Terminal}) ->
                        Dpa =:= timeout orelse Terminal =:= timeout
                    end,
                    Disconnects
                )
            of
                true -> disconnect_failed;
                false -> drained
            end;
        _ ->
            drained
    end;
shutdown_outcome(teardown_failed, ok) ->
    teardown_failed.

drain_requests(Config, Deadline) ->
    case opendsc_lifecycle:begin_drain(
        maps:get(drain_timeout_ms, Config, 30000), Deadline
    ) of
        {ok, OperationId, _DrainDeadline} ->
            ok = opendsc_systemd:status(draining),
            case opendsc_lifecycle:await_drain(OperationId) of
                {ok, drained} ->
                    drained;
                {ok, deadline_expired, _Pending} ->
                    case await_pending_responses(Deadline) of
                        ok -> deadline_expired;
                        {error, _} -> teardown_failed
                    end;
                {error, _Reason} ->
                    opendsc_log:emit(<<"diameter.integration.error">>, #{
                        reason => shutdown_failed
                    }),
                    teardown_failed
            end;
        {error, _Reason} ->
            teardown_failed
    end.

await_pending_responses(Deadline) ->
    case opendsc_lifecycle:drain_status() of
        #{in_flight := 0} ->
            ok;
        #{in_flight := _} ->
            case erlang:monotonic_time(millisecond) < Deadline of
                true ->
                    timer:sleep(min(10, remaining(Deadline))),
                    await_pending_responses(Deadline);
                false ->
                    {error, pending_request_response_timeout}
            end;
        _ ->
            {error, pending_request_response_timeout}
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

add_transports(Transports, C) ->
    Deadline = erlang:monotonic_time(millisecond) + shutdown_budget(C),
    add_transports(Transports, C, Deadline, []).
add_transports([], _, _, Inventory) ->
    {ok, lists:reverse(Inventory)};
add_transports([Transport | Rest], C, Deadline, Inventory) ->
    case add_one(Transport, C, Deadline) of
        {ok, Entry} -> add_transports(Rest, C, Deadline, [Entry | Inventory]);
        {error, R} -> {error, R};
        {error, R, _Entry} -> {error, R}
    end.

%% Returns {error, Reason, Entry} when the transport exists but did not become ready.
add_one({Type, Module, Config}, C, Deadline) ->
    {StartModule, StartConfig} = start_transport(Module, Config),
    Opts = [
        {transport_module, StartModule},
        {transport_config, StartConfig},
        {connect_timer, maps:get(tc_ms, C)},
        {watchdog_timer, maps:get(tw_ms, C)},
        {capx_timeout, maps:get(capx_timeout_ms, C)},
        {dpa_timeout, maps:get(dpa_timeout_ms, C)},
        {disconnect_cb, {opendsc_diameter_cb, disconnect, [maps:get(dpa_timeout_ms, C)]}},
        {capabilities_cb, {opendsc_diameter_cb, capabilities, []}}
    ],
    Type =:= listen andalso (ok = opendsc_registry:prepare_listener()),
    Result =
        try diameter:add_transport(opendsc, {Type, Opts}) of
            AddResult -> AddResult
        catch
            exit:Reason -> {error, {transport_start_exit, Reason}}
        end,
    case Result of
        {ok, Ref} ->
            Entry = transport_entry(Type, Config, Ref),
            case Type of
                connect ->
                    case await_connect_start(Ref, Deadline) of
                        ok -> {ok, Entry};
                        {error, R} -> {error, R, Entry}
                    end;
                listen ->
                    case opendsc_registry:await_listener() of
                        ok ->
                            {ok, Entry};
                        {error, R} ->
                            opendsc_log:emit(
                                <<"diameter.integration.error">>,
                                #{reason => listener_start_failed}
                            ),
                            {error, R, Entry}
                    end
            end;
        {error, R} ->
            opendsc_log:emit(<<"diameter.integration.error">>, #{reason => transport_start_failed}),
            {error, R}
    end.

await_connect_start(Ref, Deadline) ->
    case opendsc_registry:connect_start_result(Ref) of
        ready ->
            ok;
        {error, _} = Error ->
            Error;
        pending ->
            Remaining = Deadline - erlang:monotonic_time(millisecond),
            case Remaining > 0 of
                true ->
                    timer:sleep(min(10, Remaining)),
                    await_connect_start(Ref, Deadline);
                false ->
                    {error, {uncertain, connect_start_outcome_unknown}}
            end
    end.

-ifdef(TEST).
start_transport(Module, Config) ->
    case persistent_term:get(?TEST_TRANSPORT_KEY, undefined) of
        undefined ->
            {Module, Config};
        Controller ->
            {opendsc_config_fault_transport, [
                {fault_controller, Controller}, {fault_transport_module, Module} | Config
            ]}
    end.
-else.
start_transport(Module, Config) -> {Module, Config}.
-endif.

do_add_peer(Peer, Revision, ChangeId, Deadline, #{config := C} = S) ->
    Id = maps:get(id, Peer),
    case transport_plan(C, [Peer], #{Id => Revision}, ChangeId) of
        {ok, [Transport]} ->
            case add_one(Transport, C, Deadline) of
                {ok, Entry} ->
                    {{ok, maps:get(ref, Entry)}, track(Entry, S)};
                {error, R} ->
                    {{error, R}, S};
                {error, R, Entry} ->
                    case discard_transports([Entry], Deadline) of
                        ok -> {{error, R}, S};
                        {error, Why} -> {{error, {uncertain, Why}}, S}
                    end
            end;
        {ok, []} ->
            {{error, transport_unavailable}, S};
        {error, R} ->
            {{error, R}, S}
    end.

do_remove_peer(PeerId, Deadline, S) ->
    Refs = peer_refs(PeerId, S),
    Inventory = maps:get(transport_refs, S),
    Entries = [maps:get(Ref, Inventory) || Ref <- Refs],
    case discard_transports(Entries, Deadline) of
        ok -> {{ok, Refs}, untrack(Refs, S)};
        {error, Why} -> {{error, {uncertain, Why}}, S}
    end.

peer_refs(PeerId, S) ->
    [
        Ref
     || {Ref, #{peer_id := Id}} <- maps:to_list(maps:get(transport_refs, S)), Id =:= PeerId
    ].

%% Retire, remove and join exact Refs; the caller treats failure as an uncertain outcome.
discard_transports([], _) ->
    ok;
discard_transports(Entries, Deadline) ->
    Refs = [maps:get(ref, Entry) || Entry <- Entries],
    try
        lists:foreach(
            fun(Entry) ->
                Ref = maps:get(ref, Entry),
                Metadata = proplists:get_value(
                    opendsc_generation, maps:get(transport_options, Entry)
                ),
                ok = opendsc_registry:retire_transport(Ref, Metadata)
            end,
            Entries
        ),
        ok = diameter:remove_transport(opendsc, fun(Ref, _, _) -> lists:member(Ref, Refs) end),
        lists:foreach(
            fun(Ref) -> ok = opendsc_registry:await_transport(Ref, Deadline) end, Refs
        )
    of
        ok -> ok
    catch
        Class:Reason ->
            opendsc_log:emit(
                <<"diameter.integration.error">>, #{reason => transport_removal_failed}
            ),
            {error, {Class, Reason}}
    end.

track(Entry, S) ->
    refresh_listeners(S#{
        transport_refs => (maps:get(transport_refs, S))#{maps:get(ref, Entry) => Entry}
    }).

untrack(Refs, S) ->
    refresh_listeners(S#{transport_refs => maps:without(Refs, maps:get(transport_refs, S))}).

refresh_listeners(S) ->
    S#{
        listener_refs => maps:from_list([
            {ListenerId, Ref}
         || #{listener_id := ListenerId, ref := Ref} <- maps:values(maps:get(transport_refs, S))
        ])
    }.

transport_plan(C, Peers, PeerRevisions, ChangeId) ->
    case missing_peer_revisions(Peers, PeerRevisions) of
        [] ->
            case check_transport_availability(Peers) of
                ok ->
                    case inbound_transports(Peers, C, PeerRevisions, ChangeId) of
                        {ok, Inbound} ->
                            case outbound_transports(Peers, PeerRevisions, ChangeId) of
                                {ok, Outbound} -> {ok, Inbound ++ Outbound};
                                {error, _} = Error -> Error
                            end;
                        {error, _} = Error ->
                            Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        _ ->
            {error, missing_peer_revision}
    end.

missing_peer_revisions(Peers, PeerRevisions) ->
    [
        maps:get(id, Peer)
     || Peer <- Peers,
        not maps:is_key(maps:get(id, Peer), PeerRevisions)
    ].

-doc "Check SCTP capability when the validated peers require it, logging and returning an error if unavailable. Introduced in 0.1.0. Unreleased F10 addition.".
-spec check_transport_availability([opendsc_config:peer()]) -> ok | {error, transport_unavailable}.
check_transport_availability(Peers) ->
    RequiresSctp = lists:any(
        fun
            (#{transport := sctp}) -> true;
            (_) -> false
        end,
        Peers
    ),
    case RequiresSctp of
        false ->
            ok;
        true ->
            case opendsc_sctp_params:availability() of
                ok ->
                    ok;
                {error, Reason} ->
                    opendsc_log:emit(<<"diameter.integration.error">>, #{reason => Reason}),
                    {error, transport_unavailable}
            end
    end.

inbound_transports(Peers, C, PeerRevisions, ChangeId) ->
    inbound_transports(Peers, C, PeerRevisions, ChangeId, []).
inbound_transports([], _, _, _, Acc) ->
    {ok, lists:reverse(Acc)};
inbound_transports([#{direction := inbound} = Peer | Rest], C, PeerRevisions, ChangeId, Acc) ->
    case stage_generation(Peer, PeerRevisions, ChangeId) of
        {ok, Metadata} ->
            case inbound_transport(Peer, Metadata, C) of
                {ok, Transport} ->
                    inbound_transports(Rest, C, PeerRevisions, ChangeId, [Transport | Acc]);
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end;
inbound_transports([_ | Rest], C, PeerRevisions, ChangeId, Acc) ->
    inbound_transports(Rest, C, PeerRevisions, ChangeId, Acc).

inbound_transport(Peer, Metadata, Config) ->
    ListenerId = maps:get(listener_id, Peer),
    Catalogue = maps:get(listener_catalogue, Config, #{}),
    case maps:find(ListenerId, Catalogue) of
        error ->
            {error, unknown_listener};
        {ok, #{transport := tcp, addresses := [Address], port := Port} = Endpoint} ->
            Device = maps:get(device, Endpoint, undefined),
            {ok,
                {listen, opendsc_transport,
                    [
                        {opendsc_peer, Peer},
                        {opendsc_generation, Metadata},
                        {ip, Address},
                        {port, Port},
                        family(Address)
                    ] ++ device_options(Device)}};
        {ok, #{transport := sctp, addresses := Addresses, port := Port} = Endpoint} ->
            Device = maps:get(device, Endpoint, undefined),
            Params = maps:get(sctp_params, Peer, opendsc_sctp_params:default()),
            {ok,
                {listen, opendsc_sctp_transport,
                    [
                        {opendsc_peer, Peer},
                        {opendsc_generation, Metadata}
                    ] ++
                        [{ip, Address} || Address <- Addresses] ++
                        [
                            {port, Port},
                            family(hd(Addresses)),
                            {opendsc_device, Device}
                        ] ++ opendsc_sctp_params:socket_options(Params, Device)}}
    end.

outbound_transports(Peers, PeerRevisions, ChangeId) ->
    outbound_transports(Peers, PeerRevisions, ChangeId, []).
outbound_transports([], _, _, Acc) ->
    {ok, lists:reverse(Acc)};
outbound_transports(
    [#{direction := outbound, transport := sctp} = Peer | Rest], Revisions, ChangeId, Acc
) ->
    case stage_generation(Peer, Revisions, ChangeId) of
        {ok, Metadata} ->
            Transport = {connect, opendsc_sctp_transport, peer_options(Peer, Metadata)},
            outbound_transports(Rest, Revisions, ChangeId, [Transport | Acc]);
        {error, _} = Error ->
            Error
    end;
outbound_transports([#{direction := outbound} = Peer | Rest], Revisions, ChangeId, Acc) ->
    case stage_generation(Peer, Revisions, ChangeId) of
        {ok, Metadata} ->
            Transport = {connect, opendsc_transport, peer_options(Peer, Metadata)},
            outbound_transports(Rest, Revisions, ChangeId, [Transport | Acc]);
        {error, _} = Error ->
            Error
    end;
outbound_transports([_ | Rest], Revisions, ChangeId, Acc) ->
    outbound_transports(Rest, Revisions, ChangeId, Acc).

stage_generation(Peer, PeerRevisions, ChangeId) ->
    PeerId = maps:get(id, Peer),
    case maps:find(PeerId, PeerRevisions) of
        {ok, Revision} -> opendsc_registry:stage_peer(ChangeId, Peer, Revision);
        error -> {error, missing_peer_revision}
    end.

initial_peer_revisions(Peers) ->
    maps:from_list([{maps:get(id, Peer), make_ref()} || Peer <- Peers]).

transport_entry(Type, Config, Ref) ->
    Metadata = proplists:get_value(opendsc_generation, Config, #{}),
    Generation = maps:filter(
        fun(_, Value) -> Value =/= undefined end,
        maps:with(
            [peer_id, peer_revision, change_id, listener_id, listener_endpoint],
            Metadata
        )
    ),
    maps:merge(
        Generation,
        #{type => Type, ref => Ref, transport_options => Config}
    ).

device_options(undefined) -> [];
device_options(Device) -> [{bind_to_device, Device}].

-spec peer_options(opendsc_config:peer(), map()) -> list().
peer_options(#{transport := sctp} = P, Metadata) ->
    Device = maps:get(bind_device, P, undefined),
    [{opendsc_peer, P}, {opendsc_generation, Metadata}, {opendsc_device, Device}] ++
        [{raddr, A} || A <- maps:get(addresses, P)] ++
        [{rport, maps:get(port, P)}] ++
        [{ip, L} || L <- maps:get(local_addresses, P)] ++
        [family(maps:get(address, P))] ++
        opendsc_sctp_params:socket_options(maps:get(sctp_params, P), Device);
peer_options(P, Metadata) ->
    A = maps:get(address, P),
    [
        {opendsc_peer, P},
        {opendsc_generation, Metadata},
        {raddr, A},
        {rport, maps:get(port, P)},
        family(A),
        {ip, maps:get(local_address, P)}
    ] ++
        device_options(maps:get(bind_device, P, undefined)).
family(A) when tuple_size(A) =:= 4 -> inet;
family(A) when tuple_size(A) =:= 8 -> inet6.
