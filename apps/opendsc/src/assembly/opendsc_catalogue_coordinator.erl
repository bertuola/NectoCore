-module(opendsc_catalogue_coordinator).
-moduledoc """
Coordinate atomic publication of the composed event and alarm catalogues.
Normal owner replacement builds both tables from one sealed staging handoff.
Legacy publication preserves the supplied event table unchanged while deriving
alarms from staging. Failed replacement leaves the prior snapshot intact.

## Configuration

This module reads no configuration.
""".
-export([publish_table/2, clear/0, registered/0, snapshot/0, replace_owner/2]).

-define(CATALOGUE_KEY, {necto_core_log, catalogue}).

-doc "Publish a sealed staging handoff and supplied event table as one snapshot. Introduced in 1.0.0.".
-spec publish_table(map(), map()) -> ok.
publish_table(#{version := 1, sealed := true} = Staging, #{version := 1, sealed := true} = Table) ->
    Alarms = necto_alarm_catalogue:from_staging(Staging),
    persistent_term:put(?CATALOGUE_KEY, #{staging => Staging, events => Table, alarms => Alarms}).

-doc "Remove the composed catalogue snapshot. Introduced in 1.0.0.".
-spec clear() -> ok.
clear() ->
    _ = persistent_term:erase(?CATALOGUE_KEY),
    ok.

-doc "Return whether a complete snapshot has been published. Introduced in 1.0.0.".
-spec registered() -> boolean().
registered() ->
    persistent_term:get(?CATALOGUE_KEY, undefined) =/= undefined.

-doc "Return one complete snapshot or an explicit absence error. Introduced in 1.0.0.".
-spec snapshot() -> {ok, map()} | {error, not_registered}.
snapshot() ->
    case persistent_term:get(?CATALOGUE_KEY, undefined) of
        undefined -> {error, not_registered};
        Snapshot -> {ok, Snapshot}
    end.

-doc "Validate and atomically replace an owner's contribution. Introduced in 1.0.0.".
-spec replace_owner(platform | diameter, map()) -> ok | {error, term()}.
replace_owner(Owner, Contribution) ->
    case snapshot() of
        {ok, #{staging := Staging}} ->
            case necto_catalogue_staging:replace(Staging, Owner, Contribution) of
                {ok, Updated} ->
                    case necto_core_log:build_table(Updated) of
                        {ok, Table} -> publish_table(Updated, Table);
                        {error, _} = Error -> Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.
