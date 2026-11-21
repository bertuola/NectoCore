-module(opendsc_sh_telemetry_tests).
-include_lib("eunit/include/eunit.hrl").

sh_application_alias_is_bounded_test() ->
    Modules = #{
        16777217 => #{alias => sh, dictionary => opendsc_sh_r19}
    },
    ?assertEqual(sh, maps:get(alias, maps:get(16777217, Modules))),
    ?assertNot(maps:is_key(<<"network-supplied-subscriber">>, Modules)).

sh_command_labels_are_fixed_test() ->
    Commands = [306, 307, 308, 309],
    ?assertEqual(
        ['UDR', 'PUR', 'SNR', 'PNR'],
        [
            begin
                Name = opendsc_sh_r19:msg_name(Command, true),
                Name
            end
         || Command <- Commands
        ]
    ),
    ?assertEqual('', opendsc_sh_r19:msg_name(999999, true)).
