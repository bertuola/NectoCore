update_logic_plan(Fixture, Proposals) when is_map(Fixture), is_list(Proposals) ->
    case maps:find(<<"error">>, Fixture) of
        {ok, Message} ->
            {error, Message};
        error ->
            case update_logic_validate_metadata(Fixture, Proposals) of
                ok ->
                    update_logic_plan_valid(Fixture, Proposals);
                Error ->
                    Error
            end
    end;
update_logic_plan(Fixture, #{<<"error">> := Message}) when is_map(Fixture) ->
    {error, update_logic_to_binary(Message)};
update_logic_plan(_, _) ->
    {error, <<"invalid update metadata or open proposal data">>}.

update_logic_plan_valid(Fixture, Proposals) ->
    #{<<"current">> := CurrentOtp, <<"releases">> := OtpReleases} = maps:get(<<"otp">>, Fixture),
    OtpUpdates = case update_logic_newest_otp(CurrentOtp, OtpReleases) of
        none -> [];
        OtpVersion -> [update_logic_update(otp, <<"erlang">>, OtpVersion)]
    end,
    HexUpdates = lists:flatmap(
        fun(#{<<"name">> := Name, <<"current">> := Current, <<"releases">> := Releases}) ->
            case update_logic_newest_hex(Current, Releases) of
                none -> [];
                HexVersion -> [update_logic_update(hex, Name, HexVersion)]
            end
        end,
        maps:get(<<"hex">>, Fixture, [])
    ),
    Open = update_logic_proposal_identities(Proposals),
    Updates = [
        U
     || U <- OtpUpdates ++ HexUpdates,
        not lists:member(maps:get(<<"identity">>, U), Open)
    ],
    {ok, Updates}.

update_logic_validate_metadata(Fixture, Proposals) ->
    Otp = maps:get(<<"otp">>, Fixture, undefined),
    Hex = maps:get(<<"hex">>, Fixture, []),
    case
        update_logic_valid_otp_metadata(Otp) andalso
            update_logic_valid_hex_metadata(Hex) andalso
            lists:all(fun update_logic_valid_proposal/1, Proposals)
    of
        true -> ok;
        false -> {error, <<"invalid or incomplete update metadata or open proposal data">>}
    end.

update_logic_valid_otp_metadata(#{<<"current">> := Current, <<"releases">> := Releases})
        when is_binary(Current), is_list(Releases) ->
    case update_logic_version_tuple(Current) of
        {ok, {29, _, _}} ->
            lists:all(fun update_logic_nonempty_binary/1, Releases) andalso
                lists:member(<<"OTP-", Current/binary>>, Releases);
        _ ->
            false
    end;
update_logic_valid_otp_metadata(_) ->
    false.

update_logic_otp_observations(Current, Pages) when is_list(Pages), Pages =/= [] ->
    case length(Pages) =< 20 andalso update_logic_otp_page_lengths(Pages) of
        true ->
            Releases = lists:append(Pages),
            case lists:all(fun update_logic_otp_release_metadata/1, Releases) of
                true ->
                    Tags = [maps:get(<<"tag_name">>, R) || R <- Releases],
                    Stable = [
                        Tag
                     || #{<<"tag_name">> := Tag, <<"draft">> := false,
                          <<"prerelease">> := false} <- Releases
                    ],
                    Metadata = #{<<"current">> => Current, <<"releases">> => Stable},
                    case length(Tags) =:= length(lists:usort(Tags)) andalso
                        update_logic_valid_otp_metadata(Metadata)
                    of
                        true -> {ok, update_logic_newest_otp(Current, Stable)};
                        false -> {error, <<"invalid or incomplete OTP release metadata">>}
                    end;
                false ->
                    {error, <<"invalid or incomplete OTP release metadata">>}
            end;
        false ->
            {error, <<"invalid or incomplete OTP release pagination">>}
    end;
update_logic_otp_observations(_, _) ->
    {error, <<"invalid or incomplete OTP release pagination">>}.

update_logic_otp_page_lengths([Last]) when is_list(Last) ->
    length(Last) < 100;
update_logic_otp_page_lengths([Page | Rest]) when is_list(Page), Rest =/= [] ->
    length(Page) =:= 100 andalso update_logic_otp_page_lengths(Rest);
update_logic_otp_page_lengths(_) ->
    false.

update_logic_otp_release_metadata(#{
    <<"tag_name">> := Tag, <<"draft">> := Draft, <<"prerelease">> := Prerelease
}) when is_boolean(Draft), is_boolean(Prerelease) ->
    update_logic_nonempty_binary(Tag);
update_logic_otp_release_metadata(_) ->
    false.

update_logic_valid_hex_metadata(Hex) when is_list(Hex) ->
    lists:all(fun update_logic_valid_hex_package/1, Hex) andalso
        length(Hex) =:= length(lists:usort([maps:get(<<"name">>, P) || P <- Hex]));
update_logic_valid_hex_metadata(_) ->
    false.

update_logic_valid_hex_package(#{
    <<"name">> := Name, <<"current">> := Current, <<"releases">> := Releases
}) when is_binary(Name), is_binary(Current), is_list(Releases) ->
    update_logic_rebar_name(Name) andalso update_logic_version_tuple(Current) =/= error andalso
        lists:all(fun update_logic_valid_hex_release/1, Releases) andalso
        lists:member(Current, [update_logic_release_version(Release) || Release <- Releases]);
update_logic_valid_hex_package(_) ->
    false.

update_logic_valid_hex_release(#{<<"version">> := Version}) ->
    update_logic_hex_version(Version);
update_logic_valid_hex_release(Version) ->
    update_logic_hex_version(Version).

update_logic_hex_version(Value) when is_binary(Value) ->
    re:run(
        Value,
        <<"^(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)"
          "(-[0-9A-Za-z-]+(\\.[0-9A-Za-z-]+)*)?"
          "(\\+[0-9A-Za-z-]+(\\.[0-9A-Za-z-]+)*)?$">>,
        [{capture, none}]
    ) =:= match;
update_logic_hex_version(_) ->
    false.

update_logic_nonempty_binary(Value) ->
    is_binary(Value) andalso byte_size(Value) > 0.

update_logic_valid_proposal(Value) when is_binary(Value) ->
    byte_size(Value) > 0;
update_logic_valid_proposal(Value) when is_list(Value), Value =/= [] ->
    lists:all(fun(Byte) -> is_integer(Byte) andalso Byte >= 0 andalso Byte =< 255 end, Value);
update_logic_valid_proposal(_) ->
    false.

update_logic_open_proposals(Items) when is_list(Items), length(Items) < 1000 ->
    case lists:all(
        fun
            (#{<<"headRefName">> := Name}) -> update_logic_nonempty_binary(Name);
            (_) -> false
        end,
        Items
    ) of
        true -> {ok, [maps:get(<<"headRefName">>, Item) || Item <- Items]};
        false -> {error, <<"invalid open pull request metadata">>}
    end;
update_logic_open_proposals(Items) when is_list(Items) ->
    {error, <<"open pull request list reached its limit; deduplication is incomplete">>};
update_logic_open_proposals(_) ->
    {error, <<"invalid open pull request metadata">>}.

update_logic_ubuntu_releases(Baseline, Metadata) when is_binary(Baseline), is_binary(Metadata) ->
    Normalized = string:trim(binary:replace(Metadata, <<"\r\n">>, <<"\n">>, [global])),
    case {update_logic_ubuntu_series(Baseline), Normalized} of
        {{ok, BaselineParts, Baseline}, Data} when Data =/= <<>> ->
            Sections = binary:split(Data, <<"\n\n">>, [global]),
            case update_logic_ubuntu_sections(Sections, []) of
                {ok, Releases} ->
                    Series = [Parts || {Parts, _} <- Releases],
                    case
                        lists:member(BaselineParts, Series) andalso
                            length(Series) =:= length(lists:usort(Series))
                    of
                        true ->
                            {ok, [Release || {Parts, Release} <- lists:sort(Releases),
                                Parts > BaselineParts]};
                        false ->
                            {error, <<"Ubuntu metadata has missing or duplicate release series">>}
                    end;
                Error -> Error
            end;
        _ ->
            {error, <<"invalid Ubuntu baseline or release metadata">>}
    end;
update_logic_ubuntu_releases(_, _) ->
    {error, <<"invalid Ubuntu baseline or release metadata">>}.

update_logic_ubuntu_sections([], Acc) ->
    {ok, Acc};
update_logic_ubuntu_sections([Section | Rest], Acc) ->
    Lines = binary:split(string:trim(Section), <<"\n">>, [global]),
    case update_logic_ubuntu_fields(Lines, #{}) of
        {ok, #{
            <<"Dist">> := Dist,
            <<"Version">> := Version,
            <<"Supported">> := Supported
        }} ->
            case {update_logic_ubuntu_series(Version), Supported,
                re:run(Dist, <<"^[a-z][a-z0-9-]*$">>, [{capture, none}])}
            of
                {{ok, Parts, Series}, Vendor, match} when Vendor =:= <<"0">>; Vendor =:= <<"1">> ->
                    Release = #{
                        <<"series">> => Series,
                        <<"version">> => Version,
                        <<"codename">> => Dist,
                        <<"vendor_supported">> => Vendor =:= <<"1">>,
                        <<"status">> => <<"unsupported-platform-migration">>
                    },
                    update_logic_ubuntu_sections(Rest, [{Parts, Release} | Acc]);
                _ ->
                    {error, <<"invalid Ubuntu release metadata">>}
            end;
        _ ->
            {error, <<"invalid Ubuntu release metadata">>}
    end.

update_logic_ubuntu_fields([], Fields) ->
    {ok, Fields};
update_logic_ubuntu_fields([Line | Rest], Fields) ->
    case binary:split(Line, <<": ">>) of
        [Key, Value] when Key =/= <<>>, Value =/= <<>> ->
            case maps:is_key(Key, Fields) of
                true -> {error, duplicate_field};
                false -> update_logic_ubuntu_fields(Rest, Fields#{Key => Value})
            end;
        _ ->
            {error, invalid_field}
    end.

update_logic_ubuntu_series(Value) when is_binary(Value) ->
    case re:run(
        Value,
        <<"^([0-9]{1,2})\\.([0-9]{2})(\\.[0-9]+)?( LTS)?$">>,
        [{capture, [1, 2], binary}]
    ) of
        {match, [Year, Month]} ->
            MonthNumber = binary_to_integer(Month),
            case MonthNumber >= 1 andalso MonthNumber =< 12 of
                true ->
                    {ok, {binary_to_integer(Year), MonthNumber}, <<Year/binary, ".", Month/binary>>};
                false ->
                    error
            end;
        nomatch ->
            error
    end;
update_logic_ubuntu_series(_) ->
    error.

update_logic_lock_snapshot(Bytes) when is_binary(Bytes) ->
    case unicode:characters_to_list(Bytes) of
        Characters when is_list(Characters) ->
            case erl_scan:string(Characters) of
                {ok, Tokens, _} ->
                    case erl_parse:parse_term(Tokens) of
                        {ok, Lock} when is_map(Lock) -> {ok, Lock};
                        _ -> {error, <<"invalid tooling lock snapshot">>}
                    end;
                _ -> {error, <<"invalid tooling lock snapshot">>}
            end;
        _ -> {error, <<"invalid tooling lock snapshot">>}
    end;
update_logic_lock_snapshot(_) ->
    {error, <<"invalid tooling lock snapshot">>}.

update_logic_ubuntu_package_pins(#{
    otp_release := #{
        native_system := #{
            distribution := "ubuntu", release := Release, architecture := Architecture,
            packages := Runtime
        },
        build_runtime := #{native_system := #{packages := Build}},
        launcher := #{packages := Launcher},
        nss := #{packages := Nss}
    }
}) when
    is_list(Runtime), Runtime =/= [], is_list(Build), Build =/= [],
    is_list(Launcher), Launcher =/= [], is_list(Nss), Nss =/= []
->
    case {update_logic_ascii_binary(Release), update_logic_ascii_binary(Architecture)} of
        {{ok, Baseline}, {ok, Arch}} ->
            case {update_logic_ubuntu_series(Baseline),
                re:run(Arch, <<"^[a-z0-9][a-z0-9-]*$">>, [{capture, none}])}
            of
                {{ok, _, Baseline}, match} ->
                    case update_logic_ubuntu_package_entries(Runtime ++ Build ++ Launcher ++ Nss, #{}) of
                        {ok, Packages} -> {ok, Baseline, Arch, lists:sort(maps:values(Packages))};
                        Error -> Error
                    end;
                _ -> {error, <<"invalid Ubuntu platform in tooling lock">>}
            end;
        _ -> {error, <<"invalid Ubuntu platform in tooling lock">>}
    end;
update_logic_ubuntu_package_pins(_) ->
    {error, <<"incomplete Ubuntu package inventory in tooling lock">>}.

update_logic_ubuntu_package_entries([], Acc) ->
    {ok, Acc};
update_logic_ubuntu_package_entries([
    #{name := Name0, version := Version0, source_package := Source0, source_version := SourceVersion0}
    | Rest
], Acc) ->
    case [update_logic_ascii_binary(V) || V <- [Name0, Version0, Source0, SourceVersion0]] of
        [{ok, Name}, {ok, Version}, {ok, Source}, {ok, SourceVersion}] ->
            case
                update_logic_debian_name(Name) andalso update_logic_debian_name(Source) andalso
                    update_logic_debian_version(Version) andalso
                    update_logic_debian_version(SourceVersion)
            of
                true ->
                    Package = {Name, Version, Source, SourceVersion},
                    case maps:find(Name, Acc) of
                        error -> update_logic_ubuntu_package_entries(Rest, Acc#{Name => Package});
                        {ok, Package} -> update_logic_ubuntu_package_entries(Rest, Acc);
                        {ok, _} -> {error, <<"conflicting Ubuntu package lock identities">>}
                    end;
                false ->
                    {error, <<"invalid Ubuntu package lock identity">>}
            end;
        _ ->
            {error, <<"invalid Ubuntu package lock identity">>}
    end;
update_logic_ubuntu_package_entries(_, _) ->
    {error, <<"invalid Ubuntu package lock entry">>}.

update_logic_ascii_binary(Value) when is_list(Value), Value =/= [] ->
    case lists:all(fun(Byte) -> is_integer(Byte) andalso Byte >= 32 andalso Byte =< 126 end, Value) of
        true -> {ok, list_to_binary(Value)};
        false -> error
    end;
update_logic_ascii_binary(_) ->
    error.

update_logic_debian_name(Value) ->
    re:run(Value, <<"^[a-z0-9][a-z0-9+.-]+$">>, [{capture, none}]) =:= match.

update_logic_debian_version(Value) ->
    re:run(Value, <<"^[0-9][A-Za-z0-9.+:~\\-]*$">>, [{capture, none}]) =:= match.

update_logic_ubuntu_package_candidates(Pins, Output, Evidence) when
    is_list(Pins), is_binary(Output),
    (Evidence =:= <<"metadata-only">> orelse Evidence =:= <<"archive-verified">>)
->
    Rows = binary:split(string:trim(Output), <<"\n">>, [global]),
    Expected = maps:from_list([{Name, {Version, Source, SourceVersion}} ||
        {Name, Version, Source, SourceVersion} <- Pins]),
    case update_logic_ubuntu_candidate_rows(Rows, Expected, #{}, Evidence) of
        {ok, Seen} when map_size(Seen) =:= map_size(Expected), map_size(Expected) > 0 ->
            {ok, [maps:get(Name, Seen) || Name <- lists:sort(maps:keys(Seen))]};
        _ ->
            {error, <<"incomplete or invalid Ubuntu package candidate output">>}
    end;
update_logic_ubuntu_package_candidates(_, _, _) ->
    {error, <<"incomplete or invalid Ubuntu package candidate output">>}.

update_logic_ubuntu_reconcile(Pins, First, Second) ->
    case {
        update_logic_ubuntu_package_candidates(Pins, First, <<"archive-verified">>),
        update_logic_ubuntu_package_candidates(Pins, Second, <<"archive-verified">>)
    } of
        {{ok, Candidates}, {ok, Candidates}} ->
            {ok, Candidates};
        {{ok, _}, {ok, _}} ->
            {error, <<"independent Ubuntu package observations disagree">>};
        _ ->
            {error, <<"independent Ubuntu package observations are incomplete or invalid">>}
    end.

update_logic_ubuntu_candidate_rows([], _, Seen, _) ->
    {ok, Seen};
update_logic_ubuntu_candidate_rows([Row | Rest], Expected, Seen, Evidence) ->
    case binary:split(Row, <<"\t">>, [global]) of
        [Name, Candidate, Comparison, CandidateSource, CandidateSourceVersion, ArchiveHash, Evidence] ->
            case {maps:find(Name, Expected), maps:is_key(Name, Seen),
                update_logic_debian_version(Candidate),
                lists:member(Comparison, [<<"newer">>, <<"equal">>, <<"older">>]),
                update_logic_debian_name(CandidateSource),
                update_logic_debian_version(CandidateSourceVersion),
                re:run(ArchiveHash, <<"^[0-9a-f]{64}$">>, [{capture, none}]) =:= match}
            of
                {{ok, {Version, Source, SourceVersion}}, false, true, true, true, true, true}
                    when Candidate =/= Version orelse
                        (Comparison =:= <<"equal">> andalso CandidateSource =:= Source andalso
                            CandidateSourceVersion =:= SourceVersion) ->
                    Entry = #{
                        <<"name">> => Name, <<"locked_version">> => Version,
                        <<"locked_source_package">> => Source,
                        <<"locked_source_version">> => SourceVersion,
                        <<"candidate_version">> => Candidate, <<"comparison">> => Comparison,
                        <<"candidate_source_package">> => CandidateSource,
                        <<"candidate_source_version">> => CandidateSourceVersion,
                        <<"candidate_archive_sha256">> => ArchiveHash,
                        <<"archive_verification">> => Evidence
                    },
                    update_logic_ubuntu_candidate_rows(Rest, Expected, Seen#{Name => Entry}, Evidence);
                _ -> error
            end;
        _ -> error
    end.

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

update_logic_rebar_pins([[]]) ->
    {ok, []};
update_logic_rebar_pins([{"1.2.0", Entries}, Attributes]) when
    is_list(Entries), is_list(Attributes)
->
    case update_logic_rebar_entries(Entries, [], [], []) of
        {ok, Pins, Names} ->
            case update_logic_rebar_attributes(Attributes, Names) of
                true -> {ok, lists:sort(Pins)};
                false -> {error, <<"invalid rebar.lock package checksums">>}
            end;
        Error ->
            Error
    end;
update_logic_rebar_pins(_) ->
    {error, <<"unsupported rebar.lock format">>}.

update_logic_rebar_entries([], Pins, Names, _) ->
    {ok, Pins, Names};
update_logic_rebar_entries([{App, {pkg, Package, Version}, Level} | Rest], Pins, Names, Packages)
        when is_binary(App), is_binary(Package), is_binary(Version), is_integer(Level), Level >= 0 ->
    case
        update_logic_rebar_name(App) andalso update_logic_rebar_name(Package) andalso
            update_logic_version_tuple(Version) =/= error andalso
            not lists:member(App, Names) andalso not lists:member(Package, Packages)
    of
        true ->
            update_logic_rebar_entries(
                Rest,
                [#{app => App, package => Package, version => Version} | Pins],
                [App | Names],
                [Package | Packages]
            );
        false ->
            {error, <<"invalid or duplicate rebar.lock package">>}
    end;
update_logic_rebar_entries(_, _, _, _) ->
    {error, <<"unsupported rebar.lock package source or entry">>}.

update_logic_rebar_name(Name) ->
    byte_size(Name) =< 255 andalso
        re:run(Name, <<"^[a-z][a-z0-9_]*$">>, [{capture, none}]) =:= match.

update_logic_rebar_attributes(Attributes, Names) ->
    length(Attributes) =:= 2 andalso
        lists:sort([Key || {Key, _} <- Attributes]) =:= [pkg_hash, pkg_hash_ext] andalso
        update_logic_rebar_hashes(proplists:get_value(pkg_hash, Attributes), Names) andalso
        update_logic_rebar_hashes(proplists:get_value(pkg_hash_ext, Attributes), Names).

update_logic_rebar_hashes(Hashes, Names) when is_list(Hashes) ->
    length(Hashes) =:= length(Names) andalso
        lists:sort([Name || {Name, _} <- Hashes]) =:= lists:sort(Names) andalso
        lists:all(
            fun
                ({Name, Hash}) when is_binary(Name), is_binary(Hash) ->
                    re:run(Hash, <<"^[0-9a-fA-F]{64}$">>, [{capture, none}]) =:= match;
                (_) ->
                    false
            end,
            Hashes
        );
update_logic_rebar_hashes(_, _) ->
    false.

update_logic_rebar_app(Package, Pins) ->
    case [App || #{app := App, package := Name} <- Pins, Name =:= Package] of
        [App] -> {ok, App};
        _ -> {error, <<"candidate package has no unique rebar.lock application">>}
    end.

update_logic_rebar_candidate(Package, Version, Before, After) ->
    Previous = [P || #{package := Name} = P <- Before, Name =:= Package],
    Resolved = [P || #{package := Name} = P <- After, Name =:= Package],
    case {Previous, Resolved, update_logic_version_tuple(Version)} of
        {[#{app := App, version := Old}], [#{app := App, version := Version}], {ok, Target}} ->
            case update_logic_version_tuple(Old) of
                {ok, Current} when Current < Target, element(1, Current) =:= element(1, Target) ->
                    ok;
                _ ->
                    {error, <<"resolved package is not the proposed supported update">>}
            end;
        _ ->
            {error, <<"rebar.lock does not contain the exact proposed package and version">>}
    end.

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

update_logic_inventory_args(Profile, BaseDir) when
    (Profile =:= "default" orelse Profile =:= "test"), is_list(BaseDir), BaseDir =/= []
->
    [
        "check",
        "--profile",
        Profile,
        "--release-dir",
        filename:join([BaseDir, "default", "rel", "opendsc"])
    ].

update_logic_candidate_audit_result(Status, Report, Revision) when is_map(Report) ->
    case {Status, maps:get(<<"outcome">>, Report, undefined)} of
        {0, <<"clean">>} ->
            update_logic_candidate_audit_evidence(Report, Revision, ok);
        {1, <<"vulnerable">>} ->
            update_logic_candidate_audit_evidence(Report, Revision, {error, vulnerable});
        {S, <<"error">>} when S =/= 0 ->
            {error, audit_error};
        _ ->
            {error, invalid_report}
    end;
update_logic_candidate_audit_result(_, _, _) ->
    {error, invalid_report}.

update_logic_candidate_audit_evidence(Report, Revision, Result) ->
    Digest = maps:get(<<"inventory_digest">>, Report, undefined),
    ValidDigest = is_binary(Digest) andalso
        re:run(Digest, <<"^[0-9a-f]{64}$">>, [{capture, none}]) =:= match,
    case
        is_binary(Revision) andalso
            re:run(Revision, <<"^([0-9a-f]{40}|[0-9a-f]{64})$">>, [{capture, none}]) =:= match andalso
            maps:get(<<"source_revision">>, Report, undefined) =:= Revision andalso
            maps:get(<<"fixture">>, Report, undefined) =:= false andalso
            maps:get(<<"scanner_status">>, Report, undefined) =:= <<"success">> andalso
            maps:get(<<"scanner_provider">>, Report, undefined) =:= <<"otp-osv-api">> andalso
            ValidDigest andalso update_logic_audit_coverage(Report, Result)
    of
        true -> Result;
        false -> {error, invalid_report}
    end.

update_logic_audit_coverage(Report, Result) ->
    Required = lists:sort([<<"runtime">>, <<"build">>, <<"documentation">>, <<"test">>]),
    Groups = maps:get(<<"groups">>, Report, undefined),
    Expected = maps:get(<<"expected_packages">>, Report, undefined),
    Checked = maps:get(<<"checked_packages">>, Report, undefined),
    ByGroup = maps:get(<<"group_packages">>, Report, undefined),
    is_list(Groups) andalso lists:sort(Groups) =:= Required andalso
        is_list(Expected) andalso Expected =/= [] andalso
        lists:all(fun update_logic_nonempty_binary/1, Expected) andalso
        is_list(Checked) andalso Checked =/= [] andalso
        lists:all(fun(P) -> update_logic_valid_audit_package(P, Required) end, Checked) andalso
        is_map(ByGroup) andalso lists:sort(maps:keys(ByGroup)) =:= Required andalso
        update_logic_audit_coverage_matches(Expected, Checked, ByGroup, Required, Result).

update_logic_audit_coverage_matches(Expected, Checked, ByGroup, Required, Result) ->
    Refs = [maps:get(<<"inventory_ref">>, P) || P <- Checked],
    Purls = [maps:get(<<"purl">>, maps:get(<<"package">>, P)) || P <- Checked],
    Active = lists:append([
        [V || V <- maps:get(<<"vulnerabilities">>, P), not maps:is_key(<<"withdrawn">>, V)]
     || P <- Checked
    ]),
    length(Refs) =:= length(lists:usort(Refs)) andalso
        lists:sort(Expected) =:= lists:sort(Purls) andalso
        lists:all(fun(Group) ->
            GroupPurls = maps:get(Group, ByGroup),
            is_list(GroupPurls) andalso GroupPurls =/= [] andalso
                lists:sort(GroupPurls) =:= lists:sort([
                    maps:get(<<"purl">>, maps:get(<<"package">>, P))
                 || P <- Checked, lists:member(Group, maps:get(<<"inventory_groups">>, P))
                ])
        end, Required) andalso
        case Result of
            ok -> Active =:= [];
            {error, vulnerable} -> Active =/= []
        end.

update_logic_valid_audit_package(P, Required) when is_map(P) ->
    Package = maps:get(<<"package">>, P, undefined),
    Groups = maps:get(<<"inventory_groups">>, P, undefined),
    Vulnerabilities = maps:get(<<"vulnerabilities">>, P, undefined),
    is_map(Package) andalso
        lists:all(fun(Key) -> update_logic_nonempty_binary(maps:get(Key, Package, undefined)) end,
            [<<"name">>, <<"version">>, <<"purl">>, <<"ecosystem">>]) andalso
        update_logic_nonempty_binary(maps:get(<<"inventory_ref">>, P, undefined)) andalso
        is_map(maps:get(<<"advisory_query">>, P, undefined)) andalso
        is_boolean(maps:get(<<"shipped">>, P, undefined)) andalso
        is_list(Groups) andalso Groups =/= [] andalso
        length(Groups) =:= length(lists:usort(Groups)) andalso
        lists:all(fun(Group) -> lists:member(Group, Required) end, Groups) andalso
        is_list(Vulnerabilities) andalso
        lists:all(fun update_logic_valid_audit_vulnerability/1, Vulnerabilities);
update_logic_valid_audit_package(_, _) ->
    false.

update_logic_valid_audit_vulnerability(V) when is_map(V) ->
    update_logic_nonempty_binary(maps:get(<<"id">>, V, undefined)) andalso
        is_list(maps:get(<<"affected">>, V, undefined)) andalso
        maps:get(<<"affected">>, V) =/= [] andalso
        case maps:find(<<"withdrawn">>, V) of
            error -> true;
            {ok, Value} -> update_logic_osv_timestamp(Value)
        end;
update_logic_valid_audit_vulnerability(_) ->
    false.

update_logic_osv_timestamp(Value) when is_binary(Value) ->
    case re:run(
        Value,
        "^([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})(?:\\.[0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})\\z",
        [{capture, [1, 2, 3, 4, 5, 6, 7], binary}]
    ) of
        {match, [Y, M, D, H, Min, S, Zone]} ->
            Year = binary_to_integer(Y),
            Year > 0 andalso
                calendar:valid_date({Year, binary_to_integer(M), binary_to_integer(D)}) andalso
                binary_to_integer(H) < 24 andalso binary_to_integer(Min) < 60 andalso
                binary_to_integer(S) =< 60 andalso update_logic_osv_timezone(Zone);
        nomatch ->
            false
    end;
update_logic_osv_timestamp(_) ->
    false.

update_logic_osv_timezone(<<"Z">>) ->
    true;
update_logic_osv_timezone(<<_, H1, H2, $:, M1, M2>>) ->
    binary_to_integer(<<H1, H2>>) < 24 andalso binary_to_integer(<<M1, M2>>) < 60.

update_logic_candidate_bom_result(0, Bytes, Report) when
    is_binary(Bytes), byte_size(Bytes) > 1, is_map(Report)
->
    Size = byte_size(Bytes) - 1,
    case Bytes of
        <<Bom:Size/binary, $\n>> ->
            Digest = string:lowercase(binary:encode_hex(crypto:hash(sha256, Bom))),
            case maps:get(<<"inventory_digest">>, Report, undefined) =:= Digest andalso
                update_logic_candidate_bom_matches(Bom, Report)
            of
                true -> ok;
                _ -> {error, invalid_bom}
            end;
        _ ->
            {error, invalid_bom}
    end;
update_logic_candidate_bom_result(_, _, _) ->
    {error, invalid_bom}.

update_logic_candidate_bom_matches(Bytes, Report) ->
    Decoded = try json:decode(Bytes) catch error:_ -> invalid end,
    case Decoded of
        #{
            <<"bomFormat">> := <<"CycloneDX">>,
            <<"metadata">> := #{<<"properties">> := Metadata},
            <<"components">> := Components,
            <<"dependencies">> := Dependencies
        } when is_list(Components), Components =/= [], is_list(Dependencies) ->
            Checked = maps:get(<<"checked_packages">>, Report, undefined),
            update_logic_bom_property(Metadata, <<"opendsc:complete-release">>) =:= {ok, <<"true">>} andalso
                update_logic_bom_property(Metadata, <<"opendsc:inventory-scope">>) =:=
                    {ok, <<"complete-release-tool">>} andalso
                update_logic_bom_native_platforms(Components) andalso
                is_list(Checked) andalso Checked =/= [] andalso
                update_logic_bom_reconcile(Components, Dependencies, Checked);
        _ ->
            false
    end.

update_logic_bom_reconcile(Components, Dependencies, Checked) ->
    ValidComponents = lists:all(fun(C) ->
        is_map(C) andalso update_logic_nonempty_binary(maps:get(<<"bom-ref">>, C, undefined))
    end, Components),
    ValidChecked = lists:all(fun(P) ->
        is_map(P) andalso update_logic_nonempty_binary(maps:get(<<"inventory_ref">>, P, undefined))
    end, Checked),
    case ValidComponents andalso ValidChecked of
        true ->
            ComponentRefs = [maps:get(<<"bom-ref">>, C) || C <- Components],
            CheckedRefs = [maps:get(<<"inventory_ref">>, P) || P <- Checked],
            ByRef = maps:from_list([{maps:get(<<"inventory_ref">>, P), P} || P <- Checked]),
            length(ComponentRefs) =:= length(lists:usort(ComponentRefs)) andalso
                length(CheckedRefs) =:= length(lists:usort(CheckedRefs)) andalso
                lists:sort(ComponentRefs) =:= lists:sort(CheckedRefs) andalso
                lists:all(fun(C) ->
                    update_logic_bom_component_matches(C, maps:get(maps:get(<<"bom-ref">>, C), ByRef))
                end, Components) andalso
                update_logic_bom_dependencies(Dependencies, ComponentRefs);
        false ->
            false
    end.

update_logic_bom_component_matches(Component, Checked) ->
    Props = maps:get(<<"properties">>, Component, undefined),
    Package = maps:get(<<"package">>, Checked, undefined),
    Query = maps:get(<<"advisory_query">>, Checked, undefined),
    Groups = maps:get(<<"inventory_groups">>, Checked, undefined),
    Shipped = maps:get(<<"shipped">>, Checked, undefined),
    case {update_logic_bom_property(Props, <<"opendsc:groups">>),
        update_logic_bom_property(Props, <<"opendsc:shipped">>)} of
        {{ok, GroupText}, {ok, ShippedText}} when
            is_map(Package), is_map(Query), is_list(Groups), is_boolean(Shipped)
        ->
            BomGroups = binary:split(GroupText, <<",">>, [global]),
            BomGroups =/= [] andalso length(BomGroups) =:= length(lists:usort(BomGroups)) andalso
                lists:sort(BomGroups) =:= lists:sort(Groups) andalso
                ShippedText =:= atom_to_binary(Shipped) andalso
                update_logic_bom_package_matches(Component, Package, Props) andalso
                update_logic_bom_query_matches(Package, Props, Query);
        _ ->
            false
    end.

update_logic_bom_package_matches(Component, Package, Props) ->
    case maps:find(<<"purl">>, Component) of
        {ok, Purl} ->
            update_logic_nonempty_binary(Purl) andalso
                update_logic_nonempty_binary(maps:get(<<"name">>, Component, undefined)) andalso
                update_logic_nonempty_binary(maps:get(<<"version">>, Component, undefined)) andalso
                maps:get(<<"purl">>, Package, undefined) =:= Purl andalso
                maps:get(<<"name">>, Component, undefined) =:= maps:get(<<"name">>, Package, undefined) andalso
                maps:get(<<"version">>, Component, undefined) =:= maps:get(<<"version">>, Package, undefined);
        error ->
            case {update_logic_bom_property(Props, <<"opendsc:source_repository">>),
                update_logic_bom_property(Props, <<"opendsc:source_revision">>)} of
                {{ok, Repository}, {ok, Revision}} ->
                    maps:get(<<"ecosystem">>, Package, undefined) =:= <<"GIT">> andalso
                        maps:get(<<"name">>, Package, undefined) =:= Repository andalso
                        maps:get(<<"version">>, Package, undefined) =:= Revision;
                _ -> false
            end
    end.

update_logic_bom_query_matches(
    #{<<"ecosystem">> := <<"Ubuntu:", Release/binary>> = Ecosystem,
        <<"purl">> := <<"pkg:deb/ubuntu/", _/binary>> = Purl},
    Props,
    #{<<"package">> := #{<<"name">> := Source, <<"ecosystem">> := Ecosystem},
        <<"version">> := Version}
) when Release =:= <<"24.04">>; Release =:= <<"26.04">> ->
    Suffix = <<"?arch=amd64&distro=ubuntu-", Release/binary>>,
    binary:match(Purl, Suffix) =:= {byte_size(Purl) - byte_size(Suffix), byte_size(Suffix)} andalso
        update_logic_nonempty_binary(Source) andalso update_logic_nonempty_binary(Version) andalso
        update_logic_bom_property(Props, <<"opendsc:source_package">>) =:= {ok, Source} andalso
        update_logic_bom_property(Props, <<"opendsc:source_version">>) =:= {ok, Version};
update_logic_bom_query_matches(
    #{<<"ecosystem">> := <<"GIT">>, <<"version">> := Revision},
    _,
    #{<<"commit">> := Revision}
) ->
    update_logic_nonempty_binary(Revision);
update_logic_bom_query_matches(
    #{<<"ecosystem">> := Ecosystem, <<"purl">> := Purl},
    _,
    #{<<"package">> := #{<<"purl">> := Purl}}
) when Ecosystem =:= <<"Hex">>; Ecosystem =:= <<"NuGet">>; Ecosystem =:= <<"Go">> ->
    update_logic_nonempty_binary(Purl);
update_logic_bom_query_matches(_, _, _) ->
    false.

update_logic_bom_property(Properties, Name) when is_list(Properties) ->
    Values = [
        Value
     || #{<<"name">> := Key, <<"value">> := Value} <- Properties,
        Key =:= Name
    ],
    case Values of
        [Value] when is_binary(Value) -> {ok, Value};
        _ -> error
    end;
update_logic_bom_property(_, _) ->
    error.

update_logic_bom_native_platforms(Components) ->
    Platforms = [update_logic_bom_native_platform(C) || C <- Components],
    not lists:member(invalid, Platforms) andalso
        lists:usort([P || {native, P} <- Platforms]) =:= [<<"26.04">>].

update_logic_bom_native_platform(Component) when is_map(Component) ->
    Props = maps:get(<<"properties">>, Component, undefined),
    Source = update_logic_bom_property(Props, <<"opendsc:source">>),
    Purl = maps:get(<<"purl">>, Component, undefined),
    case {Source, Purl} of
        {{ok, <<"bundled:system:ubuntu:", Release/binary>>}, _} ->
            case binary:split(Release, <<":">>) of
                [Version, <<"amd64">>] when Version =:= <<"24.04">>; Version =:= <<"26.04">> ->
                    update_logic_bom_native_component(Component, Props, Purl, Version);
                _ -> invalid
            end;
        {{ok, <<"bundled:system:", _/binary>>}, _} ->
            invalid;
        {_, <<"pkg:deb/", _/binary>>} ->
            invalid;
        _ ->
            none
    end;
update_logic_bom_native_platform(_) ->
    invalid.

update_logic_bom_native_component(Component, Props, Purl, Release) ->
    Name = maps:get(<<"name">>, Component, undefined),
    Version = maps:get(<<"version">>, Component, undefined),
    Source = update_logic_bom_property(Props, <<"opendsc:source_package">>),
    SourceVersion = update_logic_bom_property(Props, <<"opendsc:source_version">>),
    case {Name, Version, Source, SourceVersion} of
        {N, V, {ok, S}, {ok, SV}} when is_binary(N), is_binary(V) ->
            ValidName = fun(X) ->
                re:run(X, <<"^[a-z0-9][a-z0-9+.-]+$">>, [{capture, none}]) =:= match
            end,
            ValidVersion = fun(X) ->
                re:run(X, <<"^[0-9][A-Za-z0-9.+:~_-]*$">>, [{capture, none}]) =:= match
            end,
            case ValidName(N) andalso ValidVersion(V) andalso ValidName(S) andalso
                ValidVersion(SV) andalso
                Purl =:= <<"pkg:deb/ubuntu/", N/binary, "@", (uri_string:quote(V))/binary,
                    "?arch=amd64&distro=ubuntu-", Release/binary>> of
                true -> {native, Release};
                false -> invalid
            end;
        _ ->
            invalid
    end.

update_logic_bom_dependencies(Dependencies, ComponentRefs) ->
    Valid = lists:all(fun
        (#{<<"ref">> := Ref, <<"dependsOn">> := Edges}) when is_binary(Ref), is_list(Edges) ->
            lists:all(fun(Edge) -> lists:member(Edge, ComponentRefs) end, Edges) andalso
                length(Edges) =:= length(lists:usort(Edges));
        (_) -> false
    end, Dependencies),
    case Valid of
        true ->
            Refs = [maps:get(<<"ref">>, D) || D <- Dependencies],
            length(Refs) =:= length(lists:usort(Refs)) andalso
                lists:sort(Refs) =:= lists:sort(ComponentRefs);
        false ->
            false
    end.

update_logic_candidate_boms_reconcile(First, Second) ->
    case {update_logic_normalize_candidate_bom(First), update_logic_normalize_candidate_bom(Second)} of
        {{ok, Normalized}, {ok, Normalized}} -> ok;
        {{ok, _}, {ok, _}} -> {error, <<"candidate BOM graphs differ">>};
        _ -> {error, <<"invalid or incomplete candidate BOM">>}
    end.

update_logic_normalize_candidate_bom(#{
    <<"bomFormat">> := <<"CycloneDX">>, <<"specVersion">> := Spec,
    <<"version">> := Version, <<"metadata">> := #{<<"properties">> := Metadata},
    <<"components">> := Components, <<"dependencies">> := Dependencies
} = Bom) when
    is_binary(Spec), Spec =/= <<>>, is_integer(Version), Version > 0,
    is_list(Components), Components =/= [], is_list(Dependencies)
->
    ValidMetadata = update_logic_bom_native_platforms(Components) andalso
        update_logic_bom_property(Metadata, <<"opendsc:complete-release">>) =:=
        {ok, <<"true">>} andalso
        update_logic_bom_property(Metadata, <<"opendsc:inventory-scope">>) =:=
            {ok, <<"complete-release-tool">>},
    Normalized = [update_logic_normalize_candidate_component(C) || C <- Components],
    case ValidMetadata andalso lists:all(fun({ok, _}) -> true; (_) -> false end, Normalized) of
        true ->
            Cs = [C || {ok, C} <- Normalized],
            Refs = [maps:get(<<"bom-ref">>, C) || C <- Cs],
            case length(Refs) =:= length(lists:usort(Refs)) andalso
                update_logic_bom_dependencies(Dependencies, Refs)
            of
                true ->
                    Edges = [D#{<<"dependsOn">> => lists:sort(maps:get(<<"dependsOn">>, D))}
                        || D <- Dependencies],
                    {ok, Bom#{<<"components">> => lists:sort(Cs),
                        <<"dependencies">> => lists:sort(Edges)}};
                false ->
                    error
            end;
        false ->
            error
    end;
update_logic_normalize_candidate_bom(_) ->
    error.

update_logic_normalize_candidate_component(#{
    <<"bom-ref">> := Ref, <<"type">> := Type, <<"name">> := Name,
    <<"version">> := Version, <<"hashes">> := Hashes, <<"properties">> := Properties
} = Component) when is_list(Hashes), is_list(Properties) ->
    ValidProperties = lists:all(fun
        (#{<<"name">> := Key, <<"value">> := Value} = Property) ->
            map_size(Property) =:= 2 andalso update_logic_nonempty_binary(Key) andalso
                update_logic_nonempty_binary(Value);
        (_) -> false
    end, Properties),
    case ValidProperties of
        true ->
            Keys = [maps:get(<<"name">>, P) || P <- Properties],
            Sha = [H || #{<<"alg">> := <<"SHA-256">>, <<"content">> := H} <- Hashes],
            Groups = case update_logic_bom_property(Properties, <<"opendsc:groups">>) of
                {ok, Value} -> binary:split(Value, <<",">>, [global]);
                error -> []
            end,
            Shipped = update_logic_bom_property(Properties, <<"opendsc:shipped">>),
            Evidence = update_logic_bom_property(Properties, <<"opendsc:evidence">>),
            case
                lists:all(fun update_logic_nonempty_binary/1, [Ref, Type, Name, Version]) andalso
                    length(Keys) =:= length(lists:usort(Keys)) andalso
                    length(Hashes) =:= 1 andalso length(Sha) =:= 1 andalso
                    is_binary(hd(Sha)) andalso
                    re:run(hd(Sha), <<"^[0-9a-f]{64}$">>, [{capture, none}]) =:= match andalso
                    Groups =/= [] andalso length(Groups) =:= length(lists:usort(Groups)) andalso
                    lists:all(fun(G) -> lists:member(G, [
                        <<"runtime">>, <<"build">>, <<"documentation">>, <<"test">>
                    ]) end, Groups) andalso
                    (Shipped =:= {ok, <<"true">>} orelse Shipped =:= {ok, <<"false">>}) andalso
                    case Evidence of {ok, Value2} -> update_logic_nonempty_binary(Value2); _ -> false end
            of
                true ->
                    StableProperties = [
                        P || P <- Properties, maps:get(<<"name">>, P) =/= <<"opendsc:evidence">>
                    ],
                    {ok, Component#{<<"properties">> => lists:sort(StableProperties)}};
                false ->
                    error
            end;
        false ->
            error
    end;
update_logic_normalize_candidate_component(_) ->
    error.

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
