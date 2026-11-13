update_logic_plan(Fixture, Proposals) when is_map(Fixture), is_list(Proposals) ->
    case maps:find(<<"error">>, Fixture) of
        {ok, Message} ->
            {error, Message};
        error ->
            Otp = maps:get(<<"otp">>, Fixture, #{}),
            CurrentOtp = maps:get(<<"current">>, Otp, <<>>),
            OtpReleases = maps:get(<<"releases">>, Otp, []),
            OtpUpdates = case update_logic_newest_otp(CurrentOtp, OtpReleases) of
                none -> [];
                OtpVersion -> [update_logic_update(otp, <<"erlang">>, OtpVersion)]
            end,
            HexUpdates = lists:flatmap(
                fun(#{<<"name">> := Name, <<"current">> := Current, <<"releases">> := Releases}) ->
                    case update_logic_newest_hex(Current, Releases) of
                        none -> [];
                        HexVersion -> [update_logic_update(hex, Name, HexVersion)]
                    end;
                   (_) ->
                    throw(invalid_hex_metadata)
                end,
                maps:get(<<"hex">>, Fixture, [])
            ),
            Open = update_logic_proposal_identities(Proposals),
            Updates = [
                U
             || U <- OtpUpdates ++ HexUpdates,
                not lists:member(maps:get(<<"identity">>, U), Open)
            ],
            {ok, Updates}
    end;
update_logic_plan(Fixture, #{<<"error">> := Message}) when is_map(Fixture) ->
    {error, update_logic_to_binary(Message)};
update_logic_plan(_, _) ->
    {error, <<"invalid update metadata or open proposal data">>}.

update_logic_tooling_pins(#{packages := Packages}) when is_list(Packages) ->
    update_logic_tooling_pins(Packages, #{});
update_logic_tooling_pins(_) ->
    {error, <<"invalid supplemental tooling lock">>}.

update_logic_tooling_pins([], Pins) ->
    {ok, lists:sort(maps:to_list(Pins))};
update_logic_tooling_pins([Package | Rest], Pins) ->
    case update_logic_tooling_pin(Package) of
        {ok, {Name, Version}} ->
            case maps:find(Name, Pins) of
                error ->
                    update_logic_tooling_pins(Rest, Pins#{Name => Version});
                {ok, Version} ->
                    {error, <<"duplicate supplemental package identity">>};
                {ok, _OtherVersion} ->
                    {error, <<"conflicting supplemental package versions">>}
            end;
        {error, Message} ->
            {error, Message}
    end.

update_logic_tooling_pin(
    #{name := Name, version := Version, checksum := Checksum}
) when is_atom(Name), is_list(Version), is_list(Checksum) ->
    case
        {
            update_logic_version_tuple(Version),
            re:run(Checksum, "^[0-9a-f]{64}$", [{capture, none}])
        }
    of
        {{ok, _}, match} ->
            {ok, {atom_to_binary(Name, utf8), list_to_binary(Version)}};
        _ ->
            {error, <<"invalid supplemental package pin">>}
    end;
update_logic_tooling_pin(_) ->
    {error, <<"invalid supplemental package pin">>}.

update_logic_merge_package_pins(PinLists) when is_list(PinLists) ->
    update_logic_merge_package_pins(PinLists, #{}).

update_logic_check_rebar_version(Pinned, Locked, Output)
        when is_binary(Pinned), is_binary(Locked), is_binary(Output) ->
    case
        {
            update_logic_version_tuple(Pinned),
            update_logic_version_tuple(Locked),
            update_logic_rebar_output_version(Output)
        }
    of
        {{ok, _}, {ok, _}, {ok, Actual}} when Pinned =:= Locked, Pinned =:= Actual ->
            ok;
        {{ok, _}, {ok, _}, {ok, _}} when Pinned =/= Locked ->
            {error, <<".tool-versions and config/tooling.lock rebar pins disagree">>};
        {{ok, _}, {ok, _}, {ok, _}} ->
            {error, <<"running rebar3 version does not match the exact rebar pin">>};
        _ ->
            {error, <<"invalid exact rebar pin or rebar3 version output">>}
    end;
update_logic_check_rebar_version(_, _, _) ->
    {error, <<"invalid exact rebar pin or rebar3 version output">>}.

update_logic_check_rebar_asset(Expected, Bytes)
        when is_binary(Expected), is_binary(Bytes) ->
    case re:run(Expected, <<"^[0-9a-f]{64}$">>, [{capture, none}]) of
        match ->
            Actual = string:lowercase(binary:encode_hex(crypto:hash(sha256, Bytes))),
            case Actual =:= Expected of
                true -> ok;
                false -> {error, <<"rebar3 executable digest does not match config/tooling.lock">>}
            end;
        nomatch ->
            {error, <<"invalid rebar3 executable digest in config/tooling.lock">>}
    end;
update_logic_check_rebar_asset(_, _) ->
    {error, <<"invalid rebar3 executable digest input">>}.

update_logic_rebar_output_version(Output) ->
    case string:lexemes(string:trim(Output), " \t\r\n") of
        [<<"rebar">>, Version, <<"on">>, <<"Erlang/OTP">> | _] ->
            case update_logic_version_tuple(Version) of
                {ok, _} -> {ok, Version};
                error -> error
            end;
        _ ->
            error
    end.

update_logic_merge_package_pins([], Pins) ->
    {ok, lists:sort(maps:to_list(Pins))};
update_logic_merge_package_pins([Pins | Rest], Acc) when is_list(Pins) ->
    case update_logic_merge_package_pins(Pins, Acc) of
        {ok, Merged} ->
            update_logic_merge_package_pins(Rest, maps:from_list(Merged));
        Error ->
            Error
    end;
update_logic_merge_package_pins([{Name, Version} | Rest], Acc) when
    is_binary(Name), is_binary(Version)
->
    case update_logic_version_tuple(Version) of
        {ok, _} ->
            case maps:find(Name, Acc) of
                error ->
                    update_logic_merge_package_pins(Rest, Acc#{Name => Version});
                {ok, Version} ->
                    update_logic_merge_package_pins(Rest, Acc);
                {ok, _OtherVersion} ->
                    {error, <<"conflicting package versions across locks">>}
            end;
        error ->
            {error, <<"invalid exact package version in lock">>}
    end;
update_logic_merge_package_pins([_ | _], _) ->
    {error, <<"invalid package identity in lock">>};
update_logic_merge_package_pins(_, _) ->
    {error, <<"invalid package pin list">>}.

update_logic_update(Kind, Name, Version) ->
    Identity = case Kind of
        otp -> <<"update/otp-", Version/binary>>;
        hex -> iolist_to_binary([<<"update/hex-">>, Name, <<"-">>, Version])
    end,
    #{kind => Kind, name => Name, version => Version, <<"identity">> => Identity}.

update_logic_select_proposal(Updates, SupplementalNames) ->
    lists:foldl(
        fun(Update, {Selected, Blocked}) ->
            case update_logic_proposal_readiness(Update, SupplementalNames) of
                ok when Selected =:= none -> {Update, Blocked};
                ok -> {Selected, Blocked};
                {error, Reason} ->
                    {Selected, Blocked ++ [
                        #{<<"identity">> => maps:get(<<"identity">>, Update), <<"reason">> => Reason}
                    ]}
            end
        end,
        {none, []},
        Updates
    ).

update_logic_proposal_readiness(#{kind := otp, version := Version}, _) ->
    {error, iolist_to_binary([
        <<"OTP ">>, Version,
        <<" proposal blocked: exact config/tooling.lock otp_release regeneration is unavailable. "
          "Release tags alone cannot establish the reviewed source archive SHA-256/revision, "
          "ERTS and shipped application versions, source relocations, installed build-runtime "
          "application manifests, native/launcher declarations and generated release root_manifest. "
          "Obtain and verify the matching source archive, supported Linux runtime and assembled "
          "release through the approved provenance flow before updating both locks; "
          ".tool-versions and config/tooling.lock were not changed.">>
    ])};
update_logic_proposal_readiness(#{kind := hex, name := Name}, SupplementalNames) ->
    case lists:member(Name, SupplementalNames) of
        false -> ok;
        true ->
            {error, iolist_to_binary([
                <<"Hex ">>, Name,
                <<" proposal blocked: exact supplemental config/tooling.lock regeneration is "
                  "unavailable. rebar3 upgrade only regenerates rebar.lock; it does not rewrite "
                  "the supplemental package version/checksum or reconcile native/embedded "
                  "dependency closures. Regenerate and verify the authoritative supplemental "
                  "lock through the approved provenance flow before proposing this update; "
                  "both locks were not changed.">>
            ])}
    end.

update_logic_proposal_identities(List) ->
    [update_logic_to_binary(Item) || Item <- List, is_binary(Item) orelse is_list(Item)].

update_logic_newest_otp(Current, Releases) ->
    case update_logic_version_tuple(Current) of
        {ok, {29, _, _} = CurrentParts} ->
            update_logic_newest(CurrentParts, [
                Parts
             || Release <- Releases,
                {ok, Candidate} <- [update_logic_otp_version(Release)],
                {ok, Parts} <- [update_logic_version_tuple(Candidate)],
                element(1, Parts) =:= 29
            ]);
        _ ->
            none
    end.

update_logic_otp_version(<<"OTP-", Version/binary>>) ->
    {ok, Version};
update_logic_otp_version(Value) when is_list(Value) ->
    update_logic_otp_version(list_to_binary(Value));
update_logic_otp_version(_) ->
    error.

update_logic_newest_hex(Current, Releases) ->
    case update_logic_version_tuple(Current) of
        {ok, {Major, _, _} = CurrentParts} ->
            update_logic_newest(CurrentParts, [
                Parts
             || Release <- Releases,
                Version <- [update_logic_release_version(Release)],
                {ok, Parts} <- [update_logic_version_tuple(Version)],
                element(1, Parts) =:= Major
            ]);
        _ ->
            none
    end.

update_logic_release_version(#{<<"version">> := Version}) ->
    update_logic_to_binary(Version);
update_logic_release_version(Version) ->
    update_logic_to_binary(Version).

update_logic_newest(CurrentParts, Versions) ->
    Newer = [Parts || Parts <- Versions, Parts > CurrentParts],
    case Newer of
        [] ->
            none;
        _ ->
            list_to_binary(
                string:join(
                    [integer_to_list(N) || N <- tuple_to_list(lists:max(Newer))],
                    "."
                )
            )
    end.

update_logic_version_tuple(Value) when is_list(Value) ->
    update_logic_version_tuple(list_to_binary(Value));
update_logic_version_tuple(Value) when is_binary(Value) ->
    case re:run(
        Value,
        <<"^(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)$">>,
        [{capture, [1, 2, 3], binary}]
    ) of
        {match, [Major, Minor, Patch]} ->
            {ok, {binary_to_integer(Major), binary_to_integer(Minor), binary_to_integer(Patch)}};
        nomatch ->
            error
    end;
update_logic_version_tuple(_) ->
    error.

update_logic_to_binary(Value) when is_binary(Value) -> Value;
update_logic_to_binary(Value) when is_list(Value) -> list_to_binary(Value).
