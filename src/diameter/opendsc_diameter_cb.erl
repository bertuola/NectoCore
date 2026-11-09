-module(opendsc_diameter_cb).
-moduledoc <<
    "Diameter callbacks for connection admission, teardown, and startup realm relay routing.\n\n",
    "## Configuration\n\n",
    "| Parameter | Source | Type | Default | Valid values | Change class | Effect |\n",
    "| --- | --- | --- | --- | --- | --- | --- |\n",
    "| dpa_timeout_ms | bootstrap | Positive integer (ms) | 2000 | Greater than zero | cold | startup failure |\n",
    "| routes[].peer_id | peer_file | Nonempty string | required | Exact id of a retained valid peer; unknown fields reject only that route | cold | skip log entry |\n"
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
    ok = opendsc_registry:peer_up(Owner),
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
-doc "Decline calls that lack a validated per-request route. Introduced in 0.1.0. Unreleased F3 addition.".
pick_peer(_, _, _, _, _) -> false.
-doc "Intersect OTP candidates with current watchdog usability, actual application support and the admitted target, excluding ingress. Introduced in 0.1.0. Unreleased F3 addition.".
pick_peer(Local, Remote, Service, _, _, #{target := Id, ingress := Ingress, fields := Fields}) ->
    App = maps:get(application_id, Fields),
    Usable = usable_peers(Service),
    case
        [
            P
         || {Owner, Caps} = P <- Local ++ Remote,
            Owner =/= Ingress,
            lists:member(Owner, Usable),
            supports(Caps, App),
            opendsc_registry:routing_peer(Owner, Id)
        ]
    of
        [Peer | _] -> {ok, Peer};
        [] -> false
    end.

usable_peers(Service) ->
    case diameter:service_info(Service, connections) of
        undefined ->
            [];
        Connections when is_list(Connections) ->
            [
                Owner
             || C <- Connections,
                {Owner, _} <- [proplists:get_value(peer, C)],
                {_, _, okay} <- [proplists:get_value(watchdog, C)]
            ]
    end.
-doc "Discard calls without request context. Introduced in 0.1.0. Unreleased F3 addition.".
prepare_request(_, _, _, _) -> discard.
-doc "Send opaque requests unchanged and observe only the encoded send-intent point. Introduced in 0.1.0. Unreleased F3 addition.".
prepare_request(Packet, _, _, _, C) ->
    {eval_packet, {send, Packet}, fun(_) -> forwarded(C) end}.
-doc "Never retransmit to an alternate peer. Introduced in 0.1.0. Unreleased F3 addition.".
prepare_retransmit(_, _, _, _) -> discard.
-doc "Never retransmit a routed request. Introduced in 0.1.0. Unreleased F3 addition.".
prepare_retransmit(_, _, _, _, _) -> discard.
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
    Protocol = [error_code(E) || E <- Errors, error_code(E) =/= 3001],
    case Protocol of
        [Code | _] ->
            invalid(Packet, Caps, Owner, Code);
        [] when H#diameter_header.is_error -> invalid(Packet, Caps, Owner, 3008);
        [] when not H#diameter_header.is_proxiable ->
            reject(Packet, Caps, Owner, 3002, not_proxiable, #{});
        [] ->
            case opendsc_routing:envelope(Packet) of
                {error, Code, Avp} ->
                    invalid(Packet#diameter_packet{errors = [{Code, Avp}]}, Caps, Owner, Code);
                {ok, Envelope} ->
                    case opendsc_routing:route(Envelope, Routes, iolist_to_binary(Local)) of
                        {error, Code, Reason} -> reject(Packet, Caps, Owner, Code, Reason, #{});
                        {ok, #{peer_id := Id}} -> forward(Packet, Service, Caps, Owner, Id)
                    end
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
    Id
) ->
    Ingress = opendsc_registry:routing_context(Owner),
    Context = #{
        target => Id,
        ingress => Owner,
        fields =>
            maps:merge(Ingress, (opendsc_routing:context(Packet))#{route_peer_id => Id})
    },
    RouteRecord = #diameter_avp{data = {diameter_gen_base_rfc6733, 'Route-Record', Sender}},
    %% OTP assigns a fresh hop id and correlates the call; no relay-local table.
    Request = [H#diameter_header{hop_by_hop_id = undefined} | Avps ++ [RouteRecord]],
    %% Public diameter:call refuses relay aliases. The existing base alias is
    %% only a raw header/AVP carrier; explicit peers retain OTP liveness checks.
    Peers = [{peer, P} || P <- opendsc_registry:routing_owners(Id)],
    case {Peers, lists:member({peer, Owner}, Peers)} of
        {[], _} -> reject(Packet, Caps, Owner, 3002, peer_unavailable, #{route_peer_id => Id});
        {_, true} -> reject(Packet, Caps, Owner, 3002, source_peer, #{route_peer_id => Id});
        {_, false} -> forward_call(Packet, Caps, Owner, Service, Request, Context, Peers)
    end.

forward_call(
    #diameter_packet{header = H} = Packet,
    Caps,
    Owner,
    Service,
    Request,
    Context,
    Peers
) ->
    case
        diameter:call(
            Service,
            base,
            Request,
            [{extra, [#{}, Context]}, {timeout, 5000} | Peers]
        )
    of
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
                    no_connection -> peer_unavailable;
                    _ -> delivery_failed
                end,
            reject(Packet, Caps, Owner, 3002, Category, maps:get(fields, Context))
    end.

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

forwarded(#{ingress := Owner, target := Id, fields := Fields}) ->
    ok = opendsc_registry:routing_event(Owner, <<"diameter.routing.forwarded">>, Fields),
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
    ).
