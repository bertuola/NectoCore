-module(opendsc_manifest_validation_tests).
-include_lib("eunit/include/eunit.hrl").

manifest_validation_fixture_test() ->
    Valid = os:cmd(
        "escript scripts/check_manifest.escript test/governance/fixtures/manifest/valid"
    ),
    ?assertEqual(
        0,
        element(
            1,
            exec("escript scripts/check_manifest.escript test/governance/fixtures/manifest/valid")
        )
    ),
    ?assertEqual(
        1,
        element(
            1,
            exec("escript scripts/check_manifest.escript test/governance/fixtures/manifest/invalid")
        )
    ),
    ?assertNotEqual(nomatch, string:str(Valid, "Manifest")),
    ok.

exec(Command) ->
    Port = open_port({spawn, Command}, [exit_status, stderr_to_stdout, eof]),
    collect_port(Port, 0, []).

collect_port(Port, Status, Acc) ->
    receive
        {Port, {data, Data}} ->
            collect_port(Port, Status, [Data | Acc]);
        {Port, {exit_status, Status0}} ->
            collect_port(Port, Status0, Acc);
        {Port, eof} ->
            {Status, lists:flatten(lists:reverse(Acc))}
    after 30000 ->
        {124, "timed out"}
    end.
