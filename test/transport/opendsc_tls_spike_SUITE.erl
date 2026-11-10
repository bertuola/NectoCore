-module(opendsc_tls_spike_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("kernel/include/file.hrl").
-include_lib("diameter/include/diameter.hrl").
-include_lib("public_key/include/public_key.hrl").
-export([suite/0, all/0, init_per_suite/1, end_per_suite/1]).
-export([
    suite_credentials/1,
    fixture_profiles/1,
    direct_tls/1,
    tls12_compatibility/1,
    tls12_requires_opt_in/1,
    mutual_certificate_required/1,
    invalid_certificates_rejected/1,
    plaintext_rejected/1,
    public_metadata_boundary/1,
    fixture_identities/1,
    temporary_credentials_cleaned/1,
    capabilities/4
]).

suite() ->
    [{timetrap, {seconds, 30}}].

all() ->
    [
        suite_credentials,
        fixture_profiles,
        direct_tls,
        tls12_compatibility,
        tls12_requires_opt_in,
        mutual_certificate_required,
        invalid_certificates_rejected,
        plaintext_rejected,
        public_metadata_boundary,
        fixture_identities,
        temporary_credentials_cleaned
    ].

init_per_suite(Config) ->
    {ok, Started} = application:ensure_all_started(ssl),
    {ok, DiameterStarted} = application:ensure_all_started(diameter),
    Applications = lists:reverse(DiameterStarted) ++ lists:reverse(Started),
    try
        Fixture = opendsc_tls_test_support:create_files(?config(priv_dir, Config)),
        [{tls_fixture, Fixture}, {started_applications, Applications} | Config]
    catch
        Class:Reason:Stacktrace ->
            stop_applications(Applications),
            erlang:raise(Class, Reason, Stacktrace)
    end.

end_per_suite(Config) ->
    try
        opendsc_tls_test_support:delete_fixture(?config(tls_fixture, Config))
    after
        stop_applications(?config(started_applications, Config))
    end.

stop_applications(Applications) ->
    lists:foreach(fun(App) -> ok = application:stop(App) end, Applications).

suite_credentials(Config) ->
    Fixture = ?config(tls_fixture, Config),
    ?assertMatch(#{directory := _, files := _}, Fixture),
    {ok, DirectoryInfo} = file:read_file_info(maps:get(directory, Fixture)),
    ?assertEqual(8#700, DirectoryInfo#file_info.mode band 8#777),
    EncodedConfig = term_to_binary(Config),
    maps:foreach(
        fun(_Variant, Paths) ->
            lists:foreach(
                fun(Path) ->
                    {ok, Info} = file:read_file_info(Path),
                    ?assertEqual(8#600, Info#file_info.mode band 8#777)
                end,
                maps:values(Paths)
            ),
            {ok, PEM} = file:read_file(maps:get(keyfile, Paths)),
            [{_Type, DER, not_encrypted}] = public_key:pem_decode(PEM),
            ?assertEqual(nomatch, binary:match(EncodedConfig, PEM)),
            ?assertEqual(nomatch, binary:match(EncodedConfig, DER))
        end,
        maps:get(files, Fixture)
    ).

fixture_profiles(Config) ->
    opendsc_tls_test_support:with_fixture(?config(priv_dir, Config), fun(Fixture) ->
        lists:foreach(
            fun(Role) ->
                Default = opendsc_tls_test_support:options(Fixture, Role),
                ?assertEqual(undefined, proplists:get_value(supported_groups, Default)),
                ?assertEqual(['tlsv1.3'], proplists:get_value(versions, Default)),
                ?assertEqual(undefined, proplists:get_value(reuse_sessions, Default)),
                ?assertEqual(disabled, proplists:get_value(session_tickets, Default)),
                Compatibility = opendsc_tls_test_support:options(
                    Fixture, Role, tls12_compatibility
                ),
                ?assertEqual(['tlsv1.3', 'tlsv1.2'], proplists:get_value(versions, Compatibility)),
                ?assertEqual(undefined, proplists:get_value(supported_groups, Compatibility)),
                ?assertEqual(false, proplists:get_value(reuse_sessions, Compatibility)),
                ?assertEqual(disabled, proplists:get_value(session_tickets, Compatibility))
            end,
            [server, client]
        )
    end).

direct_tls(Config) ->
    with_listener(Config, fun(Fixture, _Service) ->
        with_client(Fixture, client, fun(Socket) ->
            {ok, Details} = ssl:connection_information(Socket, [
                protocol, selected_cipher_suite, selected_group
            ]),
            ?assertEqual('tlsv1.3', proplists:get_value(protocol, Details)),
            ?assert(is_map(proplists:get_value(selected_cipher_suite, Details))),
            ?assert(
                lists:member(proplists:get_value(selected_group, Details), ssl:groups(default))
            ),
            ok = ssl:send(Socket, cer()),
            ?assertEqual(2001, result(Socket)),
            {Owner, Before} = callback_observation(),
            ?assert(is_pid(Owner)),
            ct:pal(
                "Client-owned TLS metadata: ~p; callback public-info summary: ~p",
                [Details, Before]
            )
        end)
    end).

tls12_compatibility(Config) ->
    with_listener(Config, tls12_compatibility, fun(Fixture, _Service) ->
        with_client(Fixture, client, fun(Socket) ->
            {ok, Details} = ssl:connection_information(Socket, [protocol]),
            ?assertEqual('tlsv1.3', proplists:get_value(protocol, Details)),
            ok = ssl:send(Socket, cer()),
            ?assertEqual(2001, result(Socket)),
            _ = callback_observation()
        end),
        with_client_options(tls12_options(Fixture), fun(Socket) ->
            {ok, Details} = ssl:connection_information(Socket, [
                protocol, selected_cipher_suite, ecc
            ]),
            ?assertEqual('tlsv1.2', proplists:get_value(protocol, Details)),
            Cipher = proplists:get_value(selected_cipher_suite, Details),
            ?assert(lists:member(maps:get(key_exchange, Cipher), [ecdhe_rsa, ecdhe_ecdsa])),
            ?assert(
                lists:member(maps:get(cipher, Cipher), [
                    aes_128_gcm, aes_256_gcm, chacha20_poly1305
                ])
            ),
            ?assertEqual(aead, maps:get(mac, Cipher)),
            ?assertMatch({named_curve, _}, proplists:get_value(ecc, Details)),
            ok = ssl:send(Socket, cer()),
            ?assertEqual(2001, result(Socket)),
            _ = callback_observation(),
            ct:pal("Client-owned TLS 1.2 compatibility metadata: ~p", [Details])
        end)
    end).

tls12_requires_opt_in(Config) ->
    with_listener(Config, fun(Fixture, _Service) ->
        assert_rejected_options(tls12_options(Fixture), tls12_without_opt_in),
        no_admission()
    end).

tls12_options(Fixture) ->
    [
        {versions, ['tlsv1.2']}
        | [
            Option
         || {Key, _} = Option <-
                opendsc_tls_test_support:options(Fixture, client, tls12_compatibility),
            not lists:member(Key, [versions, session_tickets])
        ]
    ].

mutual_certificate_required(Config) ->
    with_listener(Config, fun(Fixture, _Service) ->
        assert_rejected(Fixture, missing_client_cert),
        no_admission()
    end).

invalid_certificates_rejected(Config) ->
    with_listener(Config, fun(Fixture, _Service) ->
        lists:foreach(
            fun(Variant) ->
                assert_rejected(Fixture, Variant)
            end,
            [expired, not_yet_valid, untrusted, key_mismatch]
        ),
        no_admission()
    end).

plaintext_rejected(Config) ->
    with_listener(Config, fun(_Fixture, _Service) ->
        {ok, Socket} = tcp_until_ready(erlang:monotonic_time(millisecond) + 5000),
        try
            ok = gen_tcp:send(Socket, cer()),
            case gen_tcp:recv(Socket, 0, 5000) of
                {error, closed} -> ok;
                {ok, <<21, _/binary>>} -> ok;
                Other -> ct:fail({expected_tls_alert_or_close, Other})
            end,
            no_admission()
        after
            gen_tcp:close(Socket)
        end
    end).

public_metadata_boundary(Config) ->
    with_listener(Config, fun(Fixture, Service) ->
        with_client(Fixture, client, fun(Socket) ->
            ok = ssl:send(Socket, cer()),
            ?assertEqual(2001, result(Socket)),
            {Owner, Before} = callback_observation(),
            After = await_connection(Service, 5000),
            ct:pal(
                "Public metadata boundary (not an F9 gate pass): owner=~p before=~p after=~p",
                [Owner, Before, After]
            ),
            ?assertEqual(false, maps:get(peer_certificate, Before)),
            ?assertEqual(false, maps:get(peer_certificate, After)),
            ?assertEqual(unavailable, maps:get(local_endpoint, After)),
            ?assertEqual(unavailable, maps:get(remote_endpoint, After)),
            ?assertEqual([], maps:get(negotiated_metadata, Before)),
            ?assertEqual([], maps:get(negotiated_metadata, After))
        end)
    end).

temporary_credentials_cleaned(Config) ->
    PrivDir = ?config(priv_dir, Config),
    {ok, Before} = file:list_dir(PrivDir),
    opendsc_tls_test_support:with_fixture(PrivDir, fun(Fixture) ->
        lists:foreach(
            fun(Variant) ->
                Paths = opendsc_tls_test_support:write_files(Fixture, Variant),
                lists:foreach(
                    fun(Path) ->
                        {ok, Info} = file:read_file_info(Path),
                        ?assertEqual(8#600, Info#file_info.mode band 8#777)
                    end,
                    maps:values(Paths)
                )
            end,
            [
                server,
                client,
                expired,
                not_yet_valid,
                untrusted,
                wrong_san,
                cn_only,
                wildcard,
                malformed_file,
                key_mismatch
            ]
        )
    end),
    ?assertEqual({ok, lists:sort(Before)}, sorted_files(PrivDir)),
    ?assertError(
        synthetic_fixture_failure,
        opendsc_tls_test_support:with_fixture(PrivDir, fun(Fixture) ->
            _ = opendsc_tls_test_support:write_files(Fixture, client),
            error(synthetic_fixture_failure)
        end)
    ),
    FileFixture = opendsc_tls_test_support:create_files(PrivDir),
    try
        Paths = maps:get(client, maps:get(files, FileFixture)),
        ?assert(filelib:is_regular(maps:get(keyfile, Paths)))
    after
        opendsc_tls_test_support:delete_fixture(FileFixture)
    end,
    ?assertEqual({ok, lists:sort(Before)}, sorted_files(PrivDir)).

fixture_identities(Config) ->
    Fixture = ?config(tls_fixture, Config),
    ?assertEqual(["peer.example.net"], dns_names(Fixture, client)),
    ?assertEqual(["wrong.example.net"], dns_names(Fixture, wrong_san)),
    ?assertEqual(["*.example.net"], dns_names(Fixture, wildcard)),
    ?assertEqual([], dns_names(Fixture, cn_only)),
    #'OTPCertificate'{tbsCertificate = #'OTPTBSCertificate'{subject = Subject}} =
        public_key:pkix_decode_cert(
            certificate_der(Fixture, cn_only), otp
        ),
    ?assertMatch(
        {rdnSequence, [
            [
                #'AttributeTypeAndValue'{
                    type = ?'id-at-commonName', value = {utf8String, <<"peer.example.net">>}
                }
            ]
        ]},
        Subject
    ).

capabilities(_Ref, _Caps, Service, Test) ->
    Summary = summarize(diameter:service_info(Service, transport)),
    Test ! {tls_spike_callback, self(), Summary},
    ok.

with_listener(Config, Fun) ->
    with_listener(Config, default, Fun).

with_listener(Config, Profile, Fun) ->
    ct:timetrap({seconds, 30}),
    Fixture = ?config(tls_fixture, Config),
    {ok, Probe} = gen_tcp:listen(5658, [{ip, {127, 0, 0, 1}}, {reuseaddr, true}]),
    ok = gen_tcp:close(Probe),
    ServerOptions = opendsc_tls_test_support:options(Fixture, server, Profile),
    Service = {?MODULE, make_ref()},
    ok = diameter:start_service(Service, [
        {'Origin-Host', <<"node.example.net">>},
        {'Origin-Realm', <<"example.net">>},
        {'Host-IP-Address', [{127, 0, 0, 1}]},
        {'Vendor-Id', 0},
        {'Product-Name', <<"OpenDSC TLS spike">>},
        {'Auth-Application-Id', [16#FFFFFFFF]},
        {restrict_connections, false},
        {application, [
            {alias, relay},
            {dictionary, diameter_gen_relay},
            {module, opendsc_test_peer}
        ]}
    ]),
    try
        {ok, _Ref} = diameter:add_transport(
            Service,
            {listen, [
                {transport_module, diameter_tcp},
                {capabilities_cb, {?MODULE, capabilities, [Service, self()]}},
                {transport_config, [
                    {ssl_options, true},
                    {ip, {127, 0, 0, 1}},
                    {port, 5658},
                    {reuseaddr, true},
                    {fail_if_no_peer_cert, true}
                    | ServerOptions
                ]}
            ]}
        ),
        Fun(Fixture, Service)
    after
        ok = diameter:stop_service(Service),
        ok = diameter:remove_transport(Service, true)
    end.

with_client(Fixture, Variant, Fun) ->
    with_client_options(opendsc_tls_test_support:options(Fixture, Variant), Fun).

with_client_options(Options, Fun) ->
    {ok, Socket} = connect_until_ready(
        Options,
        erlang:monotonic_time(millisecond) + 5000
    ),
    try
        Fun(Socket)
    after
        ssl:close(Socket)
    end.

connect_until_ready(Opts, Deadline) ->
    case opendsc_tls_test_support:connect(5658, Opts) of
        {error, econnrefused} = Error ->
            case erlang:monotonic_time(millisecond) < Deadline of
                true ->
                    timer:sleep(20),
                    connect_until_ready(Opts, Deadline);
                false ->
                    Error
            end;
        Result ->
            Result
    end.

tcp_until_ready(Deadline) ->
    case gen_tcp:connect({127, 0, 0, 1}, 5658, [binary, {active, false}], 1000) of
        {error, econnrefused} = Error ->
            case erlang:monotonic_time(millisecond) < Deadline of
                true ->
                    timer:sleep(20),
                    tcp_until_ready(Deadline);
                false ->
                    Error
            end;
        Result ->
            Result
    end.

assert_rejected(Fixture, Variant) ->
    Opts = opendsc_tls_test_support:options(Fixture, Variant),
    assert_rejected_options(Opts, Variant).

assert_rejected_options(Opts, Variant) ->
    case connect_until_ready(Opts, erlang:monotonic_time(millisecond) + 5000) of
        {error, {tls_alert, _}} ->
            ok;
        {ok, Socket} ->
            try
                _ = ssl:send(Socket, cer()),
                ?assertMatch({error, _}, opendsc_tls_test_support:recv(Socket, 5000))
            after
                ssl:close(Socket)
            end;
        {error, Reason} ->
            ct:fail({unexpected_client_connect_error, Variant, Reason})
    end.

dns_names(Fixture, Variant) ->
    #'OTPCertificate'{tbsCertificate = #'OTPTBSCertificate'{extensions = Extensions}} =
        public_key:pkix_decode_cert(
            certificate_der(Fixture, Variant), otp
        ),
    lists:append([
        [Name || {dNSName, Name} <- Values]
     || #'Extension'{extnID = ?'id-ce-subjectAltName', extnValue = Values} <- Extensions
    ]).

certificate_der(Fixture, Variant) ->
    Paths = maps:get(Variant, maps:get(files, Fixture)),
    {ok, PEM} = file:read_file(maps:get(certfile, Paths)),
    [{'Certificate', DER, not_encrypted}] = public_key:pem_decode(PEM),
    DER.

cer() ->
    opendsc_test_peer:cer(<<"peer.example.net">>, <<"example.net">>, {127, 0, 0, 1}).

result(Socket) ->
    {ok, #diameter_packet{msg = Message}} = opendsc_tls_test_support:recv(Socket, 5000),
    diameter_gen_base_rfc6733:'#get-'('Result-Code', Message).

callback_observation() ->
    receive
        {tls_spike_callback, Owner, Summary} -> {Owner, Summary}
    after 5000 ->
        ct:fail(capabilities_callback_timeout)
    end.

no_admission() ->
    receive
        {tls_spike_callback, _, _} -> ct:fail(unauthenticated_capabilities_callback)
    after 100 -> ok
    end.

await_connection(Service, Timeout) ->
    Deadline = erlang:monotonic_time(millisecond) + Timeout,
    await_connection_until(Service, Deadline).

await_connection_until(Service, Deadline) ->
    Connections = diameter:service_info(Service, connections),
    case Connections of
        [_ | _] ->
            summarize(Connections);
        [] ->
            case erlang:monotonic_time(millisecond) < Deadline of
                true ->
                    timer:sleep(20),
                    await_connection_until(Service, Deadline);
                false ->
                    ct:fail(public_connection_info_timeout)
            end
    end.

summarize(TransportInfo) ->
    Ports = port_info(TransportInfo),
    #{
        peer_certificate => lists:any(
            fun(Port) ->
                lists:keymember(peercert, 1, proplists:get_value(ssl, Port, []))
            end,
            Ports
        ),
        local_endpoint => first_value(socket, Ports),
        remote_endpoint => first_value(peer, Ports),
        negotiated_metadata => lists:append([
            [
                {Key, Value}
             || {Key, Value} <- Port,
                lists:member(Key, [protocol, selected_cipher_suite, selected_group])
            ]
         || Port <- Ports
        ])
    }.

port_info(Term) when is_list(Term) ->
    lists:append([port_info(Item) || Item <- Term]);
port_info({port, Values}) when is_list(Values) ->
    [Values];
port_info({_Key, Value}) ->
    port_info(Value);
port_info(_) ->
    [].

first_value(Key, Ports) ->
    case [Value || Port <- Ports, {K, Value} <- Port, K =:= Key] of
        [Value | _] -> Value;
        [] -> unavailable
    end.

sorted_files(Directory) ->
    {ok, Files} = file:list_dir(Directory),
    {ok, lists:sort(Files)}.
