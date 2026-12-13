-module(opendsc_sup).
-moduledoc <<
    "Supervise the configuration guard, authority and runtime owners with ordered restart and bounded service shutdown.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. Startup receives validated bootstrap settings and a protected durable-store context; runtime children read the current desired snapshot from `opendsc_config`.\n"
>>.
-behaviour(supervisor).
-export([start_link/2, init/1]).
-ifdef(TEST).
-export([test_init_for_platform/2]).
-endif.

-doc "Start the linked OpenDSC supervisor with validated bootstrap and prepared store context. Returns the supervisor pid or a start error. Introduced in 0.1.0. Unreleased F10 addition.".
-spec start_link(opendsc_config:config(), map()) -> {ok, pid()} | {error, term()}.
start_link(Bootstrap, Store) ->
    supervisor:start_link({local, ?MODULE}, ?MODULE, {Bootstrap, Store}).

-doc "Supervisor init/1 callback: start guard, authority, registry, alarm subsystem, coordinated audit and Diameter runtime, and capture in dependency order. Introduced in 0.1.0. Unreleased F10 addition.".
-spec init({opendsc_config:config(), map()}) -> {ok, {map(), [map()]}}.
init({Bootstrap, Store}) ->
    init_for_platform(os:type(), {Bootstrap, Store}).

-ifdef(TEST).
-doc "Test-build-only: construct children for a specified platform. Introduced in 0.1.0. Unreleased P1 addition.".
test_init_for_platform(Platform, Arguments) ->
    init_for_platform(Platform, Arguments).
-endif.

init_for_platform(Platform, {Bootstrap, Store}) ->
    Budget = opendsc_service:shutdown_budget(Bootstrap),
    CoreChildren = [
        #{
            id => lifecycle,
            start => {opendsc_lifecycle, start_link, [Bootstrap]}
        },
        #{id => config_guard, start => {opendsc_config_guard, start_link, [Budget]}},
        #{
            id => config,
            start =>
                {opendsc_config, start_link, [
                    #{bootstrap => Bootstrap, store => Store, require_guard => true}
                ]}
        },
        #{id => state_store, start => {opendsc_state_store_ets, start_link, []}},
        #{
            id => pseudonym_keys,
            start => {opendsc_pseudonym_keys, start_link, [Bootstrap]}
        },
        #{id => backend_store, start => {opendsc_backend_store, start_link, []}},
        #{id => registry, start => {opendsc_registry, start_link, []}}
    ],
    ServiceChild = #{
        id => service,
        start => {opendsc_service, start_link, []},
        %% The owner enforces its current deadline; globals can outlive this childspec.
        shutdown => infinity
    },
    CoreChildrenAndService =
        case Platform of
            {unix, linux} ->
                CoreChildren ++
                    [
                        #{
                            id => alarm,
                            start => {opendsc_alarm_sup, start_link, []},
                            type => supervisor
                        },
                        #{id => backend_health, start => {opendsc_backend_health, start_link, []}},
                        #{
                            id => runtime,
                            start => {opendsc_runtime_sup, start_link, []},
                            type => supervisor
                        }
                    ];
            _ ->
                CoreChildren ++ [ServiceChild]
        end,
    Children =
        case Platform of
            {unix, linux} ->
                CoreChildrenAndService ++
                    [
                        #{id => capture, start => {opendsc_capture, start_link, []}}
                    ];
            _ ->
                CoreChildrenAndService
        end,
    {ok, {#{strategy => rest_for_one, intensity => 3, period => 10}, Children}}.
