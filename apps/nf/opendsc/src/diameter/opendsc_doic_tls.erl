-module(opendsc_doic_tls).
-moduledoc """
Bounded validation of cold DOIC authority TLS material.

This helper loads protected material and connects to the configured endpoint
with server authentication and a client credential. It does not prove that
the server authenticated the client, bind the writer identity, establish
fencing or authorize Diameter or ledger mutation.

## Configuration

The supplied cold settings contain the authority CA, client certificate and
private-key paths from `opendsc_config`. The client key must be owned by the
service and mode 0600. All material must be readable, regular, single-link,
at most 65536 bytes and not writable by group or others.

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
| --- | --- | --- | --- | --- | --- | --- |
| doic_authority_ca_file | bootstrap settings | Absolute filesystem path | required | Service-readable PEM authority trust anchor | cold | Invalid material rejects the connection |
| doic_authority_client_cert_file | bootstrap settings | Absolute filesystem path | required | Service-readable PEM client certificate bound to Origin-Host | cold | Invalid material rejects the connection |
| doic_authority_client_key_file | bootstrap settings | Absolute filesystem path | required | Service-owned PEM private key with mode 0600 | cold | Invalid material rejects the connection |
| doic_authority_endpoint | bootstrap settings | HTTPS URI | required | Absolute HTTPS URI with host and path; no userinfo or fragment | cold | Invalid settings reject the connection |
| doic_authority_server_identity | bootstrap settings | DNS identity | required | Non-wildcard DNS identity for TLS hostname verification | cold | Invalid settings reject the connection |
| doic_authority_connect_timeout_ms | bootstrap settings | Integer (ms) | 3000 | 100 through 30000 | cold | Bounds the connection; invalid settings reject it |
""".

-include_lib("kernel/include/file.hrl").
-include_lib("public_key/include/public_key.hrl").

-export([
    validate_material/1,
    load_material/1,
    writer_identity/1,
    connect/1,
    connect_bound/1, connect_bound/2
]).
-ifdef(TEST).
-export([with_material_test_hook/2]).
-endif.

-define(MAX_PEM, 65536).
-define(CHALLENGE, <<"OpenDSC DOIC client key validation">>).

-doc """
Check protected file identities, bounded PEM certificates, certificate
validity and client certificate/private-key correspondence. Errors contain
no paths, credentials or certificate contents. This does not authenticate
the authority or grant permission to use the ledger. Introduced in 0.1.0.
""".
-spec validate_material(map()) -> ok | {error, invalid_material}.
validate_material(Settings) ->
    case load_material(Settings) of
        {ok, _} -> ok;
        {error, _} = Error -> Error
    end.

-doc """
Load the exact validated certificate chain, trust anchors and unencrypted
private-key PEM entry for use by a TLS client. The returned key is secret and
must never be logged, persisted or exposed through management. This is not
proof of an authenticated authority, writer identity or fencing.
Introduced in 0.1.0.
""".
-spec load_material(map()) ->
    {ok, #{
        cacerts := [binary()],
        certificate_chain := [binary()],
        key := {atom(), binary(), not_encrypted}
    }}
    | {error, invalid_material}.
load_material(#{
    doic_authority_ca_file := Ca,
    doic_authority_client_cert_file := Cert,
    doic_authority_client_key_file := Key
}) ->
    material_test_hook(),
    case {read_material(Ca, public), read_material(Cert, public), read_material(Key, private)} of
        {{ok, CaPem}, {ok, CertPem}, {ok, KeyPem}} ->
            validate_pem(CaPem, CertPem, KeyPem);
        _ ->
            {error, invalid_material}
    end;
load_material(_) ->
    {error, invalid_material}.

-ifdef(TEST).
-doc "Temporarily install a test-only material-loading hook. Introduced in 0.1.0.".
with_material_test_hook(Hook, Fun) ->
    opendsc_test_hook:with_hook({?MODULE, material_test_hook}, Hook, Fun).

material_test_hook() ->
    case opendsc_test_hook:dispatch({?MODULE, material_test_hook}, [before_load, undefined]) of
        undefined -> ok;
        continue -> ok
    end.
-else.
material_test_hook() ->
    ok.
-endif.

-doc """
Return the lowercase SHA-256 fingerprint of the validated leaf client
certificate. This identifies the credential but does not prove that the
authority authenticated it or that infrastructure fencing is effective.
Introduced in 0.1.0.
""".
-spec writer_identity(map()) -> {ok, binary()} | {error, invalid_material}.
writer_identity(Settings) ->
    case load_material(Settings) of
        {ok, Material} -> {ok, material_writer_identity(Material)};
        {error, _} = Error -> Error
    end.

material_writer_identity(#{certificate_chain := [Leaf | _]}) ->
    binary:encode_hex(crypto:hash(sha256, Leaf), lowercase).

-doc """
Connect to the configured HTTPS host over TLS 1.3 with a client certificate,
pinned CA certificates, hostname verification and session resumption disabled.
The caller owns and must close the returned socket. A successful connection
does not prove the authority requested or authenticated the client certificate,
or establish authority compliance, client identity binding or fencing.
Errors never contain credential or peer data.
Introduced in 0.1.0.
""".
-spec connect(map()) ->
    {ok, ssl:sslsocket()}
    | {error, invalid_settings | invalid_material | tls_unavailable | tls_close_failed}.
connect(Settings) ->
    case connect_bound(Settings) of
        {ok, Socket, _} -> {ok, Socket};
        {error, _} = Error -> Error
    end.

-doc """
Connect as `connect/1`, returning the fingerprint of the exact validated
leaf certificate supplied to TLS with the socket. The caller must still
verify that the authority authenticated that credential, binds it to the
Diameter identity, and enforces independently verified fencing.
Introduced in 0.1.0.
""".
-spec connect_bound(map()) ->
    {ok, ssl:sslsocket(), binary()}
    | {error, invalid_settings | invalid_material | tls_unavailable | tls_close_failed}.
connect_bound(Settings) ->
    connect_bound(Settings, infinity).

-doc """
Connect with an absolute monotonic millisecond deadline. The remaining
deadline bounds the TLS connection timeout; material loading and local
verification are checked before and after the connection.
Introduced in 0.1.0.
""".
-spec connect_bound(map(), integer() | infinity) ->
    {ok, ssl:sslsocket(), binary()}
    | {error,
        invalid_settings
        | invalid_material
        | tls_unavailable
        | tls_close_failed
        | authority_timeout}.
connect_bound(
    #{
        doic_authority_endpoint := Endpoint,
        doic_authority_server_identity := Identity,
        doic_authority_connect_timeout_ms := Timeout
    } = Settings,
    Deadline
) when
    is_binary(Identity),
    is_integer(Timeout, 100, 30000),
    (is_integer(Deadline) orelse Deadline =:= infinity)
->
    case {endpoint(Endpoint), valid_server_identity(Identity), remaining(Timeout, Deadline)} of
        {{ok, Host, Port}, true, {ok, _}} ->
            case load_material(Settings) of
                {ok, Material} ->
                    connect_with_deadline(Host, Port, Identity, Timeout, Deadline, Material);
                {error, _} = Error ->
                    Error
            end;
        {{ok, _, _}, true, expired} ->
            {error, authority_timeout};
        _ ->
            {error, invalid_settings}
    end;
connect_bound(_, _) ->
    {error, invalid_settings}.

connect_with_deadline(Host, Port, Identity, Timeout, Deadline, Material) ->
    case remaining(Timeout, Deadline) of
        {ok, BoundedTimeout} ->
            case connect_tls(Host, Port, Identity, BoundedTimeout, Material) of
                {ok, Socket} ->
                    case remaining(Timeout, Deadline) of
                        {ok, _} ->
                            {ok, Socket, material_writer_identity(Material)};
                        expired ->
                            case ssl:close(Socket) of
                                ok -> {error, authority_timeout};
                                {error, _} -> {error, tls_close_failed}
                            end
                    end;
                {error, tls_unavailable} = Error ->
                    case remaining(Timeout, Deadline) of
                        expired -> {error, authority_timeout};
                        {ok, _} -> Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        expired ->
            {error, authority_timeout}
    end.

remaining(Timeout, infinity) ->
    {ok, Timeout};
remaining(Timeout, Deadline) ->
    case Deadline - erlang:monotonic_time(millisecond) of
        Remaining when Remaining > 0 -> {ok, min(Remaining, Timeout)};
        _ -> expired
    end.

endpoint(Endpoint) when is_binary(Endpoint), byte_size(Endpoint) =< 2048 ->
    try uri_string:parse(Endpoint) of
        #{scheme := Scheme, host := Host, path := <<"/", _/binary>>} = Uri when
            is_binary(Scheme), is_binary(Host), byte_size(Host) > 0
        ->
            Port = maps:get(port, Uri, 443),
            case
                string:lowercase(Scheme) =:= <<"https">> andalso
                    is_integer(Port, 1, 65535) andalso
                    not maps:is_key(userinfo, Uri) andalso not maps:is_key(fragment, Uri) andalso
                    lists:all(fun(C) -> C >= 33 andalso C =< 126 end, binary_to_list(Endpoint))
            of
                true -> {ok, binary_to_list(Host), Port};
                false -> error
            end;
        _ ->
            error
    catch
        error:badarg -> error
    end;
endpoint(_) ->
    error.

valid_server_identity(Identity) ->
    opendsc_config_schema:valid_identity(Identity) andalso
        case inet:parse_address(binary_to_list(Identity)) of
            {error, einval} -> true;
            _ -> false
        end.

connect_tls(Host, Port, Identity, Timeout, #{
    cacerts := Cas, certificate_chain := Chain, key := {KeyType, KeyDer, not_encrypted}
}) ->
    Options = [
        binary,
        {active, false},
        {verify, verify_peer},
        {versions, ['tlsv1.3']},
        {session_tickets, disabled},
        {server_name_indication, binary_to_list(Identity)},
        {customize_hostname_check, [
            {match_fun, public_key:pkix_verify_hostname_match_fun(https)}
        ]},
        {cacerts, Cas},
        {certs_keys, [#{cert => Chain, key => {KeyType, KeyDer}}]}
    ],
    case ssl:connect(Host, Port, Options, Timeout) of
        {ok, Socket} ->
            verify_server_identity(Socket, Identity);
        {error, _} ->
            {error, tls_unavailable}
    end.

verify_server_identity(Socket, Identity) ->
    Verified =
        case ssl:peercert(Socket) of
            {ok, Certificate} ->
                public_key:pkix_verify_hostname(
                    Certificate,
                    [{dns_id, binary_to_list(Identity)}],
                    [{match_fun, public_key:pkix_verify_hostname_match_fun(https)}]
                );
            {error, _} ->
                false
        end,
    case Verified of
        true ->
            {ok, Socket};
        false ->
            case ssl:close(Socket) of
                ok -> {error, tls_unavailable};
                {error, _} -> {error, tls_close_failed}
            end
    end.

read_material(Path, Kind) when is_binary(Path); is_list(Path) ->
    case {filename:pathtype(Path), file:read_file_info("/proc/self"), file:read_link_info(Path)} of
        {absolute, {ok, #file_info{uid = Uid}}, {ok, Before}} ->
            case safe_file(Before, Uid, Kind) of
                true -> read_open(Path, Before, Uid, Kind);
                false -> {error, invalid_material}
            end;
        _ ->
            {error, invalid_material}
    end;
read_material(_, _) ->
    {error, invalid_material}.

read_open(Path, Before, Uid, Kind) ->
    case file:open(Path, [read, raw, binary]) of
        {ok, File} ->
            Result = read_descriptor(File, Path, Before, Uid, Kind),
            case file:close(File) of
                ok -> Result;
                {error, _} -> {error, invalid_material}
            end;
        {error, _} ->
            {error, invalid_material}
    end.

read_descriptor(File, Path, Before, Uid, Kind) ->
    case file:read_file_info(File) of
        {ok, Before} ->
            case
                {
                    file:read(File, ?MAX_PEM + 1),
                    file:read_file_info(File),
                    file:read_link_info(Path)
                }
            of
                {{ok, Bytes}, {ok, After}, {ok, Named}} ->
                    Stable = Before#file_info{atime = undefined},
                    case
                        safe_file(After, Uid, Kind) andalso
                            After#file_info{atime = undefined} =:= Stable andalso
                            Named#file_info{atime = undefined} =:= Stable andalso
                            byte_size(Bytes) =:= Before#file_info.size
                    of
                        true -> {ok, Bytes};
                        false -> {error, invalid_material}
                    end;
                _ ->
                    {error, invalid_material}
            end;
        _ ->
            {error, invalid_material}
    end.

safe_file(
    #file_info{type = regular, uid = Owner, mode = Mode, links = 1, size = Size}, Uid, Kind
) when
    Size > 0, Size =< ?MAX_PEM
->
    case Kind of
        private -> Owner =:= Uid andalso Mode band 8#7777 =:= 8#600;
        public -> (Owner =:= Uid orelse Owner =:= 0) andalso Mode band 8#022 =:= 0
    end;
safe_file(_, _, _) ->
    false.

validate_pem(CaPem, CertPem, KeyPem) ->
    try
        Cas = certificates(CaPem),
        [Leaf | _] = CertificateChain = certificates(CertPem),
        true = Cas =/= [],
        [KeyEntry] = public_key:pem_decode(KeyPem),
        {_, _, not_encrypted} = KeyEntry,
        Key = public_key:pem_entry_decode(KeyEntry),
        #'Certificate'{tbsCertificate = Tbs} = public_key:pkix_decode_cert(Leaf, plain),
        #'TBSCertificate'{subjectPublicKeyInfo = Spki} = Tbs,
        PublicDer = public_key:der_encode('SubjectPublicKeyInfo', Spki),
        Public = public_key:pem_entry_decode({'SubjectPublicKeyInfo', PublicDer, not_encrypted}),
        Digest = digest(Public),
        Signature = public_key:sign(?CHALLENGE, Digest, Key),
        true = public_key:verify(?CHALLENGE, Digest, Signature, Public),
        {ok, #{cacerts => Cas, certificate_chain => CertificateChain, key => KeyEntry}}
    catch
        error:_ -> {error, invalid_material}
    end.

certificates(Pem) ->
    Entries = public_key:pem_decode(Pem),
    true = length(Entries) > 0 andalso length(Entries) =< 16,
    [
        begin
            #'Certificate'{tbsCertificate = Tbs} = public_key:pkix_decode_cert(Der, plain),
            #'TBSCertificate'{validity = Validity} = Tbs,
            true = valid_period(Validity),
            Der
        end
     || {'Certificate', Der, not_encrypted} <- require_certificates(Entries)
    ].

require_certificates(Entries) ->
    true = lists:all(
        fun
            ({'Certificate', Der, not_encrypted}) when is_binary(Der) -> true;
            (_) -> false
        end,
        Entries
    ),
    Entries.

digest({_, {namedCurve, Oid}}) when Oid =:= {1, 3, 101, 112}; Oid =:= {1, 3, 101, 113} ->
    none;
digest(_) ->
    sha256.

valid_period(#'Validity'{notBefore = From, notAfter = To}) ->
    Now = calendar:datetime_to_gregorian_seconds(calendar:universal_time()),
    timestamp(From) =< Now andalso Now =< timestamp(To).

timestamp({utcTime, Value}) ->
    <<Year:2/binary, Rest/binary>> = list_to_binary(Value),
    Century =
        case binary_to_integer(Year) >= 50 of
            true -> <<"19">>;
            false -> <<"20">>
        end,
    timestamp_value(<<Century/binary, Year/binary, Rest/binary>>);
timestamp({generalTime, Value}) ->
    timestamp_value(list_to_binary(Value)).

timestamp_value(
    <<Year:4/binary, Month:2/binary, Day:2/binary, Hour:2/binary, Minute:2/binary, Second:2/binary,
        "Z">>
) ->
    Date = {binary_to_integer(Year), binary_to_integer(Month), binary_to_integer(Day)},
    Time = {binary_to_integer(Hour), binary_to_integer(Minute), binary_to_integer(Second)},
    {H, M, S} = Time,
    true = calendar:valid_date(Date) andalso H < 24 andalso M < 60 andalso S < 60,
    calendar:datetime_to_gregorian_seconds({Date, Time}).
