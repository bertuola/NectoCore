-module(necto_alarm_log).
-moduledoc <<
    "Format privacy-safe alarm transition events for live and replay delivery.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-export([emit/1, replay/2, stdout/1, validate_stdout/1]).
-ifdef(TEST).
-export([validate_stdout_test/1]).
-endif.

-doc "Emit one live transition through the normal Logger pipeline. Introduced in F5 (unreleased).".
-spec emit(map()) -> ok.
emit(Record) ->
    {Name, Fields} = event(Record, false),
    necto_core_log:emit(Name, Fields).

-doc "Format and synchronously submit one replay transition to the supplied output. Introduced in F5 (unreleased).".
-spec replay(map(), fun((iolist()) -> ok | {error, term()})) -> ok | {error, term()}.
replay(Record, Sink) ->
    {Name, Fields} = event(Record, true),
    Normalized = necto_core_log:event(Name, Fields),
    LogEvent = #{
        level => necto_core_log:level(Name, Fields),
        msg => {report, Normalized},
        meta => #{time => erlang:system_time(microsecond)}
    },
    case necto_core_log:safety_filter(LogEvent, undefined) of
        stop -> {error, unsafe_event};
        _ -> write_output(Sink, necto_json_formatter:format(LogEvent, #{}))
    end.

-doc "Synchronously write a replay line to the configured F4 standard-output destination. Introduced in F5 (unreleased).".
-spec stdout(iolist()) -> ok | {error, term()}.
stdout(Bytes) ->
    case logger:get_handler_config(default) of
        {ok, Config} ->
            case validate_stdout(Config) of
                ok -> io:put_chars(user, Bytes);
                {error, _} = Error -> Error
            end;
        {error, Reason} ->
            {error, {log_handler_unavailable, Reason}}
    end.

-ifdef(TEST).
-doc "Validate a proposed F4 output configuration in test builds. Introduced in F5 (unreleased).".
validate_stdout_test(Config) ->
    validate_stdout(Config).
-endif.

-doc "Check that a logger handler is the F4 JSON standard-output pipeline captured by journald. Returns ok or an explicit unsupported-destination error. Introduced in F5 (unreleased).".
-spec validate_stdout(map()) -> ok | {error, unsupported_log_destination}.
validate_stdout(#{
    module := logger_std_h,
    config := #{type := standard_io},
    formatter := {necto_json_formatter, _},
    filters := Filters
}) ->
    case lists:keyfind(opendsc_safety, 1, Filters) of
        {opendsc_safety, {Filter, _}} ->
            case Filter =:= fun necto_core_log:safety_filter/2 of
                true -> ok;
                false -> {error, unsupported_log_destination}
            end;
        _ ->
            {error, unsupported_log_destination}
    end;
validate_stdout(_) ->
    {error, unsupported_log_destination}.

write_output(Sink, Bytes) ->
    try Sink(Bytes) of
        ok -> ok;
        {error, _} = Error -> Error;
        Other -> {error, {invalid_output_result, Other}}
    catch
        error:Reason -> {error, {output_error, Reason}};
        exit:Reason -> {error, {output_exit, Reason}}
    end.

event(
    #{
        transition := Kind,
        transition_id := Id,
        alarm := #{key := {Type, {ObjectKind, ObjectId}}} = Alarm
    },
    Replayed
) ->
    Name =
        case Kind of
            raised -> <<"alarm.raised">>;
            changed -> <<"alarm.changed">>;
            cleared -> <<"alarm.cleared">>;
            acknowledged -> <<"alarm.acknowledged">>
        end,
    SafeId =
        case ObjectKind of
            disk -> binary:encode_hex(crypto:hash(sha256, ObjectId), lowercase);
            _ -> ObjectId
        end,
    Acknowledged =
        case Replayed of
            true -> null;
            false -> maps:get(acknowledged, Alarm)
        end,
    {Name, #{
        alarm_type => Type,
        alarm_object_kind => ObjectKind,
        alarm_object_id => SafeId,
        alarm_severity => maps:get(severity, Alarm),
        alarm_event_type => maps:get(event_type, Alarm),
        alarm_probable_cause => maps:get(probable_cause, Alarm),
        alarm_acknowledged => Acknowledged,
        alarm_transition_id => binary:encode_hex(Id, lowercase),
        alarm_replayed => Replayed
    }}.
