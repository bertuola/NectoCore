-module(opendsc_osv_tests).
-include_lib("eunit/include/eunit.hrl").

protocol_test_() ->
    {timeout, 120, fun protocol/0}.

protocol() ->
    Base =
        case os:getenv("REBAR_BASE_DIR") of
            false -> "_build";
            Value -> Value
        end,
    Root = filename:join(Base, "osv-protocol-" ++ os:getpid()),
    Source = filename:join(Root, "opendsc_osv_subject.erl"),
    ok = filelib:ensure_dir(Source),
    {ok, Script} = file:read_file("scripts/dependencies.escript"),
    [_, Body] = binary:split(Script, <<"\n">>),
    Subject = binary:replace(Body, <<"-mode(compile).">>, <<
        "-module(opendsc_osv_subject).\n"
        "-export([osv_pages/2,osv_request/3,audit_package_results/3,audit_result/4,scanner_lock/1,native_system_platform/2])."
    >>),
    ok = file:write_file(Source, Subject),
    try
        {ok, M, Beam} = compile:file(Source, [binary, return_errors, nowarn_unused_function]),
        {module, M} = code:load_binary(M, Source, Beam),
        try
            pages(),
            reports(),
            supported_identities(),
            native_system_platform(),
            provider_lock(),
            transport()
        after
            code:delete(M),
            code:purge(M)
        end
    after
        ok = file:delete(Source),
        ok = file:del_dir(Root)
    end.

pages() ->
    Query = #{<<"package">> => #{<<"purl">> => <<"pkg:hex/proper@1.5.0">>}},
    A = advisory(<<"first">>),
    B = advisory(<<"second">>),
    Git = #{
        <<"ranges">> => [
            #{
                <<"type">> => <<"GIT">>,
                <<"repo">> => <<"https://example.org/upstream">>,
                <<"events">> => [#{<<"introduced">> => <<"0">>}]
            }
        ]
    },
    WithGit = A#{<<"affected">> => [Git | maps:get(<<"affected">>, A)]},
    ?assertEqual(
        [WithGit],
        opendsc_osv_subject:osv_pages(Query, fun(_) ->
            encode(#{<<"vulns">> => [WithGit]})
        end)
    ),
    Fetch = fun(Q) ->
        case maps:find(<<"page_token">>, Q) of
            error ->
                ?assertEqual(Query, Q),
                encode(#{<<"vulns">> => [A], <<"next_page_token">> => <<"next">>});
            {ok, <<"next">>} ->
                ?assertEqual(Query#{<<"page_token">> => <<"next">>}, Q),
                encode(#{<<"vulns">> => [B]})
        end
    end,
    ?assertEqual([A, B], opendsc_osv_subject:osv_pages(Query, Fetch)),
    ?assertEqual([], opendsc_osv_subject:osv_pages(Query, fun(_) -> <<"{}">> end)),
    lists:foreach(
        fun(Bytes) ->
            rejected(fun() -> opendsc_osv_subject:osv_pages(Query, fun(_) -> Bytes end) end)
        end,
        [
            <<>>,
            <<"{invalid">>,
            <<"null">>,
            <<"[]">>,
            <<"{\"error\":\"service\"}">>,
            <<"{\"vulns\":[],\"vulns\":[]}">>,
            <<"{} {}">>,
            <<"{\"vulns\":null}">>,
            <<"{\"vulns\":{}}">>,
            encode(#{<<"vulns">> => [A, A]}),
            encode(#{<<"vulns">> => [#{}]}),
            encode(#{<<"vulns">> => [A#{<<"affected">> => []}]}),
            encode(#{<<"vulns">> => [A#{<<"affected">> => [#{}]}]}),
            encode(#{<<"next_page_token">> => null}),
            encode(#{<<"next_page_token">> => <<"repeated">>})
        ]
    ),
    Duplicate = fun(Q) ->
        case maps:is_key(<<"page_token">>, Q) of
            false -> encode(#{<<"vulns">> => [A], <<"next_page_token">> => <<"next">>});
            true -> encode(#{<<"vulns">> => [A]})
        end
    end,
    rejected(fun() -> opendsc_osv_subject:osv_pages(Query, Duplicate) end),
    Interrupted = fun(Q) ->
        case maps:is_key(<<"page_token">>, Q) of
            false -> encode(#{<<"vulns">> => [A], <<"next_page_token">> => <<"next">>});
            true -> throw({dependency_error, 2, <<"interrupted service">>})
        end
    end,
    rejected(fun() -> opendsc_osv_subject:osv_pages(Query, Interrupted) end).

provider_lock() ->
    Lock = #{provider => otp_osv_api, version => "v1", url => "https://api.osv.dev/v1/query"},
    ?assertEqual(ok, opendsc_osv_subject:scanner_lock(Lock)),
    lists:foreach(
        fun(Invalid) ->
            rejected(fun() -> opendsc_osv_subject:scanner_lock(Invalid) end)
        end,
        [
            Lock#{url => "http://127.0.0.1"},
            Lock#{version => "v2"},
            Lock#{provider => ignored},
            Lock#{assets => []},
            maps:remove(url, Lock)
        ]
    ).

native_system_platform() ->
    Lock = #{distribution => "ubuntu", release => "26.04", architecture => "amd64"},
    ?assertEqual(
        ok,
        opendsc_osv_subject:native_system_platform(
            Lock, <<"ID=ubuntu\nVERSION_ID=\"26.04\"\n">>
        )
    ),
    lists:foreach(
        fun({Input, Release}) ->
            rejected(fun() -> opendsc_osv_subject:native_system_platform(Input, Release) end)
        end,
        [
            {Lock, <<"ID=ubuntu\nVERSION_ID=\"24.04\"\n">>},
            {Lock#{release => "24.04"}, <<"ID=ubuntu\nVERSION_ID=\"24.04\"\n">>},
            {Lock, <<"ID=ubuntu\nID=debian\nVERSION_ID=\"26.04\"\n">>},
            {Lock, <<"ID=ubuntu\nVERSION_ID=\"26.04\"\nVERSION_ID=\"24.04\"\n">>},
            {Lock#{architecture => "arm64"}, <<"ID=ubuntu\nVERSION_ID=\"26.04\"\n">>},
            {Lock#{release => "28.04"}, <<"ID=ubuntu\nVERSION_ID=\"28.04\"\n">>}
        ]
    ).

supported_identities() ->
    Nuget = #{
        source => {bundled, <<"validator:linux-amd64">>},
        name => <<"System.Text.Json">>,
        version => <<"10.0.14">>,
        ecosystem => nuget,
        purl => <<"pkg:nuget/system.text.json@10.0.14">>,
        groups => [build],
        shipped => false
    },
    Deb = #{
        source => {bundled, <<"system:ubuntu:24.04:amd64">>},
        name => <<"libc6">>,
        version => <<"2.39-0ubuntu8.9">>,
        ecosystem => deb,
        purl => <<"pkg:deb/ubuntu/libc6@2.39-0ubuntu8.9?arch=amd64&distro=ubuntu-24.04">>,
        source_package => <<"glibc">>,
        source_version => <<"2.39-0ubuntu8.9">>,
        groups => [runtime],
        shipped => false
    },
    Finding = advisory(<<"UBUNTU-UNFILTERED">>),
    Queries = [
        #{<<"package">> => #{<<"purl">> => maps:get(purl, Nuget)}},
        #{
            <<"package">> => #{<<"name">> => <<"glibc">>, <<"ecosystem">> => <<"Ubuntu:24.04">>},
            <<"version">> => <<"2.39-0ubuntu8.9">>
        }
    ],
    Fetch = fun(Q) ->
        ?assert(lists:member(Q, Queries)),
        case maps:is_key(<<"version">>, Q) of
            true -> encode(#{<<"vulns">> => [Finding]});
            false -> <<"{}">>
        end
    end,
    {1, Report} = opendsc_osv_subject:audit_package_results([Nuget, Deb], #{}, Fetch),
    [N, D] = maps:get(<<"checked_packages">>, Report),
    ?assertEqual(<<"NuGet">>, maps:get(<<"ecosystem">>, maps:get(<<"package">>, N))),
    ?assertEqual(<<"Ubuntu:24.04">>, maps:get(<<"ecosystem">>, maps:get(<<"package">>, D))),
    ?assertEqual(lists:last(Queries), maps:get(<<"advisory_query">>, D)),
    ?assertEqual([Finding], maps:get(<<"vulnerabilities">>, D)),
    Deb26 = Deb#{
        source => {bundled, <<"system:ubuntu:26.04:amd64">>},
        version => <<"2.43-2ubuntu2.7">>,
        purl => <<"pkg:deb/ubuntu/libc6@2.43-2ubuntu2.7?arch=amd64&distro=ubuntu-26.04">>,
        source_version => <<"2.43-2ubuntu2.7">>
    },
    Query26 = #{
        <<"package">> => #{<<"name">> => <<"glibc">>, <<"ecosystem">> => <<"Ubuntu:26.04">>},
        <<"version">> => <<"2.43-2ubuntu2.7">>
    },
    {1, Report26} = opendsc_osv_subject:audit_package_results([Deb26], #{}, fun(Q) ->
        ?assertEqual(Query26, Q),
        encode(#{<<"vulns">> => [Finding]})
    end),
    [Checked26] = maps:get(<<"checked_packages">>, Report26),
    ?assertEqual(Query26, maps:get(<<"advisory_query">>, Checked26)),
    ?assertEqual([Finding], maps:get(<<"vulnerabilities">>, Checked26)),
    {2, _} = opendsc_osv_subject:audit_package_results(
        [Deb26#{purl => maps:get(purl, Deb)}], #{}, fun(_) -> error(unexpected_query) end
    ),
    Go = Nuget#{
        ecosystem => golang,
        name => <<"example.org/module">>,
        version => <<"v1.2.3-0.20260102030405-abcdef123456">>,
        purl => <<"pkg:golang/example.org/module@v1.2.3-0.20260102030405-abcdef123456">>
    },
    {0, GoReport} = opendsc_osv_subject:audit_package_results([Go], #{}, fun(Q) ->
        ?assertEqual(#{<<"package">> => #{<<"purl">> => maps:get(purl, Go)}}, Q),
        <<"{}">>
    end),
    [GoChecked] = maps:get(<<"checked_packages">>, GoReport),
    ?assertEqual(<<"Go">>, maps:get(<<"ecosystem">>, maps:get(<<"package">>, GoChecked))),
    Other = Nuget#{source => {bundled, <<"validator:windows-amd64">>}, groups => [test]},
    {0, Distinct} = opendsc_osv_subject:audit_package_results(
        [Nuget, Other], #{}, fun(_) -> <<"{}">> end
    ),
    [First, Second] = maps:get(<<"checked_packages">>, Distinct),
    ?assertEqual([<<"build">>], maps:get(<<"inventory_groups">>, First)),
    ?assertEqual([<<"test">>], maps:get(<<"inventory_groups">>, Second)),
    ?assertNotEqual(maps:get(<<"inventory_ref">>, First), maps:get(<<"inventory_ref">>, Second)),
    {0, Reordered} = opendsc_osv_subject:audit_result(0, [Second, First], [Nuget, Other], #{}),
    ?assertEqual(
        [<<"test">>],
        maps:get(
            <<"inventory_groups">>,
            hd(maps:get(<<"checked_packages">>, Reordered))
        )
    ),
    lists:foreach(
        fun(Raw) ->
            {2, Invalid} = opendsc_osv_subject:audit_result(0, Raw, [Nuget, Other], #{}),
            ?assertEqual(<<"error">>, maps:get(<<"outcome">>, Invalid))
        end,
        [
            [First],
            [First, First],
            [First#{<<"advisory_query">> => #{}}, Second],
            [First#{<<"package">> => maps:get(<<"package">>, D)}, Second]
        ]
    ),
    lists:foreach(
        fun(Bad) ->
            {2, Error} = opendsc_osv_subject:audit_package_results(
                [Nuget, Bad],
                #{},
                fun(_) -> error(query_before_complete_identity_validation) end
            ),
            ?assertEqual(<<"error">>, maps:get(<<"outcome">>, Error)),
            ?assertEqual([], maps:get(<<"checked_packages">>, Error)),
            ?assert(is_binary(maps:get(<<"error">>, Error)))
        end,
        [
            Nuget#{purl => <<"pkg:hex/not-nuget@1.0.0">>},
            Nuget#{ecosystem => unknown},
            maps:remove(source_package, Deb),
            Deb#{source_version => <<"not a version">>},
            Deb#{source => {bundled, <<"system:other">>}},
            #{
                source => {bundled, <<"otp:29.1.2">>},
                name => <<"kernel">>,
                version => <<"11.0.4">>,
                groups => [runtime],
                shipped => true
            }
        ]
    ).

reports() ->
    C = #{
        source => hex,
        name => <<"proper">>,
        version => <<"1.5.0">>,
        groups => [build, documentation, test],
        shipped => false
    },
    {0, Clean} = opendsc_osv_subject:audit_package_results([C], #{}, fun(Query) ->
        ?assertEqual(#{<<"package">> => #{<<"purl">> => <<"pkg:hex/proper@1.5.0">>}}, Query),
        <<"{}">>
    end),
    ?assertEqual(<<"clean">>, maps:get(<<"outcome">>, Clean)),
    [Checked] = maps:get(<<"checked_packages">>, Clean),
    ?assertEqual(
        [<<"build">>, <<"documentation">>, <<"test">>], maps:get(<<"inventory_groups">>, Checked)
    ),
    A = advisory(<<"unfiltered">>),
    {1, Vulnerable} = opendsc_osv_subject:audit_package_results([C], #{}, fun(_) ->
        encode(#{<<"vulns">> => [A]})
    end),
    ?assertEqual(<<"vulnerable">>, maps:get(<<"outcome">>, Vulnerable)),
    [Found] = maps:get(<<"checked_packages">>, Vulnerable),
    ?assertEqual([A], maps:get(<<"vulnerabilities">>, Found)),
    {2, Error} = opendsc_osv_subject:audit_package_results([C], #{}, fun(_) ->
        throw({dependency_error, 2, <<"service unavailable">>})
    end),
    ?assertEqual(<<"error">>, maps:get(<<"outcome">>, Error)),
    ?assertEqual(<<"service unavailable">>, maps:get(<<"error">>, Error)),
    {2, Malformed} = opendsc_osv_subject:audit_package_results([C], #{}, fun(_) ->
        <<"{malformed">>
    end),
    ?assert(is_binary(maps:get(<<"error">>, Malformed))).

transport() ->
    {ok, _} = application:ensure_all_started(inets),
    {ok, _} = application:ensure_all_started(ssl),
    with_server(
        <<"HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}">>,
        fun(URL) -> ?assertEqual(<<"{}">>, request(URL)) end
    ),
    lists:foreach(
        fun(Response) ->
            with_server(Response, fun(URL) -> rejected(fun() -> request(URL) end) end)
        end,
        [
            <<"HTTP/1.1 503 Unavailable\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}">>,
            <<"HTTP/1.1 302 Found\r\nLocation: https://api.osv.dev/v1/query\r\nContent-Length: 0\r\nConnection: close\r\n\r\n">>,
            <<"HTTP/1.1 200 OK\r\nContent-Length: 10\r\nConnection: close\r\n\r\n{}">>
        ]
    ),
    with_server(
        <<"HTTP/1.1 200 OK\r\nContent-Length: 33554433\r\nConnection: close\r\n\r\n">>,
        fun(URL) ->
            try request(URL) of
                Value -> error({accepted_oversized_response, Value})
            catch
                throw:{dependency_error, 2, Message} ->
                    ?assertNotEqual(
                        nomatch,
                        binary:match(iolist_to_binary(Message), <<"body">>)
                    )
            end
        end
    ),
    {ok, Socket} = gen_tcp:listen(0, [{ip, {127, 0, 0, 1}}]),
    {ok, {_, Port}} = inet:sockname(Socket),
    ok = gen_tcp:close(Socket),
    rejected(fun() -> request("http://127.0.0.1:" ++ integer_to_list(Port)) end),
    rejected(fun() ->
        opendsc_osv_subject:osv_request(
            "https://api.osv.dev/v1/query",
            #{},
            erlang:monotonic_time(millisecond) - 1
        )
    end),
    untrusted_tls().

untrusted_tls() ->
    CertOptions = [{key, {rsa, 2048, 65537}}, {digest, sha256}],
    Config = public_key:pkix_test_data(#{root => CertOptions, peer => CertOptions}),
    {ok, Listen} = ssl:listen(0, [binary, {active, false}, {ip, {127, 0, 0, 1}} | Config]),
    {ok, {_, Port}} = ssl:sockname(Listen),
    {Pid, Ref} = spawn_monitor(fun() ->
        {ok, Transport} = ssl:transport_accept(Listen, 15000),
        case ssl:handshake(Transport, 15000) of
            {error, _} ->
                ok;
            {ok, Client} ->
                {ok, _} = ssl:recv(Client, 0, 15000),
                ok = ssl:send(Client, <<"HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n{}">>),
                ok = ssl:close(Client)
        end
    end),
    try
        try request("https://127.0.0.1:" ++ integer_to_list(Port)) of
            Value -> error({accepted_untrusted_tls, Value})
        catch
            throw:{dependency_error, 2, Message} ->
                ?assertMatch(
                    {_, {_, _}},
                    {Message, binary:match(iolist_to_binary(Message), <<"unknown_ca">>)}
                )
        end
    after
        ok = ssl:close(Listen),
        receive
            {'DOWN', Ref, process, Pid, normal} -> ok;
            {'DOWN', Ref, process, Pid, Reason} -> error({tls_server_failed, Reason})
        after 16000 ->
            exit(Pid, kill),
            error(tls_server_timeout)
        end
    end.

request(URL) ->
    opendsc_osv_subject:osv_request(URL, #{}, erlang:monotonic_time(millisecond) + 15000).

with_server(Response, Fun) ->
    {ok, Listen} = gen_tcp:listen(0, [binary, {active, false}, {ip, {127, 0, 0, 1}}]),
    {ok, {_, Port}} = inet:sockname(Listen),
    {Pid, Ref} = spawn_monitor(fun() ->
        {ok, Client} = gen_tcp:accept(Listen, 15000),
        {ok, _} = gen_tcp:recv(Client, 0, 15000),
        ok = gen_tcp:send(Client, Response),
        ok = gen_tcp:close(Client)
    end),
    try
        Fun("http://127.0.0.1:" ++ integer_to_list(Port))
    after
        ok = gen_tcp:close(Listen),
        receive
            {'DOWN', Ref, process, Pid, normal} -> ok;
            {'DOWN', Ref, process, Pid, Reason} -> error({server_failed, Reason})
        after 16000 ->
            exit(Pid, kill),
            error(server_timeout)
        end
    end.

encode(Value) ->
    iolist_to_binary(json:encode(Value)).

advisory(ID) ->
    #{
        <<"id">> => ID,
        <<"affected">> => [
            #{
                <<"package">> => #{<<"name">> => <<"proper">>, <<"ecosystem">> => <<"Hex">>},
                <<"ranges">> => [
                    #{<<"type">> => <<"SEMVER">>, <<"events">> => [#{<<"introduced">> => <<"0">>}]}
                ]
            }
        ]
    }.

rejected(Fun) ->
    try Fun() of
        Value -> error({accepted_invalid_osv_response, Value})
    catch
        throw:{dependency_error, 2, Message} ->
            ?assert(byte_size(iolist_to_binary(Message)) > 0)
    end.
