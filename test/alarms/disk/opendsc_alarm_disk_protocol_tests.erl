-module(opendsc_alarm_disk_protocol_tests).
-include_lib("eunit/include/eunit.hrl").

request_round_trip_test() ->
    lists:foreach(
        fun({Kind, Timeout}) ->
            {ok, Bytes} = opendsc_alarm_disk_protocol:encode_request(Kind, Timeout),
            ?assertMatch(
                {ok, {Kind, Timeout, SentAt}} when is_integer(SentAt) andalso SentAt > 0,
                opendsc_alarm_disk_protocol:decode_request(Bytes)
            )
        end,
        [{probe, 1}, {sample, 1000}, {sample, 60000}]
    ).

invalid_requests_are_rejected_test() ->
    Now = erlang:system_time(millisecond),
    lists:foreach(
        fun(Input) ->
            ?assertEqual(
                {error, invalid_request}, opendsc_alarm_disk_protocol:decode_request(Input)
            )
        end,
        [
            <<>>,
            <<"F5DS", 1, 1, 0:32, Now:64>>,
            <<"F5DS", 2, 1, 1000:32, Now:64>>,
            <<"F5DS", 1, 3, 1000:32, Now:64>>,
            <<"F5DS", 1, 1, 60001:32, Now:64>>,
            <<"F5DS", 1, 1, 1000:32, 0:64>>,
            <<"F5DS", 1, 1, 1000:32, Now:64, 0>>,
            not_binary
        ]
    ),
    ?assertEqual({error, invalid_request}, opendsc_alarm_disk_protocol:encode_request(sample, 0)),
    ?assertEqual({error, invalid_request}, opendsc_alarm_disk_protocol:encode_request(other, 100)).

response_round_trip_test() ->
    lists:foreach(
        fun(Result) ->
            {ok, Header, Payload} = opendsc_alarm_disk_protocol:encode_response(Result),
            ?assertEqual(
                {ok, {Result, byte_size(Payload)}},
                decode_response(Header, Payload)
            )
        end,
        [
            {ok, <<>>},
            {ok, <<"df output">>},
            {error, command_busy},
            {error, command_timeout},
            {error, command_failed},
            {error, output_too_large},
            {error, unsafe_service_configuration},
            {error, service_timeout}
        ]
    ).

invalid_response_is_rejected_test() ->
    ?assertEqual(
        {error, invalid_response},
        opendsc_alarm_disk_protocol:decode_header(<<"F5DR", 1, 0, 1048577:32>>)
    ),
    ?assertEqual(
        {error, invalid_response},
        opendsc_alarm_disk_protocol:decode_header(<<"F5DR", 1, 9, 0:32>>)
    ),
    ?assertEqual(
        {error, invalid_response},
        opendsc_alarm_disk_protocol:decode_header(<<"F5DR", 1, 1, 1:32>>)
    ),
    ?assertEqual(
        {error, invalid_response},
        opendsc_alarm_disk_protocol:encode_response({error, unknown})
    ),
    ?assertEqual(
        {error, invalid_response},
        opendsc_alarm_disk_protocol:encode_response(not_a_response)
    ).

decode_response(Header, Payload) ->
    case opendsc_alarm_disk_protocol:decode_header(Header) of
        {ok, {ok, Size}} when byte_size(Payload) =:= Size ->
            {ok, {{ok, Payload}, Size}};
        {ok, {{error, Reason}, 0}} when Payload =:= <<>> ->
            {ok, {{error, Reason}, 0}};
        Error ->
            Error
    end.
