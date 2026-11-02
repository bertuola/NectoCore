#!/usr/bin/env escript
main(_) ->
    Path = filename:join([code:root_dir(), "releases",
                          erlang:system_info(otp_release), "OTP_VERSION"]),
    case file:read_file(Path) of
        {ok, Version} ->
            case string:trim(Version) of
                <<"29.1.2">> -> ok;
                Other ->
                    io:format(standard_error,
                              "OpenDSC requires OTP 29.1.2; found ~ts~n", [Other]),
                    halt(1)
            end;
        {error, Reason} ->
            io:format(standard_error, "Cannot verify OTP version: ~p~n", [Reason]),
            halt(1)
    end.
