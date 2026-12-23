-module(opendsc_diameter_cb).
-moduledoc <<
    "Diameter callbacks for connection admission, teardown, policy screening, role selection, and startup realm relay routing.\n\n",
    "## Configuration\n\n",
    "| Parameter | Source | Type | Default | Valid values | Change class | Effect |\n",
    "| --- | --- | --- | --- | --- | --- | --- |\n",
    "| backends | peer_file | Array of backend bindings | [] | Each binding names one existing backend module, local identity, application IDs and bounded callback/duplicate policy | cold | document rejection |\n",
    "| application_modules | bootstrap | Application-Id to OTP alias/dictionary map | S6a, S13, Sh, and SLg | Each entry has a unique atom alias and a loaded release dictionary module exporting msg_header/1 and msg_name/2; every backend Application-Id must be mapped | cold | startup failure |\n",
    "| peers[].local_identity | peer_file | Diameter identity | primary identity | Existing primary or backend-hosted identity; changing an existing peer assignment is cold | warm/cold | document rejection |\n",
    "| peers[].s6a_node_type | peer_file | Enum | optional | mme, sgsn, or combined for requests originated by this peer | warm | document rejection |\n",
    "| peers[].cx_transit | peer_file | Boolean | false | Designates a Cx intermediate; does not grant authorization | warm | document rejection |\n",
    "| peers[].transit_agent | peer_file | Boolean | false | Designates an intermediate Diameter agent; does not grant authorization | warm | document rejection |\n",
    "| global.dpa_timeout_ms | peer_file | Positive integer (ms) | required | Greater than zero | warm | document rejection |\n",
    "| routes | peer_file | Array | [] | Optional array; non-array fails whole-file validation | hot | document rejection |\n",
    "| routes[].peer_id | peer_file | Nonempty string | optional | Legacy alternative to peers; exact id of a retained valid peer | hot | document rejection |\n",
    "| routes[].peers | peer_file | Array of candidates | required with peer id alternative | Nonempty; at most four named-route candidates; unique exact retained peer IDs | hot | document rejection |\n",
    "| routes[].timeout_ms | peer_file | Integer (ms) | 1000 | 100 through 5000 per peer attempt | hot | document rejection |\n",
    "| routes[].failover | peer_file | Object | #{on_timeout => false,result_codes => []} | Distinct base Result-Codes 3000 through 5999; connection failures always permit retry | hot | document rejection |\n",
    "| backends[].alarm_raise_count | peer_file | Positive integer | 5 | 1 through 100000; failure or timeout count that raises the alarm | hot | document rejection |\n",
    "| backends[].alarm_clear_count | peer_file | Positive integer | 2 | 1 through 99999 and below alarm_raise_count; clear when recent count is lower | hot | document rejection |\n",
    "| backends[].alarm_window_ms | peer_file | Integer (ms) | 60000 | 1 through 86400000; rolling window for both thresholds | hot | document rejection |\n"
>>.
-include_lib("diameter/include/diameter.hrl").
-define(METRIC_BACKEND_ANSWER_KEY, {?MODULE, metric_backend_answer}).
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
    handle_error/5, handle_error/6,
    backend_request/7
]).

%% Release builds never defer peer-up, so that branch is unreachable there.
-dialyzer({no_match, [peer_up/3]}).
-ifdef(TEST).
-export([
    test_peer_up/1,
    test_attempt/1,
    test_doic_answer/1,
    test_local_backend/3,
    test_cx_push_targets/5,
    test_sh_pnr_destination/1,
    test_sh_pnr_targets/5,
    test_relay_protocol_errors/3,
    test_topology_transform/5,
    test_topology_policy/4,
    test_forward_failure_code/1,
    test_empty_attempt/1,
    test_select_attempt/3,
    test_validate_doic_answer/3,
    test_process_validated_doic_answer/2
]).
-define(PEER_UP_KEY, {?MODULE, test_peer_up}).
-define(ATTEMPT_KEY, {?MODULE, test_attempt}).
-define(DOIC_ANSWER_KEY, {?MODULE, test_doic_answer}).

-doc "Test-build-only: process a staged answer assumed to have passed application validation. Introduced in 0.1.0.".
test_process_validated_doic_answer({doic_correlated_answer, Packet, Owner, Caps}, Context) ->
    process_correlated_doic_answer(Packet, Owner, Caps, Context).

-doc "Test-build-only: install a hook that may defer registry peer-up for an owner and its configured peer ID. Introduced in 0.1.0. Unreleased F10 addition.".
-spec test_peer_up(undefined | fun((pid(), binary() | undefined) -> continue | defer | term())) ->
    ok.
test_peer_up(undefined) ->
    opendsc_test_hook:clear(?PEER_UP_KEY);
test_peer_up(Hook) when is_function(Hook, 2) ->
    opendsc_test_hook:install(?PEER_UP_KEY, Hook).

-doc "Test-build-only: hold a request before selecting a relay attempt to test snapshot/revision pinning across configuration commits. undefined removes the hook. Introduced in 0.1.0. Unreleased F10 addition.".
-spec test_attempt(undefined | fun(([binary()], map()) -> term())) -> ok.
test_attempt(undefined) ->
    opendsc_test_hook:clear(?ATTEMPT_KEY);
test_attempt(Hook) when is_function(Hook, 2) ->
    opendsc_test_hook:install(?ATTEMPT_KEY, Hook).

-doc "Test-build-only: pause a correlated DOIC answer before its association authorization. Introduced in 0.1.0.".
-spec test_doic_answer(undefined | fun((pid(), binary()) -> term())) -> ok.
test_doic_answer(undefined) ->
    opendsc_test_hook:clear(?DOIC_ANSWER_KEY);
test_doic_answer(Hook) when is_function(Hook, 2) ->
    opendsc_test_hook:install(?DOIC_ANSWER_KEY, Hook).

doic_answer_gate(Owner, PeerId) ->
    _ = opendsc_test_hook:dispatch(?DOIC_ANSWER_KEY, [Owner, PeerId]),
    ok.

attempt_gate(Tried, Context) ->
    case opendsc_test_hook:dispatch(?ATTEMPT_KEY, [Tried, Context]) of
        undefined -> continue;
        Result -> Result
    end.

test_doic_context(Context, {doic_test_context, #{doic_transaction := _, doic_draws := _} = Extra}) ->
    maps:merge(Context, maps:with([doic_transaction, doic_draws], Extra));
test_doic_context(Context, _) ->
    Context.

-doc "Test-build-only: select a backend by case-insensitive local identity and Application-Id. Introduced in 0.1.0.".
test_local_backend(Backends, LocalIdentity, ApplicationId) ->
    local_backend(Backends, LocalIdentity, ApplicationId).

-doc "Test-build-only: apply the Cx named-destination and transit candidate filter. Introduced in 0.1.0.".
test_cx_push_targets(Attempts, Envelope, Header, Routes, Peers) ->
    restrict_cx_push_targets(Attempts, Envelope, Header, Routes, Peers).

-doc "Test-build-only: extract PNR's mandatory Destination-Host. Introduced in 0.1.0.".
test_sh_pnr_destination(Packet) ->
    opendsc_routing:sh_pnr_destination(Packet).

-doc "Test-build-only: apply the Sh PNR named-destination filter. Introduced in 0.1.0.".
test_sh_pnr_targets(Attempts, Envelope, Header, Routes, Peers) ->
    restrict_sh_pnr_targets(Attempts, Envelope, Header, Routes, Peers).

-doc "Test-build-only: filter protocol errors for a selected relay dictionary. Introduced in 0.1.0.".
test_relay_protocol_errors(Errors, Dictionary, Role) ->
    relay_protocol_errors(Errors, Dictionary, Role).

-doc "Test-build-only: run the F14 topology transformation at the callback boundary. Introduced in 0.1.0.".
test_topology_transform(Value, Direction, Partner, Realm, Ring) ->
    case Direction of
        ingress ->
            opendsc_topology_hiding:transform_ingress(Value, Partner, Realm, Ring);
        egress ->
            opendsc_topology_hiding:transform_egress(
                Value, Partner, Realm, Ring, 30
            )
    end.

-doc "Test-build-only: apply partner policy with the currently available key ring. Introduced in 0.1.0.".
test_topology_policy(Packet, Partner, Direction, Operational) ->
    topology_policy_packet(Packet, Partner, Direction, Operational).

-doc "Test-build-only: map a failed correlated peer call to its local Diameter result code. Introduced in 0.1.0.".
test_forward_failure_code(Reason) ->
    forward_failure_code(Reason).

-doc "Test-build-only: evaluate a relay attempt with no remaining route pools. Introduced in 0.1.0.".
test_empty_attempt(Context) ->
    attempt(undefined, undefined, [], Context, [], none, none).

-doc "Test-build-only: evaluate overload-aware selection of supplied candidates. Introduced in 0.1.0.".
test_select_attempt(Eligible, Candidates, Context) ->
    select_attempt(Eligible, Candidates, Context).

-doc "Test-build-only: validate and process a correlated DOIC answer. Introduced in 0.1.0.".
test_validate_doic_answer(Result, Context, Request) ->
    validate_doic_aware_answer(Result, Context, Request).

peer_up_gate(Owner) ->
    case
        opendsc_test_hook:dispatch(
            ?PEER_UP_KEY,
            [Owner, maps:get(peer_id, opendsc_registry:routing_context(Owner), undefined)]
        )
    of
        undefined ->
            continue;
        defer ->
            defer;
        _ ->
            continue
    end.
-else.
peer_up_gate(_Owner) -> continue.
attempt_gate(_Tried, _Context) -> continue.
doic_answer_gate(_Owner, _PeerId) -> ok.
test_doic_context(Context, _) -> Context.
-endif.

-doc "Admit only the configured peer identity and synchronously observed socket source; return the registry's admission result. Introduced in 0.1.0.".
-spec capabilities(term(), #diameter_caps{}) -> ok | discard | 3010.
capabilities(
    _Ref,
    #diameter_caps{
        origin_host = {_, Host},
        origin_realm = {_, Realm},
        vendor_id = {_, Vendor},
        product_name = {_, Product}
    } = Caps
) ->
    ok = opendsc_registry:metadata(self(), #{
        vendor_id => Vendor,
        product_name => iolist_to_binary(Product),
        applications => remote_applications(Caps),
        local_applications => local_applications(Caps)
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
        continue ->
            ok = opendsc_registry:peer_up(Owner),
            label_peer_process(Owner);
        defer ->
            ok
    end,
    State.
-doc "Diameter peer_down/3 callback: notify the registry that the configured peer went down and leave callback state unchanged. Introduced in 0.1.0.".
peer_down(_Service, {Owner, _Caps}, State) ->
    ok = opendsc_registry:service_event({peer_down, Owner}),
    State.
-doc "Diameter pick_peer/4 callback: decline peer selection because this application does not route requests. Introduced in 0.1.0.".
pick_peer(Local, Remote, Service, #{selected := _} = Context) ->
    pick_peer_context(Local, Remote, Service, Context);
pick_peer(_, _, _, _) ->
    false.
-doc "Diameter prepare_request/3 callback: discard outgoing application requests because F1 has no request-routing implementation. Introduced in 0.1.0.".
prepare_request(_, _, _) -> discard.
-doc "Diameter prepare_retransmit/3 callback: discard outgoing retransmissions because requests are not routed. Introduced in 0.1.0.".
prepare_retransmit(_, _, _) -> discard.
-doc "Diameter handle_answer/4 callback: report that application answers are disabled. Introduced in 0.1.0.".
handle_answer(_, _, _, _) -> {error, requests_disabled}.
-doc "Diameter handle_error/4 callback: return the supplied callback error without transforming it. Introduced in 0.1.0.".
handle_error(Reason, _, _, _) -> {error, Reason}.
-doc "Diameter handle_request/3 callback: reject application requests with 3002, preserve mandatory protocol errors and proxy AVPs, and emit only a payload-free rejection event. Introduced in 0.1.0.".
handle_request(#diameter_packet{} = Packet, Service, {Owner, _Caps} = Peer) ->
    necto_trace:with_span(
        <<"opendsc.request">>,
        trace_root_attributes(Owner, Packet),
        fun(_) -> handle_unrouted_request(Packet, Service, Peer) end
    ).

handle_unrouted_request(#diameter_packet{header = H, errors = Errors} = Packet, _, {Owner, Caps}) ->
    Started = erlang:monotonic_time(microsecond),
    Dimensions = metric_dimensions(
        Owner, H#diameter_header.application_id, H#diameter_header.cmd_code
    ),
    telemetry:execute([opendsc, diameter, request], #{count => 1}, Dimensions),
    capture_callback_packet(Owner, Packet, ingress),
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
    Answer =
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
            true -> request_answer(Packet, Caps, Result, Owner);
            false -> {answer_message, Result}
        end,
    emit_answer_metrics(Answer, Dimensions, Started),
    Answer.

trace_root_attributes(
    Owner,
    #diameter_packet{
        header = #diameter_header{application_id = ApplicationId, cmd_code = CommandCode}
    } = Packet
) ->
    Dimensions = metric_dimensions(Owner, ApplicationId, CommandCode),
    Attributes0 = #{<<"stage">> => request},
    Attributes1 = trace_dimension(<<"peer.id">>, peer_id, Dimensions, Attributes0),
    Attributes2 = trace_dimension(<<"application">>, application, Dimensions, Attributes1),
    Attributes3 = trace_dimension(<<"command">>, command, Dimensions, Attributes2),
    case maps:get(session_id_hash, opendsc_routing:context(Packet), null) of
        Hash when is_binary(Hash), byte_size(Hash) =:= 64 ->
            Attributes3#{<<"session.id_hash">> => Hash};
        _ ->
            Attributes3
    end.

trace_dimension(Attribute, Dimension, Dimensions, Attributes) ->
    case maps:get(Dimension, Dimensions, undefined) of
        Value when is_atom(Value), Value =/= undefined ->
            Attributes#{Attribute => Value};
        Value when is_binary(Value) ->
            Attributes#{Attribute => Value};
        _ ->
            Attributes
    end.

%% OTP resets relay-only 3001 and copies Proxy-Info only from decoded grouped lists.
request_answer(
    #diameter_packet{header = H, avps = Avps, errors = Errors} = Packet,
    #diameter_caps{origin_host = {Host, _}, origin_realm = {Realm, _}},
    Result,
    Owner
) ->
    Copied = [
        A#diameter_avp{value = undefined}
     || Entry <- Avps,
        A <- [avp_header(Entry)],
        A#diameter_avp.vendor_id =:= undefined,
        A#diameter_avp.code =:= 263 orelse A#diameter_avp.code =:= 284,
        %% The relay codec marks a malformed AVP as {ResultCode, Data}; it cannot
        %% be re-encoded and is reported through Failed-AVP (RFC 6733 §7.5).
        is_binary(A#diameter_avp.data)
    ],
    Failed =
        case [A || {Code, #diameter_avp{} = A} <- Errors, Code =:= Result] of
            [A | _] -> [{'Failed-AVP', [[{'AVP', [A]}]]}];
            [] -> []
        end,
    ApplicationAvps = error_answer_application_avps(H, Result),
    Answer = #diameter_packet{
        header = H#diameter_header{
            is_request = false,
            is_error = result_code_error_bit(Result),
            is_retransmitted = false
        },
        msg = [
            'answer-message',
            {'Origin-Host', Host},
            {'Origin-Realm', Realm},
            {'Result-Code', Result},
            {'AVP', ApplicationAvps ++ Copied}
            | Failed
        ],
        errors = false
    },
    case topology_packet_egress(Answer, Owner) of
        {ok, EgressAnswer} ->
            capture_callback_packet(Owner, EgressAnswer, egress),
            {reply, EgressAnswer};
        {error, Reason} ->
            report_topology_failure(Packet, Owner, Reason),
            discard
    end.

error_answer_application_avps(#diameter_header{application_id = 16777251}, _) ->
    [{'Auth-Session-State', 1}];
error_answer_application_avps(#diameter_header{application_id = ApplicationId}, Result) when
    Result >= 4000, Result < 6000
->
    case persistent_term:get({opendsc, config}, undefined) of
        #{routing := #{application_modules := Modules}} ->
            case maps:get(ApplicationId, Modules, undefined) of
                #{dictionary := Dictionary} when
                    Dictionary =:= opendsc_cx_r19; Dictionary =:= opendsc_sh_r19
                ->
                    VendorApplication = #diameter_avp{
                        code = 260,
                        is_mandatory = true,
                        data = <<
                            266:32,
                            16#40:8,
                            12:24,
                            10415:32,
                            258:32,
                            16#40:8,
                            12:24,
                            ApplicationId:32
                        >>
                    },
                    [VendorApplication, {'Auth-Session-State', 1}];
                _ ->
                    []
            end;
        _ ->
            []
    end;
error_answer_application_avps(_, _) ->
    [].

result_code_error_bit(Code) when Code >= 3000, Code < 4000 ->
    true;
result_code_error_bit(_) ->
    false.

avp_header([A | _]) -> A;
avp_header(A) -> A.

error_code({Code, _}) -> Code;
error_code(Code) -> Code.

-doc "Relay application lifecycle callback with immutable startup routes. Introduced in 0.1.0. Unreleased F3 addition.".
peer_up(Service, Peer, State, _) -> peer_up(Service, Peer, State).
-doc "Relay application lifecycle callback with immutable startup routes. Introduced in 0.1.0. Unreleased F3 addition.".
peer_down(Service, Peer, State, _) -> peer_down(Service, Peer, State).
-doc "Decline calls without a selected attempt context. Introduced in 0.1.0. Unreleased F6 addition.".
pick_peer(Local, Remote, Service, _, #{selected := _} = Context) ->
    pick_peer_context(Local, Remote, Service, Context);
pick_peer(_, _, _, _, _) ->
    false.
-doc "Intersect the selected attempt with live OTP and registry eligibility. Introduced in 0.1.0. Unreleased F6 addition.".
pick_peer(Local, Remote, Service, _, _, #{selected := _} = Context) ->
    pick_peer_context(Local, Remote, Service, Context);
pick_peer(_, _, _, _, _, _) ->
    false.

pick_peer_context(
    Local,
    Remote,
    Service,
    #{selected := {Owner, Id}, fields := Fields} = Context
) ->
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
-doc "Prepare a hosted backend request using its selected peer context. Introduced in 0.1.0.".
prepare_request(Packet, _, {Owner, _}, #{ingress := undefined} = Context) ->
    with_callback_trace(Context, fun() ->
        case topology_packet_egress(Packet, Owner) of
            {ok, Packet1} ->
                prepare_outgoing_packet(Packet1, Owner, Context);
            {error, Reason} ->
                report_topology_failure(Packet, Owner, Reason),
                discard
        end
    end);
prepare_request(_, _, _, _) ->
    discard.
-doc "Send opaque requests unchanged and observe the encoded send-intent point with the selected peer. Introduced in 0.1.0. Unreleased F6 addition.".
prepare_request(Packet, _, {Owner, _}, _, C) ->
    with_callback_trace(C, fun() ->
        case topology_packet_egress(Packet, Owner) of
            {ok, Packet1} ->
                prepare_outgoing_packet(Packet1, Owner, C);
            {error, Reason} ->
                report_topology_failure(Packet, Owner, Reason),
                discard
        end
    end);
prepare_request(_, _, _, _, _) ->
    discard.

prepare_outgoing_packet(Packet, Owner, Context) ->
    case doic_outgoing_packet(Packet, Context) of
        {ok, Prepared} ->
            capture_callback_packet(
                Owner, Prepared, egress, maps:get(application_dictionary, Context, undefined)
            ),
            {eval_packet, {send, Prepared}, fun(_) ->
                with_callback_trace(Context, fun() -> forwarded(Context, Owner) end)
            end};
        {error, _} ->
            doic_boundary_error(doic_advertisement_invalid, Owner, Context),
            discard
    end.

doic_outgoing_packet(
    #diameter_packet{msg = [#diameter_header{} | _] = Request} = Packet,
    #{doic_transaction := #{local_identity := Identity}}
) ->
    case necto_diameter_doic:advertise_request(Request, Identity) of
        {ok, Rewritten} ->
            {ok, Packet#diameter_packet{msg = Rewritten, bin = undefined}};
        {error, _} = Error ->
            Error
    end;
doic_outgoing_packet(_, #{doic_transaction := _}) ->
    {error, invalid_packet};
doic_outgoing_packet(Packet, _) ->
    {ok, Packet}.
-doc "Decline retransmission callbacks without per-request relay context. Introduced in 0.1.0. Unreleased F6 addition.".
prepare_retransmit(_, _, _, _) -> discard.
-doc "Return transport failover to the request-local public-call retry loop. Introduced in 0.1.0. Unreleased F6 addition.".
prepare_retransmit(_, _, _, _, _) ->
    {discard, failover}.
-doc "Restore the answer topology and stage correlated DOIC processing until application validation succeeds. Introduced in 0.1.0. Unreleased F3 addition.".
handle_answer(Packet, _, _, {Owner, Caps}, Context) ->
    with_callback_trace(Context, fun() ->
        case topology_packet_ingress(Packet, Owner) of
            {ok, Packet1} ->
                capture_callback_packet(
                    Owner, Packet1, ingress, callback_dictionary(Context)
                ),
                correlated_doic_answer(Packet1, Owner, Caps, Context);
            {error, Reason} ->
                report_topology_failure(Packet, Owner, Reason),
                {error, unresolvable_pseudonym}
        end
    end).
-doc "Restore the answer topology and stage correlated DOIC processing until application validation succeeds; the ingress adapter restores the hop. Introduced in 0.1.0. Unreleased F3 addition.".
handle_answer(Packet, _, _, {Owner, Caps}, _, Context) ->
    with_callback_trace(Context, fun() ->
        case topology_packet_ingress(Packet, Owner) of
            {ok, Packet1} ->
                capture_callback_packet(
                    Owner, Packet1, ingress, callback_dictionary(Context)
                ),
                correlated_doic_answer(Packet1, Owner, Caps, Context);
            {error, Reason} ->
                report_topology_failure(Packet, Owner, Reason),
                {error, unresolvable_pseudonym}
        end
    end).

correlated_doic_answer(
    Packet,
    Owner,
    Caps,
    #{doic_transaction := _}
) ->
    {doic_correlated_answer, Packet, Owner, Caps};
correlated_doic_answer(Packet, _, _, _) ->
    Packet.

process_correlated_doic_answer(
    Packet,
    Owner,
    Caps,
    #{doic_transaction := #{upstream := Upstream, local_identity := Identity}} = Context
) ->
    case maps:get(selected, Context, undefined) of
        {Owner, PeerId} ->
            apply_correlated_reports(Packet, Owner, PeerId, Caps, Context);
        _ ->
            doic_boundary_error(doic_source_mismatch, Owner, Context)
    end,
    case Upstream of
        undefined ->
            Packet;
        _ ->
            case necto_diameter_doic:relay_answer(Packet, Upstream, Identity) of
                {ok, Answer} ->
                    Answer;
                {error, _} ->
                    doic_boundary_error(doic_answer_rewrite_failed, Owner, Context),
                    case necto_diameter_doic:relay_answer(Packet, #{doic => false}, Identity) of
                        {ok, Safe} ->
                            Safe;
                        {error, _} ->
                            doic_boundary_error(doic_answer_invalid, Owner, Context),
                            {error, invalid_answer}
                    end
            end
    end.

apply_correlated_reports(
    Packet, Owner, PeerId, #diameter_caps{origin_host = {_, PeerHost}}, Context
) when is_binary(PeerHost) ->
    case necto_diameter_doic:decode_reports(Packet) of
        {ok, []} ->
            ok;
        {ok, Reports} ->
            case necto_diameter_doic:decode_capabilities(Packet, PeerHost) of
                {ok, Capabilities} ->
                    lists:foreach(
                        fun(Report) ->
                            apply_correlated_report(Report, Owner, PeerId, Context, Capabilities)
                        end,
                        Reports
                    );
                {error, _} ->
                    doic_report_event(Owner, Context, rejected, invalid_report),
                    doic_boundary_error(doic_capabilities_rejected, Owner, Context)
            end;
        {error, _} ->
            doic_report_event(Owner, Context, rejected, invalid_report),
            doic_boundary_error(doic_answer_invalid, Owner, Context)
    end;
apply_correlated_reports(_, Owner, _, _, Context) ->
    doic_boundary_error(doic_source_unavailable, Owner, Context).

apply_correlated_report({ok, Report}, Owner, PeerId, Context, Capabilities) ->
    ok = doic_answer_gate(Owner, PeerId),
    case
        opendsc_registry:doic_apply(
            Owner, PeerId, Context#{doic_capabilities => Capabilities}, Report#{algorithm => loss}
        )
    of
        {ok, applied} ->
            doic_report_event(Owner, Context, accepted, accepted);
        {ok, ignored} ->
            doic_report_event(Owner, Context, rejected, rejected);
        {error, Reason} ->
            doic_report_event(Owner, Context, rejected, doic_report_rejection(Reason)),
            doic_boundary_error(doic_report_rejected, Owner, Context)
    end;
apply_correlated_report({error, invalid_report}, Owner, _, Context, _) ->
    doic_report_event(Owner, Context, rejected, invalid_report),
    doic_boundary_error(doic_report_invalid, Owner, Context).

doic_report_rejection(unauthorized) -> unauthorized;
doic_report_rejection(invalid_report) -> invalid_report;
doic_report_rejection(expired) -> expired;
doic_report_rejection(_) -> rejected.

doic_report_event(Owner, Context, Outcome, Reason) ->
    Fields = maps:get(fields, Context),
    case
        opendsc_registry:doic_routing_event(Owner, <<"overload_report_received">>, #{
            application_id => maps:get(application_id, Fields),
            reason => Reason,
            outcome => Outcome
        })
    of
        ok -> ok;
        {error, _} -> doic_boundary_error(doic_diagnostic_unavailable, Owner, Context)
    end.

doic_boundary_error(Reason) ->
    necto_core_log:emit(<<"diameter.integration.error">>, #{reason => Reason}).

doic_boundary_error(Reason, Owner, Context) ->
    Fields =
        case Context of
            #{
                selected := {Owner, PeerId},
                doic_peer_context := {Owner, PeerId, PeerContext}
            } when is_map(PeerContext) ->
                maps:with([transport_protocol | necto_core_log:common_fields()], PeerContext);
            _ ->
                #{}
        end,
    necto_core_log:emit(<<"diameter.integration.error">>, Fields#{reason => Reason}).

-doc "Return a call failure to the ingress adapter. Introduced in 0.1.0. Unreleased F3 addition.".
handle_error(Reason, _, _, _, _) -> {error, Reason}.
-doc "Return a call failure without logging; ingress adapter emits exactly one rejection. Introduced in 0.1.0. Unreleased F3 addition.".
handle_error(Reason, _, _, _, _, _) -> {error, Reason}.

topology_packet_egress(Packet, Owner) ->
    topology_packet(Packet, Owner, egress).

topology_packet_ingress(Packet, Owner) ->
    topology_packet(Packet, Owner, ingress).

topology_packet(Packet, Owner, Direction) ->
    case opendsc_registry:routing_context(Owner) of
        #{peer_id := PartnerId} ->
            case opendsc_config:snapshot() of
                {ok, #{operational := Operational}} ->
                    topology_policy_packet(Packet, PartnerId, Direction, Operational);
                {error, _} ->
                    {error, configuration_unavailable}
            end;
        _ ->
            {error, routing_context_unavailable}
    end.

transform_topology_packet(Packet, PartnerId, PartnerRealm, egress, Ring, RetentionDays) ->
    opendsc_topology_hiding:transform_packet_egress(
        Packet, PartnerId, PartnerRealm, Ring, RetentionDays
    );
transform_topology_packet(Packet, PartnerId, PartnerRealm, ingress, Ring, _RetentionDays) ->
    opendsc_topology_hiding:transform_packet_ingress(
        Packet, PartnerId, PartnerRealm, Ring
    ).

topology_policy_packet(Packet, PartnerId, Direction, Operational) ->
    case topology_policy(Operational, PartnerId, Direction) of
        disabled ->
            {ok, Packet};
        {ok, PartnerRealm, RetentionDays} ->
            case opendsc_pseudonym_keys:current_ring() of
                {ok, Ring} ->
                    transform_topology_packet(
                        Packet,
                        PartnerId,
                        PartnerRealm,
                        Direction,
                        Ring,
                        RetentionDays
                    );
                {error, _} ->
                    {error, key_ring_unavailable}
            end;
        {error, _} = Error ->
            Error
    end.

topology_policy(Operational, PartnerId, Direction) ->
    PartnerKey = partner_policy_key(PartnerId),
    case maps:get(topology_hiding, Operational, undefined) of
        #{partners := Partners, retention_days := RetentionDays} ->
            case maps:find(PartnerKey, Partners) of
                {ok, #{
                    partner_facing_realm := Realm,
                    applications := Applications
                }} ->
                    case maps:get(16777251, Applications, #{}) of
                        Policy when is_map(Policy) ->
                            case maps:get(Direction, Policy, false) of
                                true -> {ok, Realm, RetentionDays};
                                false -> disabled
                            end;
                        _ ->
                            disabled
                    end;
                error ->
                    disabled
            end;
        undefined ->
            disabled;
        _ ->
            {error, invalid_topology_policy}
    end.

partner_policy_key(PartnerId) when is_binary(PartnerId) -> PartnerId;
partner_policy_key(PartnerId) -> iolist_to_binary(PartnerId).

partner_id(Owner) ->
    case opendsc_registry:routing_context(Owner) of
        #{peer_id := PeerId} when is_binary(PeerId) -> PeerId;
        _ -> <<"unknown-partner">>
    end.

bounded_topology_reason(unavailable_key) -> unavailable_key;
bounded_topology_reason(expired_pseudonym) -> expired_pseudonym;
bounded_topology_reason(unknown_pseudonym) -> unknown_pseudonym;
bounded_topology_reason(wrong_realm) -> wrong_realm;
bounded_topology_reason(malformed_pseudonym) -> malformed_pseudonym;
bounded_topology_reason(hmac_mismatch) -> hmac_mismatch;
bounded_topology_reason(_) -> resolution_failed.

report_topology_failure(Packet, Owner, Reason) ->
    SafeReason = bounded_topology_reason(Reason),
    _ = necto_core_log:emit(<<"topology.pseudonym_unresolvable">>, #{
        partner_id => partner_id(Owner),
        application_id => packet_application_id(Packet),
        avp_category => host_identity,
        reason => SafeReason
    }),
    case SafeReason of
        resolution_failed ->
            ok;
        _ ->
            _ = necto_pseudonym_health:observe(
                partner_id(Owner), atom_to_binary(SafeReason, utf8)
            ),
            ok
    end.

packet_application_id(#diameter_packet{
    header = #diameter_header{application_id = ApplicationId}
}) ->
    ApplicationId;
packet_application_id(#diameter_packet{msg = [#diameter_header{application_id = Id} | _]}) ->
    Id;
packet_application_id(#diameter_packet{}) ->
    undefined.

-doc "Validate and route an opaque request through public diameter:call/4; preserve error proxy AVPs even on late failure. Introduced in 0.1.0. Unreleased F3 addition.".
handle_request(
    #diameter_packet{header = H, errors = Errors} = Packet,
    Service,
    {Owner,
        #diameter_caps{
            origin_host = {Local, _},
            origin_realm = {LocalRealm, _}
        } = Caps},
    CallbackState
) ->
    necto_trace:with_span(
        <<"opendsc.request">>,
        trace_root_attributes(Owner, Packet),
        fun(_) ->
            handle_routed_request(
                Packet,
                Service,
                Owner,
                Caps,
                H,
                Errors,
                Local,
                LocalRealm,
                CallbackState
            )
        end
    ).

handle_routed_request(
    #diameter_packet{header = H, errors = Errors} = Packet,
    Service,
    Owner,
    Caps,
    H,
    Errors,
    Local,
    LocalRealm,
    CallbackState
) ->
    capture_callback_packet(Owner, Packet, ingress),
    RequestRef = make_ref(),
    case necto_lifecycle:admit_request(RequestRef) of
        ok ->
            RequestStarted = erlang:monotonic_time(microsecond),
            put(?METRIC_BACKEND_ANSWER_KEY, false),
            MetricDimensions = metric_dimensions(
                Owner, H#diameter_header.application_id, H#diameter_header.cmd_code
            ),
            telemetry:execute(
                [opendsc, diameter, request],
                #{count => 1},
                MetricDimensions
            ),
            try
                Result =
                    handle_admitted_request(
                        Packet,
                        Service,
                        Owner,
                        Caps,
                        H,
                        Errors,
                        Local,
                        LocalRealm,
                        CallbackState,
                        RequestRef
                    ),
                FinalResult =
                    case necto_lifecycle:complete_request(RequestRef, answer) of
                        ok ->
                            Result;
                        {error, deadline_expired} ->
                            ok = necto_lifecycle:complete_request(RequestRef, error),
                            request_answer(Packet, Caps, 3002, Owner);
                        {error, _Reason} ->
                            necto_core_log:emit(<<"diameter.integration.error">>, #{
                                reason => shutdown_failed
                            }),
                            request_answer(Packet, Caps, 3002, Owner)
                    end,
                case get(?METRIC_BACKEND_ANSWER_KEY) of
                    true -> ok;
                    _ -> emit_answer_metrics(FinalResult, MetricDimensions, RequestStarted)
                end,
                FinalResult
            catch
                Class:Reason:Stack ->
                    _ = necto_lifecycle:complete_request(RequestRef, error),
                    erlang:raise(Class, Reason, Stack)
            after
                erase(?METRIC_BACKEND_ANSWER_KEY)
            end;
        {error, _Reason} ->
            reject(Packet, Caps, Owner, 3002, ingress_not_admitted, #{})
    end.

metric_dimensions(Owner, ApplicationId, CommandCode) ->
    try metric_dimensions_snapshot(Owner, ApplicationId, CommandCode) of
        Dimensions -> Dimensions
    catch
        exit:{noproc, _} -> unknown_metric_dimensions();
        exit:{normal, _} -> unknown_metric_dimensions();
        exit:{timeout, _} -> unknown_metric_dimensions()
    end.

metric_dimensions_snapshot(Owner, ApplicationId, CommandCode) ->
    Unknown = #{
        peer_ids => [],
        applications => [],
        commands => []
    },
    case {opendsc_registry:routing_context(Owner), opendsc_config:snapshot()} of
        {
            #{peer_id := PeerId},
            {ok, #{
                routing := #{application_modules := Modules},
                operational := #{peers := Peers}
            }}
        } ->
            case maps:find(ApplicationId, Modules) of
                {ok, #{alias := Application, dictionary := Dictionary}} ->
                    Command = metric_command(Dictionary, CommandCode),
                    necto_metrics:normalize_dimensions(
                        #{peer_id => PeerId, application => Application, command => Command},
                        #{
                            peer_ids => [maps:get(id, Peer) || Peer <- Peers],
                            applications => [
                                maps:get(alias, Module)
                             || Module <- maps:values(Modules)
                            ],
                            commands => [Command]
                        }
                    );
                error ->
                    necto_metrics:normalize_dimensions(#{}, Unknown)
            end;
        _ ->
            necto_metrics:normalize_dimensions(#{}, Unknown)
    end.

unknown_metric_dimensions() ->
    necto_metrics:normalize_dimensions(#{}, #{
        peer_ids => [],
        applications => [],
        commands => []
    }).

metric_command(Dictionary, CommandCode) ->
    try Dictionary:msg_name(CommandCode, true) of
        Command when is_atom(Command), Command =/= '', Command =/= undefined ->
            Command;
        _ ->
            undefined
    catch
        _:_ -> undefined
    end.

emit_answer_metrics(discard, _Dimensions, _Started) ->
    ok;
emit_answer_metrics(Result, Dimensions, Started) ->
    ResultClass = necto_metrics:result_code_class(metric_result_code(Result)),
    Tags = Dimensions#{result_code_class => ResultClass},
    telemetry:execute([opendsc, diameter, answer], #{count => 1}, Tags),
    Duration = max(0, erlang:monotonic_time(microsecond) - Started) / 1000000,
    telemetry:execute(
        [opendsc, diameter, answer_latency],
        #{duration => Duration},
        Tags
    ).

metric_result_code({answer_message, Code}) when is_integer(Code) ->
    Code;
metric_result_code({reply, [_Name | Avps]}) when is_map(Avps) ->
    maps:get('Result-Code', Avps, undefined);
metric_result_code({reply, #diameter_packet{msg = Message}}) when is_list(Message) ->
    case [Code || {'Result-Code', Code} <- Message, is_integer(Code)] of
        [Code | _] -> Code;
        [] -> undefined
    end;
metric_result_code(#diameter_packet{avps = Avps}) ->
    metric_packet_result_code(Avps);
metric_result_code(_) ->
    undefined.

metric_packet_result_code(Avps) when is_list(Avps) ->
    case
        [
            Code
         || Entry <- Avps,
            #diameter_avp{code = 268, vendor_id = undefined, data = <<Code:32>>} <-
                [metric_avp_header(Entry)]
        ]
    of
        [Code | _] -> Code;
        [] -> undefined
    end;
metric_packet_result_code(_) ->
    undefined.

metric_avp_header([#diameter_avp{} = Avp | _]) -> Avp;
metric_avp_header(#diameter_avp{} = Avp) -> Avp;
metric_avp_header(_) -> undefined.

handle_admitted_request(
    Packet, Service, Owner, Caps, H, Errors, Local, LocalRealm, CallbackState, RequestRef
) ->
    Captured = captured_routes(CallbackState),
    NodeType = request_node_type(Packet, Owner, Captured),
    ValidationMode = request_validation_mode(Packet, Owner, Captured),
    Role = request_validation_role(Packet, H, Captured),
    Validation = necto_trace:with_span(
        <<"opendsc.validation">>,
        #{<<"stage">> => validation},
        fun(_) -> validate_application_request(Packet, H, NodeType, Captured, Role) end
    ),
    ValidationResult =
        case Validation of
            {error, ToleratedCode, ToleratedFailedAvp} = ValidationError when
                ValidationMode =:= non_strict,
                H#diameter_header.application_id =:= 16777251
            ->
                case tolerable_s6a_finding(Packet, ToleratedCode, ToleratedFailedAvp) of
                    true ->
                        emit_validation_tolerated(Owner, request, ToleratedFailedAvp),
                        ok;
                    false ->
                        ValidationError
                end;
            _ ->
                Validation
        end,
    case ValidationResult of
        ok ->
            {Routes, _, _, _, _, _} = Captured,
            Dictionary = request_dictionary(H#diameter_header.application_id, Routes),
            case application_transport_allowed(Owner, Dictionary) of
                true ->
                    handle_validated_request(
                        Packet,
                        Service,
                        Owner,
                        Caps,
                        H,
                        relay_protocol_errors(Errors, Dictionary, Role),
                        Local,
                        LocalRealm,
                        Captured,
                        RequestRef
                    );
                false ->
                    reject(Packet, Caps, Owner, 3002, no_application_route, #{})
            end;
        {error, Code, FailedAvp} ->
            emit_validation_failure(Owner, request, Code, FailedAvp),
            InvalidPacket = validation_error_packet(Packet, Code, FailedAvp),
            request_answer(InvalidPacket, Caps, Code, Owner);
        {cx_error, #{result_code := Code} = Error} ->
            emit_validation_failure(Owner, request, Code, maps:get(failed_avp, Error, undefined)),
            cx_validation_answer(Packet, Caps, Owner, Error);
        {sh_error, #{result_code := Code} = Error} ->
            emit_validation_failure(Owner, request, Code, maps:get(failed_avp, Error, undefined)),
            sh_validation_answer(Packet, Caps, Owner, Error)
    end.

cx_validation_answer(Packet, Caps, Owner, #{result_code := Code, failed_avp := _} = Error) ->
    case necto_diameter_cx_validation:wire_failed_avp(Packet, Error) of
        {ok, Avp} ->
            request_answer(validation_error_packet(Packet, Code, Avp), Caps, Code, Owner);
        {error, unavailable} ->
            request_answer(validation_error_packet(Packet, 5012, undefined), Caps, 5012, Owner)
    end;
cx_validation_answer(Packet, Caps, Owner, #{result_code := Code}) ->
    request_answer(validation_error_packet(Packet, Code, undefined), Caps, Code, Owner).

sh_validation_answer(Packet, Caps, Owner, #{result_code := Code, failed_avp := _} = Error) ->
    case necto_diameter_sh_validation:wire_failed_avp(Packet, Error) of
        {ok, Avp} ->
            request_answer(validation_error_packet(Packet, Code, Avp), Caps, Code, Owner);
        {error, unavailable} ->
            request_answer(validation_error_packet(Packet, 5012, undefined), Caps, 5012, Owner)
    end;
sh_validation_answer(Packet, Caps, Owner, #{result_code := Code}) ->
    request_answer(validation_error_packet(Packet, Code, undefined), Caps, Code, Owner).

validation_error_packet(Packet, Code, #diameter_avp{} = Avp) ->
    Packet#diameter_packet{errors = [{Code, Avp}]};
validation_error_packet(Packet, Code, _) ->
    Packet#diameter_packet{errors = [Code]}.

application_transport_allowed(Owner, opendsc_cx_r19) ->
    opendsc_registry:routing_transport(Owner) =:= sctp;
application_transport_allowed(_, _) ->
    true.

request_dictionary(ApplicationId, Routes) when is_map(Routes) ->
    case route_application(ApplicationId, Routes) of
        {ok, _, Module} -> Module;
        error -> undefined
    end;
request_dictionary(_, _) ->
    undefined.

request_validation_role(Packet, Header, {_, _, Roles, _, _, _}) ->
    case opendsc_routing:envelope(Packet) of
        {ok, #{realm := Realm}} ->
            opendsc_roles:select(Realm, Header#diameter_header.application_id, Roles);
        _ ->
            proxy
    end.

request_validation_mode(Packet, Owner, {_, Revisions, _, _, Peers, _Backends}) ->
    PeerId = maps:get(peer_id, opendsc_registry:routing_context(Owner), undefined),
    case {ingress_allowed(Owner, Revisions), opendsc_routing:envelope(Packet)} of
        {true, {ok, #{origin := Origin}}} ->
            case
                [
                    maps:get(validation_mode, Peer, strict)
                 || #{id := Id, origin_host := Host} = Peer <- Peers,
                    Id =:= PeerId,
                    opendsc_routing:identity_key(Host) =:= opendsc_routing:identity_key(Origin)
                ]
            of
                [Mode] -> Mode;
                [] -> strict
            end;
        _ ->
            strict
    end.

peer_validation_modes(Peers) ->
    maps:from_list([
        {maps:get(id, Peer), maps:get(validation_mode, Peer, strict)}
     || Peer <- Peers
    ]).

relay_protocol_errors(Errors, opendsc_sh_r19, relay) ->
    [Error || Error <- Errors, not necto_diameter_sh_validation:relay_ignorable_error(Error)];
relay_protocol_errors(Errors, opendsc_cx_r19, relay) ->
    [
        Error
     || Error <- Errors,
        not is_unknown_mandatory_error(Error)
    ];
relay_protocol_errors(Errors, _, _) ->
    Errors.

is_unknown_mandatory_error({5001, #diameter_avp{name = undefined}}) -> true;
is_unknown_mandatory_error(_) -> false.

handle_validated_request(
    Packet, Service, Owner, Caps, H, Errors, Local, LocalRealm, Captured, RequestRef
) ->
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
                    case ingress_supports_application(Owner, H#diameter_header.application_id) of
                        false ->
                            reject(Packet, Caps, Owner, 3002, no_application_route, #{});
                        true ->
                            {Plan, Revisions, Roles, PartnerPolicies, Peers, Backends} = Captured,
                            case ingress_allowed(Owner, Revisions) of
                                true ->
                                    necto_trace:with_span(
                                        <<"opendsc.route">>,
                                        #{<<"stage">> => route},
                                        fun(_) ->
                                            route_request(
                                                Packet,
                                                Service,
                                                Caps,
                                                Owner,
                                                H,
                                                Local,
                                                LocalRealm,
                                                Plan,
                                                Roles,
                                                Revisions,
                                                PartnerPolicies,
                                                Peers,
                                                Backends,
                                                RequestRef
                                            )
                                        end
                                    );
                                false ->
                                    reject(Packet, Caps, Owner, 3002, ingress_not_admitted, #{})
                            end
                    end
            end
    end.

validate_application_request(
    #diameter_packet{} = Packet,
    #diameter_header{application_id = 16777251},
    NodeType,
    _,
    _
) ->
    case necto_diameter_s6a_validation:validate(Packet, request, NodeType) of
        ok ->
            ok;
        {error, #{result_code := Code} = Error} ->
            {error, Code, maps:get(failed_avp, Error, undefined)}
    end;
validate_application_request(
    #diameter_packet{} = Packet,
    #diameter_header{application_id = 16777252},
    _,
    _,
    _
) ->
    case necto_diameter_s13_validation:validate(Packet, request) of
        ok ->
            ok;
        {error, #{result_code := Code} = Error} ->
            {error, Code, maps:get(failed_avp, Error, undefined)}
    end;
validate_application_request(
    #diameter_packet{} = Packet,
    #diameter_header{application_id = 16777255},
    _,
    _,
    _
) ->
    case necto_diameter_slg_validation:validate(Packet, request) of
        ok ->
            ok;
        {error, #{result_code := Code} = Error} ->
            {error, Code, maps:get(failed_avp, Error, undefined)}
    end;
validate_application_request(
    #diameter_packet{} = Packet,
    #diameter_header{application_id = 16777291},
    _,
    _,
    _
) ->
    case necto_diameter_slh_validation:validate(Packet, request) of
        ok ->
            ok;
        {error, #{result_code := Code} = Error} ->
            {error, Code, maps:get(failed_avp, Error, undefined)}
    end;
validate_application_request(
    #diameter_packet{} = Packet,
    #diameter_header{application_id = 16777217},
    _,
    _,
    Role
) ->
    case necto_diameter_sh_validation:validate(Packet, request, Role) of
        ok ->
            ok;
        {error, #{result_code := _} = Error} ->
            {sh_error, Error}
    end;
validate_application_request(
    #diameter_packet{} = Packet,
    #diameter_header{application_id = ApplicationId},
    _,
    {#{application_modules := Modules}, _, _, _, _, _},
    Role
) ->
    case maps:get(ApplicationId, Modules, undefined) of
        #{dictionary := opendsc_cx_r19} ->
            case necto_diameter_cx_validation:validate(Packet, request, Role) of
                ok -> ok;
                {error, Error} -> {cx_error, Error}
            end;
        _ ->
            ok
    end;
validate_application_request(_, _, _, _, _) ->
    ok.

emit_validation_failure(Owner, Stage, Code, #diameter_avp{code = AvpCode} = Avp) ->
    Fields0 = #{
        validation_stage => Stage,
        result_code => Code,
        avp_code => AvpCode
    },
    Fields =
        case Avp#diameter_avp.vendor_id of
            VendorId when is_integer(VendorId) -> Fields0#{avp_vendor_id => VendorId};
            _ -> Fields0
        end,
    ok = opendsc_registry:routing_event(Owner, <<"diameter.validation.failed">>, Fields);
emit_validation_failure(Owner, Stage, Code, _) ->
    ok = opendsc_registry:routing_event(Owner, <<"diameter.validation.failed">>, #{
        validation_stage => Stage,
        result_code => Code
    }).

emit_validation_tolerated(Owner, Stage, #diameter_avp{code = AvpCode} = Avp) ->
    Fields0 = #{validation_stage => Stage, avp_code => AvpCode},
    Fields =
        case Avp#diameter_avp.vendor_id of
            VendorId when is_integer(VendorId) -> Fields0#{avp_vendor_id => VendorId};
            _ -> Fields0
        end,
    ok = opendsc_registry:routing_event(Owner, <<"diameter.validation.tolerated">>, Fields);
emit_validation_tolerated(Owner, Stage, _) ->
    ok = opendsc_registry:routing_event(Owner, <<"diameter.validation.tolerated">>, #{
        validation_stage => Stage
    }).

tolerable_s6a_finding(#diameter_packet{}, Code, #diameter_avp{}) when
    Code =:= 5004; Code =:= 5005; Code =:= 5008; Code =:= 5009
->
    true;
tolerable_s6a_finding(_, _, _) ->
    false.

ingress_supports_application(Owner, ApplicationId) ->
    Context = opendsc_registry:routing_context(Owner),
    supports_application(maps:get(applications, Context, []), ApplicationId).

%% One snapshot read per request; every retry attempt reuses it.
captured_routes(Fallback) ->
    case persistent_term:get({opendsc, config}, undefined) of
        #{
            routing := Routing0,
            peer_revisions := Revisions,
            roles := Roles,
            partner_policies := PartnerPolicies
        } = Snapshot ->
            ApplicationModules = maps:get(
                application_modules, Routing0, default_application_modules()
            ),
            Routing = Routing0#{application_modules => ApplicationModules},
            Operational = maps:get(operational, Snapshot, #{}),
            Peers = maps:get(peers, Operational, []),
            Backends = backend_bindings(
                maps:get(backends, Operational, []),
                ApplicationModules
            ),
            {Routing, Revisions, Roles, PartnerPolicies, Peers, Backends};
        _ ->
            case Fallback of
                #{routes := Routes0, backends := Backends} = State ->
                    ApplicationModules = maps:get(
                        application_modules, State, default_application_modules()
                    ),
                    Routes = Routes0#{application_modules => ApplicationModules},
                    {Routes, undefined, #{}, #{}, [],
                        backend_bindings(
                            Backends,
                            ApplicationModules
                        )};
                Routes ->
                    case Routes of
                        RoutesMap when is_map(RoutesMap) ->
                            {
                                RoutesMap#{application_modules => default_application_modules()},
                                undefined,
                                #{},
                                #{},
                                [],
                                []
                            };
                        _ ->
                            {Routes, undefined, #{}, #{}, [], []}
                    end
            end
    end.

backend_bindings(Backends, ApplicationModules) ->
    [Backend#{application_modules => ApplicationModules} || Backend <- Backends].

default_application_modules() ->
    #{
        16777251 => #{alias => s6a, dictionary => opendsc_s6a_r19},
        16777217 => #{alias => sh, dictionary => opendsc_sh_r19},
        16777255 => #{alias => slg, dictionary => opendsc_slg_r19},
        16777291 => #{alias => slh, dictionary => opendsc_slh_r19}
    }.

request_node_type(Packet, Owner, {_, Revisions, _, Policies, Peers, _Backends}) ->
    PeerId = maps:get(peer_id, opendsc_registry:routing_context(Owner), undefined),
    case {ingress_allowed(Owner, Revisions), opendsc_routing:envelope(Packet)} of
        {true, {ok, #{origin := Origin}}} ->
            case
                [
                    Type
                 || #{id := Id, origin_host := Host, s6a_node_type := Type} <- Peers,
                    Id =:= PeerId,
                    opendsc_routing:identity_key(Host) =:= opendsc_routing:identity_key(Origin)
                ]
            of
                [NodeType] ->
                    NodeType;
                [] ->
                    Policy = maps:get(PeerId, Policies, #{}),
                    maps:get(
                        opendsc_routing:identity_key(Origin),
                        maps:get(origin_node_types, Policy, #{}),
                        unknown
                    )
            end;
        _ ->
            unknown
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

route_request(
    Packet,
    Service,
    Caps,
    Owner,
    H,
    Local,
    LocalRealm,
    Routes,
    Roles,
    Revisions,
    PartnerPolicies,
    Peers,
    Backends,
    RequestRef
) ->
    route_request(
        Packet,
        Service,
        Caps,
        Owner,
        H,
        Local,
        LocalRealm,
        Routes,
        Roles,
        Revisions,
        PartnerPolicies,
        Peers,
        Backends,
        RequestRef,
        check_screening
    ).

route_request(
    Packet,
    Service,
    Caps,
    Owner,
    H,
    Local,
    LocalRealm,
    Routes,
    Roles,
    Revisions,
    PartnerPolicies,
    Peers,
    Backends,
    RequestRef,
    ScreeningState
) ->
    case opendsc_routing:envelope(Packet) of
        {error, Code, Avp} ->
            invalid(Packet#diameter_packet{errors = [{Code, Avp}]}, Caps, Owner, Code);
        {ok, Envelope} ->
            Role = opendsc_roles:select(
                maps:get(realm, Envelope),
                H#diameter_header.application_id,
                Roles
            ),
            PeerId = maps:get(peer_id, opendsc_registry:routing_context(Owner), undefined),
            Policy = maps:get(PeerId, PartnerPolicies, undefined),
            Screening =
                case ScreeningState of
                    screened ->
                        allow;
                    check_screening ->
                        necto_trace:with_span(
                            <<"opendsc.screening">>,
                            #{<<"stage">> => screening},
                            fun(_) ->
                                opendsc_screening:check(
                                    inbound,
                                    maps:get(origin_realm, Envelope),
                                    H#diameter_header.application_id,
                                    H#diameter_header.cmd_code,
                                    Policy
                                )
                            end
                        )
                end,
            case Screening of
                allow ->
                    case ScreeningState of
                        check_screening ->
                            case topology_packet_ingress(Packet, Owner) of
                                {ok, IngressPacket} ->
                                    route_request(
                                        IngressPacket,
                                        Service,
                                        Caps,
                                        Owner,
                                        H,
                                        Local,
                                        LocalRealm,
                                        Routes,
                                        Roles,
                                        Revisions,
                                        PartnerPolicies,
                                        Peers,
                                        Backends,
                                        RequestRef,
                                        screened
                                    );
                                {error, Reason} ->
                                    report_topology_failure(Packet, Owner, Reason),
                                    request_answer(Packet, Caps, 3002, Owner)
                            end;
                        screened ->
                            route_screened_request(
                                Packet,
                                Service,
                                Caps,
                                Owner,
                                H,
                                Local,
                                LocalRealm,
                                Routes,
                                Revisions,
                                PartnerPolicies,
                                Peers,
                                Backends,
                                RequestRef,
                                Envelope,
                                Role,
                                Policy
                            )
                    end;
                {deny, Rule, Action} ->
                    screening_reject(Packet, Caps, Owner, Policy, Rule, Action)
            end
    end.

route_screened_request(
    Packet,
    Service,
    Caps,
    Owner,
    H,
    Local,
    LocalRealm,
    Routes,
    Revisions,
    PartnerPolicies,
    Peers,
    Backends,
    RequestRef,
    Envelope,
    Role,
    Policy
) ->
    case
        local_backend_for_request(
            Backends,
            Envelope,
            iolist_to_binary(Local),
            iolist_to_binary(LocalRealm),
            H#diameter_header.application_id
        )
    of
        {ok, Backend} ->
            necto_trace:with_span(
                <<"opendsc.backend">>,
                #{<<"stage">> => backend},
                fun(_) ->
                    invoke_local_backend(
                        Packet,
                        H,
                        Caps,
                        Owner,
                        Backend,
                        LocalRealm,
                        maps:get(origin, Envelope)
                    )
                end
            );
        none ->
            case
                routing_attempt_plan(
                    Envelope,
                    H,
                    Routes,
                    iolist_to_binary(Local)
                )
            of
                {error, Code, Reason} ->
                    Result = route_miss_result(
                        Code, Reason, H#diameter_header.application_id, Routes
                    ),
                    reject(Packet, Caps, Owner, Result, Reason, #{});
                {ok, UnfilteredAttempts} ->
                    Attempts = restrict_cx_push_targets(
                        UnfilteredAttempts, Envelope, H, Routes, Peers
                    ),
                    Attempts1 = restrict_sh_pnr_targets(
                        Attempts, Envelope, H, Routes, Peers
                    ),
                    {Eligible, Denied} = necto_trace:with_span(
                        <<"opendsc.screening">>,
                        #{<<"stage">> => screening},
                        fun(_) ->
                            screen_attempts(
                                Attempts1,
                                Envelope,
                                H#diameter_header.application_id,
                                H#diameter_header.cmd_code,
                                PartnerPolicies
                            )
                        end
                    ),
                    lists:foreach(
                        fun({Rule, PartnerId}) ->
                            emit_screening_event(
                                <<"diameter.screening.rejected">>,
                                Packet,
                                Owner,
                                PartnerId,
                                Rule,
                                discard
                            )
                        end,
                        Denied
                    ),
                    case
                        {
                            has_candidates(Attempts),
                            has_candidates(Eligible),
                            is_cx_push(H, Routes)
                        }
                    of
                        {false, _, true} ->
                            reject(
                                Packet,
                                Caps,
                                Owner,
                                3002,
                                no_application_route,
                                #{}
                            );
                        {true, false, _} ->
                            reject(
                                Packet,
                                Caps,
                                Owner,
                                3003,
                                partner_screening_denied,
                                #{}
                            );
                        _ ->
                            case
                                route_application(
                                    H#diameter_header.application_id, Routes
                                )
                            of
                                {ok, Application, Dictionary} ->
                                    forward(
                                        Packet,
                                        Service,
                                        Caps,
                                        Owner,
                                        Eligible,
                                        Role,
                                        Policy,
                                        Revisions,
                                        Application,
                                        Dictionary,
                                        peer_validation_modes(Peers),
                                        is_map(Revisions) orelse
                                            is_cx_push(H, Routes) orelse
                                            is_sh_pnr(H, Routes),
                                        maps:get(origin_realm, Envelope),
                                        maps:get(host, Envelope),
                                        RequestRef
                                    );
                                error ->
                                    reject(
                                        Packet,
                                        Caps,
                                        Owner,
                                        3002,
                                        no_application_route,
                                        #{}
                                    )
                            end
                    end
            end
    end.

routing_attempt_plan(
    Envelope,
    #diameter_header{application_id = 16777255, cmd_code = Command} = Header,
    Routes,
    Local
) when Command =:= 8388620; Command =:= 8388621 ->
    ApplicationId = Header#diameter_header.application_id,
    FixedEnvelope = Envelope#{application_id => ApplicationId},
    case opendsc_routing:fixed_destination(FixedEnvelope, Routes) of
        {ok, Candidate} ->
            Timeout =
                case opendsc_routing:attempt_plan(FixedEnvelope, ApplicationId, Routes, Local) of
                    {ok, [#{timeout_ms := Value} | _]} -> Value;
                    _ -> 1000
                end,
            {ok, [
                #{
                    peers => [Candidate],
                    tier => direct,
                    timeout_ms => Timeout,
                    failover => #{on_timeout => false, result_codes => []}
                }
            ]};
        {error, _Code, _Reason} = Error ->
            Error
    end;
routing_attempt_plan(
    Envelope,
    #diameter_header{application_id = 16777291, cmd_code = 8388622} = Header,
    Routes,
    Local
) ->
    ApplicationId = Header#diameter_header.application_id,
    FixedEnvelope = Envelope#{application_id => ApplicationId},
    case opendsc_routing:fixed_destination(FixedEnvelope, Routes) of
        {ok, Candidate} ->
            Timeout =
                case opendsc_routing:attempt_plan(FixedEnvelope, ApplicationId, Routes, Local) of
                    {ok, [#{timeout_ms := Value} | _]} -> Value;
                    _ -> 1000
                end,
            {ok, [#{tier => direct, peers => [Candidate], timeout_ms => Timeout}]};
        {error, _Code, _Reason} = Error ->
            Error
    end;
routing_attempt_plan(Envelope, #diameter_header{application_id = ApplicationId}, Routes, Local) ->
    opendsc_routing:attempt_plan(Envelope, ApplicationId, Routes, Local).

is_cx_push(#diameter_header{application_id = ApplicationId, cmd_code = Code}, Routes) ->
    (Code =:= 304 orelse Code =:= 305) andalso
        request_dictionary(ApplicationId, Routes) =:= opendsc_cx_r19.

restrict_cx_push_targets(Attempts, Envelope, Header, Routes, Peers) ->
    case is_cx_push(Header, Routes) of
        false ->
            Attempts;
        true ->
            Host = maps:get(host, Envelope, undefined),
            PeerHosts = maps:get(peer_hosts, Routes, #{}),
            Target =
                case Host of
                    undefined -> undefined;
                    _ -> maps:get(opendsc_config:identity(Host), PeerHosts, undefined)
                end,
            Transit = maps:from_list([
                {maps:get(id, Peer), true}
             || #{cx_transit := true} = Peer <- Peers
            ]),
            DirectFailover =
                case [A || #{tier := Tier} = A <- Attempts, Tier =/= direct] of
                    [Route | _] ->
                        maps:get(failover, Route, #{on_timeout => false, result_codes => []});
                    [] ->
                        #{on_timeout => false, result_codes => []}
                end,
            [
                (cx_push_failover(Attempt, DirectFailover))#{
                    peers => [
                        Candidate
                     || #{peer_id := PeerId} = Candidate <- maps:get(peers, Attempt),
                        Host =/= undefined,
                        (PeerId =:= Target orelse
                            (maps:get(tier, Attempt) =/= direct andalso
                                maps:is_key(PeerId, Transit)))
                    ]
                }
             || Attempt <- Attempts
            ]
    end.

restrict_sh_pnr_targets(Attempts, Envelope, Header, Routes, Peers) ->
    case is_sh_pnr(Header, Routes) of
        false ->
            Attempts;
        true ->
            Host = maps:get(host, Envelope, undefined),
            PeerHosts = maps:get(peer_hosts, Routes, #{}),
            Target =
                case Host of
                    undefined -> undefined;
                    _ -> maps:get(opendsc_config:identity(Host), PeerHosts, undefined)
                end,
            Transit = maps:from_list([
                {maps:get(id, Peer), true}
             || #{transit_agent := true} = Peer <- Peers
            ]),
            [
                Attempt#{
                    peers => [
                        Candidate
                     || #{peer_id := PeerId} = Candidate <- maps:get(peers, Attempt),
                        Host =/= undefined,
                        (PeerId =:= Target orelse
                            (maps:get(tier, Attempt) =/= direct andalso
                                maps:is_key(PeerId, Transit)))
                    ]
                }
             || Attempt <- Attempts
            ]
    end.

is_sh_pnr(#diameter_header{application_id = ApplicationId, cmd_code = Code}, Routes) ->
    Code =:= 309 andalso
        request_dictionary(ApplicationId, Routes) =:= opendsc_sh_r19.

cx_push_failover(#{tier := direct} = Attempt, Failover) ->
    Attempt#{failover := Failover};
cx_push_failover(Attempt, _) ->
    Attempt.

route_miss_result(3003, no_application_route, ApplicationId, Routes) ->
    case route_application(ApplicationId, Routes) of
        {ok, _, opendsc_cx_r19} -> 3002;
        _ -> 3003
    end;
route_miss_result(Code, _, _, _) ->
    Code.

route_application(0, _Routes) ->
    {ok, base, undefined};
route_application(ApplicationId, Routes) ->
    case maps:find(ApplicationId, maps:get(application_modules, Routes, #{})) of
        {ok, #{alias := Application, dictionary := Dictionary}} ->
            {ok, Application, Dictionary};
        error ->
            error
    end.

local_backend(Backends, LocalIdentity, ApplicationId) ->
    case
        [
            Backend
         || #{local_identity := Identity, applications := Applications} = Backend <- Backends,
            opendsc_routing:identity_key(Identity) =:=
                opendsc_routing:identity_key(LocalIdentity),
            lists:member(ApplicationId, Applications)
        ]
    of
        [Backend] -> {ok, Backend};
        [] -> none;
        _ -> none
    end.

local_backend_for_request(Backends, Envelope, LocalIdentity, LocalRealm, ApplicationId) ->
    case maps:get(host, Envelope) of
        undefined ->
            case string:lowercase(maps:get(realm, Envelope)) =:= string:lowercase(LocalRealm) of
                true -> local_backend(Backends, LocalIdentity, ApplicationId);
                false -> none
            end;
        Host ->
            case opendsc_config:identity(Host) =:= opendsc_config:identity(LocalIdentity) of
                true -> local_backend(Backends, LocalIdentity, ApplicationId);
                false -> none
            end
    end.

invoke_local_backend(
    #diameter_packet{msg = [Command | Avps]} = Packet,
    #diameter_header{
        application_id = ApplicationId,
        end_to_end_id = EndToEnd
    },
    Caps,
    Owner,
    Backend,
    LocalRealm,
    OriginHost
) when is_atom(Command), is_map(Avps) ->
    Reply =
        case maps:get(duplicate_handling, Backend, true) of
            true ->
                dispatch_with_duplicate_handling(
                    Packet,
                    ApplicationId,
                    EndToEnd,
                    OriginHost,
                    Backend,
                    LocalRealm
                );
            false ->
                invoke_backend(Packet, ApplicationId, Backend, LocalRealm)
        end,
    backend_reply(Packet, Caps, Owner, Reply);
invoke_local_backend(Packet, _Header, Caps, Owner, _Backend, _LocalRealm, _OriginHost) ->
    reject(Packet, Caps, Owner, 5012, invalid_backend_request, #{}).

backend_reply(
    #diameter_packet{header = #diameter_header{application_id = 16777216}} = Packet,
    Caps,
    Owner,
    {answer_message, 3004}
) ->
    Code =
        case opendsc_routing:values(293, Packet#diameter_packet.avps) of
            [#diameter_avp{data = Host}] when is_binary(Host), byte_size(Host) > 0 -> 3004;
            _ -> 5012
        end,
    request_answer(Packet, Caps, Code, Owner);
backend_reply(Packet, Caps, Owner, {answer_message, Code}) ->
    request_answer(Packet, Caps, Code, Owner);
backend_reply(
    #diameter_packet{header = Header} = Packet,
    #diameter_caps{origin_host = {_, Peer}} = Caps,
    Owner,
    {reply, Message}
) when is_list(Message) ->
    SafeMessage =
        case necto_diameter_doic:request_capabilities(Packet, Peer) of
            {ok, #{doic := true}} ->
                Message;
            {ok, #{doic := false}} ->
                necto_diameter_doic:strip_answer_message(Message);
            {error, _} ->
                doic_boundary_error(doic_capabilities_rejected),
                necto_diameter_doic:strip_answer_message(Message)
        end,
    Answer = #diameter_packet{
        header = Header#diameter_header{is_request = false, is_retransmitted = false},
        msg = SafeMessage
    },
    case topology_packet_egress(Answer, Owner) of
        {ok, #diameter_packet{msg = EgressMessage} = EgressAnswer} ->
            capture_callback_packet(Owner, EgressAnswer, egress),
            {reply, EgressMessage};
        {error, Reason} ->
            report_topology_failure(Packet, Owner, Reason),
            request_answer(Packet, Caps, 3002, Owner)
    end;
backend_reply(_Packet, _Caps, _Owner, Reply) ->
    Reply.

dispatch_with_duplicate_handling(
    Packet,
    ApplicationId,
    EndToEnd,
    OriginHost,
    Backend,
    LocalRealm
) ->
    OriginKey = opendsc_routing:identity_key(OriginHost),
    Timeout = maps:get(answer_timeout_ms, Backend),
    Ttl = maps:get(duplicate_window_ms, Backend, 240000),
    Now = erlang:monotonic_time(millisecond),
    case opendsc_backend_store:claim(OriginKey, EndToEnd, self(), Now, Ttl) of
        {claimed, Token} ->
            Reply = invoke_backend(Packet, ApplicationId, Backend, LocalRealm),
            case
                opendsc_backend_store:complete(
                    OriginKey,
                    EndToEnd,
                    Token,
                    Reply,
                    erlang:monotonic_time(millisecond),
                    Ttl
                )
            of
                {ok, Waiters} ->
                    lists:foreach(
                        fun(Waiter) -> Waiter ! {opendsc_backend_duplicate_reply, Reply} end,
                        Waiters
                    ),
                    Reply;
                {error, stale_claim} ->
                    Reply
            end;
        joined ->
            emit_backend_event(Backend, <<"backend.duplicate.joined">>, #{}),
            receive
                {opendsc_backend_duplicate_reply, Reply} -> Reply
            after Timeout + 1000 ->
                {answer_message, 3004}
            end;
        {replay, Reply} ->
            emit_backend_event(Backend, <<"backend.duplicate.replayed">>, #{}),
            Reply;
        store_full ->
            emit_backend_event(Backend, <<"backend.duplicate.store_full">>, #{}),
            {answer_message, 3004};
        {error, _Reason} ->
            {answer_message, 5012}
    end.

invoke_backend(
    #diameter_packet{
        header = #diameter_header{cmd_code = CommandCode},
        msg = [Command | _Avps]
    } = Packet,
    ApplicationId,
    Backend,
    LocalRealm
) ->
    Timeout = maps:get(answer_timeout_ms, Backend),
    MetricDimensions = metric_dimensions(self(), ApplicationId, CommandCode),
    MetricStarted = erlang:monotonic_time(microsecond),
    #{alias := Application, dictionary := Dictionary} = maps:get(
        ApplicationId, maps:get(application_modules, Backend)
    ),
    emit_backend_event(Backend, <<"backend.request.delivered">>, #{
        application_id => ApplicationId,
        command_code => CommandCode
    }),
    Context = #{
        local_identity => maps:get(local_identity, Backend),
        local_realm => iolist_to_binary(LocalRealm),
        application => Application,
        application_id => ApplicationId,
        dictionary => Dictionary,
        backend_id => maps:get(id, Backend),
        deadline => erlang:monotonic_time(millisecond) + Timeout,
        request => opendsc_routing:context(Packet)
    },
    Outcome = opendsc_backend_dispatch:invoke(
        maps:get(module, Backend),
        Command,
        Packet#diameter_packet.msg,
        Context,
        Timeout,
        #{dimensions => MetricDimensions, started_at => MetricStarted}
    ),
    put(?METRIC_BACKEND_ANSWER_KEY, true),
    emit_backend_outcome(Backend, ApplicationId, CommandCode, Outcome),
    record_backend_health(Backend, Outcome),
    opendsc_backend_dispatch:reply(Command, Packet#diameter_packet.msg, Outcome, Context).

emit_backend_outcome(Backend, ApplicationId, CommandCode, {ok, Result}) ->
    emit_backend_event(Backend, <<"backend.answered">>, #{
        application_id => ApplicationId,
        command_code => CommandCode,
        result_class => result_class(Result)
    });
emit_backend_outcome(Backend, ApplicationId, _CommandCode, {error, timeout}) ->
    emit_backend_event(Backend, <<"backend.deadline_exceeded">>, #{
        application_id => ApplicationId
    });
emit_backend_outcome(Backend, ApplicationId, _CommandCode, {error, Reason}) ->
    emit_backend_event(Backend, <<"backend.failed">>, #{
        application_id => ApplicationId,
        reason => backend_failure_reason(Reason)
    }).

record_backend_health(Backend, {error, timeout}) ->
    record_backend_health_failure(Backend, timeout);
record_backend_health(Backend, {error, _Reason}) ->
    record_backend_health_failure(Backend, failure);
record_backend_health(_Backend, _Outcome) ->
    ok.

record_backend_health_failure(Backend, Failure) ->
    BackendId = maps:get(id, Backend),
    Thresholds = maps:merge(
        #{alarm_raise_count => 5, alarm_clear_count => 2, alarm_window_ms => 60000},
        maps:with(
            [alarm_raise_count, alarm_clear_count, alarm_window_ms],
            Backend
        )
    ),
    case opendsc_backend_health:record(BackendId, Failure, Thresholds) of
        ok ->
            ok;
        {error, Reason} ->
            necto_core_log:emit(<<"diameter.integration.error">>, #{
                reason => alarm_transition_failed
            }),
            _ = Reason,
            ok
    end.

emit_backend_event(Backend, Name, Fields) ->
    necto_core_log:emit(Name, Fields#{backend_id => maps:get(id, Backend)}).

result_class({answer, _}) ->
    complete_answer;
result_class({result, _}) ->
    result_code;
result_class({experimental_result, _, _}) ->
    experimental_result.

backend_failure_reason({backend_crashed, _}) ->
    backend_crashed;
backend_failure_reason(invalid_backend_result) ->
    invalid_backend_result.

screen_attempts(Attempts, Envelope, ApplicationId, Command, PartnerPolicies) ->
    {Filtered, Denied} = lists:mapfoldl(
        fun(Attempt, Seen) ->
            {Peers, NextSeen} = lists:foldl(
                fun(Candidate, {Allowed, Blocked}) ->
                    PeerId = maps:get(peer_id, Candidate),
                    Policy = maps:get(PeerId, PartnerPolicies, undefined),
                    case
                        opendsc_screening:check(
                            outbound,
                            maps:get(realm, Envelope),
                            ApplicationId,
                            Command,
                            Policy
                        )
                    of
                        allow ->
                            {[Candidate | Allowed], Blocked};
                        {deny, Rule, _Action} ->
                            DeniedPeer = {Rule, policy_id(Policy)},
                            {Allowed, [DeniedPeer | Blocked]}
                    end
                end,
                {[], Seen},
                maps:get(peers, Attempt)
            ),
            {Attempt#{peers => lists:reverse(Peers)}, NextSeen}
        end,
        [],
        Attempts
    ),
    {Filtered, lists:usort(Denied)}.

policy_id(#{id := Id}) ->
    Id;
policy_id(_) ->
    undefined.

has_candidates(Attempts) ->
    lists:any(fun(Attempt) -> maps:get(peers, Attempt) =/= [] end, Attempts).

screening_reject(Packet, Caps, Owner, Policy, Rule, Action) ->
    Response =
        case Action of
            {answer, Code} ->
                fun() -> request_answer(Packet, Caps, Code, Owner) end;
            discard ->
                fun() -> discard end
        end,
    PartnerId = policy_id(Policy),
    emit_screening_event(
        <<"diameter.screening.rejected">>,
        Packet,
        Owner,
        PartnerId,
        Rule,
        action_name(Action)
    ),
    case Rule of
        origin_realm ->
            emit_screening_event(
                <<"diameter.screening.spoofed">>,
                Packet,
                Owner,
                PartnerId,
                Rule,
                undefined
            );
        _ ->
            ok
    end,
    Response().

emit_screening_event(Event, Packet, Owner, PartnerId, Rule, Action) ->
    Fields0 = (opendsc_routing:context(Packet))#{screening_rule => Rule},
    Fields1 =
        case PartnerId of
            Id when is_binary(Id), byte_size(Id) > 0 -> Fields0#{partner_id => Id};
            _ -> Fields0
        end,
    Fields =
        case Action of
            answer -> Fields1#{screening_action => answer};
            discard -> Fields1#{screening_action => discard};
            undefined -> Fields1
        end,
    opendsc_registry:routing_event(Owner, Event, Fields).

action_name({answer, _}) -> answer;
action_name(discard) -> discard.

dispatch_allowed() ->
    case whereis(necto_config_guard) of
        undefined ->
            not lists:keymember(opendsc, 1, application:which_applications());
        _Pid ->
            try necto_config_guard:dispatch_allowed() of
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
    request_answer(Packet, Caps, Code, Owner).

reject(Packet, Caps, Owner, Code, Reason, Fields) ->
    ok = opendsc_registry:routing_event(
        Owner,
        <<"diameter.routing.rejected">>,
        maps:merge(
            opendsc_routing:context(Packet),
            Fields#{result_code => Code, reason => Reason}
        )
    ),
    request_answer(Packet, Caps, Code, Owner).

forward(
    #diameter_packet{header = H, avps = Avps} = Packet,
    Service,
    #diameter_caps{origin_host = {LocalIdentity, Sender}} = Caps,
    Owner,
    Attempts,
    Role,
    Policy,
    Revisions,
    Application,
    Dictionary,
    PeerValidationModes,
    ReauthorizeAttempt,
    OriginRealm,
    TargetHost,
    RequestRef
) ->
    Ingress = opendsc_registry:routing_context(Owner),
    Context = #{
        application => Application,
        application_dictionary => Dictionary,
        peer_validation_modes => PeerValidationModes,
        reauthorize_attempt => ReauthorizeAttempt,
        ingress_origin_realm => OriginRealm,
        doic_target_host => TargetHost,
        doic_ingress_capabilities => necto_diameter_doic:request_capabilities(Packet, Sender),
        doic_local_identity => LocalIdentity,
        hosted_service => true,
        ingress => Owner,
        role => Role,
        revisions => Revisions,
        request_ref => RequestRef,
        fields => maps:merge(Ingress, opendsc_routing:context(Packet))
    },
    RouteRecord = #diameter_avp{data = {diameter_gen_base_rfc6733, 'Route-Record', Sender}},
    case apply_proxy_removals(Avps, Policy, Role, H) of
        {ok, ModifiedAvps, Removed} ->
            case validate_modified_request(Packet, H, ModifiedAvps, RouteRecord, Removed) of
                ok ->
                    emit_removal_events(Packet, Owner, Policy, Removed),
                    %% OTP assigns a fresh hop id and correlates the call; no relay-local table.
                    Request = [
                        H#diameter_header{hop_by_hop_id = undefined}
                        | ModifiedAvps ++ [RouteRecord]
                    ],
                    %% Public diameter:call refuses relay aliases. The existing base alias is
                    %% only a raw header/AVP carrier; explicit peers retain OTP liveness checks.
                    {Result, Fields} = attempt(
                        Service, Request, Attempts, Context, [], none, none
                    ),
                    forward_result(Result, Packet, Caps, Owner, Fields);
                {error, #{result_code := Code} = Error} ->
                    emit_validation_failure(
                        Owner,
                        modified_request,
                        Code,
                        maps:get(failed_avp, Error, undefined)
                    ),
                    request_answer(Packet, Caps, 5012, Owner)
            end;
        {error, _Reason} ->
            emit_validation_failure(Owner, modified_request, 5004, undefined),
            request_answer(Packet, Caps, 5012, Owner)
    end.

apply_proxy_removals(Avps, _Policy, relay, _Header) ->
    {ok, Avps, []};
apply_proxy_removals(Avps, Policy, proxy, Header) ->
    Rules = maps:get(remove_avps, Policy, []),
    Matching = [
        {Index, Rule}
     || {Rule, Index} <- lists:zip(Rules, lists:seq(1, length(Rules))),
        maps:get(application_id, Rule, undefined) =:= Header#diameter_header.application_id,
        maps:get(command_code, Rule, undefined) =:= Header#diameter_header.cmd_code
    ],
    apply_removal_rules(Avps, Matching, []).

apply_removal_rules(Avps, [], Removed) ->
    {ok, Avps, lists:reverse(Removed)};
apply_removal_rules(Avps, [{Index, Rule} | Rest], Removed) ->
    case maps:get(path, Rule, undefined) of
        [#{vendor_id := VendorId, code := Code}] when
            is_integer(VendorId, 0, 16#FFFFFFFF),
            is_integer(Code, 0, 16#FFFFFFFF)
        ->
            WireVendor =
                case VendorId of
                    0 -> undefined;
                    _ -> VendorId
                end,
            {Kept, Count} = lists:foldl(
                fun(Entry, {Acc, N}) ->
                    Avp = opendsc_routing:header(Entry),
                    case
                        Avp#diameter_avp.code =:= Code andalso
                            Avp#diameter_avp.vendor_id =:= WireVendor
                    of
                        true -> {Acc, N + 1};
                        false -> {[Entry | Acc], N}
                    end
                end,
                {[], 0},
                Avps
            ),
            NextRemoved =
                case Count of
                    0 -> Removed;
                    _ -> [{Index, VendorId, Code} | Removed]
                end,
            apply_removal_rules(lists:reverse(Kept), Rest, NextRemoved);
        _ ->
            {error, invalid_removal_rule}
    end.

validate_modified_request(_Packet, _Header, _Avps, _RouteRecord, []) ->
    ok;
validate_modified_request(Packet, Header, Avps, RouteRecord, _Removed) ->
    Candidate = [Header | Avps ++ [RouteRecord]],
    try diameter_codec:encode(opendsc_s6a_r19, Candidate) of
        #diameter_packet{bin = Bin} when is_binary(Bin) ->
            necto_diameter_s6a_validation:validate(
                Packet#diameter_packet{avps = Avps, bin = Bin},
                request
            )
    catch
        error:badarg ->
            {error, #{result_code => 5004}}
    end.

emit_removal_events(_Packet, _Owner, _Policy, []) ->
    ok;
emit_removal_events(Packet, Owner, Policy, Removed) ->
    PartnerId = maps:get(id, Policy, undefined),
    lists:foreach(
        fun({RuleIndex, _VendorId, Code}) ->
            Fields0 = (opendsc_routing:context(Packet))#{
                rule_index => RuleIndex,
                avp_code => Code
            },
            Fields =
                case PartnerId of
                    Id when is_binary(Id), byte_size(Id) > 0 -> Fields0#{partner_id => Id};
                    _ -> Fields0
                end,
            ok = opendsc_registry:routing_event(Owner, <<"diameter.policy.modified">>, Fields)
        end,
        Removed
    ).

forward_result(
    {error, {malformed_s6a_answer, Code, FailedAvp}},
    #diameter_packet{} = Packet,
    Caps,
    Owner,
    _Fields
) ->
    emit_validation_failure(Owner, answer, Code, FailedAvp),
    request_answer(Packet, Caps, 5012, Owner);
forward_result(
    {error, {malformed_s13_answer, Code, FailedAvp}},
    #diameter_packet{} = Packet,
    Caps,
    Owner,
    _Fields
) ->
    emit_validation_failure(Owner, answer, Code, FailedAvp),
    request_answer(Packet, Caps, 5012, Owner);
forward_result(
    {error, {malformed_cx_answer, Code, FailedAvp}},
    #diameter_packet{} = Packet,
    Caps,
    Owner,
    _Fields
) ->
    emit_validation_failure(Owner, answer, Code, FailedAvp),
    request_answer(Packet, Caps, 5012, Owner);
forward_result(
    {error, {malformed_sh_answer, Code, FailedAvp}},
    #diameter_packet{} = Packet,
    Caps,
    Owner,
    _Fields
) ->
    emit_validation_failure(Owner, answer, Code, FailedAvp),
    request_answer(Packet, Caps, 5012, Owner);
forward_result(Result, #diameter_packet{header = H} = Packet, Caps, Owner, Fields) ->
    case Result of
        #diameter_packet{header = AH, avps = Avps} ->
            %% Raw header/AVPs bypass dictionary reconstruction and retain a
            %% header for OTP traffic counters (binary-only replies do not).
            ReplyHeader = AH#diameter_header{hop_by_hop_id = H#diameter_header.hop_by_hop_id},
            ReplyAvps = [
                (opendsc_routing:header(A))#diameter_avp{value = undefined}
             || A <- Avps
            ],
            Answer = #diameter_packet{
                header = ReplyHeader, avps = ReplyAvps, msg = [ReplyHeader | ReplyAvps]
            },
            case topology_packet_egress(Answer, Owner) of
                {ok, #diameter_packet{avps = TransformedAvps} = TransformedAnswer} ->
                    EgressAnswer = TransformedAnswer#diameter_packet{
                        msg = [ReplyHeader | TransformedAvps]
                    },
                    capture_callback_packet(Owner, EgressAnswer, egress),
                    {reply, [ReplyHeader | TransformedAvps]};
                {error, Reason} ->
                    report_topology_failure(Packet, Owner, Reason),
                    request_answer(Packet, Caps, 3002, Owner)
            end;
        {error, Reason} ->
            Category =
                case Reason of
                    timeout -> answer_timeout;
                    no_route -> no_application_route;
                    no_connection -> peer_unavailable;
                    _ -> delivery_failed
                end,
            Code = forward_failure_code(Reason),
            reject(Packet, Caps, Owner, Code, Category, Fields)
    end.

forward_failure_code(no_route) ->
    3003;
forward_failure_code(overload_too_busy) ->
    3004;
forward_failure_code(overload_unable_to_comply) ->
    5012;
forward_failure_code(_) ->
    3002.

attempt(_Service, _Request, [], Context, Tried, First, _Trigger) ->
    Result =
        case maps:get(doic_abated, Context, []) of
            [] ->
                case Tried of
                    [] -> {error, no_route};
                    _ -> exhausted(First)
                end;
            Scopes ->
                emit_doic_abatement(Context, throttled),
                {error, doic_exhausted(Context, Scopes)}
        end,
    {Result, maps:get(fields, Context)};
attempt(Service, Request, [Pool | Rest], Context0, Tried, First, Trigger) ->
    GateResult = attempt_gate(Tried, Context0),
    Context = doic_attempt_context(test_doic_context(Context0, GateResult)),
    Reauthorize = maps:get(reauthorize_attempt, Context, false),
    Candidates = [
        P
     || P <- maps:get(peers, Pool),
        not lists:member(maps:get(peer_id, P), Tried)
    ],
    Eligible = [
        {Peer, Id}
     || {O, Caps} = Peer <- live_peers(Service),
        (maps:get(ingress, Context, undefined) =:= undefined orelse
            O =/= maps:get(ingress, Context)),
        supports(Caps, maps:get(application_id, maps:get(fields, Context))),
        application_transport_allowed(O, maps:get(application_dictionary, Context, undefined)),
        #{peer_id := Id} <- Candidates,
        route_peer(O, Id, maps:get(revisions, Context, undefined)),
        (not Reauthorize orelse opendsc_registry:routing_authorized(O, Id, Context))
    ],
    case select_attempt(Eligible, Candidates, Context) of
        {error, _} ->
            doic_boundary_error(doic_selection_unavailable),
            {{error, doic_unavailable}, maps:get(fields, Context)};
        {none, Abated} ->
            Updated = record_doic_abatement(Context, Abated),
            case {maps:get(tier, Pool), Abated, maps:get(doic_abated, Updated, [])} of
                {direct, _, _} ->
                    attempt(Service, Request, Rest, Updated, Tried, First, Trigger);
                {_, [_ | _], _} ->
                    attempt(Service, Request, Rest, Updated, Tried, First, Trigger);
                {_, _, [_ | _]} ->
                    attempt(Service, Request, Rest, Updated, Tried, First, Trigger);
                _ ->
                    Result =
                        case Tried of
                            [] -> {error, no_connection};
                            _ -> exhausted(First)
                        end,
                    {Result, maps:get(fields, Updated)}
            end;
        {selected, PeerOwner, #{peer_id := Id, priority := Priority}, Abated, PeerContext} ->
            SelectedContext = record_doic_abatement(Context, Abated),
            emit_doic_abatement(SelectedContext, diverted),
            Fields = (maps:get(fields, Context))#{
                route_peer_id => Id, route_tier => maps:get(tier, Pool), priority => Priority
            },
            CxRetryT = maps:get(cx_retry_t, Context, false) orelse transport_retry(Trigger),
            C = (maps:remove(doic_abated_owners, SelectedContext))#{
                selected => {PeerOwner, Id},
                doic_peer_context => {PeerOwner, Id, PeerContext},
                validation_mode =>
                    maps:get(Id, maps:get(peer_validation_modes, Context, #{}), strict),
                fields => Fields,
                cx_retry_t => CxRetryT
            },
            emit_attempt_event(C, <<"diameter.routing.selected">>, Fields),
            case Trigger of
                none ->
                    ok;
                _ ->
                    emit_attempt_event(
                        C, <<"diameter.routing.failover">>, maps:merge(Fields, Trigger)
                    )
            end,
            WireRequest =
                case {Tried, maps:get(application_dictionary, Context, undefined), CxRetryT} of
                    {[], _, _} -> Request;
                    {_, opendsc_cx_r19, false} -> Request;
                    _ -> mark_retry(Request)
                end,
            Result0 = necto_trace:with_span(
                <<"opendsc.relay.attempt">>,
                #{
                    <<"stage">> => relay_attempt,
                    <<"peer.id">> => Id
                },
                fun(_) ->
                    case attempt_timeout(Pool, Context) of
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
                    end
                end
            ),
            Result = necto_trace:with_span(
                <<"opendsc.proxy">>,
                #{<<"stage">> => proxy},
                fun(_) -> validate_doic_aware_answer(Result0, C, Request) end
            ),
            case retry_trigger(Result, Pool) of
                none ->
                    Final =
                        case Result of
                            {error, {malformed_s6a_answer, _, _}} ->
                                Result;
                            {error, {malformed_cx_answer, _, _}} ->
                                Result;
                            {error, {malformed_sh_answer, _, _}} ->
                                Result;
                            {error, {malformed_application_answer, _}} ->
                                Result;
                            {error, _} when is_record(First, diameter_packet) ->
                                exhausted(First);
                            _ ->
                                Result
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

doic_attempt_context(#{doic_transaction := _, doic_draws := _} = Context) ->
    Context;
doic_attempt_context(#{doic_transaction := _} = Context) ->
    Context#{
        doic_draws => {
            rand:uniform(10000) - 1, rand:uniform(10000) - 1, rand:uniform(10000) - 1
        }
    };
doic_attempt_context(Context) ->
    Context.

select_attempt(Eligible, Candidates, #{doic_transaction := _, doic_draws := Draws} = Context) ->
    Owners = [{Owner, Id} || {{Owner, _}, Id} <- Eligible],
    case opendsc_registry:doic_select(Owners, Candidates, Context, Draws) of
        {ok, #{selected := none, abated := Abated}} ->
            {none, Abated};
        {ok, #{selected := {Owner, Route}, selected_context := PeerContext, abated := Abated}} ->
            {selected, Owner, Route, Abated, PeerContext};
        {error, _} = Error ->
            Error
    end;
select_attempt(Eligible, Candidates, _) ->
    Ids = lists:usort([Id || {_, Id} <- Eligible]),
    case opendsc_routing:weight_total(Candidates, Ids) of
        0 ->
            {none, []};
        Total ->
            {ok, #{peer_id := Id} = Route} =
                opendsc_routing:select([Candidates], Ids, rand:uniform(Total)),
            {{Owner, _}, Id} = lists:keyfind(Id, 2, Eligible),
            {selected, Owner, Route, [], undefined}
    end.

record_doic_abatement(Context, []) ->
    Context;
record_doic_abatement(Context, Abated) ->
    Scopes = lists:usort(lists:append([S || {_, _, S} <- Abated])),
    Owners = [{Owner, Id} || {Owner, Id, _} <- Abated],
    Context#{
        doic_abated => lists:usort(Scopes ++ maps:get(doic_abated, Context, [])),
        doic_abated_owners => lists:usort(Owners ++ maps:get(doic_abated_owners, Context, []))
    }.

emit_doic_abatement(Context, Outcome) ->
    Application = maps:get(application_id, maps:get(fields, Context)),
    lists:foreach(
        fun({Owner, _}) ->
            opendsc_registry:routing_event(Owner, <<"abatement_applied">>, #{
                application_id => Application,
                reason => Outcome,
                outcome => Outcome
            })
        end,
        maps:get(doic_abated_owners, Context, [])
    ).

doic_exhausted(Context, Scopes) ->
    %% RFC 7683 section 8 discourages retries from non-supporting clients.
    case
        {
            maps:get(doic_transaction, Context, undefined),
            maps:get(doic_target_host, Context, undefined),
            lists:member(realm, Scopes)
        }
    of
        {#{upstream := #{doic := true}}, undefined, false} -> overload_too_busy;
        _ -> overload_unable_to_comply
    end.

%% Reuse the relay route planner and peer-selection loop for backend-originated calls.
-doc "Route a backend-originated request through the selected hosted service's configured peer candidates. Introduced in 0.1.0.".
-spec backend_request(
    term(),
    binary(),
    reference(),
    #diameter_packet{},
    pos_integer(),
    atom(),
    module()
) ->
    #diameter_packet{} | {error, term()}.
backend_request(
    Service,
    LocalIdentity,
    RequestRef,
    #diameter_packet{
        header = Header,
        avps = Avps
    } = Packet,
    Timeout,
    Application,
    Dictionary
) ->
    {Routes, Revisions, _Roles, PartnerPolicies, Peers, _Backends} = captured_routes(undefined),
    case opendsc_routing:envelope(Packet) of
        {ok, Envelope} ->
            case routing_attempt_plan(Envelope, Header, Routes, LocalIdentity) of
                {ok, UnfilteredAttempts} ->
                    Attempts0 = restrict_cx_push_targets(
                        UnfilteredAttempts, Envelope, Header, Routes, Peers
                    ),
                    Attempts1 = restrict_sh_pnr_targets(
                        Attempts0, Envelope, Header, Routes, Peers
                    ),
                    Eligible = outbound_attempts(
                        Attempts1,
                        Peers,
                        PartnerPolicies,
                        LocalIdentity,
                        maps:get(realm, Envelope),
                        Header#diameter_header.application_id,
                        Header#diameter_header.cmd_code
                    ),
                    case has_candidates(Eligible) of
                        true ->
                            Request = [
                                Header#diameter_header{
                                    hop_by_hop_id = undefined,
                                    end_to_end_id = undefined
                                }
                                | Avps
                            ],
                            Context = #{
                                application => Application,
                                application_dictionary => Dictionary,
                                reauthorize_attempt => is_map(Revisions),
                                hosted_service => true,
                                ingress => undefined,
                                role => relay,
                                revisions => Revisions,
                                request_ref => RequestRef,
                                request_timeout_ms => Timeout,
                                doic_target_host => maps:get(host, Envelope),
                                fields => (opendsc_routing:context(Packet))#{
                                    local_identity => LocalIdentity
                                }
                            },
                            {Result, _Fields} =
                                attempt(Service, Request, Eligible, Context, [], none, none),
                            Result;
                        false ->
                            {error, no_route}
                    end;
                {error, Code, Reason} ->
                    {error, {route_rejected, Code, Reason}}
            end;
        {error, Code, _Avp} ->
            {error, {invalid_request, Code}}
    end.

outbound_attempts(Attempts, Peers, PartnerPolicies, LocalIdentity, Realm, ApplicationId, Command) ->
    lists:map(
        fun(Attempt) ->
            Attempt#{
                peers => [
                    Candidate
                 || Candidate <- maps:get(peers, Attempt),
                    outbound_candidate_allowed(
                        Candidate,
                        Peers,
                        PartnerPolicies,
                        LocalIdentity,
                        Realm,
                        ApplicationId,
                        Command
                    )
                ]
            }
        end,
        Attempts
    ).

outbound_candidate_allowed(
    #{peer_id := PeerId},
    Peers,
    PartnerPolicies,
    LocalIdentity,
    Realm,
    ApplicationId,
    Command
) ->
    case lists:keyfind(PeerId, 1, [{maps:get(id, Peer), Peer} || Peer <- Peers]) of
        {PeerId, Peer} ->
            opendsc_routing:identity_key(maps:get(local_identity, Peer)) =:=
                opendsc_routing:identity_key(LocalIdentity) andalso
                opendsc_screening:check(
                    outbound,
                    Realm,
                    ApplicationId,
                    Command,
                    maps:get(PeerId, PartnerPolicies, undefined)
                ) =:= allow;
        false ->
            false
    end.

emit_attempt_event(#{ingress := undefined}, _Event, _Fields) ->
    ok;
emit_attempt_event(#{ingress := Owner}, Event, Fields) ->
    ok = opendsc_registry:routing_event(Owner, Event, Fields).

validate_doic_aware_answer(
    {doic_correlated_answer, #diameter_packet{} = Answer, Owner, Caps},
    #{doic_transaction := _} = Context,
    Request
) ->
    case validate_doic_aware_answer(Answer, Context, Request) of
        #diameter_packet{} ->
            process_correlated_doic_answer(Answer, Owner, Caps, Context);
        {error, _} = Error ->
            Error
    end;
validate_doic_aware_answer(
    #diameter_packet{} = Answer, #{doic_transaction := _} = Context, Request
) ->
    case necto_diameter_doic:relay_answer(Answer, #{doic => false}, <<>>) of
        {ok, ValidationAnswer} ->
            case validate_application_answer(ValidationAnswer, Context, Request) of
                #diameter_packet{} -> Answer;
                {error, _} = Error -> Error
            end;
        {error, _} ->
            {error, invalid_answer}
    end;
validate_doic_aware_answer(Result, Context, Request) ->
    validate_application_answer(Result, Context, Request).

validate_application_answer(
    #diameter_packet{} = Answer,
    #{fields := #{application_id := ApplicationId}} = Context,
    Request
) ->
    case
        {
            ApplicationId,
            (Answer#diameter_packet.header)#diameter_header.is_error,
            maps:get(application_dictionary, Context, undefined)
        }
    of
        {16777251, _, _} ->
            validate_s6a_answer(Answer, Request, Context);
        {16777252, _, _} ->
            validate_s13_answer(Answer);
        {16777255, _, _} ->
            case necto_diameter_slg_validation:validate(Answer, answer) of
                ok ->
                    Answer;
                {error, #{result_code := Code} = Error} ->
                    {error, {malformed_slg_answer, Code, maps:get(failed_avp, Error, undefined)}}
            end;
        {16777291, _, _} ->
            case necto_diameter_slh_validation:validate(Answer, answer) of
                ok ->
                    Answer;
                {error, #{result_code := Code} = Error} ->
                    {error, {malformed_slh_answer, Code, maps:get(failed_avp, Error, undefined)}}
            end;
        {16777217, _, opendsc_sh_r19} ->
            case
                necto_diameter_sh_validation:validate(
                    Answer, answer, maps:get(role, Context, proxy)
                )
            of
                ok ->
                    Answer;
                {error, #{result_code := Code} = Error} ->
                    {error, {malformed_sh_answer, Code, maps:get(failed_avp, Error, undefined)}}
            end;
        {_, _, opendsc_cx_r19} ->
            case
                necto_diameter_cx_validation:validate(
                    Answer, answer, maps:get(role, Context, proxy)
                )
            of
                ok ->
                    Answer;
                {error, #{result_code := Code} = Error} ->
                    {error, {malformed_cx_answer, Code, maps:get(failed_avp, Error, undefined)}}
            end;
        {_OtherId, true, _} ->
            Answer;
        {_OtherId, false, Dictionary} when
            is_atom(Dictionary), Dictionary =/= undefined, Dictionary =/= ''
        ->
            case valid_dictionary_packet(Answer, Dictionary) of
                true -> Answer;
                false -> {error, {malformed_application_answer, invalid_dictionary_answer}}
            end;
        _ ->
            Answer
    end;
validate_application_answer(Result, _, _) ->
    Result.

validate_s6a_answer(
    #diameter_packet{} = Answer,
    [#diameter_header{} = Header | Avps],
    Context
) ->
    Request = #diameter_packet{header = Header, avps = Avps},
    case necto_diameter_s6a_validation:validate_answer(Answer, Request) of
        ok ->
            Answer;
        {error, #{result_code := Code} = Error} ->
            FailedAvp = maps:get(failed_avp, Error, undefined),
            case
                maps:get(validation_mode, Context, strict) =:= non_strict andalso
                    tolerable_s6a_finding(Answer, Code, FailedAvp)
            of
                true ->
                    case maps:get(selected, Context, undefined) of
                        {Owner, _PeerId} ->
                            emit_validation_tolerated(Owner, answer, FailedAvp);
                        _ ->
                            ok
                    end,
                    Answer;
                false ->
                    {error, {malformed_s6a_answer, Code, FailedAvp}}
            end
    end;
validate_s6a_answer(Result, _, _) ->
    Result.

validate_s13_answer(#diameter_packet{} = Answer) ->
    case necto_diameter_s13_validation:validate(Answer, answer) of
        ok ->
            Answer;
        {error, #{result_code := Code} = Error} ->
            {error, {malformed_s13_answer, Code, maps:get(failed_avp, Error, undefined)}}
    end.

valid_dictionary_packet(#diameter_packet{msg = Message}, Dictionary) ->
    try diameter_codec:encode(Dictionary, Message) of
        #diameter_packet{} -> true
    catch
        _:_ -> false
    end.

attempt_timeout(Pool, Context) ->
    Configured = min(
        maps:get(timeout_ms, Pool, 1000),
        maps:get(request_timeout_ms, Context, maps:get(timeout_ms, Pool, 1000))
    ),
    case
        active_attempt_deadline(
            maps:get(request_ref, Context), erlang:monotonic_time(millisecond) + Configured
        )
    of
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
    TraceContext = necto_trace:current_context(),
    {Pid, Monitor} = spawn_monitor(fun() ->
        necto_trace:with_context(TraceContext, fun() ->
            CallbackContext = Context#{trace_context => TraceContext},
            Extra =
                case maps:get(hosted_service, CallbackContext, false) of
                    true -> [CallbackContext];
                    false -> [#{}, CallbackContext]
                end,
            PeerOptions = [{peer, Peer}],
            Result = diameter:call(
                Service,
                maps:get(application, CallbackContext, base),
                Request,
                PeerOptions ++ [{extra, Extra}, {timeout, Timeout}]
            ),
            Parent ! {diameter_call_result, self(), Result}
        end)
    end),
    Deadline = erlang:monotonic_time(millisecond) + Timeout,
    await_diameter_call(Pid, Monitor, RequestRef, Deadline).

with_callback_trace(#{trace_context := TraceContext}, Fun) ->
    necto_trace:with_context(TraceContext, Fun);
with_callback_trace(_Context, Fun) ->
    Fun().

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
    case necto_lifecycle:drain_status() of
        none ->
            {ok, AttemptDeadline};
        #{deadline := DrainDeadline} ->
            case necto_lifecycle:request_deadline(RequestRef) of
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

transport_retry(#{reason := connection_failure}) -> true;
transport_retry(#{reason := answer_timeout}) -> true;
transport_retry(_) -> false.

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

supports(Caps, App) ->
    supports_application(remote_applications(Caps), App).

remote_applications(
    #diameter_caps{
        auth_application_id = {_, Auth},
        acct_application_id = {_, Acct},
        vendor_specific_application_id = {_, Vendor}
    }
) ->
    capability_applications(Auth, Acct, Vendor).

%% Application-Ids OpenDSC itself advertised in this CER/CEA exchange.
local_applications(
    #diameter_caps{
        auth_application_id = {Auth, _},
        acct_application_id = {Acct, _},
        vendor_specific_application_id = {Vendor, _}
    }
) ->
    capability_applications(Auth, Acct, Vendor).

capability_applications(Auth, Acct, Vendor) ->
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
        ).

%% RFC 6733 section 2.4: relay capability covers every application.
supports_application(Apps, App) ->
    lists:member(App, Apps) orelse lists:member(16#FFFFFFFF, Apps).

forwarded(Context, TargetOwner) ->
    case context_peer_id(TargetOwner, Context) of
        undefined ->
            ok;
        Id ->
            Fields = (maps:get(fields, Context))#{route_peer_id => Id},
            emit_attempt_event(Context, <<"diameter.routing.forwarded">>, Fields),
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

capture_callback_packet(Owner, Packet, Direction) ->
    capture_callback_packet(Owner, Packet, Direction, undefined).

capture_callback_packet(
    Owner,
    #diameter_packet{header = #diameter_header{application_id = ApplicationId}} = Packet,
    Direction,
    DictionaryOverride
) ->
    case opendsc_capture:active_peer() of
        {ok, ActivePeerId} ->
            case callback_peer_id(Owner) of
                ActivePeerId ->
                    Dictionary = capture_dictionary(ApplicationId, DictionaryOverride),
                    case capture_packet_binary(Packet, Direction, Dictionary) of
                        {ok, Wire} ->
                            _ = opendsc_capture:record(ActivePeerId, Dictionary, Wire, Direction),
                            ok;
                        error ->
                            _ = opendsc_capture:record_failure(ActivePeerId, redaction_failed),
                            ok
                    end;
                _ ->
                    ok
            end;
        none ->
            ok
    end;
capture_callback_packet(_, _, _, _) ->
    ok.

callback_peer_id(Owner) ->
    try proc_lib:get_label(Owner) of
        {opendsc_peer, PeerId} when is_binary(PeerId) -> PeerId;
        _ -> registry_capture_peer_id(Owner)
    catch
        error:badarg -> registry_capture_peer_id(Owner);
        exit:{noproc, _} -> registry_capture_peer_id(Owner)
    end.

registry_capture_peer_id(Owner) ->
    try opendsc_registry:routing_context(Owner) of
        #{peer_id := PeerId} when is_binary(PeerId) -> PeerId;
        _ -> undefined
    catch
        exit:_Reason ->
            necto_core_log:emit(<<"diameter.integration.error">>, #{
                reason => capture_peer_lookup_failed
            }),
            undefined
    end.

callback_dictionary(Context) when is_map(Context) ->
    maps:get(application_dictionary, Context, undefined);
callback_dictionary(_) ->
    undefined.

label_peer_process(Owner) when Owner =:= self() ->
    case opendsc_registry:peer_process_context() of
        #{peer_id := PeerId} when is_binary(PeerId) ->
            proc_lib:set_label({opendsc_peer, PeerId});
        _ ->
            ok
    end;
label_peer_process(_) ->
    ok.

capture_dictionary(_ApplicationId, Dictionary) when is_atom(Dictionary), Dictionary =/= undefined ->
    Dictionary;
capture_dictionary(0, _) ->
    diameter_gen_base_rfc6733;
capture_dictionary(ApplicationId, _) ->
    case persistent_term:get({opendsc, config}, undefined) of
        #{routing := Routing} ->
            case maps:find(ApplicationId, maps:get(application_modules, Routing, #{})) of
                {ok, #{dictionary := Dictionary}} when is_atom(Dictionary) -> Dictionary;
                _ -> undefined
            end;
        _ ->
            undefined
    end.

capture_packet_binary(#diameter_packet{bin = Wire}, ingress, _Dictionary) when
    is_binary(Wire), byte_size(Wire) >= 20
->
    {ok, Wire};
capture_packet_binary(#diameter_packet{msg = Message}, _Direction, Dictionary) when
    is_list(Message), is_atom(Dictionary)
->
    try diameter_codec:encode(Dictionary, Message) of
        #diameter_packet{bin = Wire, errors = []} when is_binary(Wire), byte_size(Wire) >= 20 ->
            {ok, Wire};
        _ ->
            error
    catch
        error:_ -> error;
        exit:_ -> error;
        throw:_ -> error
    end;
capture_packet_binary(#diameter_packet{bin = Wire}, _Direction, _Dictionary) when
    is_binary(Wire), byte_size(Wire) >= 20
->
    {ok, Wire};
capture_packet_binary(_, _, _) ->
    error.
