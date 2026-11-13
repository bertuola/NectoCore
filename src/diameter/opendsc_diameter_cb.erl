-module(opendsc_diameter_cb).
-moduledoc <<
    "Diameter callbacks for connection admission, teardown, and startup realm relay routing.\n\n",
    "## Configuration\n\n",
    "| Parameter | Source | Type | Default | Valid values | Change class | Effect |\n",
    "| --- | --- | --- | --- | --- | --- | --- |\n",
    "| dpa_timeout_ms | bootstrap | Positive integer (ms) | 2000 | Greater than zero | cold | startup failure |\n",
    "| routes[].peer_id | peer_file | Nonempty string | optional | Legacy alternative to peers; exact id of a retained valid peer | hot | document rejection |\n",
    "| routes[].peers | peer_file | Array of candidates | required with peer id alternative | Nonempty; at most four named-route candidates; unique exact retained peer IDs | hot | document rejection |\n",
    "| routes[].timeout_ms | peer_file | Integer (ms) | 1000 | 100 through 5000 per peer attempt | hot | document rejection |\n",
    "| routes[].failover | peer_file | Object | #{on_timeout => false,result_codes => []} | Distinct base Result-Codes 3000 through 5999; connection failures always permit retry | hot | document rejection |\n"
>>.
-include_lib("diameter/include/diameter.hrl").
-export([
    capabilities/2,
    disconnect/4,
    peer_up/3,
    peer_down/3,
    pick_peer/4,
    prepare_request/3,
    prepare_retransmit/3,
    handle_answer/4,
    handle_error/4,
    handle_request/3
]).
-export([
    peer_up/4,
    peer_down/4,
    handle_request/4,
    pick_peer/5, pick_peer/6,
    prepare_request/4, prepare_request/5,
    prepare_retransmit/4, prepare_retransmit/5,
    handle_answer/5, handle_answer/6,
    handle_error/5, handle_error/6
]).

%% Release builds never defer peer-up, so that branch is unreachable there.
-dialyzer({no_match, [peer_up/3]}).
-ifdef(TEST).
-export([test_peer_up/1, test_attempt/1]).
-define(PEER_UP_KEY, {?MODULE, test_peer_up}).
-define(ATTEMPT_KEY, {?MODULE, test_attempt}).

-doc "Test-build-only: install a hook that may defer registry peer-up for an owner and its configured peer ID. Introduced in 0.1.0. Unreleased F10 addition.".
-spec test_peer_up(fun((pid(), binary() | undefined) -> continue | defer | term())) -> ok.
test_peer_up(Hook) when is_function(Hook, 2) ->
    persistent_term:put(?PEER_UP_KEY, Hook).

-doc "Test-build-only: hold a request before selecting a relay attempt to test snapshot/revision pinning across configuration commits. undefined removes the hook. Introduced in 0.1.0. Unreleased F10 addition.".
-spec test_attempt(undefined | fun(([binary()], map()) -> term())) -> ok.
test_attempt(undefined) ->
    _ = persistent_term:erase(?ATTEMPT_KEY),
    ok;
test_attempt(Hook) when is_function(Hook, 2) ->
    persistent_term:put(?ATTEMPT_KEY, Hook).

attempt_gate(Tried, Context) ->
    case persistent_term:get(?ATTEMPT_KEY, undefined) of
        undefined -> continue;
        Hook -> Hook(Tried, Context)
    end.

peer_up_gate(Owner) ->
    case persistent_term:get(?PEER_UP_KEY, undefined) of
        undefined ->
            continue;
        Hook ->
            PeerId = maps:get(peer_id, opendsc_registry:routing_context(Owner), undefined),
            case Hook(Owner, PeerId) of
                defer -> defer;
                _ -> continue
            end
    end.
-else.
peer_up_gate(_Owner) -> continue.
attempt_gate(_Tried, _Context) -> continue.
-endif.

-doc "Admit only the configured peer identity and synchronously observed socket source; return the registry's admission result. Introduced in 0.1.0.".
-spec capabilities(term(), #diameter_caps{}) -> ok | discard | 3010.
capabilities(_Ref, #diameter_caps{
    origin_host = {_, Host},
    origin_realm = {_, Realm},
    vendor_id = {_, Vendor},
    product_name = {_, Product},
    auth_application_id = {_, Apps}
}) ->
    ok = opendsc_registry:metadata(self(), #{
        vendor_id => Vendor,
        product_name => iolist_to_binary(Product),
        applications => Apps
    }),
    opendsc_registry:admit(
        self(),
        opendsc_config:diameter_host(iolist_to_binary(Host)),
        opendsc_config:diameter_realm(iolist_to_binary(Realm))
    ).

-doc "Create a goaway DPR using the supplied configured timeout in milliseconds. Introduced in 0.1.0.".
disconnect(_Reason, _Ref, _Peer, Timeout) ->
    {dpr, [{cause, goaway}, {timeout, Timeout}]}.
-doc "Diameter peer_up/3 callback: record the admitted owner in the registry and return the callback state unchanged. Introduced in 0.1.0.".
peer_up(_Service, {Owner, _Caps}, State) ->
    case peer_up_gate(Owner) of
        continue -> ok = opendsc_registry:peer_up(Owner);
        defer -> ok
    end,
    State.
-doc "Diameter peer_down/3 callback: notify the registry that the configured peer went down and leave callback state unchanged. Introduced in 0.1.0.".
peer_down(_Service, {Owner, _Caps}, State) ->
    ok = opendsc_registry:service_event({peer_down, Owner}),
    State.
-doc "Diameter pick_peer/4 callback: decline peer selection because this application does not route requests. Introduced in 0.1.0.".
pick_peer(_, _, _, _) -> false.
-doc "Diameter prepare_request/3 callback: discard outgoing application requests because F1 has no request-routing implementation. Introduced in 0.1.0.".
prepare_request(_, _, _) -> discard.
-doc "Diameter prepare_retransmit/3 callback: discard outgoing retransmissions because requests are not routed. Introduced in 0.1.0.".
prepare_retransmit(_, _, _) -> discard.
-doc "Diameter handle_answer/4 callback: report that application answers are disabled. Introduced in 0.1.0.".
handle_answer(_, _, _, _) -> {error, requests_disabled}.
-doc "Diameter handle_error/4 callback: return the supplied callback error without transforming it. Introduced in 0.1.0.".
handle_error(Reason, _, _, _) -> {error, Reason}.
-doc "Diameter handle_request/3 callback: reject application requests with 3002, preserve mandatory protocol errors and proxy AVPs, and emit only a payload-free rejection event. Introduced in 0.1.0.".
handle_request(#diameter_packet{header = H, errors = Errors} = Packet, _, {Owner, Caps}) ->
    Result =
        case [error_code(E) || E <- Errors, error_code(E) =/= 3001] of
            [] when H#diameter_header.is_error -> 3008;
            [] -> 3002;
            [Code | _] -> Code
        end,
    ok = opendsc_registry:request_rejected(
        Owner,
        H#diameter_header.cmd_code,
        H#diameter_header.application_id,
        Result
    ),
    case
        lists:any(fun(E) -> error_code(E) =:= 3001 end, Errors) orelse
            lists:any(
                fun(Entry) ->
                    A = avp_header(Entry),
                    A#diameter_avp.code =:= 284 andalso A#diameter_avp.vendor_id =:= undefined
                end,
                Packet#diameter_packet.avps
            )
    of
        true -> request_answer(Packet, Caps, Result);
        false -> {answer_message, Result}
    end.

%% OTP resets relay-only 3001 and copies Proxy-Info only from decoded grouped lists.
request_answer(
    #diameter_packet{header = H, avps = Avps, errors = Errors},
    #diameter_caps{origin_host = {Host, _}, origin_realm = {Realm, _}},
    Result
) ->
    Copied = [
        A#diameter_avp{value = undefined}
     || Entry <- Avps,
        A <- [avp_header(Entry)],
        A#diameter_avp.vendor_id =:= undefined,
        A#diameter_avp.code =:= 263 orelse A#diameter_avp.code =:= 284
    ],
    Failed =
        case [A || {Code, #diameter_avp{} = A} <- Errors, Code =:= Result] of
            [A | _] -> [{'Failed-AVP', [[{'AVP', [A]}]]}];
            [] -> []
        end,
    {reply, #diameter_packet{
        header = H#diameter_header{
            is_request = false,
            is_error = true,
            is_retransmitted = false
        },
        errors = false,
        msg = [
            'answer-message',
            {'Origin-Host', Host},
            {'Origin-Realm', Realm},
            {'Result-Code', Result},
            {'AVP', Copied}
            | Failed
        ]
    }}.

avp_header([A | _]) -> A;
avp_header(A) -> A.

error_code({Code, _}) -> Code;
error_code(Code) -> Code.

-doc "Relay application lifecycle callback with immutable startup routes. Introduced in 0.1.0. Unreleased F3 addition.".
peer_up(Service, Peer, State, _) -> peer_up(Service, Peer, State).
-doc "Relay application lifecycle callback with immutable startup routes. Introduced in 0.1.0. Unreleased F3 addition.".
peer_down(Service, Peer, State, _) -> peer_down(Service, Peer, State).
-doc "Decline calls without a selected attempt context. Introduced in 0.1.0. Unreleased F6 addition.".
pick_peer(_, _, _, _, _) -> false.
-doc "Intersect the selected attempt with live OTP and registry eligibility. Introduced in 0.1.0. Unreleased F6 addition.".
pick_peer(Local, Remote, Service, _, _, #{selected := {Owner, Id}, fields := Fields} = Context) ->
    Revisions = maps:get(revisions, Context, undefined),
    case
        [
            P
         || {O, Caps} = P <- Local ++ Remote,
            O =:= Owner,
            dispatch_allowed(),
            lists:keymember(O, 1, live_peers(Service)),
            supports(Caps, maps:get(application_id, Fields)),
            route_peer(O, Id, Revisions)
        ]
    of
        [Peer | _] -> {ok, Peer};
        [] -> false
    end.

live_peers(Service) ->
    case diameter:service_info(Service, connections) of
        undefined ->
            [];
        Connections ->
            [
                {Owner, #diameter_caps{
                    auth_application_id = proplists:get_value(auth_application_id, Caps),
                    acct_application_id = proplists:get_value(acct_application_id, Caps),
                    vendor_specific_application_id =
                        proplists:get_value(vendor_specific_application_id, Caps)
                }}
             || C <- Connections,
                {Owner, _Started} <- [proplists:get_value(peer, C)],
                {_, _, okay} <- [proplists:get_value(watchdog, C)],
                Caps <- [proplists:get_value(caps, C)]
            ]
    end.
-doc "Discard calls without request context. Introduced in 0.1.0. Unreleased F3 addition.".
prepare_request(_, _, _, _) -> discard.
-doc "Send opaque requests unchanged and observe the encoded send-intent point with the selected peer. Introduced in 0.1.0. Unreleased F6 addition.".
prepare_request(Packet, _, {Owner, _}, _, C) ->
    {eval_packet, {send, Packet}, fun(_) -> forwarded(C, Owner) end};
prepare_request(_, _, _, _, _) ->
    discard.
-doc "Decline retransmission callbacks without per-request relay context. Introduced in 0.1.0. Unreleased F6 addition.".
prepare_retransmit(_, _, _, _) -> discard.
-doc "Return transport failover to the request-local public-call retry loop. Introduced in 0.1.0. Unreleased F6 addition.".
prepare_retransmit(_, _, _, _, _) ->
    {discard, failover}.
-doc "Return the received answer packet unchanged. Introduced in 0.1.0. Unreleased F3 addition.".
handle_answer(Packet, _, _, _, _) -> Packet.
-doc "Return the received answer packet unchanged; ingress adapter restores its hop using raw header/AVPs. Introduced in 0.1.0. Unreleased F3 addition.".
handle_answer(Packet, _, _, _, _, _) -> Packet.
-doc "Return a call failure to the ingress adapter. Introduced in 0.1.0. Unreleased F3 addition.".
handle_error(Reason, _, _, _, _) -> {error, Reason}.
-doc "Return a call failure without logging; ingress adapter emits exactly one rejection. Introduced in 0.1.0. Unreleased F3 addition.".
handle_error(Reason, _, _, _, _, _) -> {error, Reason}.

-doc "Validate and route an opaque request through public diameter:call/4; preserve error proxy AVPs even on late failure. Introduced in 0.1.0. Unreleased F3 addition.".
handle_request(
    #diameter_packet{header = H, errors = Errors} = Packet,
    Service,
    {Owner, #diameter_caps{origin_host = {Local, _}} = Caps},
    Routes
) ->
    RequestRef = make_ref(),
    case opendsc_lifecycle:admit_request(RequestRef) of
        ok ->
            try
                Result =
                    handle_admitted_request(
                        Packet, Service, Owner, Caps, H, Errors, Local, Routes, RequestRef
                    ),
                case opendsc_lifecycle:complete_request(RequestRef, answer) of
                    ok ->
                        Result;
                    {error, deadline_expired} ->
                        ok = opendsc_lifecycle:complete_request(RequestRef, error),
                        request_answer(Packet, Caps, 3002);
                    {error, _Reason} ->
                        opendsc_log:emit(<<"diameter.integration.error">>, #{
                            reason => shutdown_failed
                        }),
                        request_answer(Packet, Caps, 3002)
                end
            catch
                Class:Reason:Stack ->
                    _ = opendsc_lifecycle:complete_request(RequestRef, error),
                    erlang:raise(Class, Reason, Stack)
            end;
        {error, _Reason} ->
            reject(Packet, Caps, Owner, 3002, ingress_not_admitted, #{})
    end.

handle_admitted_request(Packet, Service, Owner, Caps, H, Errors, Local, Routes, RequestRef) ->
    Protocol = [error_code(E) || E <- Errors, error_code(E) =/= 3001],
    case Protocol of
        [Code | _] ->
            invalid(Packet, Caps, Owner, Code);
        [] when H#diameter_header.is_error -> invalid(Packet, Caps, Owner, 3008);
        [] when not H#diameter_header.is_proxiable ->
            reject(Packet, Caps, Owner, 3002, not_proxiable, #{});
        [] ->
            case dispatch_allowed() of
                false ->
                    reject(Packet, Caps, Owner, 3002, no_application_route, #{});
                true ->
                    {Plan, Revisions} = captured_routes(Routes),
                    case ingress_allowed(Owner, Revisions) of
                        true ->
                            route_request(
                                Packet, Service, Caps, Owner, H, Local, Plan, Revisions, RequestRef
                            );
                        false ->
                            reject(Packet, Caps, Owner, 3002, ingress_not_admitted, #{})
                    end
            end
    end.

%% One snapshot read per request; every retry attempt reuses it.
captured_routes(Fallback) ->
    case persistent_term:get({opendsc, config}, undefined) of
        #{routing := Routing, peer_revisions := Revisions} -> {Routing, Revisions};
        _ -> {Fallback, undefined}
    end.

%% A connection whose peer generation is not in the captured snapshot (for example a
%% warm candidate before commit, or a replaced revision) must not inject traffic.
ingress_allowed(_Owner, undefined) ->
    true;
ingress_allowed(Owner, Revisions) ->
    case maps:get(peer_id, opendsc_registry:routing_context(Owner), undefined) of
        undefined -> false;
        PeerId -> route_peer(Owner, PeerId, Revisions)
    end.

route_peer(Owner, PeerId, undefined) ->
    opendsc_registry:routing_peer(Owner, PeerId);
route_peer(Owner, PeerId, Revisions) ->
    case maps:find(PeerId, Revisions) of
        {ok, Revision} -> opendsc_registry:routing_peer(Owner, PeerId, Revision);
        error -> false
    end.

route_request(Packet, Service, Caps, Owner, H, Local, Routes, Revisions, RequestRef) ->
    case opendsc_routing:envelope(Packet) of
        {error, Code, Avp} ->
            invalid(Packet#diameter_packet{errors = [{Code, Avp}]}, Caps, Owner, Code);
        {ok, Envelope} ->
            case
                opendsc_routing:attempt_plan(
                    Envelope,
                    H#diameter_header.application_id,
                    Routes,
                    iolist_to_binary(Local)
                )
            of
                {error, Code, Reason} -> reject(Packet, Caps, Owner, Code, Reason, #{});
                {ok, Attempts} ->
                    forward(Packet, Service, Caps, Owner, Attempts, Revisions, RequestRef)
            end
    end.

dispatch_allowed() ->
    case whereis(opendsc_config_guard) of
        undefined ->
            not lists:keymember(opendsc, 1, application:which_applications());
        _Pid ->
            try opendsc_config_guard:dispatch_allowed() of
                Allowed -> Allowed
            catch
                exit:{noproc, _} -> false;
                exit:{normal, _} -> false;
                exit:{timeout, _} -> false
            end
    end.

invalid(Packet, Caps, Owner, Code) ->
    ok = opendsc_registry:routing_event(
        Owner,
        <<"diameter.request.invalid">>,
        (opendsc_routing:context(Packet))#{
            result_code => Code,
            reason => protocol_validation_failed
        }
    ),
    request_answer(Packet, Caps, Code).

reject(Packet, Caps, Owner, Code, Reason, Fields) ->
    ok = opendsc_registry:routing_event(
        Owner,
        <<"diameter.routing.rejected">>,
        maps:merge(
            opendsc_routing:context(Packet),
            Fields#{result_code => Code, reason => Reason}
        )
    ),
    request_answer(Packet, Caps, Code).

forward(
    #diameter_packet{header = H, avps = Avps} = Packet,
    Service,
    #diameter_caps{origin_host = {_, Sender}} = Caps,
    Owner,
    Attempts,
    Revisions,
    RequestRef
) ->
    Ingress = opendsc_registry:routing_context(Owner),
    Context = #{
        ingress => Owner,
        revisions => Revisions,
        request_ref => RequestRef,
        fields => maps:merge(Ingress, opendsc_routing:context(Packet))
    },
    RouteRecord = #diameter_avp{data = {diameter_gen_base_rfc6733, 'Route-Record', Sender}},
    %% OTP assigns a fresh hop id and correlates the call; no relay-local table.
    Request = [H#diameter_header{hop_by_hop_id = undefined} | Avps ++ [RouteRecord]],
    %% Public diameter:call refuses relay aliases. The existing base alias is
    %% only a raw header/AVP carrier; explicit peers retain OTP liveness checks.
    {Result, Fields} = attempt(Service, Request, Attempts, Context, [], none, none),
    forward_result(Result, Packet, Caps, Owner, Fields).

forward_result(Result, #diameter_packet{header = H} = Packet, Caps, Owner, Fields) ->
    case Result of
        #diameter_packet{header = AH, avps = Avps} ->
            %% Raw header/AVPs bypass dictionary reconstruction and retain a
            %% header for OTP traffic counters (binary-only replies do not).
            {reply, [
                AH#diameter_header{hop_by_hop_id = H#diameter_header.hop_by_hop_id}
                | [(opendsc_routing:header(A))#diameter_avp{value = undefined} || A <- Avps]
            ]};
        {error, Reason} ->
            Category =
                case Reason of
                    timeout -> answer_timeout;
                    no_route -> no_application_route;
                    no_connection -> peer_unavailable;
                    _ -> delivery_failed
                end,
            Code =
                case Reason of
                    no_route -> 3003;
                    _ -> 3002
                end,
            reject(Packet, Caps, Owner, Code, Category, Fields)
    end.

attempt(_Service, _Request, [], Context, Tried, First, _Trigger) ->
    Result =
        case Tried of
            [] -> {error, no_route};
            _ -> exhausted(First)
        end,
    {Result, maps:get(fields, Context)};
attempt(Service, Request, [Pool | Rest], Context, Tried, First, Trigger) ->
    _ = attempt_gate(Tried, Context),
    Candidates = [
        P
     || P <- maps:get(peers, Pool),
        not lists:member(maps:get(peer_id, P), Tried)
    ],
    Eligible = [
        {Peer, Id}
     || {O, Caps} = Peer <- live_peers(Service),
        O =/= maps:get(ingress, Context),
        supports(Caps, maps:get(application_id, maps:get(fields, Context))),
        #{peer_id := Id} <- Candidates,
        route_peer(O, Id, maps:get(revisions, Context, undefined))
    ],
    Ids = lists:usort([Id || {_, Id} <- Eligible]),
    Total = opendsc_routing:weight_total(Candidates, Ids),
    case Total of
        0 ->
            case maps:get(tier, Pool) of
                direct ->
                    attempt(Service, Request, Rest, Context, Tried, First, Trigger);
                _ ->
                    Result =
                        case Tried of
                            [] -> {error, no_connection};
                            _ -> exhausted(First)
                        end,
                    {Result, maps:get(fields, Context)}
            end;
        _ ->
            {ok, #{peer_id := Id, priority := Priority}} =
                opendsc_routing:select([Candidates], Ids, rand:uniform(Total)),
            {{PeerOwner, _}, Id} = lists:keyfind(Id, 2, Eligible),
            Fields = (maps:get(fields, Context))#{
                route_peer_id => Id, route_tier => maps:get(tier, Pool), priority => Priority
            },
            C = Context#{selected => {PeerOwner, Id}, fields => Fields},
            ok = opendsc_registry:routing_event(
                maps:get(ingress, C), <<"diameter.routing.selected">>, Fields
            ),
            case Trigger of
                none ->
                    ok;
                _ ->
                    ok = opendsc_registry:routing_event(
                        maps:get(ingress, C),
                        <<"diameter.routing.failover">>,
                        maps:merge(Fields, Trigger)
                    )
            end,
            WireRequest =
                case Tried of
                    [] -> Request;
                    _ -> mark_retry(Request)
                end,
            Result =
                case attempt_timeout(Pool, maps:get(request_ref, Context)) of
                    {ok, Timeout} ->
                        diameter_call(
                            Service,
                            WireRequest,
                            PeerOwner,
                            C,
                            Timeout,
                            maps:get(request_ref, Context)
                        );
                    deadline_expired ->
                        {error, timeout}
                end,
            case retry_trigger(Result, Pool) of
                none ->
                    Final =
                        case {Result, First} of
                            {{error, _}, #diameter_packet{}} -> exhausted(First);
                            _ -> Result
                        end,
                    {Final, Fields};
                NextTrigger ->
                    Initial =
                        case First of
                            none ->
                                case Result of
                                    #diameter_packet{} -> Result;
                                    {error, timeout} -> timeout;
                                    _ -> connection
                                end;
                            _ ->
                                First
                        end,
                    attempt(
                        Service,
                        Request,
                        [Pool | Rest],
                        C,
                        [Id | Tried],
                        Initial,
                        NextTrigger
                    )
            end
    end.

attempt_timeout(Pool, RequestRef) ->
    Configured = maps:get(timeout_ms, Pool, 1000),
    case active_attempt_deadline(RequestRef, erlang:monotonic_time(millisecond) + Configured) of
        {ok, Deadline} ->
            Remaining = Deadline - erlang:monotonic_time(millisecond),
            case Remaining > 0 of
                true -> {ok, Remaining};
                false -> deadline_expired
            end;
        {error, _Reason} ->
            deadline_expired
    end.

diameter_call(Service, Request, Peer, Context, Timeout, RequestRef) ->
    Parent = self(),
    {Pid, Monitor} = spawn_monitor(fun() ->
        Result = diameter:call(Service, base, Request, [
            {peer, Peer},
            {extra, [#{}, Context]},
            {timeout, Timeout}
        ]),
        Parent ! {diameter_call_result, self(), Result}
    end),
    Deadline = erlang:monotonic_time(millisecond) + Timeout,
    await_diameter_call(Pid, Monitor, RequestRef, Deadline).

await_diameter_call(Pid, Monitor, RequestRef, Deadline) ->
    case active_attempt_deadline(RequestRef, Deadline) of
        {ok, ActiveDeadline} ->
            Remaining = ActiveDeadline - erlang:monotonic_time(millisecond),
            case Remaining > 0 of
                false ->
                    cancel_diameter_call(Pid, Monitor);
                true ->
                    receive
                        {diameter_call_result, Pid, Result} ->
                            erlang:demonitor(Monitor, [flush]),
                            Result;
                        {'DOWN', Monitor, process, Pid, Reason} ->
                            {error, {diameter_call_failed, Reason}}
                    after min(10, Remaining) ->
                        await_diameter_call(Pid, Monitor, RequestRef, ActiveDeadline)
                    end
            end;
        {error, _Reason} ->
            cancel_diameter_call(Pid, Monitor)
    end.

cancel_diameter_call(Pid, Monitor) ->
    exit(Pid, kill),
    erlang:demonitor(Monitor, [flush]),
    {error, timeout}.

active_attempt_deadline(RequestRef, AttemptDeadline) ->
    case opendsc_lifecycle:drain_status() of
        none ->
            {ok, AttemptDeadline};
        #{deadline := DrainDeadline} ->
            case opendsc_lifecycle:request_deadline(RequestRef) of
                {ok, RequestDeadline} ->
                    {ok, min(AttemptDeadline, min(DrainDeadline, RequestDeadline))};
                {error, _Reason} = Error ->
                    Error
            end;
        {error, _Reason} = Error ->
            Error
    end.

exhausted(#diameter_packet{} = Answer) -> Answer;
exhausted(timeout) -> {error, timeout};
exhausted(_) -> {error, failover}.

mark_retry([H | Avps]) -> [H#diameter_header{is_retransmitted = true} | Avps].

retry_trigger({error, Reason}, Pool) ->
    case Reason of
        timeout ->
            case maps:get(on_timeout, maps:get(failover, Pool, #{}), false) of
                true -> #{reason => answer_timeout};
                false -> none
            end;
        no_connection ->
            #{reason => connection_failure};
        failover ->
            #{reason => connection_failure};
        _ ->
            none
    end;
retry_trigger(#diameter_packet{header = #diameter_header{is_error = true}, avps = Avps}, Pool) ->
    Codes = [
        Code
     || Entry <- Avps,
        #diameter_avp{code = 268, vendor_id = undefined, data = <<Code:32>>} <-
            [opendsc_routing:header(Entry)]
    ],
    case Codes of
        [Code] ->
            case lists:member(Code, maps:get(result_codes, maps:get(failover, Pool, #{}), [])) of
                true -> #{reason => result_code, result_code => Code};
                false -> none
            end;
        _ ->
            none
    end;
retry_trigger(_, _) ->
    none.

supports(
    #diameter_caps{
        auth_application_id = {_, Auth},
        acct_application_id = {_, Acct},
        vendor_specific_application_id = {_, Vendor}
    },
    App
) ->
    Apps =
        Auth ++ Acct ++
            lists:flatmap(
                fun
                    (Group) when is_list(Group) ->
                        lists:append([
                            Ids
                         || {K, Ids} <- Group,
                            K =:= 'Auth-Application-Id' orelse K =:= 'Acct-Application-Id'
                        ]);
                    (Group) when is_tuple(Group) ->
                        [_Name, _Vendor | Ids] = tuple_to_list(Group),
                        lists:append(Ids)
                end,
                Vendor
            ),
    lists:member(App, Apps) orelse lists:member(16#FFFFFFFF, Apps).

forwarded(#{ingress := Owner} = Context, TargetOwner) ->
    case context_peer_id(TargetOwner, Context) of
        undefined ->
            ok;
        Id ->
            Fields = (maps:get(fields, Context))#{route_peer_id => Id},
            ok = opendsc_registry:routing_event(
                Owner, <<"diameter.routing.forwarded">>, Fields
            ),
            App = maps:get(application_id, Fields),
            Application =
                case App of
                    16777251 -> s6a;
                    _ -> other
                end,
            Command =
                case {App, maps:get(command_code, Fields)} of
                    {16777251, 316} -> ulr;
                    {16777251, 318} -> air;
                    _ -> other
                end,
            telemetry:execute(
                [opendsc, routing, forwarded],
                #{count => 1},
                #{peer_id => Id, application => Application, command => Command}
            )
    end.

context_peer_id(Owner, #{selected := {Owner, Id}}) -> Id;
context_peer_id(_, _) -> undefined.
