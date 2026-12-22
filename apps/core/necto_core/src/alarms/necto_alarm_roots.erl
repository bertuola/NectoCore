-module(necto_alarm_roots).
-moduledoc <<
    "Derive the application and OTP trees that must not contain alarm history.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. Runtime paths come from the code server.\n"
>>.
-export([protected/0, validate_history/1]).
-ifdef(TEST).
-export([derive_test/2, protected_test/3, validate_history_test/2, validate_test/2]).
-endif.

-doc "Find the protected OTP and application roots; reject an unverified development tree. Introduced in F5 (unreleased).".
-spec protected() -> {ok, [file:filename_all()]} | {error, atom()}.
protected() ->
    protected_for(os:type(), fun code:lib_dir/1, fun code:root_dir/0).

protected_for({unix, linux}, LibDir, RootDir) ->
    case LibDir(opendsc) of
        {error, _} -> {error, application_root_unverified};
        App -> derive(RootDir(), App)
    end;
protected_for(_, _, _) ->
    {error, unsupported_platform}.

-doc "Validate a history path against every protected tree and return the OTP root for continued checks. Introduced in F5 (unreleased).".
-spec validate_history(term()) -> {ok, file:filename_all()} | {error, term()}.
validate_history(History) ->
    validate_with_roots(History, protected()).

validate_with_roots(History, {ok, [Primary | _] = Roots}) ->
    case validate_all(History, Roots) of
        ok -> {ok, Primary};
        {error, _} = Error -> Error
    end;
validate_with_roots(_, {error, _} = Error) ->
    Error.

-ifdef(TEST).
-doc "Resolve protected roots through injected platform/path functions in test builds. Introduced in F5 (unreleased).".
protected_test(Platform, App, Otp) ->
    protected_for(Platform, fun(_) -> App end, fun() -> Otp end).
-doc "Validate a history path against an injected protected-root result in test builds. Introduced in F5 (unreleased).".
validate_history_test(History, Protected) ->
    validate_with_roots(History, Protected).
-doc "Derive roots from injected runtime paths in test builds. Introduced in F5 (unreleased).".
derive_test(Otp, App) -> derive(Otp, App).
-doc "Validate a history path against injected protected roots in test builds. Introduced in F5 (unreleased).".
validate_test(History, Roots) -> validate_all(History, Roots).
-endif.

derive(Otp0, App0) ->
    Otp = filename:absname(Otp0),
    App = filename:absname(App0),
    OtpParts = filename:split(Otp),
    AppParts = filename:split(App),
    case {safe_parts(OtpParts) andalso safe_parts(AppParts), lists:prefix(OtpParts, AppParts)} of
        {false, _} ->
            {error, application_root_unverified};
        {true, true} ->
            {ok, [Otp]};
        {true, false} ->
            case project_root(App) of
                {ok, Project} -> {ok, [Otp, Project]};
                error -> {error, application_root_unverified}
            end
    end.

safe_parts(Parts) ->
    not lists:member("..", Parts) andalso not lists:member(".", Parts).

project_root(Directory) ->
    case
        filelib:is_regular(filename:join(Directory, "rebar.config")) andalso
            (filelib:is_regular(filename:join([Directory, "src", "opendsc.app.src"])) orelse
                filelib:is_regular(
                    filename:join([Directory, "apps", "nf", "opendsc", "src", "opendsc.app.src"])
                ))
    of
        true ->
            {ok, Directory};
        false ->
            Parent = filename:dirname(Directory),
            case Parent =:= Directory of
                true -> error;
                false -> project_root(Parent)
            end
    end.

validate_all(_, []) ->
    ok;
validate_all(History, [Root | Rest]) ->
    case necto_alarm_history_path:validate(History, Root) of
        ok -> validate_all(History, Rest);
        {error, _} = Error -> Error
    end.
