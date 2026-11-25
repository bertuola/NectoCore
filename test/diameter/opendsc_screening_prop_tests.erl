-module(opendsc_screening_prop_tests).
-include_lib("eunit/include/eunit.hrl").

authorization_property_test() ->
    Generator = proper_types:tuple([
        proper_types:elements([inbound, outbound]),
        proper_types:elements([inferred, enforce, allow_all]),
        proper_types:boolean(),
        proper_types:boolean(),
        proper_types:boolean(),
        proper_types:elements([0, 16777251, 16#FFFFFFFF]),
        proper_types:elements([0, 316, 16#FFFFFF])
    ]),
    Property = proper:forall(Generator, fun(
        {Direction, Mode, RealmAllowed, AppAllowed, CmdAllowed, App, Cmd}
    ) ->
        Matching =
            case RealmAllowed of
                true -> [<<"Partner.Example">>];
                false -> [<<"other.example">>]
            end,
        Partner = #{
            id => <<"test-partner">>,
            inbound_origin_realms => Matching,
            outbound_destination_realms => Matching,
            applications =>
                case AppAllowed of
                    true -> [App];
                    false -> []
                end,
            commands =>
                case CmdAllowed of
                    true -> [Cmd];
                    false -> []
                end,
            on_reject => #{action => discard}
        },
        Scoped =
            case Mode of
                inferred -> Partner;
                _ -> Partner#{screening_mode => Mode}
            end,
        Decision = opendsc_screening:check(
            Direction, <<"PARTNER.EXAMPLE">>, App, Cmd, opendsc_screening:compile(Scoped)
        ),
        case RealmAllowed andalso (Mode =/= enforce orelse (AppAllowed andalso CmdAllowed)) of
            true -> Decision =:= allow;
            false -> Decision =/= allow
        end
    end),
    ?assert(proper:quickcheck(Property, [{numtests, 1000}, quiet])).
