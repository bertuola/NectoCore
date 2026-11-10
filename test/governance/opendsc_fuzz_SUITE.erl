-module(opendsc_fuzz_SUITE).
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").
-export([
    all/0,
    suite/0,
    oracle_negative_controls/1,
    peer_file/1,
    admission_ipv4/1,
    admission_ipv6/1,
    startup_policy/1
]).
-export([init_per_testcase/2, end_per_testcase/2]).
-export([replay_peer_file/2, replay_admission/3]).

-define(SECRET, <<"synthetic-fuzz-private-payload">>).
-define(HOST, <<"target.example.net">>).
-define(REALM, <<"example.net">>).

suite() -> [{timetrap, {seconds, 120}}].
all() ->
    [
        oracle_negative_controls,
        startup_policy,
        peer_file,
        admission_ipv4,
        admission_ipv6
    ].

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
    File = new_file(priv(Config)),
    [{f5_ct_service, Context}, {fuzz_snapshot, Snapshot}, {fuzz_file, File} | Config].

end_per_testcase(_, Config) ->
    %% CT invokes this in a fresh process even if the testcase hit its timetrap.
    restore(proplists:get_value(fuzz_snapshot, Config)),
    delete_file(proplists:get_value(fuzz_file, Config)),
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

admission_ipv4(Config) -> admission(Config, inet).
admission_ipv6(Config) -> admission(Config, inet6).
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

peer_trial({Tag, N}, #{file := File}) ->
    {Bin, Expected} = peer_case(Tag, N),
    exact(Expected, opendsc_config:decode(Bin)),
    ok = file:write_file(File, Bin),
    ReadExpected =
        case Expected of
            {error, D} ->
                {error, D#{path => File}};
            {ok, Ps, Ds} ->
                {ok, Ps,
                    Ds ++
                        [
                            #{
                                event => <<"config.peers_loaded">>,
                                path => File,
                                loaded => length(Ps),
                                skipped => length(Ds)
                            }
                        ]}
        end,
    exact(ReadExpected, opendsc_config:read_peers(File)),
    Diagnostics =
        case ReadExpected of
            {error, Diagnostic} -> [Diagnostic];
            {ok, _, Values} -> Values
        end,
    lists:foreach(
        fun(Diagnostic) ->
            Raw = iolist_to_binary(
                opendsc_json_formatter:format(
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
    Good = peer(<<"survivor.example.net">>, address(inet)),
    ExpectedGood = normalized(Good),
    {Tag, Policy} = lists:keyfind(Tag, 1, maps:get(peer_file, policy())),
    case Policy of
        {file_error, Reason} ->
            Bin =
                case Tag of
                    malformed ->
                        Invalid = lists:nth(1 + N rem 5, [
                            <<"{">>,
                            <<255>>,
                            <<"{} trailing">>,
                            <<"{\"peers\":[">>,
                            <<"\"unterminated">>
                        ]),
                        <<(binary:copy(<<" ">>, N * 4))/binary, Invalid/binary>>;
                    structure ->
                        json:encode(#{<<"peers">> => #{<<"private">> => nested(N, false)}});
                    duplicate_json_key ->
                        Peers = iolist_to_binary(json:encode([P, Good])),
                        <<"{\"peers\":false,\"peers\":", Peers/binary, "}">>
                end,
            {Bin, {error, #{event => <<"config.peers_file_invalid">>, reason => Reason}}};
        {entry_error, Field, Reason} ->
            Bad = bad_entry(Tag, N, P),
            Diagnostic = (expected_context(Tag, Bad))#{
                event => <<"config.peer_invalid">>,
                index => 1,
                field => Field,
                reason => Reason
            },
            {encode([Bad, P, Good]), {ok, [normalized(P), ExpectedGood], [Diagnostic]}};
        {duplicate, Field, Reason} ->
            Duplicate =
                case Tag of
                    duplicate_id ->
                        P#{<<"origin_host">> => <<"different.example.net">>};
                    duplicate_host ->
                        P#{
                            <<"id">> => <<"different">>,
                            <<"origin_host">> => string:uppercase(?HOST)
                        }
                end,
            Diagnostic = (context(Duplicate))#{
                event => <<"config.peer_invalid">>,
                index => 2,
                field => Field,
                reason => Reason
            },
            {encode([P, Duplicate, Good]), {ok, [normalized(P), ExpectedGood], [Diagnostic]}};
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
            Bin =
                case Tag of
                    top_unknown ->
                        json:encode(#{
                            <<"peers">> => [Valid, Good],
                            <<"private">> => nested(N, ?SECRET)
                        });
                    duplicate_json_key ->
                        Peers = iolist_to_binary(json:encode([Valid, Good])),
                        <<"{\"peers\":false,\"peers\":", Peers/binary, "}">>;
                    _ ->
                        encode([Valid, Good])
                end,
            {Bin, {ok, [normalized(Valid), ExpectedGood], []}}
    end.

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

expected_context(non_object, _) ->
    #{};
expected_context(Tag, P) ->
    Omit =
        case Tag of
            missing_id -> [peer_id];
            empty_id -> [peer_id];
            direction -> [direction, role];
            host_empty -> [configured_origin_host];
            host_label -> [configured_origin_host];
            host_length -> [configured_origin_host];
            realm -> [configured_origin_realm];
            address -> [remote_address];
            outbound_port -> [remote_port];
            _ -> []
        end,
    maps:without(Omit, context(P)).

context(P) ->
    Base = #{identity_source => configuration},
    Fields = [
        {<<"id">>, peer_id},
        {<<"origin_host">>, configured_origin_host},
        {<<"origin_realm">>, configured_origin_realm},
        {<<"address">>, remote_address},
        {<<"port">>, remote_port},
        {<<"local_address">>, local_address}
    ],
    WithFields = lists:foldl(
        fun({From, To}, Acc) ->
            case maps:find(From, P) of
                error ->
                    Acc;
                {ok, Value} when To =:= remote_address; To =:= local_address ->
                    case inet:parse_address(binary_to_list(Value)) of
                        {ok, IP} -> Acc#{To => IP};
                        _ -> Acc
                    end;
                {ok, Value} ->
                    Acc#{To => Value}
            end
        end,
        Base,
        Fields
    ),
    case maps:get(<<"direction">>, P, undefined) of
        <<"inbound">> -> WithFields#{role => responder, direction => inbound};
        <<"outbound">> -> WithFields#{role => initiator, direction => outbound};
        _ -> WithFields
    end.

normalized(P) ->
    {ok, IP} = inet:parse_address(binary_to_list(maps:get(<<"address">>, P))),
    Direction =
        case maps:get(<<"direction">>, P) of
            <<"inbound">> -> inbound;
            <<"outbound">> -> outbound
        end,
    Base = #{
        id => maps:get(<<"id">>, P),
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
    case maps:find(<<"local_address">>, P) of
        {ok, Text} ->
            {ok, Local} = inet:parse_address(binary_to_list(Text)),
            WithPort#{local_address => Local, local_addresses => [Local]};
        error ->
            WithPort
    end.

startup_policy(Config) ->
    with_context(context_file(Config), fun(#{file := File} = Context) ->
        configure(Context, inet, []),
        lists:foreach(
            fun({Bin, Reason}) ->
                ok = file:write_file(File, Bin),
                ?assertMatch({error, _}, opendsc:start()),
                ?assertEqual(undefined, whereis(opendsc_sup)),
                ?assertEqual(undefined, whereis(opendsc_registry)),
                Diagnostic = event(<<"config.peers_file_invalid">>),
                exact(
                    atom_to_binary(Reason), opendsc_log_test_helpers:field(Diagnostic, <<"reason">>)
                ),
                exact(
                    unicode:characters_to_binary(File),
                    opendsc_log_test_helpers:field(Diagnostic, <<"path">>)
                )
            end,
            [{<<"{">>, invalid_json}, {<<"{\"peers\":false}">>, invalid_structure}]
        ),
        ok = file:delete(File),
        exact(
            {ok, [], [#{event => <<"config.peers_file_missing">>, path => File}]},
            opendsc_config:read_peers(File)
        ),
        ok = opendsc:start(),
        _ = event(<<"config.peers_file_missing">>),
        ok = opendsc:stop(),
        %% Windows may report eacces rather than eisdir for a directory read.
        {error, #{
            event := <<"config.peers_file_read_failed">>,
            path := Directory,
            reason := ReadReason
        }} =
            opendsc_config:read_peers(priv(Config)),
        exact(priv(Config), Directory),
        ?assert(lists:member(ReadReason, [eisdir, eacces])),
        ok = application:set_env(opendsc, peers_file, Directory),
        ?assertMatch({error, _}, opendsc:start()),
        ReadDiagnostic = event(<<"config.peers_file_read_failed">>),
        exact(
            atom_to_binary(ReadReason), opendsc_log_test_helpers:field(ReadDiagnostic, <<"reason">>)
        ),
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
    Port = configure(Context, Family, [Target, Survivor | Decoys]),
    try
        ok = opendsc:start(),
        with_socket(Family, Port, fun(Healthy) ->
            accept_peer(Healthy, SurvivorHost, ?REALM, IP),
            watchdog(Healthy, SurvivorHost),
            case Tag of
                duplicate ->
                    with_socket(Family, Port, fun(Original) ->
                        accept_peer(Original, ?HOST, ?REALM, IP),
                        attempt(Family, Port, Tag, Upper, Forged),
                        watchdog(Original, ?HOST)
                    end);
                _ ->
                    attempt(Family, Port, Tag, Upper, Forged)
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

configure(#{file := File}, Family, Peers) ->
    IP = address(Family),
    %% Unsupported loopback families fail here, never return a successful skip.
    {ok, Listener} = gen_tcp:listen(0, [Family, {ip, IP}, {active, false}]),
    Port =
        try
            {ok, {_, Value}} = inet:sockname(Listener),
            Value
        after
            gen_tcp:close(Listener)
        end,
    ok = file:write_file(File, encode(Peers)),
    lists:foreach(
        fun({Key, Value}) ->
            ok = application:set_env(opendsc, Key, Value)
        end,
        [
            {origin_host, <<"opendsc.example.net">>},
            {origin_realm, ?REALM},
            {listen_address, text(IP)},
            {listen_port, Port},
            {peers_file, File},
            {vendor_id, 10415},
            {tw_ms, 6000},
            {tc_ms, 30000},
            {capx_timeout_ms, 1000},
            {dpa_timeout_ms, 100}
        ]
    ),
    Port.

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
    ok = logger:add_handler(
        Handler,
        opendsc_capture_handler,
        #{level => all, config => #{owner => self()}}
    ),
    try
        ok = logger:set_primary_config(level, all),
        Fun(#{file => File})
    after
        restore(Snapshot),
        delete_file(File),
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
priv(Config) -> proplists:get_value(priv_dir, Config).
context_file(Config) -> #{file => proplists:get_value(fuzz_file, Config)}.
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
encode(Peers) -> iolist_to_binary(json:encode(#{<<"peers">> => Peers})).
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
        <<"address">> => text(IP),
        <<"local_address">> => text(IP)
    }.
outbound(P) -> P#{<<"direction">> => <<"outbound">>, <<"port">> => 1}.
