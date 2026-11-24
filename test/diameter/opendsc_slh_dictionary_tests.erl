-module(opendsc_slh_dictionary_tests).
-include_lib("eunit/include/eunit.hrl").

application_and_command_headers_test() ->
    Module = opendsc_slh_r19,
    ?assertEqual(16777291, Module:id()),
    ?assertEqual({8388622, 16#C0, 16777291}, Module:msg_header('RIR')),
    ?assertEqual({8388622, 16#40, 16777291}, Module:msg_header('RIA')),
    ?assertEqual('RIR', Module:msg_name(8388622, true)),
    ?assertEqual('RIA', Module:msg_name(8388622, false)).

core_avp_metadata_test() ->
    Module = opendsc_slh_r19,
    lists:foreach(
        fun({Name, Header, Type}) ->
            ?assertEqual(Header, Module:avp_header(Name)),
            {Code, _, Vendor} = Header,
            ?assertEqual({Name, Type}, Module:avp_name(Code, Vendor))
        end,
        [
            {'GMLC-Number', {1474, 16#C0, 10415}, 'OctetString'},
            {'Serving-Node', {2401, 16#C0, 10415}, 'Grouped'},
            {'MME-Name', {2402, 16#C0, 10415}, 'DiameterIdentity'},
            {'Additional-Serving-Node', {2406, 16#80, 10415}, 'Grouped'},
            {'PPR-Address', {2407, 16#80, 10415}, 'Address'},
            {'MME-Realm', {2408, 16#80, 10415}, 'DiameterIdentity'},
            {'RIA-Flags', {2411, 16#80, 10415}, 'Unsigned32'},
            {'Auth-Session-State', {277, 16#40, undefined}, 'Enumerated'}
        ]
    ).

command_cardinality_test() ->
    Module = opendsc_slh_r19,
    ?assertEqual(1, Module:avp_arity('RIR', 'Session-Id')),
    ?assertEqual(1, Module:avp_arity('RIR', 'Auth-Session-State')),
    ?assertEqual(1, Module:avp_arity('RIR', 'Destination-Realm')),
    ?assertEqual({0, 1}, Module:avp_arity('RIR', 'User-Name')),
    ?assertEqual({0, 1}, Module:avp_arity('RIR', 'MSISDN')),
    ?assertEqual({0, 1}, Module:avp_arity('RIA', 'Serving-Node')),
    ?assertEqual({0, '*'}, Module:avp_arity('RIA', 'Additional-Serving-Node')),
    ?assertEqual({0, 1}, Module:avp_arity('Serving-Node', 'MME-Name')),
    ?assertEqual({0, 1}, Module:avp_arity('Additional-Serving-Node', 'MME-Realm')).
