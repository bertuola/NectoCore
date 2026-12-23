%% Copyright 2026 OpenDSC contributors.
%% SPDX-License-Identifier: Apache-2.0
-module(opendsc_diameter_sup).
-moduledoc """
Supervisor for Diameter-owned catalogue registration.

## Configuration

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
| --- | --- | --- | --- | --- | --- | --- |
| owner | opendsc_diameter application environment | Atom | diameter | diameter | code | Invalid owner rejects catalogue registration |
| event_providers | opendsc_diameter application environment | List of modules | [opendsc_diameter_events] | Valid event catalogue providers | code | Invalid providers reject catalogue registration |
| alarm_providers | opendsc_diameter application environment | List of modules | [opendsc_diameter_alarms] | Valid alarm catalogue providers | code | Invalid providers reject catalogue registration |
""".

-behaviour(supervisor).
-export([start_link/0, init/1, catalogue_contribution/0]).

-doc "Load this application's catalogue providers as plain data. Introduced in 0.1.0. Unreleased P1 addition.".
-spec catalogue_contribution() -> {ok, map()} | {error, term()}.
catalogue_contribution() ->
    necto_catalogue_loader:load(
        diameter,
        application:get_env(opendsc_diameter, owner),
        application:get_env(opendsc_diameter, event_providers),
        application:get_env(opendsc_diameter, alarm_providers)
    ).

-doc "Start the Diameter registration supervisor. Introduced in 0.1.0. Unreleased P1 addition.".
-spec start_link() -> supervisor:startlink_ret().
start_link() ->
    supervisor:start_link({local, ?MODULE}, ?MODULE, []).

-doc "Register the Diameter contribution and initialize its supervisor. Introduced in 0.1.0. Unreleased P1 addition.".
init([]) ->
    case catalogue_contribution() of
        {ok, Contribution} ->
            case necto_core_log:replace_owner(diameter, Contribution) of
                ok -> {ok, {#{strategy => one_for_one, intensity => 1, period => 5}, []}};
                {error, Reason} -> {stop, Reason}
            end;
        {error, Reason} ->
            {stop, Reason}
    end.
