-module(opendsc_app).
-moduledoc <<
    "OTP application callbacks that install the payload-free logger and start configured services.\n\n",
    "## Configuration\n\n",
    "| Parameter | Source | Type | Default | Valid values | Change class | Effect |\n",
    "| --- | --- | --- | --- | --- | --- | --- |\n",
    "| origin_host | bootstrap | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | cold | startup failure |\n",
    "| origin_realm | bootstrap | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | cold | startup failure |\n",
    "| peers_file | bootstrap | Nonempty filesystem path | required | Nonempty path without NUL; a missing file warns and starts with no peers | cold | startup failure |\n",
    "| routes | peer_file | Array | [] | Optional array; non-array fails whole-file validation | cold | startup failure |\n",
    "| default_route | peer_file | Route object | optional | Same peer, timeout and failover rules; uncapped candidate count; AVP match forbidden | cold | skip log entry |\n"
>>.
-behaviour(application).
-export([start/2, prep_stop/1, stop/1]).

-doc "OTP application start/2 callback: start OpenDSC from application environment and return the supervisor pid plus prior logger state; configuration failures are returned as startup errors. Introduced in 0.1.0.".
start(_, _) ->
    {ok, OldHandler} = logger:get_handler_config(default),
    OldPrimary = logger:get_primary_config(),
    ok = logger:set_handler_config(default, formatter, {opendsc_json_formatter, #{}}),
    ok = logger:add_handler_filter(
        default,
        opendsc_safety,
        {fun opendsc_log:safety_filter/2, undefined}
    ),
    ok = logger:set_primary_config(level, info),
    State = #{
        logger => maps:get(formatter, OldHandler),
        filters => maps:get(filters, OldHandler, []),
        level => maps:get(level, OldPrimary)
    },
    case start_configured() of
        {ok, Pid} ->
            report_disabled_alarm_platform(),
            {ok, Pid, State};
        {error, R} ->
            stop(State),
            {error, R}
    end.

report_disabled_alarm_platform() ->
    case os:type() of
        {win32, _} -> opendsc_log:emit(<<"alarm.disabled">>, #{reason => unsupported_platform});
        _ -> ok
    end.

-spec start_configured() -> {ok, pid()} | {error, term()}.
start_configured() ->
    case opendsc_config:bootstrap(maps:from_list(application:get_all_env(opendsc))) of
        {ok, C} ->
            case opendsc_config:read_operational(maps:get(peers_file, C)) of
                {ok, #{peers := Peers, routes := Routes, default_route := DefaultRoute},
                    Diagnostics} ->
                    lists:foreach(
                        fun(D) ->
                            publish(
                                maps:merge(
                                    maps:with([origin_host, origin_realm], C), D
                                )
                            )
                        end,
                        Diagnostics
                    ),
                    opendsc_sup:start_link(
                        C#{routes => Routes, default_route => DefaultRoute}, Peers
                    );
                {error, D} ->
                    publish(maps:merge(maps:with([origin_host, origin_realm], C), D)),
                    {error, D}
            end;
        {error, D} ->
            publish(D),
            {error, D}
    end.
-doc "OTP application prep_stop/1 callback: stop the peer service before shutdown and preserve logger state for stop/1. Returns the state, adding shutdown_error when graceful shutdown fails. Introduced in 0.1.0.".
prep_stop(State) ->
    case whereis(opendsc_service) of
        undefined ->
            State;
        _ ->
            case opendsc_service:stop() of
                ok -> State;
                {error, R} -> State#{shutdown_error => R}
            end
    end.
-doc "OTP application stop/1 callback: restore the default logger formatter and primary level captured by start/2. Returns ok on success. Introduced in 0.1.0.".
stop(#{logger := Formatter, filters := Filters, level := Level}) ->
    ok = logger:remove_handler_filter(default, opendsc_safety),
    restore_filters(Filters),
    ok = logger:set_handler_config(default, formatter, Formatter),
    ok = logger:set_primary_config(level, Level).

restore_filters(Filters) ->
    {ok, Handler} = logger:get_handler_config(default),
    Current = maps:get(filters, Handler, []),
    lists:foreach(
        fun({Id, _}) ->
            case lists:keymember(Id, 1, Filters) of
                true -> ok;
                false -> ok = logger:remove_handler_filter(default, Id)
            end
        end,
        Current
    ),
    lists:foreach(
        fun({Id, Filter}) ->
            case lists:keymember(Id, 1, Current) of
                true -> ok;
                false -> ok = logger:add_handler_filter(default, Id, Filter)
            end
        end,
        Filters
    ).
publish(#{event := Name} = D) -> opendsc_log:emit(Name, D).
