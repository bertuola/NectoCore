-module(opendsc_cx_validation_prop_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

malformed_packets_fail_safely_test_() ->
    {timeout, 120, fun malformed_packets_fail_safely/0}.

malformed_packets_fail_safely() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Generator = proper_types:tuple([
            proper_types:elements([300, 301, 302, 303, 304, 305]),
            proper_types:boolean(),
            proper_types:integer(0, 19),
            proper_types:integer(0, 255)
        ]),
        Property = proper:forall(Generator, fun({Command, Request, Size, Byte}) ->
            Header = #diameter_header{
                application_id = 16777216,
                cmd_code = Command,
                is_request = Request,
                is_proxiable = true,
                is_error = not Request
            },
            Direction =
                case Request of
                    true -> request;
                    false -> answer
                end,
            Packet = #diameter_packet{
                header = Header,
                bin = binary:copy(<<Byte>>, Size)
            },
            case necto_diameter_cx_validation:validate(Packet, Direction) of
                {error, #{result_code := Code}} when Code >= 3000, Code =< 5999 -> true;
                _ -> false
            end
        end),
        ?assert(proper:quickcheck(Property, [{numtests, 128}, quiet]))
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

malformed_lengths_and_flags_test_() ->
    {timeout, 120, fun malformed_lengths_and_flags/0}.

malformed_lengths_and_flags() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Generator = proper_types:tuple([
            proper_types:elements([300, 301, 302, 303, 304, 305]),
            proper_types:elements([16#C0, 16#40, 16#60]),
            proper_types:integer(0, 19),
            proper_types:integer(0, 7)
        ]),
        Property = proper:forall(Generator, fun({Command, Flags, Declared, AvpLength}) ->
            Bin =
                <<1, Declared:24, Flags:8, Command:24, 16777216:32, 1:32, 2:32, 9999:32, 16#40,
                    AvpLength:24, "secret-marker">>,
            Request = Flags band 16#80 =/= 0,
            Direction =
                case Request of
                    true -> request;
                    false -> answer
                end,
            Packet = #diameter_packet{bin = Bin},
            case necto_diameter_cx_validation:validate(Packet, Direction) of
                {error, #{result_code := Code}} = Error when Code >= 3000, Code =< 5999 ->
                    binary:match(term_to_binary(Error), <<"secret-marker">>) =:= nomatch;
                _ ->
                    false
            end
        end),
        ?assert(proper:quickcheck(Property, [{numtests, 128}, quiet]))
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

malformed_nested_groups_test_() ->
    {timeout, 120, fun malformed_nested_groups/0}.

malformed_nested_groups() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Generator = proper_types:tuple([
            proper_types:elements([300, 301, 302, 303, 304, 305]),
            proper_types:elements([16#C0, 16#40, 16#60]),
            proper_types:integer(0, 7),
            proper_types:elements([0, 16#40, 16#80, 16#C0])
        ]),
        Property = proper:forall(Generator, fun({Command, Flags, ChildLength, ChildFlags}) ->
            GroupData = <<9999:32, ChildFlags:8, ChildLength:24, "secret-marker", 0>>,
            GroupLength = 12 + byte_size(GroupData),
            Body = <<612:32, 16#80, GroupLength:24, 10415:32, GroupData/binary>>,
            Length = 20 + byte_size(Body),
            Bin = <<1, Length:24, Flags:8, Command:24, 16777216:32, 1:32, 2:32, Body/binary>>,
            Direction =
                case Flags band 16#80 of
                    0 -> answer;
                    _ -> request
                end,
            case necto_diameter_cx_validation:validate(#diameter_packet{bin = Bin}, Direction) of
                {error, #{result_code := Code}} = Error when Code >= 3000, Code =< 5999 ->
                    binary:match(term_to_binary(Error), <<"secret-marker">>) =:= nomatch;
                _ ->
                    false
            end
        end),
        ?assert(proper:quickcheck(Property, [{numtests, 128}, quiet]))
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

named_host_cardinality_test_() ->
    {timeout, 120, fun named_host_cardinality/0}.

named_host_cardinality() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Property = proper:forall(proper_types:integer(0, 4), fun(Count) ->
            Header = #diameter_header{
                version = 1,
                application_id = 16777216,
                cmd_code = 305,
                hop_by_hop_id = 1,
                end_to_end_id = 2,
                is_request = true,
                is_proxiable = true
            },
            Vsa = #diameter_avp{
                code = 260,
                type = 'Grouped',
                data = [avp(266, undefined, <<10415:32>>), avp(258, undefined, <<16777216:32>>)]
            },
            Hosts = [
                avp(293, undefined, <<"synthetic-host.example.net">>)
             || _ <- lists:seq(1, Count)
            ],
            Avps = [
                avp(263, undefined, <<"cx-property">>),
                Vsa,
                avp(277, undefined, <<1:32>>),
                avp(264, undefined, <<"hss.example.net">>),
                avp(296, undefined, <<"example.net">>),
                avp(283, undefined, <<"example.net">>),
                avp(1, undefined, <<"private-identity">>),
                avp(606, 10415, <<"synthetic-profile">>)
                | Hosts
            ],
            #diameter_packet{bin = Bin} = diameter_codec:encode(
                opendsc_cx_r19, [Header | Avps]
            ),
            Result = necto_diameter_cx_validation:validate(#diameter_packet{bin = Bin}, request),
            case {Count, Result} of
                {0, {error, #{result_code := 5005}}} -> true;
                {1, ok} -> true;
                {N, {error, #{result_code := 5009}}} when N > 1 -> true;
                _ -> false
            end
        end),
        ?assert(proper:quickcheck(Property, [{numtests, 64}, quiet]))
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

avp(Code, Vendor, Data) ->
    #diameter_avp{code = Code, vendor_id = Vendor, data = Data}.
