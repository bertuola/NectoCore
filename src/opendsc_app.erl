-module(opendsc_app).
-behaviour(application).
-export([start/2,prep_stop/1,stop/1]).

start(_,_) ->
    {ok,OldHandler} = logger:get_handler_config(default),
    OldPrimary = logger:get_primary_config(),
    ok = logger:set_handler_config(default,formatter,{opendsc_json_formatter,#{}}),
    ok = logger:set_primary_config(level,info),
    State = #{logger => maps:get(formatter,OldHandler),
              level => maps:get(level,OldPrimary)},
    case start_configured() of
        {ok,Pid} -> {ok,Pid,State};
        {error,R} -> stop(State), {error,R}
    end.

start_configured() ->
    case opendsc_config:bootstrap(maps:from_list(application:get_all_env(opendsc))) of
        {ok,C} ->
            case opendsc_config:read_peers(maps:get(peers_file,C)) of
                {ok,Peers,Diagnostics} ->
                    lists:foreach(fun(D) -> publish(maps:merge(
                         maps:with([origin_host,origin_realm],C),D)) end,Diagnostics),
                    opendsc_sup:start_link(C,Peers);
                {error,D} ->
                    publish(maps:merge(maps:with([origin_host,origin_realm],C),D)),
                    {error,D}
            end;
        {error,D} -> publish(D), {error,D}
    end.
prep_stop(State) ->
    case whereis(opendsc_service) of
        undefined -> State;
        _ ->
            case opendsc_service:stop() of
                ok -> State;
                {error,R} -> State#{shutdown_error => R}
            end
    end.
stop(#{logger := Formatter,level := Level}) ->
    ok = logger:set_handler_config(default,formatter,Formatter),
    ok = logger:set_primary_config(level,Level).
publish(#{event := Name} = D) -> opendsc_log:emit(Name,D).
