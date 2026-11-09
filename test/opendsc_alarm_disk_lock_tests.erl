-module(opendsc_alarm_disk_lock_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("kernel/include/file.hrl").

linux_lock_file_test_() ->
    case os:type() of
        {unix, linux} -> {timeout, 15, fun lock_file/0};
        _ -> []
    end.

lock_file() ->
    Dir = filename:join(
        "/tmp", "opendsc-disk-lock-test-" ++ integer_to_list(erlang:unique_integer([positive]))
    ),
    ok = file:make_dir(Dir),
    ok = file:change_mode(Dir, 8#700),
    History = filename:join(Dir, "history"),
    try
        {ok, Lock} = opendsc_alarm_disk_lock:prepare(History, code:root_dir()),
        {ok, #file_info{type = regular, mode = Mode, inode = Inode}} = file:read_link_info(Lock),
        ?assertEqual(8#600, Mode band 8#7777),
        ?assertEqual({ok, Lock}, opendsc_alarm_disk_lock:prepare(History, code:root_dir())),
        {ok, #file_info{inode = Inode}} = file:read_link_info(Lock),
        ok = file:change_mode(Lock, 8#644),
        ?assertMatch({error, _}, opendsc_alarm_disk_lock:prepare(History, code:root_dir())),
        ok = file:change_mode(Lock, 8#600),
        ok = file:delete(Lock),
        ok = file:make_symlink(History, Lock),
        ?assertMatch({error, _}, opendsc_alarm_disk_lock:prepare(History, code:root_dir())),
        ok = file:delete(Lock)
    after
        ok = file:del_dir(Dir)
    end.
