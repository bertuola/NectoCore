-module(opendsc_audit_store_tests).
-include_lib("eunit/include/eunit.hrl").

store_requires_readable_protected_journals_test() ->
    with_store(fun(Directory, Path, Uid) ->
        ?assertEqual(ok, check(Directory, Uid)),
        ok = file:change_mode(Path, 8#660),
        ?assertEqual({error, audit_failure}, check(Directory, Uid)),
        ok = file:change_mode(Path, 8#644),
        ?assertEqual({error, audit_failure}, check(Directory, Uid)),
        ok = file:change_mode(Path, 8#600),
        ?assertEqual({error, audit_failure}, check(Directory, Uid + 1)),
        ok = file:change_mode(Path, 8#000),
        ?assertEqual({error, audit_failure}, check(Directory, Uid)),
        ok = file:change_mode(Path, 8#600),
        ok = file:delete(Path),
        ?assertEqual({error, audit_failure}, check(Directory, Uid))
    end).

store_rejects_bad_headers_links_and_writable_directories_test() ->
    with_store(fun(Directory, Path, Uid) ->
        ok = file:write_file(Path, <<"not-a-journal">>),
        ?assertEqual({error, audit_failure}, check(Directory, Uid)),
        ok = file:write_file(Path, <<"LPKSHHRH">>),
        ok = file:make_link(Path, Path ++ ".journal"),
        try
            ?assertEqual({error, audit_failure}, check(Directory, Uid))
        after
            ok = file:delete(Path ++ ".journal")
        end,
        ok = file:delete(Path),
        ok = file:make_symlink("missing-file", Path),
        ?assertEqual({error, audit_failure}, check(Directory, Uid)),
        ok = file:delete(Path),
        ok = file:write_file(Path, <<"LPKSHHRH">>),
        ok = file:change_mode(Path, 8#600),
        ok = file:change_mode(Directory, 8#770),
        ?assertEqual({error, audit_failure}, check(Directory, Uid)),
        ok = file:change_mode(Directory, 8#700)
    end).

with_store(Test) ->
    Directory = filename:absname(
        filename:join(
            "/tmp", "opendsc-audit-store-" ++ integer_to_list(erlang:unique_integer([positive]))
        )
    ),
    Path = filename:join(Directory, "system.journal"),
    {ok, #{uid := Uid}} = opendsc_alarm_disk_ipc:self_credentials(),
    ok = file:make_dir(Directory),
    ok = file:change_mode(Directory, 8#700),
    ok = file:write_file(Path, <<"LPKSHHRH">>),
    ok = file:change_mode(Path, 8#600),
    try
        Test(Directory, Path, Uid)
    after
        file:change_mode(Path, 8#600),
        file:delete(Path),
        file:del_dir(Directory)
    end.

check(Directory, Uid) ->
    opendsc_audit_command:check_store_test(Directory, Uid).
