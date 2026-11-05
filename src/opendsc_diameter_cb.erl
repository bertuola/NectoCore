-module(opendsc_diameter_cb).
-moduledoc <<
    "Diameter application callbacks for connection admission, teardown, and disabled request handling.\n\n",
    "## Configuration\n\n",
    "| Parameter | Source | Type | Default | Valid values | Change class | Effect |\n",
    "| --- | --- | --- | --- | --- | --- | --- |\n",
    "| dpa_timeout_ms | bootstrap | Positive integer (ms) | 2000 | Greater than zero | cold | startup failure |\n"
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
-doc "Diameter peer_down/3 callback: leave callback state unchanged when a peer goes down. Introduced in 0.1.0.".
peer_down(_, _, State) -> State.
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
            [A | _] -> [{'Failed-AVP', [{'AVP', [A]}]}];
            [] -> []
        end,
    {reply, #diameter_packet{
        header = H#diameter_header{is_request = false, is_error = true},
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
