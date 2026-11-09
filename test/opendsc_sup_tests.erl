-module(opendsc_sup_tests).
-include_lib("eunit/include/eunit.hrl").

alarm_supervisor_child_is_platform_gated_test() ->
    {ok, {_Flags, Children}} = opendsc_sup:init({config(), []}),
    AlarmChildren = [Child || #{id := alarm} = Child <- Children],
    ChildIds = [maps:get(id, Child) || Child <- Children],
    case os:type() of
        {unix, linux} ->
            ?assertEqual([registry, alarm, service], ChildIds),
            ?assertMatch(
                [
                    #{
                        start :=
                            {opendsc_alarm_sup, start_link, [
                                #{alarm_history_path := "/var/lib/opendsc/alarm-history.bin"}, []
                            ]}
                    }
                ],
                AlarmChildren
            );
        _ ->
            ?assertEqual([registry, service], ChildIds),
            ?assertEqual([], AlarmChildren)
    end.

config() ->
    {ok, Config} = opendsc_config:bootstrap(#{
        origin_host => <<"opendsc.example.net">>,
        origin_realm => <<"example.net">>,
        listen_address => <<"127.0.0.1">>,
        peers_file => <<"peers.json">>,
        alarm_history_path => "/var/lib/opendsc/alarm-history.bin"
    }),
    Config#{routes => []}.
