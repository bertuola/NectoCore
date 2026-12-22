-module(opendsc_transport).
-moduledoc <<
    "Synchronous Diameter transport-start association on pinned OTP.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-include_lib("diameter/include/diameter.hrl").
-export([start/3, message/2]).

-doc "Diameter transport start/3 callback: associate the calling peer FSM, start TCP with the observing socket adapter, and attach its pid before returning the successful start result. Introduced in 0.1.0.".
start({Type, Ref} = Transport, Service, Config) ->
    Peer = proplists:get_value(opendsc_peer, Config),
    Metadata = proplists:get_value(opendsc_generation, Config, Peer),
    TcpConfig = proplists:delete(opendsc_generation, proplists:delete(opendsc_peer, Config)),
    ok = opendsc_registry:begin_owner(self(), Ref, Type, Metadata),
    case
        diameter_tcp:start(
            Transport,
            Service,
            [
                {module, opendsc_socket},
                {sender, false},
                {message_cb, {?MODULE, message, []}}
                | TcpConfig
            ]
        )
    of
        {ok, Pid} = Result ->
            ok = opendsc_registry:attach(self(), Pid),
            Result;
        {ok, Pid, Addresses} ->
            ok = opendsc_registry:attach(self(), Pid),
            {ok, Pid, Addresses}
    end.

-doc "Diameter transport message/2 callback: suppress acknowledgements, observe base disconnect metadata, pass received messages onward, and return sent messages unchanged. Introduced in 0.1.0.".
message(ack, false) ->
    [];
message(ack, Msg) ->
    observe(ack, Msg),
    [];
message(recv, Msg) ->
    observe(recv, Msg),
    [Msg];
message(send, Msg) ->
    [Msg].

observe(Direction, #diameter_packet{bin = Bin}) ->
    observe(Direction, Bin);
observe(Direction, <<_:8, _:24, Flags:8, 282:24, 0:32, Hop:32, End:32, _/binary>> = Bin) ->
    #diameter_packet{msg = Msg, errors = Errors} =
        diameter_codec:decode(diameter_gen_base_rfc6733, Bin),
    case Errors of
        [] ->
            Request = (Flags band 16#80) =/= 0,
            Cause =
                case Request of
                    true -> diameter_gen_base_rfc6733:'#get-'('Disconnect-Cause', Msg);
                    false -> null
                end,
            ok = opendsc_registry:disconnect(self(), Direction, Request, Hop, End, Cause);
        _ ->
            necto_core_log:emit(
                <<"diameter.integration.error">>,
                #{reason => malformed_disconnect_message}
            )
    end;
observe(_, _) ->
    ok.
