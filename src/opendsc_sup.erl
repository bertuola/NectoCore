-module(opendsc_sup).
-behaviour(supervisor).
-export([start_link/2,init/1]).

start_link(C,Peers) -> supervisor:start_link({local,?MODULE},?MODULE,{C,Peers}).
init({C,Peers}) ->
    Budget = opendsc_service:shutdown_budget(C),
    {ok,{#{strategy => rest_for_one,intensity => 3,period => 10},
         [#{id => registry,start => {opendsc_registry,start_link,[{C,Peers}]}},
          #{id => service,start => {opendsc_service,start_link,[C,Peers]},
            shutdown => Budget}]}}.
