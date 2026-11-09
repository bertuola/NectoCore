#!/usr/bin/env escript
-mode(compile).
-include_lib("kernel/include/file.hrl").

main([Release]) ->
    try
        {ok, _} = application:ensure_all_started(crypto),
        Repository = filename:dirname(filename:dirname(filename:absname(escript:script_name()))),
        Pin = otp_pin(read(filename:join(Repository, ".tool-versions"))),
        Root = code:root_dir(),
        Major = erlang:system_info(otp_release),
        Version = string:trim(read(filename:join([Root, "releases", Major, "OTP_VERSION"]))),
        ensure(Version =:= Pin, "build runtime does not match the exact OTP pin"),
        Erts = erlang:system_info(version),
        [ReleaseErts, _ReleaseVersion] = string:lexemes(
            read(filename:join([Release, "releases", "start_erl.data"])), " \t\r\n"
        ),
        ensure(ReleaseErts =:= list_to_binary(Erts), "release ERTS version differs from build"),
        same_file(
            filename:join([Root, "erts-" ++ Erts, "bin", "beam.smp"]),
            filename:join([Release, "erts-" ++ Erts, "bin", "beam.smp"])
        ),
        OsMon = code:lib_dir(os_mon),
        ensure(is_list(OsMon), "os_mon is unavailable in the build runtime"),
        OsMonDir = filename:basename(OsMon),
        same_file(
            filename:join([OsMon, "priv", "bin", "memsup"]),
            filename:join([Release, "lib", OsMonDir, "priv", "bin", "memsup"])
        ),
        Config = filename:join(Release, "config"),
        ensure_directory(Config),
        Output = filename:join(Config, "otp-version"),
        ensure_regular_or_missing(Output),
        ok = file:write_file(Output, <<Version/binary, "\n">>),
        io:format("Embedded verified OTP ~ts release provenance~n", [Version])
    catch
        Class:Reason ->
            io:format(standard_error, "OTP release provenance failed: ~tp:~tp~n", [Class, Reason]),
            halt(1)
    end;
main(_) ->
    io:format(standard_error, "Usage: embed_otp_provenance.escript <release-root>~n", []),
    halt(2).

otp_pin(Bytes) ->
    case
        re:run(Bytes, "(?m)^erlang ([0-9]+\\.[0-9]+\\.[0-9]+(?:\\.[0-9]+)?)\\r?$", [
            global, {capture, [1], binary}
        ])
    of
        {match, [[Pin]]} -> Pin;
        _ -> error(invalid_otp_pin)
    end.

read(Path) ->
    case file:read_file(Path) of
        {ok, Bytes} -> Bytes;
        {error, Reason} -> error({read_failed, Path, Reason})
    end.

same_file(Source, Bundled) ->
    ensure(
        crypto:hash(sha256, read(Source)) =:= crypto:hash(sha256, read(Bundled)),
        {bundled_file_mismatch, Bundled}
    ).

ensure_directory(Path) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = directory}} -> ok;
        Other -> error({invalid_directory, Path, Other})
    end.

ensure_regular_or_missing(Path) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = regular}} -> ok;
        {error, enoent} -> ok;
        Other -> error({invalid_output, Path, Other})
    end.

ensure(true, _) -> ok;
ensure(false, Reason) -> error(Reason).
