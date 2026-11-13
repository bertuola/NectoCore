#!/usr/bin/env escript
main(Args) ->
    PinPath = pin_path(Args),
    Pins = parse_pins(read_file(PinPath)),
    Expected = maps:get(<<"erlang">>, Pins),
    Path = filename:join([code:root_dir(), "releases",
                          erlang:system_info(otp_release), "OTP_VERSION"]),
    Actual = string:trim(read_file(Path)),
    Mode = mode(),
    case allowed(Expected, Actual, Mode) of
        true ->
            io:format("OpenDSC OTP ~ts (~s; pin ~ts)~n", [Actual, Mode, Expected]);
        false ->
            fail("OTP ~ts does not satisfy ~s mode with pin ~ts from ~ts",
                 [Actual, Mode, Expected, PinPath])
    end.

pin_path([]) ->
    filename:join(filename:dirname(filename:dirname(
        filename:absname(escript:script_name()))), ".tool-versions");
pin_path(["--pin-file", Path]) ->
    Path;
pin_path(_) ->
    fail("Usage: check_otp.escript [--pin-file <path>]", []).

read_file(Path) ->
    case file:read_file(Path) of
        {ok, Content} -> Content;
        {error, Reason} -> fail("Cannot read ~ts: ~ts", [Path, file:format_error(Reason)])
    end.

parse_pins(Content) ->
    Lines = binary:split(Content, <<"\n">>, [global]),
    Pins = lists:foldl(fun parse_line/2, #{}, Lines),
    case lists:sort(maps:keys(Pins)) of
        [<<"elixir">>, <<"erlang">>, <<"rebar">>] -> Pins;
        _ -> fail("Toolchain file requires exact erlang, rebar, and elixir pins", [])
    end.

parse_line(Line, Pins) ->
    Text = hd(binary:split(Line, <<"#">>)),
    case string:lexemes(string:trim(Text), " \t\r") of
        [] -> Pins;
        [Name, Version] when
            Name =:= <<"erlang">>; Name =:= <<"rebar">>; Name =:= <<"elixir">>
        ->
            case maps:is_key(Name, Pins) of
                true -> fail("Duplicate toolchain pin: ~ts", [Name]);
                false -> ok
            end,
            case Name of
                <<"elixir">> ->
                    case re:run(Version, "^1\\.20\\.[0-9]+-otp-29$", [{capture, none}]) of
                        match -> Pins#{Name => Version};
                        nomatch -> fail("Expected an exact Elixir 1.20.x OTP 29 pin; found ~ts", [Version])
                    end;
                _ ->
                    Parts = version(Version),
                    Major = case Name of <<"erlang">> -> 29; <<"rebar">> -> 3 end,
                    case hd(Parts) =:= Major of
                        true -> Pins#{Name => Version};
                        false -> fail("Unsupported ~ts major in ~ts", [Name, Version])
                    end
            end;
        _ -> fail("Malformed or unsupported toolchain entry: ~ts", [Line])
    end.

version(Value) ->
    case re:run(Value, "^[1-9][0-9]*\\.(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)(\\.(0|[1-9][0-9]*))?$",
                [{capture, none}]) of
        match -> [binary_to_integer(N) || N <- binary:split(Value, <<".">>, [global])];
        nomatch -> fail("Expected an exact stable version; found ~ts", [Value])
    end.

mode() ->
    case os:getenv("OPENDSC_OTP_MODE") of
        false -> strict;
        "strict" -> strict;
        "compatibility" -> compatibility;
        Other -> fail("Invalid OPENDSC_OTP_MODE: ~ts", [Other])
    end.

allowed(Expected, Actual, strict) ->
    _ = version(Actual),
    Actual =:= Expected;
allowed(Expected, Actual, compatibility) ->
    ExpectedParts = version(Expected),
    ActualParts = version(Actual),
    hd(ActualParts) =:= 29 andalso pad(ActualParts) >= pad(ExpectedParts).

pad(Parts) ->
    Parts ++ lists:duplicate(4 - length(Parts), 0).

fail(Format, Args) ->
    io:format(standard_error, "Toolchain check failed: " ++ Format ++ "~n", Args),
    halt(1).
