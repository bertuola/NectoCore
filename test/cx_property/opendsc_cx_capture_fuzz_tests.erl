-module(opendsc_cx_capture_fuzz_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

malformed_cx_capture_inputs_fail_closed_test_() ->
    {timeout, 120, fun malformed_cx_capture_inputs_fail_closed/0}.

malformed_cx_capture_inputs_fail_closed() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Generator = proper_types:tuple([
            proper_types:elements([cx_request, application_answer, error_answer, nested_auth]),
            proper_types:elements([masked, unmasked_subscriber_ids]),
            proper_types:boolean(),
            proper_types:integer(1, 32)
        ]),
        Property = proper:forall(Generator, fun({Kind, Mode, MalformLength, Delta}) ->
            Wire = packet(Kind),
            Input =
                case MalformLength of
                    true -> change_length(Wire, byte_size(Wire) + Delta);
                    false -> Wire
                end,
            Result = necto_diameter_capture_redactor:redact(ts29229_cx, Input, Mode),
            case Result of
                {ok, Redacted} ->
                    binary:match(Redacted, <<"cx-auth-capture-marker">>) =:= nomatch;
                {error, Reason} ->
                    binary:match(term_to_binary(Reason), <<"cx-auth-capture-marker">>) =:=
                        nomatch
            end
        end),
        ?assert(proper:quickcheck(Property, [{numtests, 128}, quiet]))
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

packet(Kind) ->
    {Command, IsRequest, IsError} =
        case Kind of
            cx_request -> {300, true, false};
            application_answer -> {303, false, false};
            error_answer -> {303, false, true};
            nested_auth -> {303, false, false}
        end,
    Header = #diameter_header{
        version = 1,
        cmd_code = Command,
        application_id = 16777216,
        hop_by_hop_id = 1,
        end_to_end_id = 2,
        is_request = IsRequest,
        is_proxiable = true,
        is_error = IsError
    },
    Authentication = group(612, 10415, [
        avp(608, 10415, <<"SIP Digest">>),
        avp(609, 10415, <<"cx-auth-capture-marker">>)
    ]),
    Common = [
        avp(263, undefined, <<"cx-fuzz-session">>),
        group(260, undefined, [
            avp(266, undefined, <<10415:32>>),
            avp(258, undefined, <<16777216:32>>)
        ]),
        avp(277, undefined, <<1:32>>),
        avp(264, undefined, <<"hss.example.net">>),
        avp(296, undefined, <<"example.net">>)
    ],
    Fields =
        case IsRequest of
            true ->
                Common ++ [
                    avp(283, undefined, <<"example.net">>),
                    avp(293, undefined, <<"hss.example.net">>),
                    avp(1, undefined, <<"subscriber@example.net">>),
                    avp(601, 10415, <<"sip:subscriber@example.net">>)
                ];
            false ->
                Common ++ [avp(268, undefined, <<2001:32>>), Authentication]
        end,
    #diameter_packet{bin = Wire} = diameter_codec:encode(ts29229_cx, [Header | Fields]),
    Wire.

change_length(
    <<Version:8, _Length:24, Rest/binary>>,
    Length
) ->
    <<Version:8, Length:24, Rest/binary>>.

avp(Code, Vendor, Data) ->
    #diameter_avp{code = Code, vendor_id = Vendor, data = Data, is_mandatory = false}.

group(Code, Vendor, Children) ->
    #diameter_avp{code = Code, vendor_id = Vendor, type = 'Grouped', data = Children}.
