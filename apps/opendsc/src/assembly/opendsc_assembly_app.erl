-module(opendsc_assembly_app).
-moduledoc """
Composition-only application callback for platform and Diameter catalogues.

Both owners are validated before platform bootstrap; registration failure
cannot publish a partial snapshot or emit a bootstrap event.
Diameter is an included application: the composed supervisor owns its
registration lifecycle and revalidates its contribution on restart. The
application and supervision layout change requires a rolling restart.
""".
-behaviour(application).
-export([start/2, prep_stop/1, stop/1, was_started/0, register_catalogues/0]).
-define(STARTED_KEY, {?MODULE, started}).
-ifdef(TEST).
-export([test_prepare_catalogues/1]).
-endif.

-doc "Prepare and publish owner contributions, then start the composed tree. Introduced in 0.1.0. Unreleased P1 addition.".
start(_, _) ->
    case prepare_catalogues() of
        {ok, Staging, Table} ->
            ok = opendsc_catalogue_coordinator:publish_table(Staging, Table),
            try
                case opendsc_app:begin_boot() of
                    {ok, Bootstrap, Store, State} ->
                        cleanup_failed(start_composed(Bootstrap, Store, State));
                    {error, _} = Error ->
                        cleanup_failed(Error)
                end
            catch
                Class:Exception:Stack ->
                    ok = clear_failed(),
                    erlang:raise(Class, Exception, Stack)
            end;
        {error, _} = Error ->
            Error
    end.

start_composed(Bootstrap, Store, State) ->
    StartResult =
        try
            ok = boot_test_hook(before_supervisor_start),
            opendsc_assembly_sup:start_link(Bootstrap, Store)
        catch
            Class:Exception:Stack ->
                cleanup_exception(State, undefined, Class, Exception, Stack)
        end,
    case StartResult of
        {ok, Pid} ->
            try
                ok = boot_test_hook(after_supervisor_start),
                opendsc_app:complete_boot(Pid, State)
            catch
                Class1:Exception1:Stack1 ->
                    cleanup_exception(State, Pid, Class1, Exception1, Stack1)
            end;
        {error, Reason} ->
            opendsc_app:abort_boot(State, Reason)
    end.

cleanup_exception(State, Pid, Class, Exception, Stack) ->
    Preparation = cleanup_step(fun() -> prepare_started(Pid, State) end),
    Shutdown = cleanup_step(fun() -> stop_started(Pid) end),
    Restoration = cleanup_step(fun() -> opendsc_app:stop(State) end),
    case {Preparation, Shutdown, Restoration} of
        {ok, ok, ok} ->
            erlang:raise(Class, Exception, Stack);
        Errors ->
            error({bootstrap_cleanup_failed, {Class, Exception}, Errors})
    end.

cleanup_step(Fun) ->
    try Fun() of
        ok -> ok;
        {error, _} = Error -> Error
    catch
        Class:Reason:Stack -> {error, {Class, Reason, Stack}}
    end.

prepare_started(undefined, _) ->
    ok;
prepare_started(_, State) ->
    case opendsc_app:prep_stop(State) of
        #{shutdown_error := Reason} -> {error, Reason};
        _ -> ok
    end.

stop_started(undefined) ->
    ok;
stop_started(Pid) ->
    unlink(Pid),
    Monitor = monitor(process, Pid),
    exit(Pid, shutdown),
    receive
        {'DOWN', Monitor, process, Pid, _} -> ok
    after 30000 ->
        exit(Pid, kill),
        receive
            {'DOWN', Monitor, process, Pid, _} -> {error, supervisor_shutdown_timeout}
        end
    end.

-doc "Register both owners for a standalone composed service without starting the node. Introduced in 0.1.0. Unreleased P1 addition.".
-spec register_catalogues() -> ok | {error, term()}.
register_catalogues() ->
    case opendsc_catalogue_coordinator:registered() of
        true ->
            {error, already_registered};
        false ->
            case prepare_catalogues() of
                {ok, Staging, Table} -> opendsc_catalogue_coordinator:publish_table(Staging, Table);
                {error, _} = Error -> Error
            end
    end.

-doc "Delegate bounded platform shutdown preparation. Introduced in 0.1.0. Unreleased P1 addition.".
prep_stop(State) ->
    opendsc_app:prep_stop(State).

-doc "Restore platform state and remove the published catalogue. Introduced in 0.1.0. Unreleased P1 addition.".
stop(State) ->
    Result = opendsc_app:stop(State),
    _ = persistent_term:erase(?STARTED_KEY),
    ok = opendsc_catalogue_coordinator:clear(),
    Result.

-doc "Return whether initial application bootstrap completed. Introduced in 0.1.0. Unreleased P1 addition.".
-spec was_started() -> boolean().
was_started() ->
    persistent_term:get(?STARTED_KEY, false).

cleanup_failed({ok, _, _} = Success) ->
    ok = persistent_term:put(?STARTED_KEY, true),
    Success;
cleanup_failed({error, _} = Error) ->
    ok = clear_failed(),
    Error.

clear_failed() ->
    _ = persistent_term:erase(?STARTED_KEY),
    opendsc_catalogue_coordinator:clear().

prepare_catalogues() ->
    case opendsc_app:catalogue_contribution() of
        {ok, Platform} ->
            case opendsc_diameter_sup:catalogue_contribution() of
                {ok, Diameter} -> prepare_contributions(Platform, Diameter);
                {error, _} = Error -> Error
            end;
        {error, _} = Error ->
            Error
    end.

prepare_contributions(Platform, Diameter) ->
    case nexgen_catalogue_staging:submit(nexgen_catalogue_staging:new(), platform, Platform) of
        {ok, First} ->
            case nexgen_catalogue_staging:submit(First, diameter, Diameter) of
                {ok, Second} -> seal_and_build(Second);
                {error, _} = Error -> Error
            end;
        {error, _} = Error ->
            Error
    end.

seal_and_build(Staging0) ->
    case nexgen_catalogue_staging:seal(Staging0) of
        {ok, Staging} ->
            case opendsc_log:build_table(Staging) of
                {ok, Table} -> {ok, Staging, Table};
                {error, _} = Error -> Error
            end;
        {error, _} = Error ->
            Error
    end.

-ifdef(TEST).
boot_test_hook(Point) ->
    case opendsc_test_hook:dispatch({?MODULE, boot_test_hook}, [Point, #{}]) of
        undefined -> ok;
        ok -> ok
    end.

-doc "Test-build-only: validate both owners for the requested platform. Introduced in 0.1.0. Unreleased P1 addition.".
test_prepare_catalogues(_Platform) ->
    case prepare_catalogues() of
        {ok, _, _} -> ok;
        {error, _} = Error -> Error
    end.
-else.
boot_test_hook(_) ->
    ok.
-endif.
