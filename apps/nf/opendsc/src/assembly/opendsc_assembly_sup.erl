-module(opendsc_assembly_sup).
-moduledoc """
Composition-only supervisor that precedes the existing runtime children with
the Diameter registration owner in the same restart domain.
""".
-behaviour(supervisor).
-export([start_link/2, init/1]).

-doc "Start the composed OpenDSC supervisor with prepared platform configuration. Introduced in 0.1.0. Unreleased P1 addition.".
-spec start_link(map(), map()) -> supervisor:startlink_ret().
start_link(Bootstrap, Store) ->
    supervisor:start_link({local, opendsc_sup}, ?MODULE, {Bootstrap, Store}).

-doc "Construct the ordered composition child specifications. Introduced in 0.1.0. Unreleased P1 addition.".
init(Arguments) ->
    {ok, {Flags, Children}} = opendsc_sup:init(Arguments),
    Owner = #{
        id => diameter_catalogue,
        start => {opendsc_diameter_sup, start_link, []},
        type => supervisor
    },
    Coordinator = #{
        id => catalogue_shutdown,
        start => {opendsc_assembly_guard, start_link, []},
        shutdown => 15000
    },
    Ready = #{id => catalogue_ready, start => {opendsc_assembly_ready, start_link, []}},
    {ok, {Flags, [Owner | insert_after_config(Children, Coordinator)] ++ [Ready]}}.

insert_after_config([#{id := config} = Config | Rest], Coordinator) ->
    [Config, Coordinator | Rest];
insert_after_config([Child | Rest], Coordinator) ->
    [Child | insert_after_config(Rest, Coordinator)].
