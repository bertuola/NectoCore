#!/usr/bin/env escript
%%! +S 2:2 -noshell
-mode(compile).

main(["retention", Ebin, Phase]) ->
    true = code:add_patha(Ebin),
    Deadline = erlang:monotonic_time(millisecond) + 5000,
    Path = "/tmp/f15-audit-retention-cursor",
    case Phase of
        "before" ->
            {ok, #{items := [_], next_cursor := Cursor}} =
                opendsc_audit_handler:history(#{limit => 1}, Deadline),
            true = is_binary(Cursor),
            ok = file:write_file(Path, Cursor),
            ok = file:change_mode(Path, 8#600);
        "after" ->
            {ok, Cursor} = file:read_file(Path),
            {error, invalid_request} =
                opendsc_audit_handler:history(#{limit => 1, cursor => Cursor}, Deadline),
            {ok, #{items := [], next_cursor := null}} =
                opendsc_audit_handler:history(#{}, Deadline)
    end;
main(["check-store", Ebin, Expected]) ->
    true = code:add_patha(Ebin),
    {ok, MachineBytes} = file:read_file("/etc/machine-id"),
    Directory =
        "/var/log/journal/" ++ string:trim(binary_to_list(MachineBytes)) ++
            ".opendsc-audit",
    Args = [
        "--quiet",
        "--no-pager",
        "--all",
        "--output=json",
        "--output-fields=MESSAGE,__CURSOR,_UID,_PID,_SYSTEMD_UNIT,"
        "OPENDSC_AUDIT_EVENT_ID,OPENDSC_AUDIT_OPERATION_ID",
        "--directory=" ++ Directory,
        "_UID=1000",
        "_SYSTEMD_UNIT=opendsc.service",
        "SYSLOG_IDENTIFIER=opendsc-audit",
        "--lines=+1"
    ],
    Result = opendsc_audit_command:query(Args, erlang:monotonic_time(millisecond) + 3000),
    case Expected of
        "healthy" -> {ok, _} = Result;
        "unavailable" -> {error, audit_failure} = Result
    end;
main([Ebin, OperationId]) ->
    true = code:add_patha(Ebin),
    ok = opendsc_log:configure(),
    {ok, #{uid := 1000, pid := Pid}} = opendsc_alarm_disk_ipc:self_credentials(),
    Sender = #{uid => 1000, pid => Pid, unit => <<"opendsc.service">>},
    {ok, MachineBytes} = file:read_file("/etc/machine-id"),
    Machine = string:trim(binary_to_list(MachineBytes)),
    true = length(Machine) =:= 32 andalso lists:all(fun hex/1, Machine),
    Directory = "/var/log/journal/" ++ Machine ++ ".opendsc-audit",
    Deadline = erlang:monotonic_time(millisecond) + 5000,
    Events = events(list_to_binary(OperationId)),
    {ok, Socket} = socket:open(local, dgram, default),
    try
        lists:foreach(
            fun({_Id, Packet, _Message}) ->
                ok = socket:sendto(
                    Socket,
                    Packet,
                    #{family => local, path => "/run/systemd/journal.opendsc-audit/socket"},
                    [],
                    budget(Deadline)
                )
            end,
            Events
        )
    after
        ok = socket:close(Socket)
    end,
    Args = [
        "--quiet",
        "--no-pager",
        "--all",
        "--output=json",
        "--output-fields=MESSAGE,__CURSOR,_UID,_PID,_SYSTEMD_UNIT,"
        "OPENDSC_AUDIT_EVENT_ID,OPENDSC_AUDIT_OPERATION_ID",
        "--directory=" ++ Directory,
        "_UID=1000",
        "_PID=" ++ integer_to_list(Pid),
        "_SYSTEMD_UNIT=opendsc.service",
        "SYSLOG_IDENTIFIER=opendsc-audit",
        "OPENDSC_AUDIT_OPERATION_ID=" ++ OperationId
    ],
    [{FirstId, _, _}, {SecondId, _, _}, {LastId, _, LastMessage}] = Events,
    Received = await_receipt(Args, Sender, LastId, LastMessage, Deadline),
    3 = length(Received),
    ok = opendsc_audit_sync:sync(Deadline),
    [First, Second] = query(Args ++ ["--lines=+2"], Sender, Deadline),
    {ok, #{event_id := FirstId}, _} = First,
    {ok, #{event_id := SecondId}, SecondCursor} = Second,
    [{ok, #{event_id := LastId}, _}] = query(
        Args ++ ["--after-cursor=" ++ binary_to_list(SecondCursor), "--lines=+2"],
        Sender,
        Deadline
    ),
    [{ok, #{event_id := SecondId}, SecondCursor}] = query(
        Args ++ ["--cursor=" ++ binary_to_list(SecondCursor), "--lines=+1"],
        Sender,
        Deadline
    ),
    check_owner(Deadline),
    with_configuration(fun() -> check_supervision(Deadline) end),
    check_request_reconciliation(Deadline),
    io:format(
        "PASS: native envelope, trusted receipt, persistent query, pagination, handler, sync client and supervised audit owner.~n"
    );
main(_) ->
    io:format(standard_error, "usage: audit_client.escript EBIN OPERATION_ID~n", []),
    halt(2).

check_request_reconciliation(Deadline) ->
    Writes = atomics:new(1, []),
    Effects = atomics:new(1, []),
    Write = fun(Name, Fields, WriteDeadline) ->
        case Name =:= <<"audit.outcome">> andalso atomics:add_get(Writes, 1, 1) =:= 1 of
            true -> {error, audit_failure};
            false -> opendsc_audit_handler:write(Name, Fields, WriteDeadline)
        end
    end,
    {ok, Owner} = opendsc_audit:start_link(#{
        write => Write, recover => fun opendsc_audit_handler:recover/1
    }),
    Context = #{
        actor_id => <<"fixture-administrator">>,
        actor_role => administrator,
        operation => <<"addPeer">>,
        version => 1
    },
    try
        {error, #{reason := uncertain, operation_id := Id}} = opendsc_audit:execute(
            Context,
            fun() ->
                atomics:add(Effects, 1, 1),
                {changed, success, 2}
            end,
            min(1000, budget(Deadline))
        ),
        {audited, {ok, #{items := History}}, _} = opendsc_audit:execute(
            Context#{operation => <<"listAuditHistory">>},
            fun() ->
                {ok, _} =
                    Result = opendsc:audit_history(#{
                        timeout => min(1000, budget(Deadline))
                    }),
                {Result, success, 2}
            end,
            min(1000, budget(Deadline))
        ),
        [#{result := <<"uncertain">>}] = [
            Record
         || #{operation_id := Operation, stage := <<"reconciliation">>} = Record <- History,
            Operation =:= Id
        ],
        1 = atomics:get(Effects, 1)
    after
        gen_server:stop(Owner)
    end.

check_owner(Deadline) ->
    Write = fun opendsc_audit_handler:write/3,
    Recover = fun opendsc_audit_handler:recover/1,
    {ok, Owner} = opendsc_audit:start_link(#{write => Write, recover => Recover}),
    try
        Count = atomics:new(1, []),
        Context = #{
            actor_id => <<"fixture-administrator">>,
            actor_role => administrator,
            operation => <<"addPeer">>,
            version => 1
        },
        {audited, native_effect_verified, _} = opendsc_audit:execute(
            Context,
            fun() ->
                atomics:add(Count, 1, 1),
                {native_effect_verified, success, 1}
            end,
            min(1000, budget(Deadline))
        ),
        1 = atomics:get(Count, 1),
        {audited, {ok, #{items := History}}, _} = opendsc_audit:execute(
            Context#{operation => <<"listAuditHistory">>},
            fun() ->
                {ok, _} =
                    Result = opendsc:audit_history(#{
                        timeout => min(1000, budget(Deadline))
                    }),
                {Result, success, 1}
            end,
            min(1000, budget(Deadline))
        ),
        7 = length(History)
    after
        gen_server:stop(Owner)
    end,
    {ok, Restarted} = opendsc_audit:start_link(#{write => Write, recover => Recover}),
    try
        {ok, #{items := Views, next_cursor := null}} =
            opendsc:audit_history(#{timeout => min(5000, budget(Deadline))}),
        8 = length(Views),
        {ok, #{next_cursor := Cursor}} =
            opendsc:audit_history(#{limit => 2, timeout => min(5000, budget(Deadline))}),
        true = is_binary(Cursor),
        {ok, #{items := Rest, next_cursor := null}} =
            opendsc:audit_history(#{
                limit => 100, cursor => Cursor, timeout => min(5000, budget(Deadline))
            }),
        6 = length(Rest)
    after
        gen_server:stop(Restarted)
    end,
    check_logger(Deadline).

check_logger(Deadline) ->
    ok = logger:add_handler(opendsc_audit_fixture, opendsc_audit_handler, #{
        level => notice, config => #{}, formatter => {opendsc_json_formatter, #{}}
    }),
    try
        Id = binary:encode_hex(crypto:strong_rand_bytes(16), lowercase),
        logger:notice(
            opendsc_log:event(<<"audit.outcome">>, #{
                actor_id => <<"fixture-administrator">>,
                actor_role => administrator,
                operation => <<"addPeer">>,
                result => denied,
                version => 1,
                event_id => Id,
                operation_id => Id
            })
        ),
        logger:notice(opendsc_log:event(<<"node.ready">>, #{})),
        {ok, #{items := Views, next_cursor := null}} =
            opendsc_audit_handler:history(#{}, Deadline),
        9 = length(Views),
        [#{result := <<"denied">>}] =
            [View || #{event_id := EventId} = View <- Views, EventId =:= Id]
    after
        ok = logger:remove_handler(opendsc_audit_fixture)
    end.

check_supervision(Deadline) ->
    PreviousHandler = logger:get_handler_config(opendsc_audit),
    {ok, Sup} = opendsc_audit_sup:start_link(),
    try
        [] = supervisor:which_children(Sup),
        {ok, Owner} = opendsc_audit_sup:activate(),
        {ok, 3500} = opendsc_audit:timeout(),
        {ok, Owner} = opendsc_audit_sup:activate(),
        Ref = monitor(process, Owner),
        exit(Owner, kill),
        receive
            {'DOWN', Ref, process, Owner, killed} -> ok
        after 1000 -> erlang:error(supervised_owner_did_not_stop)
        end,
        _ = await_supervised_owner(Sup, Owner, Deadline),
        {ok, 3500} = opendsc_audit:timeout(),
        {ok, #{items := Views, next_cursor := null}} = opendsc:audit_history(#{
            timeout => min(1000, budget(Deadline))
        }),
        9 = length(Views)
    after
        unlink(Sup),
        RefSup = monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', RefSup, process, Sup, shutdown} -> ok
        after 1000 -> erlang:error(audit_supervisor_did_not_stop)
        end,
        ok = opendsc_audit_handler:restore(PreviousHandler)
    end.

with_configuration(Check) ->
    Suffix = binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(8), lowercase)),
    Directory = filename:join("/tmp", "f15-audit-config-" ++ Suffix),
    ok = file:make_dir(Directory),
    try
        ok = file:change_mode(Directory, 8#700),
        State = filename:join(Directory, "state"),
        Release = filename:join(Directory, "release"),
        Primary = filename:join(Directory, "diameter.json"),
        ok = file:make_dir(State),
        ok = file:change_mode(State, 8#700),
        ok = file:make_dir(Release),
        ok = file:write_file(Primary, <<"{\"peers\":[]}">>),
        ok = file:change_mode(Primary, 8#600),
        {ok, Bootstrap} = opendsc_config:bootstrap(#{
            origin_host => <<"fixture.example.net">>,
            origin_realm => <<"example.net">>,
            listen_address => <<"127.0.0.1">>,
            diameter_file => Primary,
            config_state_dir => State,
            audit_timeout_ms => 3500
        }),
        {ok, Store} = opendsc_config_store:prepare(#{
            diameter_file => Primary, config_state_dir => State, release_root => Release
        }),
        {ok, Authority} = opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store}),
        try
            Check()
        after
            ok = gen_server:stop(Authority)
        end
    after
        ok = file:del_dir_r(Directory)
    end.

await_supervised_owner(Sup, Previous, Deadline) ->
    case supervisor:which_children(Sup) of
        [{audit, Pid, worker, [opendsc_audit]}] when is_pid(Pid), Pid =/= Previous ->
            Pid;
        _ ->
            receive
            after min(10, budget(Deadline)) -> ok
            end,
            await_supervised_owner(Sup, Previous, Deadline)
    end.

events(OperationId) ->
    Prefix = binary:part(OperationId, 0, 30),
    [
        begin
            Id = <<Prefix/binary, "0", Digit>>,
            Fields = #{
                actor_id => <<"fixture-administrator">>,
                actor_role => administrator,
                operation => <<"addPeer">>,
                result => pending,
                version => 1,
                event_id => Id,
                operation_id => OperationId
            },
            {ok, Packet, Message} = opendsc_audit_codec:encode(
                <<"audit.intent">>, Fields, erlang:system_time(microsecond)
            ),
            {Id, Packet, Message}
        end
     || Digit <- "123"
    ].

await_receipt(Args, Sender, LastId, LastMessage, Deadline) ->
    Lines = query_lines(Args ++ ["--lines=+4"], Deadline),
    Records = [opendsc_audit_codec:decode_journal(Line, Sender) || Line <- Lines],
    true = lists:all(
        fun
            ({ok, _, _}) -> true;
            (_) -> false
        end,
        Records
    ),
    case
        [
            Line
         || {Line, {ok, #{event_id := Id}, _}} <- lists:zip(Lines, Records), Id =:= LastId
        ]
    of
        [LastLine] ->
            {ok, #{event_id := LastId}, _} = opendsc_audit_codec:receipt(
                LastLine, Sender, LastMessage
            ),
            Records;
        [] ->
            receive
            after min(25, budget(Deadline)) -> ok
            end,
            await_receipt(Args, Sender, LastId, LastMessage, Deadline)
    end.

query(Args, Sender, Deadline) ->
    [opendsc_audit_codec:decode_journal(Line, Sender) || Line <- query_lines(Args, Deadline)].

query_lines(Args, Deadline) ->
    {ok, Bytes} = opendsc_audit_command:query(Args, Deadline),
    [Line || Line <- binary:split(Bytes, <<"\n">>, [global]), Line =/= <<>>].

budget(Deadline) ->
    case Deadline - erlang:monotonic_time(millisecond) of
        Wait when Wait > 0 -> Wait;
        _ -> erlang:error(query_timeout)
    end.

hex(Char) ->
    (Char >= $0 andalso Char =< $9) orelse (Char >= $a andalso Char =< $f).
