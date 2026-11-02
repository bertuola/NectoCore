-module(opendsc_log).
-moduledoc "Allowlisted structured events shared by all OpenDSC components.".
-export([event/2, emit/2]).

-spec event(binary(),map()) -> map().
event(Name,Fields) ->
    Context = [node,service,origin_host,origin_realm,peer_id,peer_origin_host,
               peer_origin_realm,identity_source,configured_origin_host,
               configured_origin_realm,vendor_id,product_name,applications,role,direction,
               local_address,local_port,remote_address,remote_port],
    Allowed = Context ++ [reason,previous_state,new_state,uptime_ms,attempt,
                          timer_kind,timing_kind,delay_min_ms,delay_max_ms,
                          scheduling_anchor,observed_at_ms,deadline_ms,disconnect_cause,
                          command_code,application_id,result_code,path,
                          loaded,skipped,index,field,setting],
    Base = maps:from_list([{K,null} || K <- Context]),
    maps:merge(Base#{event => Name,transport => tcp,node => node(),
                     service => opendsc}, maps:with(Allowed,Fields)).

-spec emit(binary(),map()) -> ok.
emit(Name,Fields) ->
    logger:log(level(Name,Fields),event(Name,Fields)).

level(<<"config.bootstrap_invalid">>,_) -> error;
level(<<"config.peers_file_invalid">>,_) -> error;
level(<<"config.peers_file_read_failed">>,_) -> error;
level(<<"diameter.integration.error">>,_) -> error;
level(<<"diameter.peer.watchdog">>,#{new_state := okay}) -> info;
level(<<"diameter.peer.watchdog">>,_) -> warning;
level(<<"diameter.peer.connect_failed">>,_) -> warning;
level(<<"diameter.peer.capx_timeout">>,_) -> warning;
level(<<"diameter.peer.admission_rejected">>,_) -> warning;
level(<<"diameter.peer.down">>,_) -> warning;
level(<<"diameter.peer.dpa_timeout">>,_) -> warning;
level(<<"diameter.request.rejected">>,_) -> warning;
level(<<"diameter.request.invalid">>,_) -> warning;
level(<<"config.peer_invalid">>,_) -> warning;
level(<<"config.peers_file_missing">>,_) -> warning;
level(_,_) -> info.
