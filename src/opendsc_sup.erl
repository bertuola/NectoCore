-module(opendsc_sup).
-moduledoc <<
    "Supervise the registry and Diameter service with ordered restart and bounded service shutdown.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-behaviour(supervisor).
-export([start_link/2, init/1]).

-doc "Start the linked OpenDSC supervisor with validated configuration and decoded peers. Returns the supervisor pid or a start error. Introduced in 0.1.0.".
-spec start_link(opendsc_config:config(), [opendsc_config:peer()]) ->
    {ok, pid()} | {error, term()}.
start_link(C, Peers) -> supervisor:start_link({local, ?MODULE}, ?MODULE, {C, Peers}).
-doc "Supervisor init/1 callback: build the rest-for-one child specification and use the DPA-derived shutdown budget for the service. Introduced in 0.1.0.".
-spec init({opendsc_config:config(), [opendsc_config:peer()]}) ->
    {ok, {map(), [map()]}}.
init({C, Peers}) ->
    Budget = opendsc_service:shutdown_budget(C),
    Children = [
        #{id => registry, start => {opendsc_registry, start_link, [{C, Peers}]}},
        #{
            id => service,
            start => {opendsc_service, start_link, [C, Peers]},
            shutdown => Budget
        }
    ],
    {ok, {
        #{strategy => rest_for_one, intensity => 3, period => 10},
        platform_children(C, Peers, Children)
    }}.

platform_children(C, Peers, [Registry, Service]) ->
    case os:type() of
        {unix, linux} ->
            [
                Registry,
                #{id => alarm, start => {opendsc_alarm_sup, start_link, [C, Peers]}},
                Service
            ];
        _ ->
            [Registry, Service]
    end.
