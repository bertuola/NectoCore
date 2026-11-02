-module(opendsc_diameter_cb).
-moduledoc "Capabilities admission using observed connection endpoints.".
-include_lib("diameter/include/diameter.hrl").
-export([capabilities/2,disconnect/4,peer_up/3,peer_down/3,pick_peer/4,
         prepare_request/3,prepare_retransmit/3,handle_answer/4,handle_error/4,
         handle_request/3]).

-doc "Admit only the configured peer identity and synchronously observed socket source.".
capabilities(_Ref,#diameter_caps{origin_host = {_,Host},origin_realm = {_,Realm},
                               vendor_id = {_,Vendor},product_name = {_,Product},
                               auth_application_id = {_,Apps}}) ->
    ok = opendsc_registry:metadata(self(),#{vendor_id => Vendor,
                          product_name => iolist_to_binary(Product),applications => Apps}),
    opendsc_registry:admit(self(),iolist_to_binary(Host),iolist_to_binary(Realm)).

-doc "Request goaway DPR with the configured independent DPA timeout.".
disconnect(_Reason,_Ref,_Peer,Timeout) ->
    {dpr,[{cause,goaway},{timeout,Timeout}]}.
peer_up(_Service,{Owner,_Caps},State) ->
    ok = opendsc_registry:peer_up(Owner),
    State.
peer_down(_,_,State) -> State.
pick_peer(_,_,_,_) -> false.
prepare_request(_,_,_) -> discard.
prepare_retransmit(_,_,_) -> discard.
handle_answer(_,_,_,_) -> {error,requests_disabled}.
handle_error(Reason,_,_,_) -> {error,Reason}.
-doc "Reject valid application requests with 3002; preserve mandatory protocol errors without AVP logging.".
handle_request(#diameter_packet{header = H,errors = Errors} = Packet,_,{Owner,Caps}) ->
    Result = case [error_code(E) || E <- Errors,error_code(E) =/= 3001] of
        [] when H#diameter_header.is_error -> 3008;
        [] -> 3002;
        [Code|_] -> Code
    end,
    ok = opendsc_registry:request_rejected(Owner,H#diameter_header.cmd_code,
                                         H#diameter_header.application_id,Result),
    case lists:any(fun(E) -> error_code(E) =:= 3001 end,Errors) orelse
         lists:any(fun(Entry) ->
             A = avp_header(Entry),
             A#diameter_avp.code =:= 284 andalso A#diameter_avp.vendor_id =:= undefined
         end,Packet#diameter_packet.avps) of
        true -> request_answer(Packet,Caps,Result);
        false -> {answer_message,Result}
    end.

%% OTP resets relay-only 3001 and copies Proxy-Info only from decoded grouped lists.
request_answer(#diameter_packet{header = H,avps = Avps,errors = Errors},
               #diameter_caps{origin_host = {Host,_},origin_realm = {Realm,_}},Result) ->
    Copied = [A#diameter_avp{value = undefined} || Entry <- Avps,
               A <- [avp_header(Entry)],A#diameter_avp.vendor_id =:= undefined,
               A#diameter_avp.code =:= 263 orelse A#diameter_avp.code =:= 284],
    Failed = case [A || {Code,#diameter_avp{} = A} <- Errors,Code =:= Result] of
        [A|_] -> [{'Failed-AVP',[{'AVP',[A]}]}];
        [] -> []
    end,
    {reply,#diameter_packet{header = H#diameter_header{is_request = false,is_error = true},
                            errors = false,
                            msg = ['answer-message',{'Origin-Host',Host},
                                   {'Origin-Realm',Realm},{'Result-Code',Result},
                                   {'AVP',Copied}|Failed]}}.

avp_header([A|_]) -> A;
avp_header(A) -> A.

error_code({Code,_}) -> Code;
error_code(Code) -> Code.
