-module(opendsc_cx_screening_prop_tests).
-include_lib("eunit/include/eunit.hrl").

screening_requires_every_permission_test_() ->
    {timeout, 120, fun screening_requires_every_permission/0}.

screening_requires_every_permission() ->
    Generator = proper_types:tuple([
        proper_types:elements([inbound, outbound]),
        proper_types:boolean(),
        proper_types:boolean(),
        proper_types:boolean(),
        proper_types:boolean(),
        proper_types:elements([300, 301, 302, 303, 304, 305])
    ]),
    Property = proper:forall(Generator, fun({Direction, HasPolicy, RealmAllowed, AppAllowed, CommandAllowed, Command}) ->
        Realms = list_if(RealmAllowed, <<"home.example">>),
        Partner = #{
            id => <<"partner">>,
            screening_mode => enforce,
            inbound_origin_realms => Realms,
            outbound_destination_realms => Realms,
            applications => list_if(AppAllowed, 16777216),
            commands => list_if(CommandAllowed, Command),
            on_reject => #{action => answer, result_code => 5003}
        },
        Policy =
            case HasPolicy of
                true -> opendsc_screening:compile(Partner);
                false -> undefined
            end,
        Decision = opendsc_screening:check(Direction, <<"HOME.EXAMPLE">>, 16777216, Command, Policy),
        case HasPolicy andalso RealmAllowed andalso AppAllowed andalso CommandAllowed of
            true -> Decision =:= allow;
            false -> Decision =/= allow
        end
    end),
    ?assert(proper:quickcheck(Property, [{numtests, 256}, quiet])).

list_if(true, Value) -> [Value];
list_if(false, _) -> [].
