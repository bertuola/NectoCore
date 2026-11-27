-module(opendsc_doic_bootstrap_fuzz_SUITE).
-include_lib("stdlib/include/assert.hrl").

-export([all/0, suite/0, invalid_values/1, watermark_order/1, invalid_authority/1]).

suite() -> [{timetrap, {seconds, 120}}].
all() -> [invalid_values, watermark_order, invalid_authority].

invalid_values(_) ->
    Generator = proper_types:tuple([
        proper_types:elements([
            local_capacity_reference,
            local_high_watermark_percent,
            local_clear_watermark_percent,
            local_reduction_percent,
            local_report_validity_seconds
        ]),
        proper_types:elements([negative, too_large, invalid_type])
    ]),
    Property = proper:forall(Generator, fun({Key, Case}) ->
        Value = invalid_value(Key, Case),
        case opendsc_config:bootstrap((base())#{Key => Value}) of
            {error, #{event := <<"config.bootstrap_invalid">>, setting := Key}} -> true;
            _ -> false
        end
    end),
    ?assertEqual(true, proper:quickcheck(Property, [{numtests, 1000}])).

watermark_order(_) ->
    Generator = proper_types:tuple([
        proper_types:integer(1, 100), proper_types:integer(0, 99)
    ]),
    Property = proper:forall(Generator, fun({High, Clear}) ->
        Result = opendsc_config:bootstrap((base())#{
            local_high_watermark_percent => High, local_clear_watermark_percent => Clear
        }),
        case {Clear < High, Result} of
            {true,
                {ok, #{
                    local_high_watermark_percent := High,
                    local_clear_watermark_percent := Clear
                }}} ->
                true;
            {false, {error, #{setting := local_clear_watermark_percent}}} ->
                true;
            _ ->
                false
        end
    end),
    ?assertEqual(true, proper:quickcheck(Property, [{numtests, 1000}])).

invalid_authority(_) ->
    Generator = proper_types:elements([
        {doic_authority_endpoint, <<"http://authority.example.net/v1">>},
        {doic_authority_endpoint, <<"https://authority.example.net">>},
        {doic_authority_endpoint, <<"https://user@authority.example.net/v1">>},
        {doic_authority_server_identity, <<"*.example.net">>},
        {doic_authority_server_identity, <<"127.0.0.1">>},
        {doic_authority_ca_file, <<"relative.pem">>},
        {doic_authority_client_cert_file, <<>>},
        {doic_authority_client_key_file, <<"relative.key">>},
        {doic_authority_connect_timeout_ms, 99},
        {doic_authority_request_timeout_ms, 30001}
    ]),
    Property = proper:forall(Generator, fun({Key, Value}) ->
        case opendsc_config:bootstrap(maps:merge(base(), (authority())#{Key => Value})) of
            {error, #{event := <<"config.bootstrap_invalid">>, setting := Key}} -> true;
            _ -> false
        end
    end),
    ?assertEqual(true, proper:quickcheck(Property, [{numtests, 1000}])).

invalid_value(_, negative) -> -1;
invalid_value(local_capacity_reference, too_large) -> 2147483648;
invalid_value(local_high_watermark_percent, too_large) -> 101;
invalid_value(local_clear_watermark_percent, too_large) -> 100;
invalid_value(local_reduction_percent, too_large) -> 101;
invalid_value(local_report_validity_seconds, too_large) -> 86401;
invalid_value(_, invalid_type) -> <<"invalid">>.

authority() ->
    #{
        doic_authority_endpoint => <<"https://authority.example.net/v1">>,
        doic_authority_ca_file => <<"/etc/opendsc/authority-ca.pem">>,
        doic_authority_server_identity => <<"authority.example.net">>,
        doic_authority_client_cert_file => <<"/etc/opendsc/authority-client.pem">>,
        doic_authority_client_key_file => <<"/etc/opendsc/authority-client.key">>
    }.

base() ->
    #{
        origin_host => <<"opendsc.example.net">>,
        origin_realm => <<"example.net">>,
        diameter_file => <<"diameter.json">>,
        config_state_dir => <<"/tmp/opendsc-config-governance-state">>,
        capture_directory => <<"/tmp/opendsc-config-governance-capture">>,
        capture_storage_quota_bytes => 1048576
    }.
