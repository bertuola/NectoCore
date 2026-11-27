-module(opendsc_doic_tls_tests).
-include_lib("eunit/include/eunit.hrl").

valid_authority_material_test() ->
    with_material(client, fun(Settings, _) ->
        ?assertEqual(ok, opendsc_doic_tls:validate_material(Settings))
    end).

writer_identity_is_leaf_certificate_fingerprint_test() ->
    with_material(client, fun(Settings, _) ->
        {ok, Pem} = file:read_file(maps:get(doic_authority_client_cert_file, Settings)),
        [{'Certificate', Leaf, not_encrypted} | _] = public_key:pem_decode(Pem),
        Expected = binary:encode_hex(crypto:hash(sha256, Leaf), lowercase),
        ?assertEqual({ok, Expected}, opendsc_doic_tls:writer_identity(Settings))
    end).

replacing_client_credential_changes_writer_identity_test() ->
    with_material(client, fun(Settings, Fixture) ->
        {ok, Original} = opendsc_doic_tls:writer_identity(Settings),
        #{certfile := Certificate, keyfile := Key} = opendsc_tls_test_support:write_files(
            Fixture, wrong_san
        ),
        {ok, Replacement} = opendsc_doic_tls:writer_identity(Settings#{
            doic_authority_client_cert_file => Certificate,
            doic_authority_client_key_file => Key
        }),
        ?assertNotEqual(Original, Replacement)
    end).

loaded_material_is_checked_and_complete_test() ->
    with_material(client, fun(Settings, _) ->
        CaPath = maps:get(doic_authority_ca_file, Settings),
        CertPath = maps:get(doic_authority_client_cert_file, Settings),
        {ok, CaPem} = file:read_file(CaPath),
        {ok, CertPem} = file:read_file(CertPath),
        ok = file:write_file(CaPath, <<CaPem/binary, CaPem/binary>>),
        ok = file:write_file(CertPath, <<CertPem/binary, CertPem/binary>>),
        {ok, Material} = opendsc_doic_tls:load_material(Settings),
        ?assertEqual('ECPrivateKey', element(1, maps:get(key, Material))),
        Ca = [Der || {'Certificate', Der, not_encrypted} <- public_key:pem_decode(CaPem)],
        Cert = [Der || {'Certificate', Der, not_encrypted} <- public_key:pem_decode(CertPem)],
        ?assertEqual(
            [crypto:hash(sha256, Der) || Der <- Ca ++ Ca],
            [crypto:hash(sha256, Der) || Der <- maps:get(cacerts, Material)]
        ),
        ?assertEqual(
            [crypto:hash(sha256, Der) || Der <- Cert ++ Cert],
            [crypto:hash(sha256, Der) || Der <- maps:get(certificate_chain, Material)]
        )
    end).

invalid_client_certificate_and_key_test() ->
    lists:foreach(
        fun(Variant) ->
            with_material(Variant, fun(Settings, _) ->
                ?assertEqual(
                    {error, invalid_material}, opendsc_doic_tls:validate_material(Settings)
                ),
                ?assertEqual(
                    {error, invalid_material}, opendsc_doic_tls:load_material(Settings)
                )
            end)
        end,
        [expired, not_yet_valid, malformed_file, key_mismatch]
    ).

unsafe_material_files_are_rejected_test() ->
    with_material(client, fun(Settings, Fixture) ->
        Key = maps:get(doic_authority_client_key_file, Settings),
        ok = file:change_mode(Key, 8#644),
        ?assertEqual({error, invalid_material}, opendsc_doic_tls:validate_material(Settings)),
        ok = file:change_mode(Key, 8#600),
        Link = filename:join(maps:get(directory, Fixture), "client-key-link"),
        ok = file:make_symlink(Key, Link),
        ?assertEqual(
            {error, invalid_material},
            opendsc_doic_tls:validate_material(Settings#{doic_authority_client_key_file => Link})
        ),
        ?assertEqual(
            {error, invalid_material},
            opendsc_doic_tls:validate_material(Settings#{doic_authority_ca_file => <<"missing">>})
        ),
        HardLink = filename:join(maps:get(directory, Fixture), "client-key-hardlink"),
        ok = file:make_link(Key, HardLink),
        ?assertEqual({error, invalid_material}, opendsc_doic_tls:validate_material(Settings))
    end).

invalid_material_paths_are_rejected_test() ->
    with_material(client, fun(Settings, _) ->
        lists:foreach(
            fun(Path) ->
                ?assertEqual(
                    {error, invalid_material},
                    opendsc_doic_tls:validate_material(Settings#{doic_authority_ca_file => Path})
                )
            end,
            [[], <<>>, <<0>>, <<255>>, [invalid], [47 | invalid], binary:copy(<<"a">>, 4097)]
        )
    end).

malformed_or_oversized_ca_is_rejected_test() ->
    with_material(client, fun(Settings, Fixture) ->
        Path = filename:join(maps:get(directory, Fixture), "bad-ca"),
        lists:foreach(
            fun(Bytes) ->
                ok = file:write_file(Path, Bytes),
                ?assertEqual(
                    {error, invalid_material},
                    opendsc_doic_tls:validate_material(Settings#{doic_authority_ca_file => Path})
                )
            end,
            [
                <<"not a certificate">>,
                <<"-----BEGIN CERTIFICATE-----\nMAA=\n-----END CERTIFICATE-----\n">>,
                <<"-----BEGIN CERTIFICATE-----\n!!!!\n-----END CERTIFICATE-----\n">>,
                binary:copy(<<"x">>, 65537)
            ]
        ),
        ok
    end).

mutual_tls_uses_loaded_material_and_checks_server_identity_test() ->
    with_tls_listener(fun(Fixture, Port) ->
        Settings = connection_settings(Fixture, Port),
        {ok, Expected} = opendsc_doic_tls:writer_identity(Settings),
        {ok, Socket, Writer} = opendsc_doic_tls:connect_bound(Settings),
        try
            ?assertEqual(Expected, Writer),
            ok = ssl:send(Socket, <<"ping">>),
            ?assertEqual({ok, <<"pong">>}, ssl:recv(Socket, 4, 5000))
        after
            ok = ssl:close(Socket)
        end
    end).

mutual_tls_rejects_wrong_server_identity_test() ->
    with_tls_listener(fun(Fixture, Port) ->
        Settings = (connection_settings(Fixture, Port))#{
            doic_authority_server_identity => <<"wrong.example.net">>
        },
        ?assertMatch({error, _}, opendsc_doic_tls:connect(Settings))
    end).

mutual_tls_rejects_untrusted_server_test() ->
    with_tls_listener(fun(Fixture, Port) ->
        Settings = connection_settings(Fixture, Port),
        UntrustedCa = filename:join(maps:get(directory, Fixture), "untrusted-root.pem"),
        UntrustedRoots = proplists:get_value(cacerts, maps:get(untrusted, Fixture)),
        ok = file:write_file(
            UntrustedCa,
            public_key:pem_encode([{'Certificate', Der, not_encrypted} || Der <- UntrustedRoots])
        ),
        ?assertMatch(
            {error, _},
            opendsc_doic_tls:connect(Settings#{doic_authority_ca_file => UntrustedCa})
        )
    end).

mutual_tls_server_rejects_untrusted_client_test() ->
    with_tls_listener(fun(Fixture, Port) ->
        Settings = connection_settings(Fixture, Port),
        #{certfile := Cert, keyfile := Key} = opendsc_tls_test_support:write_files(
            Fixture, untrusted
        ),
        case
            opendsc_doic_tls:connect(Settings#{
                doic_authority_client_cert_file => Cert,
                doic_authority_client_key_file => Key
            })
        of
            {error, tls_unavailable} ->
                ok;
            {ok, Socket} ->
                try
                    case ssl:send(Socket, <<"ping">>) of
                        ok -> ?assertMatch({error, _}, ssl:recv(Socket, 4, 5000));
                        {error, _} -> ok
                    end
                after
                    ssl:close(Socket)
                end
        end
    end).

mutual_tls_rejects_invalid_settings_test() ->
    with_material(client, fun(Settings, _) ->
        Base = Settings#{
            doic_authority_endpoint => <<"https://authority.example.net/v1">>,
            doic_authority_server_identity => <<"authority.example.net">>,
            doic_authority_connect_timeout_ms => 3000
        },
        lists:foreach(
            fun(Invalid) ->
                ?assertEqual({error, invalid_settings}, opendsc_doic_tls:connect(Invalid))
            end,
            [
                Base#{doic_authority_endpoint => <<"http://authority.example.net/v1">>},
                Base#{doic_authority_endpoint => <<"https://user@authority.example.net/v1">>},
                Base#{doic_authority_endpoint => <<"https://authority.example.net/v1#f">>},
                Base#{doic_authority_server_identity => <<"127.0.0.1">>},
                Base#{doic_authority_server_identity => <<"*.example.net">>},
                Base#{doic_authority_connect_timeout_ms => 99},
                maps:remove(doic_authority_endpoint, Base)
            ]
        )
    end).

expired_deadline_prevents_connection_test() ->
    with_material(client, fun(Settings, _) ->
        Connection = Settings#{
            doic_authority_endpoint => <<"https://127.0.0.1:1/authority">>,
            doic_authority_server_identity => <<"node.example.net">>,
            doic_authority_connect_timeout_ms => 3000
        },
        ?assertEqual(
            {error, authority_timeout},
            opendsc_doic_tls:connect_bound(Connection, erlang:monotonic_time(millisecond) - 1)
        )
    end).

connection_settings(Fixture, Port) ->
    #{cacertfile := Ca, certfile := Cert, keyfile := Key} =
        opendsc_tls_test_support:write_files(Fixture, client),
    #{
        doic_authority_endpoint => iolist_to_binary(
            io_lib:format("https://127.0.0.1:~B/authority", [Port])
        ),
        doic_authority_server_identity => <<"node.example.net">>,
        doic_authority_connect_timeout_ms => 3000,
        doic_authority_ca_file => Ca,
        doic_authority_client_cert_file => Cert,
        doic_authority_client_key_file => Key
    }.

with_tls_listener(Fun) ->
    {ok, Started} = application:ensure_all_started(ssl),
    try
        opendsc_tls_test_support:with_fixture("/tmp", fun(Fixture) ->
            Options = [
                binary,
                {active, false},
                {ip, {127, 0, 0, 1}},
                {fail_if_no_peer_cert, true}
                | opendsc_tls_test_support:options(Fixture, server)
            ],
            {ok, Listener} = ssl:listen(0, Options),
            {ok, {_, Port}} = ssl:sockname(Listener),
            {Server, Monitor} = spawn_monitor(fun() ->
                case ssl:transport_accept(Listener, 5000) of
                    {ok, Transport} ->
                        case ssl:handshake(Transport, 5000) of
                            {ok, Socket} ->
                                case ssl:recv(Socket, 4, 5000) of
                                    {ok, <<"ping">>} -> ssl:send(Socket, <<"pong">>);
                                    _ -> ok
                                end,
                                ssl:close(Socket);
                            {error, _} ->
                                ok
                        end;
                    {error, _} ->
                        ok
                end
            end),
            try
                Fun(Fixture, Port)
            after
                ok = ssl:close(Listener),
                receive
                    {'DOWN', Monitor, process, Server, _} -> ok
                after 6000 ->
                    exit(Server, kill),
                    receive
                        {'DOWN', Monitor, process, Server, _} -> ok
                    end
                end
            end
        end)
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

with_material(Variant, Fun) ->
    opendsc_tls_test_support:with_fixture("/tmp", fun(Fixture) ->
        #{cacertfile := Ca, certfile := Cert, keyfile := Key} =
            opendsc_tls_test_support:write_files(Fixture, Variant),
        Fun(
            #{
                doic_authority_ca_file => Ca,
                doic_authority_client_cert_file => Cert,
                doic_authority_client_key_file => Key
            },
            Fixture
        )
    end).
