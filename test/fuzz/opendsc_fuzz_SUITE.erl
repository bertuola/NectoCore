-module(opendsc_fuzz_SUITE).
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").
-export([
    all/0,
    suite/0,
    oracle_negative_controls/1,
    peer_file/1,
    sctp_peer_fields/1,
    admission_ipv4/1,
    admission_ipv6/1,
    startup_policy/1,
    malformed_catalogue_inputs/1,
    malformed_s6a_inputs/1,
    malformed_sh_inputs/1,
    malformed_doic_inputs/1
]).
-export([init_per_testcase/2, end_per_testcase/2]).
-export([replay_peer_file/2, replay_sctp_peer_fields/2, replay_admission/3]).

-define(SECRET, <<"synthetic-fuzz-private-payload">>).
-define(HOST, <<"target.example.net">>).
-define(REALM, <<"example.net">>).

suite() -> [{timetrap, {seconds, 120}}].
all() ->
    [
        oracle_negative_controls,
        startup_policy,
        peer_file,
        sctp_peer_fields,
        admission_ipv4,
        admission_ipv6,
        malformed_catalogue_inputs,
        malformed_s6a_inputs,
        malformed_sh_inputs,
        malformed_doic_inputs
    ].

malformed_catalogue_inputs(_) ->
    ok = load_catalogue_app(opendsc),
    ok = load_catalogue_app(opendsc_diameter),
    Keys = [
        {opendsc, event_providers},
        {opendsc, alarm_providers},
        {opendsc_catalogue_test, event_contribution},
        {opendsc_catalogue_test, alarm_contribution}
    ],
    Previous = [{App, Key, application:get_env(App, Key)} || {App, Key} <- Keys],
    OldPrimary = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    ok = logger:add_handler(opendsc_fuzz_catalogue_capture, opendsc_capture_handler, #{
        level => all, config => #{owner => self(), tag => catalogue_fuzz_log}
    }),
    try
        Events = necto_log_events_compat:definitions(),
        Alarms = necto_alarm_defs_compat:definitions(),
        Generator = proper_types:tuple([
            proper_types:elements([
                event_result,
                event_list,
                event_name,
                field_list,
                field_tuple,
                common_fields,
                common_meanings,
                alarm_result,
                alarm_type,
                alarm_severity
            ]),
            proper_types:binary()
        ]),
        Property = proper:forall(Generator, fun({Kind, Value}) ->
            malformed_catalogue_trial(Kind, Value, Events, Alarms)
        end),
        run_property(Property, 30, malformed_catalogue_inputs)
    after
        _ = application:stop(opendsc),
        lists:foreach(fun restore_catalogue_env/1, Previous),
        ok = logger:remove_handler(opendsc_fuzz_catalogue_capture),
        ok = logger:set_primary_config(level, maps:get(level, OldPrimary))
    end.

malformed_catalogue_trial(Kind, Value, Events, Alarms) ->
    {EventContribution, AlarmContribution} = malformed_contribution(Kind, Value, Events, Alarms),
    ok = application:set_env(opendsc_catalogue_test, event_contribution, EventContribution),
    ok = application:set_env(opendsc_catalogue_test, alarm_contribution, AlarmContribution),
    ok = application:set_env(opendsc, event_providers, [opendsc_catalogue_invalid_events]),
    ok = application:set_env(opendsc, alarm_providers, [opendsc_catalogue_invalid_alarms]),
    Result = application:ensure_all_started(opendsc),
    case Result of
        {error, Reason} ->
            Bytes = iolist_to_binary(io_lib:format("~tp", [Reason])),
            binary:match(Bytes, ?SECRET) =:= nomatch andalso
                whereis(opendsc_service) =:= undefined andalso
                whereis(necto_lifecycle) =:= undefined andalso
                event_table_unavailable() andalso
                safe_catalogue_logs();
        {ok, _} ->
            _ = application:stop(opendsc),
            false
    end.

malformed_contribution(event_result, _Value, _Events, Alarms) ->
    {#{secret => ?SECRET}, Alarms};
malformed_contribution(event_list, _Value, Events, Alarms) ->
    {Events#{events := ?SECRET}, Alarms};
malformed_contribution(event_name, Value, #{events := [Event | Rest]} = Events, Alarms) ->
    {Events#{events := [Event#{name := {invalid, Value}, description := ?SECRET} | Rest]}, Alarms};
malformed_contribution(field_list, _Value, Events, Alarms) ->
    {Events#{fields := ?SECRET}, Alarms};
malformed_contribution(field_tuple, Value, #{fields := Fields} = Events, Alarms) ->
    {Events#{fields := [{invalid, Value, ?SECRET} | Fields]}, Alarms};
malformed_contribution(common_fields, _Value, Events, Alarms) ->
    {Events#{common_fields := ?SECRET}, Alarms};
malformed_contribution(common_meanings, _Value, Events, Alarms) ->
    {Events#{common_field_meanings := ?SECRET}, Alarms};
malformed_contribution(alarm_result, _Value, Events, _Alarms) ->
    {Events, #{secret => ?SECRET}};
malformed_contribution(alarm_type, Value, Events, [Alarm | Rest]) ->
    {Events, [Alarm#{type := {invalid, Value}, specific_problem := ?SECRET} | Rest]};
malformed_contribution(alarm_severity, _Value, Events, [Alarm | Rest]) ->
    {Events, [Alarm#{severity := invalid, specific_problem := ?SECRET} | Rest]}.

event_table_unavailable() ->
    try necto_core_log:event(<<"node.starting">>, #{}) of
        _ -> false
    catch
        error:_ -> true
    end.

safe_catalogue_logs() ->
    receive
        {catalogue_fuzz_log, Bytes} ->
            binary:match(Bytes, ?SECRET) =:= nomatch andalso
                binary:match(Bytes, <<"node.starting">>) =:= nomatch andalso
                binary:match(Bytes, <<"node.ready">>) =:= nomatch andalso
                safe_catalogue_logs()
    after 0 ->
        true
    end.

load_catalogue_app(App) ->
    case application:load(App) of
        ok -> ok;
        {error, {already_loaded, App}} -> ok
    end.

restore_catalogue_env({App, Key, {ok, Value}}) -> application:set_env(App, Key, Value);
restore_catalogue_env({App, Key, undefined}) -> application:unset_env(App, Key).

malformed_doic_inputs(_) ->
    Generator = proper_types:tuple([
        proper_types:elements([
            missing, duplicate, malformed_sequence, invalid_reduction, invalid_scope
        ]),
        proper_types:integer(0, 1000000)
    ]),
    Property = proper:forall(Generator, fun({Kind, Value}) ->
        Type =
            case Kind of
                invalid_scope -> 3;
                _ -> 0
            end,
        Sequence =
            case Kind of
                missing -> [];
                duplicate -> [doic_avp(624, <<Value:64>>), doic_avp(624, <<Value:64>>)];
                malformed_sequence -> [doic_avp(624, <<Value:32>>)];
                _ -> [doic_avp(624, <<Value:64>>)]
            end,
        Reduction =
            case Kind of
                invalid_reduction -> 101 + Value;
                _ -> 25
            end,
        Packet = #diameter_packet{
            header = #diameter_header{application_id = 16777251, is_request = false},
            avps = [
                doic_avp(264, <<"target.example.net">>),
                [
                    doic_avp(623, <<>>),
                    doic_avp(9000, ?SECRET),
                    doic_avp(626, <<Type:32>>),
                    doic_avp(627, <<Reduction:32>>)
                    | Sequence
                ]
            ]
        },
        necto_diameter_doic:decode_reports(Packet) =:= {ok, [{error, invalid_report}]}
    end),
    run_property(Property, 5000, malformed_doic_inputs),
    RawProperty = proper:forall(proper_types:binary(), fun(Data) ->
        Packet = #diameter_packet{
            header = #diameter_header{application_id = 16777251, is_request = false},
            avps = [doic_avp(264, <<"target.example.net">>), doic_avp(623, Data)]
        },
        case necto_diameter_doic:decode_reports(Packet) of
            {ok, [{error, invalid_report}]} -> true;
            {ok, [{ok, #{scope := Scope}}]} -> lists:member(Scope, [host, realm, peer]);
            _ -> false
        end
    end),
    run_property(RawProperty, 5000, malformed_doic_inputs),
    FeaturesProperty = proper:forall(proper_types:binary(), fun(Data) ->
        Header = #diameter_header{application_id = 16777251, is_request = false},
        Packet = #diameter_packet{header = Header, avps = [doic_avp(621, Data)]},
        Request = Packet#diameter_packet{header = Header#diameter_header{is_request = true}},
        AnswerResult = necto_diameter_doic:decode_capabilities(Packet, ?HOST),
        RequestResult = necto_diameter_doic:request_capabilities(Request, ?HOST),
        valid_capability_result(AnswerResult) andalso valid_capability_result(RequestResult)
    end),
    run_property(FeaturesProperty, 5000, malformed_doic_inputs).

valid_capability_result({error, invalid_capabilities}) ->
    true;
valid_capability_result({ok, #{loss := Loss, peer_report := Peer}}) ->
    is_boolean(Loss) andalso is_boolean(Peer);
valid_capability_result(_) ->
    false.

doic_avp(Code, Data) ->
    #diameter_avp{code = Code, vendor_id = undefined, data = Data}.

init_per_testcase(TestCase, Config) ->
    ?assertEqual(undefined, whereis(opendsc_sup)),
    ?assertEqual(false, lists:keymember(opendsc, 1, application:which_applications())),
    Context =
        case {os:type(), TestCase} of
            {{unix, linux}, startup_policy} ->
                opendsc_alarm_disk_test_support:start_ct_service();
            {{unix, linux}, admission_ipv4} ->
                opendsc_alarm_disk_test_support:start_ct_service();
            {{unix, linux}, admission_ipv6} ->
                opendsc_alarm_disk_test_support:start_ct_service();
            _ ->
                undefined
        end,
    Snapshot = snapshot(),
    FileDirectory = new_file_directory(),
    File = new_file(FileDirectory),
    ok = file:write_file(File, <<>>),
    ok = file:change_mode(File, 8#600),
    [
        {f5_ct_service, Context},
        {fuzz_snapshot, Snapshot},
        {fuzz_file, File},
        {fuzz_file_directory, FileDirectory}
        | Config
    ].

end_per_testcase(_, Config) ->
    %% CT invokes this in a fresh process even if the testcase hit its timetrap.
    restore(proplists:get_value(fuzz_snapshot, Config)),
    delete_file(proplists:get_value(fuzz_file, Config)),
    ok = file:del_dir(proplists:get_value(fuzz_file_directory, Config)),
    case proplists:get_value(f5_ct_service, Config) of
        undefined -> ok;
        Context -> opendsc_alarm_disk_test_support:stop_ct_service(Context)
    end,
    ok.

oracle_negative_controls(_) ->
    %% These controls must fail closed even when a boundary incorrectly succeeds.
    ?assertException(
        error,
        {assertEqual, _},
        exact({error, #{reason => invalid_json}}, {ok, [], []})
    ),
    ?assertException(error, {assertEqual, _}, exact(3010, 2001)),
    ?assertException(error, {assertEqual, _}, exact(closed, 2001)),
    FileRegression = proper:forall(proper_types:elements([malformed]), fun(_) ->
        guarded(fun() -> exact({error, #{reason => invalid_json}}, {ok, [], []}) end)
    end),
    AdmissionRegression = proper:forall(proper_types:elements([host]), fun(_) ->
        guarded(fun() -> exact(3010, 2001) end)
    end),
    ?assertEqual(false, proper:check(FileRegression, [malformed], [quiet])),
    ?assertEqual(false, proper:check(AdmissionRegression, [host], [quiet])).

peer_file(Config) ->
    with_context(context_file(Config), fun(Context) ->
        Policy = policy(),
        Property = peer_property(Context),
        run_property(Property, 1000, replay_peer_file),
        lists:foreach(
            fun({Tag, _}) ->
                check_case(Property, {Tag, 0}, replay_peer_file)
            end,
            maps:get(peer_file, Policy)
        )
    end).

sctp_peer_fields(Config) ->
    with_context(context_file(Config), fun(#{file := File, schema_context := SchemaContext}) ->
        run_property(sctp_peer_property(File, SchemaContext), 1000, replay_sctp_peer_fields)
    end).

sctp_peer_property(File, SchemaContext) ->
    proper:forall(
        proper_types:tuple([
            proper_types:elements([
                valid_single,
                valid_multi,
                invalid_transport,
                invalid_remote_addresses,
                invalid_local_addresses,
                mismatched_address_counts,
                unknown_parameters,
                invalid_parameters_type,
                invalid_device_type,
                valid_parameter_set,
                invalid_parameter_set_range,
                invalid_parameter_set_field
            ]),
            proper_types:integer(0, 8)
        ]),
        fun({Tag, N}) ->
            guarded(fun() -> sctp_peer_trial(Tag, N, File, SchemaContext) end)
        end
    ).

sctp_peer_trial(Tag, N, File, SchemaContext) ->
    {Document, Valid} = sctp_peer_case(Tag, N),
    Encoded = iolist_to_binary(json:encode(Document)),
    Decoded = opendsc_config:decode(Encoded, SchemaContext),
    Validation =
        case {Valid, Decoded} of
            {true, {ok, [Peer], []}} ->
                ?assertEqual(sctp, maps:get(transport, Peer)),
                Remote = maps:get(addresses, Peer),
                Local = maps:get(local_addresses, Peer),
                ?assert(length(Remote) >= 1 andalso length(Remote) =< 2),
                ?assertEqual(length(Remote), length(Local)),
                ?assert(is_map(maps:get(sctp_params, Peer))),
                ok;
            {false, {error, #{reason := invalid_structure, reasons := [_ | _]}}} ->
                ok;
            Other ->
                ct:pal("Unexpected SCTP peer validation result: ~p", [Other]),
                false
        end,
    case Validation of
        false ->
            false;
        ok ->
            ok = file:write_file(File, Encoded),
            ReadResult = opendsc_config:read_peers(File, SchemaContext),
            ExpectedRead =
                case Decoded of
                    {ok, Ps, Diagnostics} ->
                        {ok, Ps,
                            Diagnostics ++
                                [
                                    #{
                                        event => <<"config.peers_loaded">>,
                                        loaded => length(Ps),
                                        skipped => 0
                                    }
                                ]};
                    {error, _} = Error ->
                        Error
                end,
            exact(ExpectedRead, ReadResult),
            true
    end.

sctp_peer_case(Tag, N) ->
    Single = #{
        <<"id">> => <<"sctp-out">>,
        <<"origin_host">> => <<"sctp-out.example.net">>,
        <<"origin_realm">> => ?REALM,
        <<"direction">> => <<"outbound">>,
        <<"transport">> => <<"sctp">>,
        <<"port">> => 3868,
        <<"addresses">> => [<<"127.0.0.2">>],
        <<"local_addresses">> => [<<"127.0.0.1">>],
        <<"sctp_parameters">> => <<"default">>
    },
    Multi = Single#{
        <<"addresses">> => [<<"127.0.0.2">>, <<"127.0.0.3">>],
        <<"local_addresses">> => [<<"127.0.0.1">>, <<"127.0.0.4">>],
        <<"bind_device">> => <<"vrf-a">>
    },
    {Peer, Valid, ParameterSets} =
        case Tag of
            valid_single ->
                {Single, true, #{}};
            valid_multi ->
                {Multi, true, #{}};
            invalid_transport ->
                {Single#{<<"transport">> => <<"tls">>}, false, #{}};
            invalid_remote_addresses ->
                {Single#{<<"addresses">> => bad_json_value(N)}, false, #{}};
            invalid_local_addresses ->
                {Single#{<<"local_addresses">> => bad_json_value(N)}, false, #{}};
            mismatched_address_counts ->
                {Multi#{<<"local_addresses">> => [<<"127.0.0.1">>]}, false, #{}};
            unknown_parameters ->
                {Single#{<<"sctp_parameters">> => <<"missing">>}, false, #{}};
            invalid_parameters_type ->
                {Single#{<<"sctp_parameters">> => bad_json_value(N)}, false, #{}};
            invalid_device_type ->
                {Single#{<<"bind_device">> => bad_device_value(N)}, false, #{}};
            valid_parameter_set ->
                {
                    Single#{<<"sctp_parameters">> => <<"fast">>},
                    true,
                    #{<<"fast">> => #{<<"heartbeat_ms">> => 5000}}
                };
            invalid_parameter_set_range ->
                {
                    Single#{<<"sctp_parameters">> => <<"fast">>},
                    false,
                    #{<<"fast">> => #{<<"heartbeat_ms">> => 3600001}}
                };
            invalid_parameter_set_field ->
                {
                    Single#{<<"sctp_parameters">> => <<"fast">>},
                    false,
                    #{<<"fast">> => #{<<"unknown">> => bad_json_value(N)}}
                }
        end,
    {
        #{
            <<"schema_version">> => 2,
            <<"peers">> => [Peer],
            <<"sctp_parameter_sets">> => ParameterSets
        },
        Valid
    }.

bad_json_value(N) ->
    lists:nth(1 + N rem 6, [null, false, 1, <<"invalid">>, [], #{}]).

bad_device_value(N) ->
    lists:nth(
        1 + N rem 6,
        [<<"bad/dev">>, binary:copy(<<"a">>, 64), null, false, 1, []]
    ).

admission_ipv4(Config) -> admission(Config, inet).
admission_ipv6(Config) -> admission(Config, inet6).

malformed_s6a_inputs(_) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        run_property(malformed_header_property(), 100, malformed_s6a_header),
        run_property(malformed_group_property(), 100, malformed_s6a_group),
        run_property(byte_stream_property(), 100, malformed_s6a_bytes),
        run_property(enumerated_value_property(), 100, malformed_s6a_enum)
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

malformed_sh_inputs(_) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Generator = proper_types:tuple([
            proper_types:elements(['UDR', 'PUR', 'SNR', 'PNR']),
            proper_types:elements([request, answer]),
            proper_types:elements([relay, proxy]),
            proper_types:elements([version, length, avp_length, grouped_child_length])
        ]),
        Property = proper:forall(Generator, fun({Command, Direction, Role, Mutation}) ->
            Wire = sh_wire(Command, Direction),
            Invalid = malformed_sh_wire(Wire, Mutation),
            case necto_diameter_sh_validation:validate(#diameter_packet{bin = Invalid}, Direction, Role) of
                {error, #{result_code := Code}} = Error when Code >= 3000, Code =< 5999 ->
                    binary:match(term_to_binary(Error), ?SECRET) =:= nomatch;
                _ ->
                    false
            end
        end),
        run_property(Property, 256, malformed_sh_inputs)
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

sh_wire(Command, Direction) ->
    Peer = #{
        identity => <<"as.example.net">>,
        session_id => <<"sh-fuzz-session">>,
        public_identity => <<"sip:synthetic@example.net">>,
        profile => ?SECRET
    },
    Request = opendsc_sh_peer:request_message(Peer, Command, <<"hss.example.net">>),
    Message =
        case Direction of
            request ->
                Request;
            answer ->
                Context = #{
                    local_identity => <<"hss.example.net">>,
                    local_realm => <<"example.net">>,
                    'Session-Id' => maps:get(session_id, Peer)
                },
                {answer, Reply} = opendsc_sh_backend_fixture:handle_request(
                    Command, Request, Context
                ),
                Reply
        end,
    #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_sh_r19, Message),
    Wire.

malformed_sh_wire(<<_:8, Rest/binary>>, version) ->
    <<2:8, Rest/binary>>;
malformed_sh_wire(<<Version:8, Length:24, Rest/binary>>, length) ->
    <<Version:8, (Length - 4):24, Rest/binary>>;
malformed_sh_wire(<<Header:20/binary, Code:32, Flags:8, _:24, Rest/binary>>, avp_length) ->
    <<Header/binary, Code:32, Flags:8, 7:24, Rest/binary>>;
malformed_sh_wire(
    <<_:20/binary, _:32, _:8, FirstLength:24, _/binary>> = Wire, grouped_child_length
) ->
    GroupOffset = 20 + ((FirstLength + 3) div 4) * 4,
    <<Prefix:GroupOffset/binary, 260:32, GroupFlags:8, GroupLength:24, ChildCode:32, ChildFlags:8,
        _:24, Rest/binary>> = Wire,
    <<Prefix/binary, 260:32, GroupFlags:8, GroupLength:24, ChildCode:32, ChildFlags:8, 7:24,
        Rest/binary>>.

malformed_header_property() ->
    proper:forall(
        proper_types:integer(0, 19),
        fun(Size) ->
            malformed_s6a_result(binary:copy(<<0>>, Size))
        end
    ).

malformed_group_property() ->
    proper:forall(
        proper_types:tuple([
            proper_types:integer(1, 7),
            proper_types:vector(7, proper_types:integer(0, 255))
        ]),
        fun({Size, Bytes}) ->
            Payload = binary:part(list_to_binary(Bytes), 0, Size),
            malformed_s6a_result(grouped_avp_wire(Payload))
        end
    ).

byte_stream_property() ->
    proper:forall(
        proper_types:vector(64, proper_types:integer(0, 255)),
        fun(Bytes) -> malformed_s6a_result(list_to_binary(Bytes)) end
    ).

enumerated_value_property() ->
    proper:forall(proper_types:integer(2, 16#FFFFFFFF), fun(Value) ->
        Packet = #diameter_packet{
            header = #diameter_header{
                application_id = 16777251,
                cmd_code = 316,
                is_request = true,
                is_proxiable = true
            },
            avps = [
                #diameter_avp{
                    code = 277,
                    type = 'Enumerated',
                    data = <<Value:32>>,
                    value = Value
                }
            ]
        },
        case necto_diameter_s6a_validation:validate(Packet, request) of
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 277}}} ->
                true;
            _ ->
                false
        end
    end).

grouped_avp_wire(Payload) ->
    AvpLength = 8 + byte_size(Payload),
    PaddingLength = (4 - AvpLength rem 4) rem 4,
    MessageLength = 20 + AvpLength + PaddingLength,
    <<
        1:8,
        MessageLength:24,
        316:24,
        16#C0:8,
        16777251:32,
        1:32,
        1:32,
        284:32,
        16#40:8,
        AvpLength:24,
        Payload/binary,
        0:(PaddingLength * 8)
    >>.

malformed_s6a_result(Wire) ->
    case necto_diameter_s6a_validation:validate(#diameter_packet{bin = Wire}, request) of
        {error, #{result_code := Code}} when Code >= 3000, Code =< 5999 ->
            true;
        Other ->
            ct:pal("Unexpected S6a validator result: ~p", [Other]),
            false
    end.

admission(Config, Family) ->
    ct:timetrap({seconds, 600}),
    with_context(context_file(Config), fun(Context) ->
        Property = admission_property(Family, Context),
        Replay = {replay_admission, Family},
        run_property(Property, 100, Replay),
        lists:foreach(
            fun({Tag, _, _}) ->
                check_case(Property, {Tag, 0, false, false}, Replay)
            end,
            maps:get(admission, policy())
        )
    end).

%% Counterexamples are PropEr's outer argument list, not the inner generated tuple.
%% See fixtures/fuzz/README.md for proper:check/3 replay and N11 evidence limits.
replay_peer_file(Counterexample, Directory) ->
    with_context(Directory, fun(Context) ->
        proper:check(peer_property(Context), Counterexample, [verbose])
    end).
replay_sctp_peer_fields(Counterexample, Directory) ->
    with_context(Directory, fun(#{file := File, schema_context := SchemaContext}) ->
        proper:check(sctp_peer_property(File, SchemaContext), Counterexample, [verbose])
    end).
replay_admission(Family, Counterexample, Directory) when
    Family =:= inet; Family =:= inet6
->
    with_context(Directory, fun(Context) ->
        proper:check(admission_property(Family, Context), Counterexample, [verbose])
    end).

peer_property(Context) ->
    Tags = [Tag || {Tag, _} <- maps:get(peer_file, policy())],
    proper:forall(
        proper_types:tuple([
            proper_types:elements(Tags), proper_types:integer(0, 8)
        ]),
        fun(Case) -> guarded(fun() -> peer_trial(Case, Context) end) end
    ).

admission_property(Family, Context) ->
    Tags = [Tag || {Tag, _, _} <- maps:get(admission, policy())],
    proper:forall(
        proper_types:tuple([
            proper_types:elements(Tags),
            proper_types:integer(0, 3),
            proper_types:boolean(),
            proper_types:boolean()
        ]),
        fun(Case) ->
            guarded(fun() -> admission_trial(Family, Case, Context) end)
        end
    ).

guarded(Check) ->
    try
        Check()
    catch
        Class:Reason:Stack ->
            ct:pal("Fuzz assertion ~p:~p at ~p", [Class, Reason, Stack]),
            false
    end.

run_property(Property, Count, Replay) ->
    case proper:quickcheck(Property, [{numtests, Count}, {max_size, 8}]) of
        true ->
            ct:pal("Bounded fuzz passed ~p trials (~p)", [Count, Replay]),
            ok;
        false ->
            Counterexample = proper:counterexample(),
            ct:pal(
                "Minimized counterexample: ~p; replay helper: ~p",
                [Counterexample, Replay]
            ),
            ct:fail({fuzz_counterexample, Replay, Counterexample})
    end.

check_case(Property, Case, Replay) ->
    case proper:check(Property, [Case], [quiet]) of
        true ->
            ok;
        false ->
            ct:pal("Policy fixture counterexample: ~p; replay helper: ~p", [[Case], Replay]),
            ct:fail({fuzz_fixture_counterexample, Replay, [Case]})
    end.

peer_trial({Tag, N}, #{file := File, schema_context := SchemaContext}) ->
    {Bin, Expected} = peer_case(Tag, N),
    exact(Expected, opendsc_config:decode(Bin, SchemaContext)),
    ok = file:write_file(File, Bin),
    ReadExpected =
        case Expected of
            {error, _} = Error ->
                Error;
            {ok, Ps, Ds} ->
                {ok, Ps,
                    Ds ++
                        [#{event => <<"config.peers_loaded">>, loaded => length(Ps), skipped => 0}]}
        end,
    exact(ReadExpected, opendsc_config:read_peers(File, SchemaContext)),
    Diagnostics =
        case ReadExpected of
            {error, Diagnostic} -> [Diagnostic];
            {ok, _, Values} -> Values
        end,
    lists:foreach(
        fun(Diagnostic) ->
            Raw = iolist_to_binary(
                necto_json_formatter:format(
                    #{level => warning, msg => {report, Diagnostic}, meta => #{}}, #{}
                )
            ),
            privacy(Raw),
            Formatted = json:decode(Raw),
            exact(maps:get(event, Diagnostic), maps:get(<<"event">>, Formatted)),
            case maps:find(reason, Diagnostic) of
                {ok, Reason} ->
                    exact(
                        atom_to_binary(Reason),
                        opendsc_log_test_helpers:field(Formatted, <<"reason">>)
                    );
                error ->
                    ok
            end
        end,
        Diagnostics
    ),
    true.

peer_case(Tag, N) ->
    P = peer(?HOST, address(inet)),
    Good = (peer(<<"survivor.example.net">>, address(inet)))#{
        <<"listener_id">> => <<"tcp-secondary">>
    },
    {Tag, Policy} = lists:keyfind(Tag, 1, maps:get(peer_file, policy())),
    case Policy of
        {file_error, Reason} ->
            Bin =
                case Tag of
                    malformed ->
                        <<"{">>;
                    structure ->
                        json:encode(#{
                            <<"schema_version">> => 2,
                            <<"peers">> => #{<<"private">> => nested(N, false)}
                        });
                    duplicate_json_key ->
                        Peers = iolist_to_binary(json:encode([P, Good])),
                        <<"{\"schema_version\":2,\"peers\":false,\"peers\":", Peers/binary, "}">>;
                    top_unknown ->
                        json:encode(#{
                            <<"schema_version">> => 2,
                            <<"peers">> => [P, Good],
                            <<"private">> => nested(N, ?SECRET)
                        })
                end,
            Failure =
                case {Tag, Reason} of
                    {malformed, invalid_json} ->
                        #{field => document, reason => invalid_json};
                    {structure, invalid_structure} ->
                        #{field => document, reason => invalid_structure};
                    {duplicate_json_key, duplicate_key} ->
                        #{field => document, reason => duplicate_key};
                    {top_unknown, unknown_field} ->
                        #{field => document, reason => unknown_field}
                end,
            {Bin, rejection([Failure])};
        {entry_error, Field, Reason} ->
            Bad = bad_entry(Tag, N, P),
            {
                encode([Bad, Good]),
                rejection([
                    #{
                        index => 1,
                        field => Field,
                        reason => Reason
                    }
                ])
            };
        {duplicate, Field, Reason} ->
            Duplicate =
                case Tag of
                    duplicate_id ->
                        P#{
                            <<"listener_id">> => <<"tcp-secondary">>,
                            <<"origin_host">> => <<"different.example.net">>
                        };
                    duplicate_host ->
                        P#{
                            <<"listener_id">> => <<"tcp-secondary">>,
                            <<"id">> => <<"different">>,
                            <<"origin_host">> => string:uppercase(?HOST)
                        }
                end,
            {
                encode([P, Duplicate]),
                rejection([
                    #{index => 2, field => Field, reason => Reason}
                ])
            };
        valid ->
            Valid =
                case Tag of
                    valid_ipv6 ->
                        (outbound(P))#{
                            <<"address">> => <<"::1">>, <<"local_address">> => <<"::1">>
                        };
                    valid_ipv4 ->
                        (outbound(P))#{<<"port">> => 65535};
                    valid_identity ->
                        MaxIdentity = iolist_to_binary(
                            lists:join(
                                <<".">>,
                                lists:duplicate(4, binary:copy(<<"a">>, 63))
                            )
                        ),
                        P#{
                            <<"origin_host">> => lists:nth(
                                1 + N rem 4,
                                [
                                    <<"a">>,
                                    binary:copy(<<"a">>, 63),
                                    MaxIdentity,
                                    <<"Ab-C.example.">>
                                ]
                            )
                        };
                    _ ->
                        P
                end,
            {encode([Valid, Good]), {ok, [normalized(Valid), normalized(Good)], []}}
    end.

rejection(Reasons) ->
    {error, #{
        event => <<"config.diameter_file_invalid">>,
        reason => invalid_structure,
        reasons => Reasons
    }}.

bad_entry(unknown, N, P) ->
    P#{<<"private">> => nested(N, ?SECRET)};
bad_entry(non_object, N, _) ->
    nested(N, null);
bad_entry(missing_id, _, P) ->
    maps:remove(<<"id">>, P);
bad_entry(empty_id, _, P) ->
    P#{<<"id">> => <<>>};
bad_entry(direction, _, P) ->
    P#{<<"direction">> => <<"both">>};
bad_entry(host_empty, _, P) ->
    P#{<<"origin_host">> => <<>>};
bad_entry(host_label, N, P) ->
    P#{<<"origin_host">> => binary:copy(<<"a">>, 64 + N)};
bad_entry(host_length, _, P) ->
    P#{<<"origin_host">> => binary:copy(<<"a.">>, 128)};
bad_entry(realm, _, P) ->
    P#{<<"origin_realm">> => <<"bad_realm">>};
bad_entry(address, _, P) ->
    P#{<<"address">> => <<"not-an-ip">>};
bad_entry(inbound_port, _, P) ->
    P#{<<"port">> => 3868};
bad_entry(inbound_local, _, P) ->
    maps:remove(<<"local_address">>, P);
bad_entry(outbound_port_missing, _, P) ->
    maps:remove(<<"port">>, outbound(P));
bad_entry(outbound_port, N, P) ->
    (outbound(P))#{
        <<"port">> => lists:nth(
            1 + N rem 8,
            [65536, 0, 1.5, <<"3868">>, null, false, [], #{}]
        )
    };
bad_entry(family, _, P) ->
    (outbound(P))#{<<"local_address">> => <<"::1">>}.

normalized(P) ->
    {ok, IP} = inet:parse_address(binary_to_list(maps:get(<<"address">>, P))),
    Direction =
        case maps:get(<<"direction">>, P) of
            <<"inbound">> -> inbound;
            <<"outbound">> -> outbound
        end,
    Base = #{
        id => maps:get(<<"id">>, P),
        enabled => true,
        origin_host => maps:get(<<"origin_host">>, P),
        origin_realm => maps:get(<<"origin_realm">>, P),
        direction => Direction,
        transport => tcp,
        address => IP,
        addresses => [IP]
    },
    WithPort =
        case maps:find(<<"port">>, P) of
            {ok, Port} -> Base#{port => Port};
            error -> Base
        end,
    WithListener =
        case Direction of
            inbound -> WithPort#{listener_id => maps:get(<<"listener_id">>, P)};
            outbound -> WithPort
        end,
    case maps:find(<<"local_address">>, P) of
        {ok, Text} ->
            {ok, Local} = inet:parse_address(binary_to_list(Text)),
            WithListener#{local_address => Local, local_addresses => [Local]};
        error ->
            WithListener
    end.

startup_policy(Config) ->
    with_context(context_file(Config), fun(#{file := File} = Context) ->
        _ = configure(Context, inet, []),
        lists:foreach(
            fun({Bin, DecodeReason, StartupReason}) ->
                ?assertMatch(
                    {error, #{reason := invalid_structure, reasons := [#{reason := DecodeReason}]}},
                    opendsc_config:decode(Bin, maps:get(schema_context, Context))
                ),
                ok = file:write_file(File, Bin),
                ?assertMatch({error, _}, opendsc:start()),
                ?assertEqual(undefined, whereis(opendsc_sup)),
                ?assertEqual(undefined, whereis(opendsc_registry)),
                Diagnostic = event(<<"config.diameter_file_invalid">>),
                exact(
                    atom_to_binary(StartupReason),
                    opendsc_log_test_helpers:field(Diagnostic, <<"reason">>)
                ),
                ?assertNot(maps:is_key(<<"path">>, maps:get(<<"details">>, Diagnostic)))
            end,
            [
                {<<"{">>, invalid_json, invalid_json},
                {<<"{\"schema_version\":2,\"peers\":false}">>, invalid_structure, invalid_primary}
            ]
        ),
        ok = file:delete(File),
        exact(
            {error, #{event => <<"config.diameter_file_read_failed">>, reason => enoent}},
            opendsc_config:read_peers(File, maps:get(schema_context, Context))
        ),
        ok = application:set_env(opendsc, diameter_file, File),
        ?assertMatch({error, _}, opendsc:start()),
        ReadDiagnostic = event(<<"config.diameter_file_read_failed">>),
        exact(
            <<"enoent">>, opendsc_log_test_helpers:field(ReadDiagnostic, <<"reason">>)
        ),
        ?assertNot(maps:is_key(<<"path">>, maps:get(<<"details">>, ReadDiagnostic))),
        true
    end).

admission_trial(Family, {Tag, Shared, Upper, Forged}, Context) ->
    IP = address(Family),
    Target0 = peer(?HOST, IP),
    Target =
        case Tag of
            source -> Target0#{<<"address">> => text(other_address(Family))};
            direction -> outbound(Target0);
            _ -> Target0
        end,
    SurvivorHost = <<"survivor.example.net">>,
    Survivor = peer(SurvivorHost, IP),
    Decoys = [
        peer(iolist_to_binary(["decoy", integer_to_list(N), ".example.net"]), IP)
     || N <- lists:seq(1, Shared)
    ],
    Ports = configure(Context, Family, [Target, Survivor | Decoys]),
    SurvivorPort = maps:get(SurvivorHost, Ports),
    TargetPort =
        case Tag of
            direction -> SurvivorPort;
            _ -> maps:get(?HOST, Ports)
        end,
    try
        ok = opendsc:start(),
        with_socket(Family, SurvivorPort, fun(Healthy) ->
            accept_peer(Healthy, SurvivorHost, ?REALM, IP),
            watchdog(Healthy, SurvivorHost),
            case Tag of
                duplicate ->
                    with_socket(Family, TargetPort, fun(Original) ->
                        accept_peer(Original, ?HOST, ?REALM, IP),
                        attempt(Family, TargetPort, Tag, Upper, Forged),
                        watchdog(Original, ?HOST)
                    end);
                _ ->
                    attempt(Family, TargetPort, Tag, Upper, Forged)
            end,
            watchdog(Healthy, SurvivorHost)
        end),
        true
    after
        ok = opendsc:stop(),
        ?assertEqual(undefined, whereis(opendsc_registry)),
        drain()
    end.

attempt(Family, Port, Tag, Upper, Forged) ->
    {Tag, Expected, Reason} = lists:keyfind(Tag, 1, maps:get(admission, policy())),
    Host0 =
        case Tag of
            host -> <<"wrong.example.net">>;
            _ -> ?HOST
        end,
    Realm0 =
        case Tag of
            realm -> <<"wrong.example.net">>;
            _ -> ?REALM
        end,
    Host = casing(Upper, Host0),
    Realm = casing(Upper, Realm0),
    Claimed =
        case Forged of
            true -> other_address(Family);
            false -> address(Family)
        end,
    drain(),
    with_socket(Family, Port, fun(Socket) ->
        ok = gen_tcp:send(Socket, cer(Host, Realm, Claimed)),
        Observed =
            case opendsc_test_peer:recv(Socket, 2000) of
                {ok, #diameter_packet{msg = CEA}} -> result(CEA);
                {error, closed} -> closed;
                Other -> error({unexpected_cea, Other})
            end,
        exact(Expected, Observed),
        case Expected of
            2001 ->
                _ = event(<<"diameter.peer.up">>),
                watchdog(Socket, Host),
                ?assertEqual([], rejection_logs(drain()));
            _ ->
                assert_socket_closed(Socket),
                Rejected = event(<<"diameter.peer.admission_rejected">>),
                exact(Reason, opendsc_log_test_helpers:field(Rejected, <<"reason">>)),
                exact(Host, opendsc_log_test_helpers:field(Rejected, <<"peer_origin_host">>)),
                exact(Realm, opendsc_log_test_helpers:field(Rejected, <<"peer_origin_realm">>)),
                exact(<<"cer">>, opendsc_log_test_helpers:field(Rejected, <<"identity_source">>)),
                exact(<<"responder">>, opendsc_log_test_helpers:field(Rejected, <<"role">>)),
                exact(
                    text(address(Family)),
                    opendsc_log_test_helpers:field(Rejected, <<"remote_address">>)
                ),
                Logs = drain(),
                ?assertEqual([], [L || #{<<"event">> := <<"diameter.peer.up">>} = L <- Logs])
        end
    end).

accept_peer(Socket, Host, Realm, IP) ->
    ok = gen_tcp:send(Socket, cer(Host, Realm, IP)),
    {ok, #diameter_packet{msg = CEA}} = opendsc_test_peer:recv(Socket, 2000),
    exact(2001, result(CEA)),
    _ = event(<<"diameter.peer.up">>),
    ok.

cer(Host, Realm, IP) ->
    %% Product-Name is allowlisted metadata; put the private marker only in an
    %% optional unknown AVP, which must not escape via raw packet/AVP logging.
    <<Version:8, _Length:24, Rest/binary>> = opendsc_test_peer:cer(Host, Realm, IP),
    Length = 8 + byte_size(?SECRET),
    Padding = ((4 - (Length rem 4)) rem 4) * 8,
    Avp = <<999999:32, 0:8, Length:24, ?SECRET/binary, 0:Padding>>,
    Total = 4 + byte_size(Rest) + byte_size(Avp),
    <<Version:8, Total:24, Rest/binary, Avp/binary>>.

watchdog(Socket, Host) ->
    ok = gen_tcp:send(
        Socket,
        opendsc_test_peer:packet(
            ['DWR', {'Origin-Host', Host}, {'Origin-Realm', ?REALM}]
        )
    ),
    {ok, #diameter_packet{msg = DWA}} = opendsc_test_peer:recv(Socket, 2000),
    exact(2001, result(DWA)).

result(Message) -> diameter_gen_base_rfc6733:'#get-'('Result-Code', Message).
rejection_logs(Logs) ->
    [L || #{<<"event">> := <<"diameter.peer.admission_rejected">>} = L <- Logs].

configure(#{file := File, config_state_dir := StateDir}, Family, Peers) ->
    IP = address(Family),
    %% Unsupported loopback families fail here, never return a successful skip.
    Inbound = [Peer || Peer <- Peers, maps:get(<<"direction">>, Peer) =:= <<"inbound">>],
    EndpointSpecs =
        case Inbound of
            [] ->
                [{undefined, <<"tcp-primary">>}];
            _ ->
                [
                    {
                        Peer,
                        case Index of
                            1 -> <<"tcp-primary">>;
                            _ -> <<"fuzz-", (integer_to_binary(Index))/binary>>
                        end
                    }
                 || {Peer, Index} <- lists:zip(Inbound, lists:seq(1, length(Inbound)))
                ]
        end,
    Endpoints = [
        {Peer, Id, Port}
     || {{Peer, Id}, Port} <- lists:zip(
            EndpointSpecs, free_ports(Family, IP, length(EndpointSpecs))
        )
    ],
    [{_PrimaryPeer, PrimaryId, PrimaryPort} | AdditionalEndpoints] = Endpoints,
    ListenerIds = maps:from_list([
        {maps:get(<<"id">>, Peer), Id}
     || {Peer, Id, _} <- Endpoints, is_map(Peer)
    ]),
    Ports = maps:from_list([
        {maps:get(<<"id">>, Peer), Port}
     || {Peer, _Id, Port} <- Endpoints, is_map(Peer)
    ]),
    ConfiguredPeers = [
        case maps:get(<<"direction">>, Peer) of
            <<"inbound">> ->
                Peer#{<<"listener_id">> => maps:get(maps:get(<<"id">>, Peer), ListenerIds)};
            <<"outbound">> ->
                maps:remove(<<"listener_id">>, Peer)
        end
     || Peer <- Peers
    ],
    TcpListeners = [
        #{id => Id, addresses => [text(IP)], port => Port}
     || {_Peer, Id, Port} <- AdditionalEndpoints
    ],
    ok = file:write_file(File, encode(ConfiguredPeers)),
    ok = file:change_mode(File, 8#600),
    opendsc_config_test_support:install_environment([
        {origin_host, <<"opendsc.example.net">>},
        {origin_realm, ?REALM},
        {listen_address, text(IP)},
        {listen_port, PrimaryPort},
        {tcp_listeners, TcpListeners},
        {diameter_file, File},
        {config_state_dir, StateDir},
        {vendor_id, 10415},
        {tw_ms, 6000},
        {tc_ms, 30000},
        {capx_timeout_ms, 1000},
        {dpa_timeout_ms, 100}
    ]),
    case map_size(Ports) of
        _ -> Ports#{primary_listener => PrimaryId, primary_port => PrimaryPort}
    end.

with_socket(Family, Port, Fun) ->
    {ok, Socket} = gen_tcp:connect(
        address(Family),
        Port,
        [Family, binary, {active, false}],
        1000
    ),
    try
        Fun(Socket)
    after
        gen_tcp:close(Socket)
    end.

with_context(Location, Fun) ->
    ?assertEqual(undefined, whereis(opendsc_sup)),
    ?assertEqual(false, lists:keymember(opendsc, 1, application:which_applications())),
    ?assertMatch({error, _}, logger:get_handler_config(opendsc_fuzz_capture)),
    Snapshot = snapshot(),
    _ = application:load(opendsc),
    Handler = opendsc_fuzz_capture,
    File =
        case Location of
            #{file := Value} -> Value;
            Directory -> new_file(Directory)
        end,
    StateDir = filename:join(
        "/tmp",
        "opendsc-fuzz-state-" ++ integer_to_list(erlang:unique_integer([positive]))
    ),
    ok = file:make_dir(StateDir),
    ok = file:change_mode(StateDir, 8#700),
    ok = logger:add_handler(
        Handler,
        opendsc_capture_handler,
        #{level => all, config => #{owner => self()}}
    ),
    try
        ok = logger:set_primary_config(level, all),
        ok = application:set_env(opendsc, config_state_dir, StateDir),
        SchemaContext = #{
            listener_catalogue => opendsc_config_test_support:catalogue([
                {<<"tcp-primary">>, tcp, [address(inet)], 3868},
                {<<"tcp-secondary">>, tcp, [address(inet)], 3869}
            ]),
            legacy_inbound_listener_map => #{},
            source => seed
        },
        Fun(#{file => File, config_state_dir => StateDir, schema_context => SchemaContext})
    after
        restore(Snapshot),
        delete_file(File),
        ok = file:del_dir_r(StateDir),
        drain()
    end.

snapshot() ->
    #{level := Level} = logger:get_primary_config(),
    #{
        environment => application:get_all_env(opendsc),
        level => Level,
        started => [Name || {Name, _, _} <- application:which_applications()],
        loaded_names => [Name || {Name, _, _} <- application:loaded_applications()],
        loaded => lists:keymember(opendsc, 1, application:loaded_applications())
    }.

restore(#{
    environment := Environment,
    level := Level,
    loaded := Loaded,
    started := Started,
    loaded_names := LoadedNames
}) ->
    ok = opendsc:stop(),
    try
        lists:foreach(
            fun({Key, _}) -> application:unset_env(opendsc, Key) end,
            application:get_all_env(opendsc)
        ),
        lists:foreach(
            fun({Key, Value}) -> application:set_env(opendsc, Key, Value) end,
            Environment
        )
    after
        _ = logger:remove_handler(opendsc_fuzz_capture),
        ok = logger:set_primary_config(level, Level),
        lists:foreach(
            fun(Name) ->
                case lists:member(Name, Started) of
                    true -> ok;
                    false -> application:stop(Name)
                end,
                case lists:member(Name, LoadedNames) of
                    true -> ok;
                    false -> application:unload(Name)
                end
            end,
            [os_mon, sasl, diameter]
        ),
        case Loaded of
            true -> ok;
            false -> application:unload(opendsc)
        end
    end.

event(Name) -> event(Name, erlang:monotonic_time(millisecond) + 2000).
event(Name, Deadline) ->
    Remaining = max(0, Deadline - erlang:monotonic_time(millisecond)),
    receive
        {json_log, Raw} ->
            privacy(Raw),
            case json:decode(Raw) of
                #{<<"event">> := Name} = Log -> Log;
                _ -> event(Name, Deadline)
            end
    after Remaining -> error({event_timeout, Name})
    end.

drain() ->
    receive
        {json_log, Raw} ->
            privacy(Raw),
            [json:decode(Raw) | drain()]
    after 0 -> []
    end.

privacy(Raw) ->
    exact(nomatch, binary:match(Raw, ?SECRET)),
    Log = json:decode(Raw),
    ?assertEqual(
        [],
        maps:keys(
            maps:with(
                [<<"packet">>, <<"payload">>, <<"avps">>, <<"raw">>, <<"entry">>], Log
            )
        )
    ).

policy() ->
    Root = source_root(filename:dirname(code:which(?MODULE)), 12),
    {ok, [Policy]} = file:consult(
        filename:join([Root, "test", "fixtures", "fuzz", "policy.config"])
    ),
    Policy.
source_root(_, 0) ->
    error(fuzz_policy_source_tree_not_found);
source_root(Directory, Attempts) ->
    case
        filelib:is_regular(
            filename:join([Directory, "test", "fixtures", "fuzz", "policy.config"])
        )
    of
        true -> Directory;
        false -> source_root(filename:dirname(Directory), Attempts - 1)
    end.
context_file(Config) -> #{file => proplists:get_value(fuzz_file, Config)}.
new_file_directory() ->
    Directory = filename:join(
        "/tmp",
        "opendsc-fuzz-file-" ++ integer_to_list(erlang:unique_integer([positive]))
    ),
    ok = file:make_dir(Directory),
    ok = file:change_mode(Directory, 8#700),
    Directory.
new_file(Directory) ->
    filename:join(
        Directory,
        "fuzz-" ++
            integer_to_list(erlang:unique_integer([positive])) ++ ".json"
    ).
delete_file(File) ->
    case file:delete(File) of
        ok -> ok;
        {error, enoent} -> ok;
        Error -> error({fuzz_file_cleanup, File, Error})
    end.
exact(Expected, Actual) -> ?assertEqual(Expected, Actual).
assert_socket_closed(Socket) ->
    %% Windows may report enotconn after the peer closes following rejection.
    ?assert(lists:member(gen_tcp:recv(Socket, 0, 2000), [{error, closed}, {error, enotconn}])).
encode(Peers) ->
    iolist_to_binary(json:encode(#{<<"schema_version">> => 2, <<"peers">> => Peers})).
nested(0, Value) -> Value;
nested(N, Value) -> [nested(N - 1, Value)].
casing(true, Value) -> string:uppercase(Value);
casing(false, Value) -> Value.
address(inet) -> {127, 0, 0, 1};
address(inet6) -> {0, 0, 0, 0, 0, 0, 0, 1}.
other_address(inet) -> {127, 0, 0, 2};
other_address(inet6) -> {0, 0, 0, 0, 0, 0, 0, 2}.
text(IP) -> list_to_binary(inet:ntoa(IP)).
peer(Host, IP) ->
    #{
        <<"id">> => Host,
        <<"origin_host">> => Host,
        <<"origin_realm">> => ?REALM,
        <<"direction">> => <<"inbound">>,
        <<"listener_id">> => <<"tcp-primary">>,
        <<"address">> => text(IP),
        <<"local_address">> => text(IP)
    }.
outbound(P) ->
    (maps:remove(<<"listener_id">>, P))#{<<"direction">> => <<"outbound">>, <<"port">> => 1}.
free_ports(Family, IP, Count) ->
    free_ports(Family, IP, Count, []).

free_ports(_Family, _IP, 0, Listeners) ->
    try
        [
            begin
                {ok, {_, Port}} = inet:sockname(Listener),
                Port
            end
         || Listener <- Listeners
        ]
    after
        lists:foreach(fun gen_tcp:close/1, Listeners)
    end;
free_ports(Family, IP, Count, Listeners) ->
    case gen_tcp:listen(0, [Family, {ip, IP}, {active, false}]) of
        {ok, Listener} ->
            free_ports(Family, IP, Count - 1, [Listener | Listeners]);
        {error, Reason} ->
            lists:foreach(fun gen_tcp:close/1, Listeners),
            error({fuzz_listener_port_allocation_failed, Reason})
    end.
