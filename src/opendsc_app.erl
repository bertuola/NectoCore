-module(opendsc_app).
-moduledoc <<
    "OTP application callbacks that install the payload-free logger and start configured services.\n\n",
    "## Configuration\n\n",
    "| Parameter | Source | Type | Default | Valid values | Change class | Effect |\n",
    "| --- | --- | --- | --- | --- | --- | --- |\n",
    "| global.origin_host | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | warm | document rejection |\n",
    "| global.origin_realm | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | warm | document rejection |\n",
    "| drain_timeout_ms | bootstrap | Integer (ms) | 30000 | 1000 through 300000 | cold | startup failure |\n"
>>.
-behaviour(application).
-export([start/2, prep_stop/1, stop/1]).
-ifdef(TEST).
-export([test_confirm_readiness/0]).
-endif.

-doc "OTP application start/2 callback: start OpenDSC from application environment and return the supervisor pid plus prior logger state; configuration failures are returned as startup errors. Introduced in 0.1.0.".
start(_, _) ->
    {ok, OldHandler} = logger:get_handler_config(default),
    OldPrimary = logger:get_primary_config(),
    ok = opendsc_log:configure(),
    State = #{
        logger => maps:get(formatter, OldHandler),
        filters => maps:get(filters, OldHandler, []),
        level => maps:get(level, OldPrimary),
        audit_handler => logger:get_handler_config(opendsc_audit)
    },
    ok = opendsc_systemd:starting(),
    ok = opendsc_log:emit(<<"node.starting">>, #{phase => starting, outcome => started}),
    case start_configured() of
        {ok, Pid} ->
            case opendsc_config:commit_boot() of
                ok ->
                    case opendsc_pseudonym_keys:validate_configuration() of
                        ok ->
                            ok = opendsc_trace:configure(),
                            report_capture_configuration(),
                            _ = spawn(fun confirm_after_public_start/0),
                            report_disabled_alarm_platform(),
                            {ok, Pid, State};
                        {error, Reason} ->
                            mark_startup_failed(),
                            unlink(Pid),
                            exit(Pid, shutdown),
                            stop(State),
                            {error, {pseudonym_key_configuration_failed, Reason}}
                    end;
                {error, Reason} ->
                    mark_startup_failed(),
                    unlink(Pid),
                    exit(Pid, shutdown),
                    stop(State),
                    {error, {configuration_commit_failed, Reason}}
            end;
        {error, R} ->
            mark_startup_failed(),
            stop(State),
            {error, R}
    end.

report_capture_configuration() ->
    case opendsc_capture:configure() of
        ok ->
            ok;
        {error, _Reason} ->
            opendsc_log:emit(<<"diameter.integration.error">>, #{
                reason => capture_configuration_failed
            })
    end.

confirm_after_public_start() ->
    case await_public_start(30000) of
        ok ->
            case opendsc_config:confirm_start() of
                {ok, _Result} ->
                    confirm_readiness();
                {error, _Reason} ->
                    mark_startup_failed(),
                    opendsc_log:emit(<<"diameter.integration.error">>, #{
                        reason => startup_confirmation_failed
                    })
            end;
        {error, _Reason} ->
            mark_startup_failed(),
            opendsc_log:emit(<<"diameter.integration.error">>, #{
                reason => startup_confirmation_failed
            })
    end.

confirm_readiness() ->
    case opendsc_lifecycle:mark_ready() of
        ok ->
            ok = opendsc_log:emit(<<"node.ready">>, #{phase => ready, outcome => ready}),
            ok = opendsc_systemd:ready();
        {error, doic_not_ready} ->
            ok;
        {error, _Reason} ->
            mark_startup_failed(),
            opendsc_log:emit(<<"diameter.integration.error">>, #{
                reason => startup_confirmation_failed
            })
    end.

-ifdef(TEST).
-doc "Test-build-only: exercise application readiness confirmation. Introduced in 0.1.0.".
test_confirm_readiness() ->
    confirm_readiness().
-endif.

mark_startup_failed() ->
    case opendsc_lifecycle:mark_startup_failed() of
        ok ->
            ok;
        {error, not_started} ->
            ok;
        {error, invalid_transition} ->
            opendsc_log:emit(<<"diameter.integration.error">>, #{
                reason => startup_confirmation_failed
            })
    end.

await_public_start(Timeout) ->
    Deadline = erlang:monotonic_time(millisecond) + Timeout,
    await_public_start_until(Deadline).

await_public_start_until(Deadline) ->
    case lists:keymember(opendsc, 1, application:which_applications()) of
        true ->
            ok;
        false ->
            case erlang:monotonic_time(millisecond) >= Deadline of
                true ->
                    {error, startup_confirmation_timeout};
                false ->
                    timer:sleep(10),
                    await_public_start_until(Deadline)
            end
    end.

report_disabled_alarm_platform() ->
    case os:type() of
        {win32, _} -> opendsc_log:emit(<<"alarm.disabled">>, #{reason => unsupported_platform});
        _ -> ok
    end.

-spec start_configured() -> {ok, pid()} | {error, term()}.
start_configured() ->
    case opendsc_config_schema:bootstrap_files(maps:from_list(application:get_all_env(opendsc))) of
        {ok, C} ->
            StoreOptions = C#{
                release_root => code:lib_dir(opendsc),
                bootstrap_environment => C
            },
            case opendsc_config_store:prepare(StoreOptions) of
                {ok, Store} ->
                    case opendsc_backup:recover_restore(StoreOptions) of
                        ok ->
                            case opendsc_config:prepare_bootstrap(C, Store) of
                                {ok, Effective} ->
                                    opendsc_sup:start_link(Effective, Store);
                                {error, Reason} ->
                                    Failure = #{
                                        event => <<"config.bootstrap_invalid">>,
                                        setting => global,
                                        reason => invalid_structure
                                    },
                                    publish(Failure),
                                    {error, {configuration_selection_failed, Reason}}
                            end;
                        {error, Reason} ->
                            Failure = #{
                                event => <<"config.bootstrap_invalid">>,
                                setting => config_state_dir,
                                reason => invalid_structure
                            },
                            publish(
                                maps:merge(maps:with([origin_host, origin_realm], C), Failure)
                            ),
                            {error, {restore_recovery_failed, Reason}}
                    end;
                {error, D} ->
                    %% Store preparation reports no event; without one the
                    %% failure must still be a bounded bootstrap error.
                    Failure = maps:merge(
                        #{event => <<"config.bootstrap_invalid">>, setting => config_state_dir},
                        D
                    ),
                    publish(maps:merge(maps:with([origin_host, origin_realm], C), Failure)),
                    {error, Failure}
            end;
        {error, D} ->
            publish(D),
            {error, D}
    end.
-doc "OTP application prep_stop/1 callback: quiesce configuration changes, disarm the guard, stop the peer service and preserve logger state for stop/1. Returns the state with shutdown_error when either step fails. Introduced in 0.1.0. Unreleased F10 addition.".
prep_stop(State) ->
    ShutdownPreparation =
        case whereis(opendsc_service) of
            undefined -> ok;
            _ -> opendsc_service:prepare_shutdown()
        end,
    ConfigResult =
        case whereis(opendsc_config) of
            undefined -> ok;
            _ -> opendsc_config:prepare_stop()
        end,
    ServiceResult =
        case whereis(opendsc_service) of
            undefined -> ok;
            _ -> opendsc_service:stop()
        end,
    case {ShutdownPreparation, ConfigResult, ServiceResult} of
        {ok, ok, ok} ->
            State;
        {PreparationError, ConfigError, ServiceError} ->
            State#{
                shutdown_error =>
                    {managed_shutdown_failed, PreparationError, ConfigError, ServiceError}
            }
    end.
-doc "OTP application stop/1 callback: restore the previous default formatter, filters and level, removing only a newly installed native audit handler. Conflicting audit-handler replacement fails explicitly. Returns ok on success. Introduced in 0.1.0.".
stop(#{logger := Formatter, filters := Filters, level := Level} = State) ->
    case maps:find(audit_handler, State) of
        {ok, PreviousAudit} -> ok = opendsc_audit_handler:restore(PreviousAudit);
        error -> ok
    end,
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
