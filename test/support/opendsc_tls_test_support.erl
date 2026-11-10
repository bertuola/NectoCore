-module(opendsc_tls_test_support).
-include_lib("public_key/include/public_key.hrl").
-include_lib("diameter/include/diameter.hrl").
-export([
    with_fixture/2,
    create_files/1,
    delete_fixture/1,
    options/2, options/3,
    write_files/2,
    connect/2,
    recv/2
]).

with_fixture(Parent, Fun) ->
    Fixture = fixture(Parent),
    try
        Fun(Fixture)
    after
        delete_fixture(Fixture)
    end.

-doc "Create protected suite credentials, returning file references only; delete with delete_fixture/1.".
create_files(Parent) ->
    Fixture = fixture(Parent),
    try
        #{
            directory => maps:get(directory, Fixture),
            files => maps:from_list([
                {Variant, write_files(Fixture, Variant)}
             || Variant <- [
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
            ])
        }
    catch
        Class:Reason:Stacktrace ->
            delete_fixture(Fixture),
            erlang:raise(Class, Reason, Stacktrace)
    end.

-doc "Remove only the files and directory owned by a synthetic TLS fixture.".
delete_fixture(#{directory := Directory}) ->
    {ok, Files} = file:list_dir(Directory),
    lists:foreach(fun(File) -> ok = file:delete(filename:join(Directory, File)) end, Files),
    ok = file:del_dir(Directory).

fixture(Parent) ->
    Directory = filename:join(Parent, "tls-" ++ integer_to_list(erlang:unique_integer([positive]))),
    ok = file:make_dir(Directory),
    try
        ok = file:change_mode(Directory, 8#700),
        RootOptions = [{digest, sha256}, {key, {namedCurve, ?'secp256r1'}}],
        Root = public_key:pkix_test_root_cert("OpenDSC synthetic CA", RootOptions),
        OtherRoot = public_key:pkix_test_root_cert("OpenDSC untrusted CA", RootOptions),
        #{
            directory => Directory,
            server => certificate(Root, "node.example.net", valid),
            client => certificate(Root, "peer.example.net", valid),
            expired => certificate(Root, "peer.example.net", expired),
            not_yet_valid => certificate(Root, "peer.example.net", not_yet_valid),
            wrong_san => certificate(Root, "wrong.example.net", valid),
            cn_only => certificate(Root, "peer.example.net", cn_only),
            wildcard => certificate(Root, "*.example.net", valid),
            untrusted => certificate(OtherRoot, "peer.example.net", valid)
        }
    catch
        Class:Reason:Stacktrace ->
            delete_fixture(#{directory => Directory}),
            erlang:raise(Class, Reason, Stacktrace)
    end.

options(Fixture, Variant) ->
    options(Fixture, Variant, default).

-doc "Use TLS 1.3 by default or explicit TLS 1.2 compatibility, without overriding groups or allowing resumption.".
options(Fixture, missing_client_cert, Profile) ->
    [
        Option
     || {Key, _} = Option <- options(Fixture, client, Profile),
        not lists:member(Key, [cert, key, certfile, keyfile])
    ];
options(#{files := Files}, Variant, Profile) ->
    profile(Profile) ++ maps:to_list(maps:get(Variant, Files));
options(Fixture, key_mismatch, Profile) ->
    [
        {key, proplists:get_value(key, maps:get(server, Fixture))}
        | proplists:delete(key, options(Fixture, client, Profile))
    ];
options(Fixture, Variant, Profile) ->
    profile(Profile) ++
        [
            {cacerts, proplists:get_value(cacerts, maps:get(server, Fixture))}
            | proplists:delete(cacerts, maps:get(Variant, Fixture))
        ].

profile(default) ->
    %% OTP rejects TLS 1.2 session options when only TLS 1.3 is enabled.
    [
        {verify, verify_peer},
        {versions, ['tlsv1.3']},
        {session_tickets, disabled}
    ];
profile(tls12_compatibility) ->
    TLS13 = [
        Cipher
     || #{key_exchange := any} = Cipher <- ssl:cipher_suites(default, 'tlsv1.3')
    ],
    TLS12 = [
        Cipher
     || #{key_exchange := Exchange, cipher := Algorithm} = Cipher <-
            ssl:cipher_suites(default, 'tlsv1.2'),
        lists:member(Exchange, [ecdhe_rsa, ecdhe_ecdsa]),
        lists:member(Algorithm, [aes_128_gcm, aes_256_gcm, chacha20_poly1305])
    ],
    case {TLS13, TLS12} of
        {[], _} ->
            error(no_usable_tls13_ciphers);
        {_, []} ->
            error(no_usable_tls12_ciphers);
        _ ->
            [
                {versions, ['tlsv1.3', 'tlsv1.2']},
                {reuse_sessions, false},
                {ciphers, TLS13 ++ TLS12}
                | proplists:delete(versions, profile(default))
            ]
    end.

write_files(Fixture, Variant) ->
    Opts = options(
        Fixture,
        case Variant of
            malformed_file -> client;
            _ -> Variant
        end
    ),
    Prefix = filename:join(maps:get(directory, Fixture), atom_to_list(Variant)),
    CertFile = Prefix ++ "-cert.pem",
    KeyFile = Prefix ++ "-key.pem",
    CAFile = Prefix ++ "-ca.pem",
    Cert = proplists:get_value(cert, Opts),
    {KeyType, KeyDER} = proplists:get_value(key, Opts),
    CertificatePEM =
        case Variant of
            malformed_file -> <<"not a PEM certificate">>;
            _ -> public_key:pem_encode([{'Certificate', Cert, not_encrypted}])
        end,
    ok = private_file(CertFile, CertificatePEM),
    ok = private_file(KeyFile, public_key:pem_encode([{KeyType, KeyDER, not_encrypted}])),
    ok = private_file(
        CAFile,
        public_key:pem_encode([
            {'Certificate', CA, not_encrypted}
         || CA <- proplists:get_value(cacerts, Opts)
        ])
    ),
    #{certfile => CertFile, keyfile => KeyFile, cacertfile => CAFile}.

connect(Port, Opts) ->
    ssl:connect(
        {127, 0, 0, 1},
        Port,
        [binary, {active, false}, {server_name_indication, "node.example.net"} | Opts],
        5000
    ).

recv(Socket, Timeout) ->
    Deadline = erlang:monotonic_time(millisecond) + Timeout,
    case ssl:recv(Socket, 4, Timeout) of
        {ok, <<Version:8, Length:24>>} when Length >= 20, Length =< 65536 ->
            Remaining = max(0, Deadline - erlang:monotonic_time(millisecond)),
            case ssl:recv(Socket, Length - 4, Remaining) of
                {ok, Rest} ->
                    {ok,
                        diameter_codec:decode(
                            diameter_gen_base_rfc6733, <<Version:8, Length:24, Rest/binary>>
                        )};
                Error ->
                    Error
            end;
        {ok, _} ->
            {error, invalid_diameter_header};
        {error, _} = Error ->
            Error
    end.

certificate(Root, Host, Variant) ->
    Usage = #'Extension'{
        extnID = ?'id-ce-keyUsage',
        extnValue = [digitalSignature, keyAgreement],
        critical = false
    },
    SAN = #'Extension'{
        extnID = ?'id-ce-subjectAltName',
        extnValue = [{dNSName, Host}],
        critical = false
    },
    Extensions =
        case Variant of
            cn_only -> [Usage];
            _ -> [Usage, SAN]
        end,
    Today = calendar:date_to_gregorian_days(element(1, calendar:universal_time())),
    {From, To} =
        case Variant of
            expired -> {Today - 3, Today - 2};
            not_yet_valid -> {Today + 2, Today + 3};
            _ -> {Today - 1, Today + 60}
        end,
    Config = public_key:pkix_test_data(#{
        root => Root,
        peer => [
            {digest, sha256},
            {key, {namedCurve, ?'secp256r1'}},
            {extensions, Extensions},
            {validity, {
                calendar:gregorian_days_to_date(From),
                calendar:gregorian_days_to_date(To)
            }}
        ]
    }),
    #'OTPCertificate'{tbsCertificate = TBS} =
        public_key:pkix_decode_cert(proplists:get_value(cert, Config), otp),
    Subject =
        {rdnSequence, [
            [
                #'AttributeTypeAndValue'{
                    type = ?'id-at-commonName', value = {utf8String, Host}
                }
            ]
        ]},
    CertificateExtensions =
        case Variant of
            cn_only ->
                [
                    Extension
                 || #'Extension'{extnID = ID} = Extension <- TBS#'OTPTBSCertificate'.extensions,
                    ID =/= ?'id-ce-subjectAltName'
                ];
            _ ->
                TBS#'OTPTBSCertificate'.extensions
        end,
    Certificate = public_key:pkix_sign(
        TBS#'OTPTBSCertificate'{subject = Subject, extensions = CertificateExtensions},
        maps:get(key, Root)
    ),
    [{cert, Certificate} | proplists:delete(cert, Config)].

private_file(Path, Bytes) ->
    {ok, File} = file:open(Path, [write, binary, exclusive]),
    try
        ok = file:change_mode(Path, 8#600),
        ok = file:write(File, Bytes)
    after
        ok = file:close(File)
    end.
