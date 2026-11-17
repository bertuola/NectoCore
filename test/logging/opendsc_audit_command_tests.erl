-module(opendsc_audit_command_tests).
-include_lib("eunit/include/eunit.hrl").

bounded_command_results_test() ->
    ?assertEqual(
        {ok, <<"fixture\n">>},
        opendsc_audit_command:run_test("/usr/bin/printf", ["fixture\\n"], deadline(1000))
    ),
    ?assertEqual(
        {error, audit_failure},
        opendsc_audit_command:run_test("/usr/bin/false", [], deadline(1000))
    ),
    ?assertEqual(
        {error, audit_timeout},
        opendsc_audit_command:run_test("/usr/bin/sleep", ["0.5"], deadline(100))
    ),
    ?assertEqual(
        {error, audit_timeout},
        opendsc_audit_command:run_test("/usr/bin/true", [], deadline(-1))
    ).

oversized_output_is_not_a_partial_success_test() ->
    ?assertEqual(
        {error, audit_output_too_large},
        opendsc_audit_command:run_test(
            "/usr/bin/head", ["-c", "1048577", "/dev/zero"], deadline(1000)
        )
    ).

invalid_deadlines_and_arguments_test() ->
    lists:foreach(
        fun(Deadline) ->
            ?assertEqual(
                {error, invalid_request},
                opendsc_audit_command:run_test("/usr/bin/true", [], Deadline)
            )
        end,
        [undefined, infinity, deadline(400000)]
    ),
    ?assertEqual(
        {error, invalid_request},
        opendsc_audit_command:query(["--vacuum-size=1"], deadline(1000))
    ).

deadline(Wait) ->
    erlang:monotonic_time(millisecond) + Wait.

query_requires_exact_safe_scope_and_bounds_test() ->
    Args = args(),
    ?assertEqual(
        {error, audit_timeout}, opendsc_audit_command:query(Args, deadline(-1))
    ),
    lists:foreach(
        fun(Bad) ->
            ?assertEqual(
                {error, invalid_request}, opendsc_audit_command:query(Bad, deadline(-1))
            )
        end,
        [
            lists:delete("--no-pager", Args),
            lists:delete("_UID=1000", Args),
            lists:delete(
                "--directory=/var/log/journal/" ++ lists:duplicate(32, $a) ++
                    ".opendsc-audit",
                Args
            ),
            ["_UID=1000" | Args],
            ["--cursor=one", "--after-cursor=two" | Args],
            ["--cursor=" ++ lists:duplicate(4097, $x) | Args],
            ["--lines=+102" | lists:delete("--lines=+2", Args)],
            ["--lines=2" | lists:delete("--lines=+2", Args)],
            ["--vacuum-size=1" | Args],
            ["--output-fields=MESSAGE" | Args],
            ["--namespace=default" | Args],
            ["_UID=01000" | lists:delete("_UID=1000", Args)]
        ]
    ).

malformed_query_options_are_rejected_without_execution_test() ->
    rand:seed(exsplus, {151, 34, 29}),
    Prefixes = [
        "_UID=",
        "_PID=",
        "--directory=",
        "--lines=",
        "--cursor=",
        "--after-cursor=",
        "OPENDSC_AUDIT_EVENT_ID=",
        "OPENDSC_AUDIT_OPERATION_ID="
    ],
    Expired = deadline(-1),
    lists:foreach(
        fun(_) ->
            Prefix = lists:nth(rand:uniform(length(Prefixes)), Prefixes),
            Raw = [rand:uniform(256) - 1 || _ <- lists:seq(1, rand:uniform(64))],
            Base = [Arg || Arg <- args(), not lists:prefix(Prefix, Arg)],
            Result = opendsc_audit_command:query([Prefix ++ Raw | Base], Expired),
            ?assert(lists:member(Result, [{error, invalid_request}, {error, audit_timeout}]))
        end,
        lists:seq(1, 1000)
    ).

args() ->
    [
        "--quiet",
        "--no-pager",
        "--all",
        "--output=json",
        "--output-fields=MESSAGE,__CURSOR,_UID,_PID,_SYSTEMD_UNIT,"
        "OPENDSC_AUDIT_EVENT_ID,OPENDSC_AUDIT_OPERATION_ID",
        "--directory=/var/log/journal/" ++ lists:duplicate(32, $a) ++ ".opendsc-audit",
        "_UID=1000",
        "_SYSTEMD_UNIT=opendsc.service",
        "SYSLOG_IDENTIFIER=opendsc-audit",
        "--lines=+2"
    ].
