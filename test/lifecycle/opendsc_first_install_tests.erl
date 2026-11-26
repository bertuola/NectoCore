-module(opendsc_first_install_tests).
-moduledoc false.
-include_lib("eunit/include/eunit.hrl").

first_install_test_() ->
    {timeout, 120, fun installer_checks/0}.

installer_checks() ->
    Python = os:find_executable("python3"),
    ?assertNotEqual(false, Python),
    Script = filename:absname("test/installation/first_install_test.py"),
    Ebin = filename:absname(filename:join(code:lib_dir(opendsc), "ebin")),
    Port = open_port(
        {spawn_executable, Python},
        [
            {args, ["-B", Script, "--ebin", Ebin]},
            binary,
            exit_status,
            stderr_to_stdout
        ]
    ),
    try
        {Status, Output} = collect(Port, []),
        ?assertMatch({0, _}, {Status, Output})
    after
        try port_close(Port) of
            _ -> ok
        catch
            error:badarg -> ok
        end
    end.

collect(Port, Acc) ->
    receive
        {Port, {data, Bytes}} ->
            collect(Port, [Bytes | Acc]);
        {Port, {exit_status, Status}} ->
            {Status, iolist_to_binary(lists:reverse(Acc))}
    after 110000 ->
        error(installer_test_timeout)
    end.
