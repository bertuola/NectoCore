-module(opendsc_otp_proxy_spike_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").

-export([
    all/0,
    init_per_suite/1,
    end_per_suite/1,
    proxy_preserves_avps/1,
    resend_preserves_avps/1,
    proxy_auto_error_preserves_proxy_info/1,
    resend_auto_error_preserves_proxy_info/1,
    proxy_result_code_is_not_retried/1,
    resend_result_code_is_not_retried/1,
    proxy_timeout_is_not_retried/1,
    resend_timeout_is_not_retried/1,
    proxy_retransmits_on_disconnect/1,
    resend_retransmits_on_disconnect/1,
    proxy_exhausts_eligible_peers/1,
    resend_exhausts_eligible_peers/1,
    proxy_denies_alternate/1,
    resend_denies_alternate/1,
    proxy_preserves_retransmitted_flag/1,
    resend_preserves_retransmitted_flag/1,
    proxy_completion_hooks_once/1,
    resend_completion_hooks_once/1,
    proxy_timeout_completion_once/1,
    resend_timeout_completion_once/1,
    proxy_result_retry_via_callback/1,
    resend_result_retry_via_callback/1,
    proxy_timeout_retry_via_callback/1,
    resend_timeout_retry_via_callback/1,
    proxy_drain_completion_via_callback/1,
    resend_drain_completion_via_callback/1,
    proxy_drain_waits_for_call_timeout/1,
    resend_drain_waits_for_call_timeout/1,
    peer_up/3,
    peer_down/3,
    pick_peer/4,
    pick_peer/5,
    prepare_request/3,
    prepare_request/4,
    prepare_retransmit/3,
    prepare_retransmit/4,
    handle_answer/4,
    handle_answer/5,
    handle_error/4,
    handle_error/5,
    handle_request/3
]).

all() ->
    [
        proxy_preserves_avps,
        resend_preserves_avps,
        proxy_auto_error_preserves_proxy_info,
        resend_auto_error_preserves_proxy_info,
        proxy_result_code_is_not_retried,
        resend_result_code_is_not_retried,
        proxy_timeout_is_not_retried,
        resend_timeout_is_not_retried,
        proxy_retransmits_on_disconnect,
        resend_retransmits_on_disconnect,
        proxy_exhausts_eligible_peers,
        resend_exhausts_eligible_peers,
        proxy_denies_alternate,
        resend_denies_alternate,
        proxy_preserves_retransmitted_flag,
        resend_preserves_retransmitted_flag,
        proxy_completion_hooks_once,
        resend_completion_hooks_once,
        proxy_timeout_completion_once,
        resend_timeout_completion_once,
        proxy_result_retry_via_callback,
        resend_result_retry_via_callback,
        proxy_timeout_retry_via_callback,
        resend_timeout_retry_via_callback,
        proxy_drain_completion_via_callback,
        resend_drain_completion_via_callback,
        proxy_drain_waits_for_call_timeout,
        resend_drain_waits_for_call_timeout
    ].

init_per_suite(Config) ->
    {ok, _} = application:ensure_all_started(diameter),
    Config.

end_per_suite(_) -> ok.

proxy_preserves_avps(_) -> forward(proxy, valid).
resend_preserves_avps(_) -> forward(resend, valid).
proxy_auto_error_preserves_proxy_info(_) -> forward(proxy, malformed).
resend_auto_error_preserves_proxy_info(_) -> forward(resend, malformed).
proxy_result_code_is_not_retried(_) -> failure_forward(proxy, result_code).
resend_result_code_is_not_retried(_) -> failure_forward(resend, result_code).
proxy_timeout_is_not_retried(_) -> failure_forward(proxy, timeout).
resend_timeout_is_not_retried(_) -> failure_forward(resend, timeout).
proxy_retransmits_on_disconnect(_) -> disconnect_forward(proxy, success).
resend_retransmits_on_disconnect(_) -> disconnect_forward(resend, success).
proxy_exhausts_eligible_peers(_) -> disconnect_forward(proxy, exhausted).
resend_exhausts_eligible_peers(_) -> disconnect_forward(resend, exhausted).
proxy_denies_alternate(_) -> disconnect_forward(proxy, denied).
resend_denies_alternate(_) -> disconnect_forward(resend, denied).
proxy_preserves_retransmitted_flag(_) -> forward(proxy, retransmitted).
resend_preserves_retransmitted_flag(_) -> forward(resend, retransmitted).
proxy_completion_hooks_once(_) -> forward(proxy, completion).
resend_completion_hooks_once(_) -> forward(resend, completion).
proxy_timeout_completion_once(_) -> failure_forward(proxy, timeout_completion).
resend_timeout_completion_once(_) -> failure_forward(resend, timeout_completion).
proxy_result_retry_via_callback(_) -> callback_retry(proxy, retry_result).
resend_result_retry_via_callback(_) -> callback_retry(resend, retry_result).
proxy_timeout_retry_via_callback(_) -> callback_retry(proxy, retry_timeout).
resend_timeout_retry_via_callback(_) -> callback_retry(resend, retry_timeout).
proxy_drain_completion_via_callback(_) -> callback_drain(proxy).
resend_drain_completion_via_callback(_) -> callback_drain(resend).
proxy_drain_waits_for_call_timeout(_) -> callback_drain_timeout(proxy).
resend_drain_waits_for_call_timeout(_) -> callback_drain_timeout(resend).

callback_drain_timeout(Mode) ->
    {ok, Lifecycle} = opendsc_lifecycle:start_link(),
    try
        ok = opendsc_lifecycle:mark_ready(),
        Service = {?MODULE, Mode, drain_timeout, self()},
        Port = free_port(),
        true = diameter:subscribe(Service),
        ok = diameter:start_service(Service, service_options()),
        try
            {ok, _} = diameter:add_transport(
                Service,
                {listen, [
                    {transport_module, diameter_tcp},
                    {transport_config, [{ip, {127, 0, 0, 1}}, {port, Port}]}
                ]}
            ),
            {ok, Source} = connect_peer(Port, <<"mme.example.net">>),
            try
                {ok, Target} = connect_peer(Port, <<"hss.example.net">>),
                try
                    wait_for_peers(Service, 2, 100),
                    Request = optional_unknown(opendsc_s6a_peer:request(316, 223, 323, false)),
                    ok = gen_tcp:send(Source, opendsc_s6a_peer:encode(Request)),
                    {ok, _} = opendsc_test_peer:recv(Target, 2000),
                    Ref = receive
                        {spike_admitted, RequestRef} -> RequestRef
                    after 1000 ->
                        ct:fail(request_not_admitted)
                    end,
                    {ok, Drain, _} = opendsc_lifecycle:begin_drain(1000),
                    ?assertEqual({ok, deadline_expired, [Ref]}, opendsc_lifecycle:await_drain(Drain)),
                    ?assertEqual({error, timeout}, gen_tcp:recv(Source, 0, 250)),
                    {ok, Returned} = opendsc_test_peer:recv(Source, 3000),
                    ?assertEqual([<<3002:32>>], [
                        A#diameter_avp.data || A <- opendsc_s6a_peer:values(268, Returned)
                    ])
                after
                    gen_tcp:close(Target)
                end
            after
                gen_tcp:close(Source)
            end
        after
            diameter:stop_service(Service),
            diameter:unsubscribe(Service)
        end
    after
        gen_server:stop(Lifecycle)
    end.

callback_drain(Mode) ->
    {ok, Lifecycle} = opendsc_lifecycle:start_link(),
    try
        ok = opendsc_lifecycle:mark_ready(),
        Service = {?MODULE, Mode, drain_completion, self()},
        Port = free_port(),
        true = diameter:subscribe(Service),
        ok = diameter:start_service(Service, service_options()),
        try
            {ok, _} = diameter:add_transport(
                Service,
                {listen, [
                    {transport_module, diameter_tcp},
                    {transport_config, [{ip, {127, 0, 0, 1}}, {port, Port}]}
                ]}
            ),
            {ok, Source} = connect_peer(Port, <<"mme.example.net">>),
            try
                {ok, Target} = connect_peer(Port, <<"hss.example.net">>),
                try
                    wait_for_peers(Service, 2, 100),
                    Request = optional_unknown(opendsc_s6a_peer:request(316, 223, 323, false)),
                    ok = gen_tcp:send(Source, opendsc_s6a_peer:encode(Request)),
                    {ok, Forward} = opendsc_test_peer:recv(Target, 2000),
                    Ref = receive
                        {spike_admitted, RequestRef} -> RequestRef
                    after 1000 ->
                        ct:fail(request_not_admitted)
                    end,
                    {ok, Drain, _} = opendsc_lifecycle:begin_drain(1000),
                    ?assertEqual({ok, deadline_expired, [Ref]}, opendsc_lifecycle:await_drain(Drain)),
                    Answer = optional_unknown(opendsc_s6a_peer:answer(Forward)),
                    ok = gen_tcp:send(Target, opendsc_s6a_peer:encode(Answer)),
                    {ok, Returned} = opendsc_test_peer:recv(Source, 2000),
                    ?assertEqual(223, (Returned#diameter_packet.header)#diameter_header.hop_by_hop_id),
                    ?assertEqual([<<3002:32>>], [
                        A#diameter_avp.data || A <- opendsc_s6a_peer:values(268, Returned)
                    ]),
                    ?assertEqual([], Returned#diameter_packet.errors),
                    ?assertEqual([<<"proxy.example.net">>], [
                        A#diameter_avp.data || A <- opendsc_s6a_peer:values(264, Returned)
                    ]),
                    ?assertEqual(
                        [A#diameter_avp.data || A <- opendsc_s6a_peer:values(284, Request)],
                        [A#diameter_avp.data || A <- opendsc_s6a_peer:values(284, Returned)]
                    ),
                    ok = gen_tcp:send(Target, opendsc_s6a_peer:encode(Answer)),
                    ?assertEqual({error, timeout}, gen_tcp:recv(Source, 0, 250))
                after
                    gen_tcp:close(Target)
                end
            after
                gen_tcp:close(Source)
            end
        after
            diameter:stop_service(Service),
            diameter:unsubscribe(Service)
        end
    after
        gen_server:stop(Lifecycle)
    end.

callback_retry(Mode, Kind) ->
    Service = {?MODULE, Mode, Kind, self()},
    Port = free_port(),
    true = diameter:subscribe(Service),
    ok = diameter:start_service(Service, service_options()),
    try
        {ok, _} = diameter:add_transport(
            Service,
            {listen, [
                {transport_module, diameter_tcp},
                {transport_config, [{ip, {127, 0, 0, 1}}, {port, Port}]}
            ]}
        ),
        {ok, Source} = connect_peer(Port, <<"mme.example.net">>),
        try
            {ok, Target} = connect_peer(Port, <<"hss.example.net">>),
            try
                {ok, Alternate} = connect_peer(Port, <<"alternate.example.net">>),
                try
                    {ok, Forbidden} = connect_peer(Port, <<"forbidden.example.net">>),
                    try
                        wait_for_peers(Service, 4, 100),
                        Request = optional_unknown(opendsc_s6a_peer:request(316, 223, 323, false)),
                        ok = gen_tcp:send(Source, opendsc_s6a_peer:encode(Request)),
                        {ok, Forward} = opendsc_test_peer:recv(Target, 2000),
                        case Kind of
                            retry_result -> send_failure_answer(result_code, Forward, Target);
                            retry_timeout -> ok
                        end,
                        {ok, Retry} = opendsc_test_peer:recv(Alternate, 3000),
                        Header = Retry#diameter_packet.header,
                        ?assertEqual(true, Header#diameter_header.is_retransmitted),
                        ?assertEqual(323, Header#diameter_header.end_to_end_id),
                        ?assertEqual(signature(Request), signature_without_route_record(Retry)),
                        Answer = optional_unknown(opendsc_s6a_peer:answer(Retry)),
                        ok = gen_tcp:send(Alternate, opendsc_s6a_peer:encode(Answer)),
                        {ok, Returned} = opendsc_test_peer:recv(Source, 3000),
                        ?assertEqual(223, (Returned#diameter_packet.header)#diameter_header.hop_by_hop_id),
                        ?assertEqual([<<2001:32>>], [
                            A#diameter_avp.data || A <- opendsc_s6a_peer:values(268, Returned)
                        ]),
                        ?assertEqual(
                            [A#diameter_avp.data || A <- opendsc_s6a_peer:values(284, Answer)],
                            [A#diameter_avp.data || A <- opendsc_s6a_peer:values(284, Returned)]
                        ),
                        case Kind of
                            retry_timeout ->
                                Late = optional_unknown(opendsc_s6a_peer:answer(Forward)),
                                ok = gen_tcp:send(Target, opendsc_s6a_peer:encode(Late));
                            retry_result ->
                                ok
                        end,
                        ok = gen_tcp:send(Alternate, opendsc_s6a_peer:encode(Answer)),
                        ?assertEqual({error, timeout}, gen_tcp:recv(Forbidden, 0, 250)),
                        ?assertEqual({error, timeout}, gen_tcp:recv(Source, 0, 250))
                    after
                        gen_tcp:close(Forbidden)
                    end
                after
                    gen_tcp:close(Alternate)
                end
            after
                gen_tcp:close(Target)
            end
        after
            gen_tcp:close(Source)
        end
    after
        diameter:stop_service(Service),
        diameter:unsubscribe(Service)
    end.

disconnect_forward(Mode, Outcome) ->
    Kind =
        case Outcome of
            denied -> deny_alt;
            _ -> disconnect
        end,
    Service = {?MODULE, Mode, Kind, self()},
    Port = free_port(),
    true = diameter:subscribe(Service),
    ok = diameter:start_service(Service, service_options()),
    try
        {ok, _} = diameter:add_transport(
            Service,
            {listen, [
                {transport_module, diameter_tcp},
                {transport_config, [{ip, {127, 0, 0, 1}}, {port, Port}]}
            ]}
        ),
        {ok, Source} = connect_peer(Port, <<"mme.example.net">>),
        try
            {ok, Target} = connect_peer(Port, <<"hss.example.net">>),
            try
                {ok, Alternate} = connect_peer(Port, <<"alternate.example.net">>),
                try
                    {ok, Forbidden} = connect_peer(Port, <<"forbidden.example.net">>),
                    try
                        wait_for_peers(Service, 4, 100),
                        Request = optional_unknown(opendsc_s6a_peer:request(316, 223, 323, false)),
                        ok = gen_tcp:send(Source, opendsc_s6a_peer:encode(Request)),
                        {ok, First} = opendsc_test_peer:recv(Target, 2000),
                        ?assertEqual(
                            false, (First#diameter_packet.header)#diameter_header.is_retransmitted
                        ),
                        ok = gen_tcp:close(Target),
                        check_retry(Outcome, Request, Alternate),
                        {ok, Returned} = opendsc_test_peer:recv(Source, 2000),
                        ?assertEqual(
                            223, (Returned#diameter_packet.header)#diameter_header.hop_by_hop_id
                        ),
                        ?assertEqual(
                            [
                                case Outcome of
                                    success -> <<2001:32>>;
                                    _ -> <<3002:32>>
                                end
                            ],
                            [Avp#diameter_avp.data || Avp <- opendsc_s6a_peer:values(268, Returned)]
                        ),
                        ?assertEqual({error, timeout}, gen_tcp:recv(Forbidden, 0, 250)),
                        ?assertEqual({error, timeout}, gen_tcp:recv(Source, 0, 250))
                    after
                        gen_tcp:close(Forbidden)
                    end
                after
                    gen_tcp:close(Alternate)
                end
            after
                gen_tcp:close(Target)
            end
        after
            gen_tcp:close(Source)
        end
    after
        diameter:stop_service(Service),
        diameter:unsubscribe(Service)
    end.

check_retry(denied, _, Alternate) ->
    receive
        {spike_candidates, _} -> ok
    after 1000 ->
        ct:fail(initial_candidates_not_observed)
    end,
    receive
        {spike_candidates, [<<"alternate.example.net">>]} -> ok
    after 3000 ->
        ct:fail(alternate_not_considered)
    end,
    ?assertEqual({error, timeout}, gen_tcp:recv(Alternate, 0, 250));
check_retry(Outcome, Request, Alternate) ->
    {ok, Retry} = opendsc_test_peer:recv(Alternate, 3000),
    RetryHeader = Retry#diameter_packet.header,
    ?assertEqual(true, RetryHeader#diameter_header.is_retransmitted),
    ?assertEqual(323, RetryHeader#diameter_header.end_to_end_id),
    ?assertEqual(signature(Request), signature_without_route_record(Retry)),
    complete_disconnect(Outcome, Retry, Alternate).

complete_disconnect(success, Retry, Alternate) ->
    Answer = optional_unknown(opendsc_s6a_peer:answer(Retry)),
    ok = gen_tcp:send(Alternate, opendsc_s6a_peer:encode(Answer));
complete_disconnect(exhausted, _, Alternate) ->
    ok = gen_tcp:close(Alternate).

failure_forward(Mode, Kind) ->
    Service = {?MODULE, Mode, Kind, self()},
    Port = free_port(),
    true = diameter:subscribe(Service),
    ok = diameter:start_service(Service, service_options()),
    try
        {ok, _} = diameter:add_transport(
            Service,
            {listen, [
                {transport_module, diameter_tcp},
                {transport_config, [{ip, {127, 0, 0, 1}}, {port, Port}]}
            ]}
        ),
        {ok, Source} = connect_peer(Port, <<"mme.example.net">>),
        try
            {ok, Target} = connect_peer(Port, <<"hss.example.net">>),
            try
                {ok, Alternate} = connect_peer(Port, <<"alternate.example.net">>),
                try
                    wait_for_peers(Service, 3, 100),
                    Request = optional_unknown(opendsc_s6a_peer:request(316, 223, 323, false)),
                    ok = gen_tcp:send(Source, opendsc_s6a_peer:encode(Request)),
                    {ok, Forward} = opendsc_test_peer:recv(Target, 2000),
                    receive
                        {spike_candidates, Hosts} ->
                            ?assertEqual(
                                [<<"alternate.example.net">>, <<"hss.example.net">>],
                                lists:sort(Hosts)
                            )
                    after 1000 ->
                        ct:fail(candidates_not_observed)
                    end,
                    check_no_early_completion(Kind),
                    send_failure_answer(Kind, Forward, Target),
                    {ok, Returned} = opendsc_test_peer:recv(Source, 2000),
                    ?assertEqual(true, (Returned#diameter_packet.header)#diameter_header.is_error),
                    ?assertEqual(
                        [<<3002:32>>],
                        [Avp#diameter_avp.data || Avp <- opendsc_s6a_peer:values(268, Returned)]
                    ),
                    check_failure_answer(Kind, Returned),
                    check_late_answer(Kind, Forward, Target, Source),
                    ?assertEqual({error, timeout}, gen_tcp:recv(Alternate, 0, 250))
                after
                    gen_tcp:close(Alternate)
                end
            after
                gen_tcp:close(Target)
            end
        after
            gen_tcp:close(Source)
        end
    after
        diameter:stop_service(Service),
        diameter:unsubscribe(Service)
    end.

send_failure_answer(result_code, Forward, Target) ->
    Answer = result_code_answer(optional_unknown(opendsc_s6a_peer:answer(Forward))),
    Wire = opendsc_s6a_peer:encode(Answer),
    #diameter_packet{errors = []} = diameter_codec:decode(diameter_gen_base_rfc6733, Wire),
    ok = gen_tcp:send(Target, Wire);
send_failure_answer(timeout, _, _) ->
    ok;
send_failure_answer(timeout_completion, _, _) ->
    ok.

check_failure_answer(result_code, Returned) ->
    receive
        {spike_result_answer_errors, Errors} -> ?assertEqual([], Errors)
    after 1000 ->
        ct:fail(result_answer_not_observed)
    end,
    ?assertEqual(
        [<<"hss.example.net">>],
        [Avp#diameter_avp.data || Avp <- opendsc_s6a_peer:values(264, Returned)]
    );
check_failure_answer(Kind, Returned) when Kind =:= timeout; Kind =:= timeout_completion ->
    check_completion(Kind),
    ?assertEqual(
        [<<"proxy.example.net">>],
        [Avp#diameter_avp.data || Avp <- opendsc_s6a_peer:values(264, Returned)]
    ).

check_late_answer(timeout_completion, Forward, Target, Source) ->
    Answer = optional_unknown(opendsc_s6a_peer:answer(Forward)),
    ok = gen_tcp:send(Target, opendsc_s6a_peer:encode(Answer)),
    ?assertEqual({error, timeout}, gen_tcp:recv(Source, 0, 250)),
    receive
        spike_packet_completion -> ct:fail(late_packet_completion);
        spike_completion -> ct:fail(late_completion)
    after 100 ->
        ok
    end;
check_late_answer(_, _, _, _) ->
    ok.

result_code_answer(#diameter_packet{header = Header, avps = Avps} = Answer) ->
    Answer#diameter_packet{
        header = Header#diameter_header{is_error = true},
        avps = [
            case Avp of
                #diameter_avp{code = 268} -> Avp#diameter_avp{data = <<3002:32>>};
                _ -> Avp
            end
         || Avp <- Avps, Avp#diameter_avp.code =/= 277
        ]
    }.

forward(Mode, AnswerKind) ->
    Service = {?MODULE, Mode, AnswerKind, self()},
    Port = free_port(),
    true = diameter:subscribe(Service),
    ok = diameter:start_service(Service, service_options()),
    try
        {ok, _} = diameter:add_transport(
            Service,
            {listen, [
                {transport_module, diameter_tcp},
                {transport_config, [{ip, {127, 0, 0, 1}}, {port, Port}]}
            ]}
        ),
        {ok, Source} = connect_peer(Port, <<"mme.example.net">>),
        try
            {ok, Target} = connect_peer(Port, <<"hss.example.net">>),
            try
                wait_for_peers(Service, 2, 100),
                Request = optional_unknown(
                    opendsc_s6a_peer:request(316, 223, 323, AnswerKind =:= retransmitted)
                ),
                RequestWire = opendsc_s6a_peer:encode(Request),
                #diameter_packet{errors = RequestErrors} = opendsc_s6a_peer:decode(RequestWire),
                ?assertEqual([], RequestErrors),
                ok = gen_tcp:send(Source, RequestWire),
                {ok, Forward} = opendsc_test_peer:recv(Target, 2000),
                ForwardHeader = Forward#diameter_packet.header,
                ?assertEqual(323, ForwardHeader#diameter_header.end_to_end_id),
                ?assertNotEqual(223, ForwardHeader#diameter_header.hop_by_hop_id),
                ?assertEqual(
                    AnswerKind =:= retransmitted, ForwardHeader#diameter_header.is_retransmitted
                ),
                ?assertEqual(signature(Request), signature_without_route_record(Forward)),
                ?assertEqual(2, length(opendsc_s6a_peer:values(284, Forward))),
                check_no_early_completion(AnswerKind),
                Answer = optional_unknown(opendsc_s6a_peer:answer(Forward)),
                SentAnswer = make_answer(AnswerKind, Answer),
                AnswerWire = opendsc_s6a_peer:encode(SentAnswer),
                check_fixture(AnswerKind, AnswerWire),
                ok = gen_tcp:send(Target, answer_writes(AnswerKind, AnswerWire)),
                {ok, Returned} = opendsc_test_peer:recv(Source, 2000),
                ReturnedHeader = Returned#diameter_packet.header,
                ?assertEqual(223, ReturnedHeader#diameter_header.hop_by_hop_id),
                ?assertEqual(323, ReturnedHeader#diameter_header.end_to_end_id),
                check_answer(AnswerKind, Answer, Returned, Target),
                case AnswerKind of
                    completion -> ?assertEqual({error, timeout}, gen_tcp:recv(Source, 0, 250));
                    _ -> ok
                end
            after
                gen_tcp:close(Target)
            end
        after
            gen_tcp:close(Source)
        end
    after
        diameter:stop_service(Service),
        diameter:unsubscribe(Service)
    end.

check_fixture(Kind, Wire) when Kind =/= malformed ->
    #diameter_packet{errors = Errors} = opendsc_s6a_peer:decode(Wire),
    ?assertEqual([], Errors);
check_fixture(malformed, Wire) ->
    #diameter_packet{errors = Errors} = opendsc_s6a_peer:decode(Wire),
    ?assertMatch([_ | _], Errors).

make_answer(Kind, Answer) when Kind =/= malformed ->
    Answer;
make_answer(malformed, #diameter_packet{avps = Avps} = Answer) ->
    Answer#diameter_packet{avps = [Avp || Avp <- Avps, Avp#diameter_avp.code =/= 264]}.

check_answer(Kind, Answer, Returned, _) when Kind =/= malformed ->
    check_completion(Kind),
    ?assertEqual(signature(Answer), signature(Returned));
check_answer(malformed, Answer, Returned, Target) ->
    receive
        {spike_proxy_info_grouped, Grouped} -> ?assertEqual([true, true], Grouped)
    after 1000 ->
        ct:fail(request_not_observed)
    end,
    receive
        {spike_answer_validation, Invalid} -> ?assertEqual(true, Invalid)
    after 1000 ->
        ct:fail(answer_not_validated)
    end,
    ?assertEqual(
        [<<3002:32>>],
        [Avp#diameter_avp.data || Avp <- opendsc_s6a_peer:values(268, Returned)]
    ),
    ?assertEqual(2, length(opendsc_s6a_peer:values(284, Answer))),
    ?assertEqual(
        [Avp#diameter_avp.data || Avp <- opendsc_s6a_peer:values(284, Answer)],
        [Avp#diameter_avp.data || Avp <- opendsc_s6a_peer:values(284, Returned)]
    ),
    ?assertEqual({error, timeout}, gen_tcp:recv(Target, 0, 250)).

check_no_early_completion(Kind) when Kind =:= completion; Kind =:= timeout_completion ->
    receive
        spike_packet_completion -> ct:fail(premature_packet_completion);
        spike_completion -> ct:fail(premature_completion)
    after 100 ->
        ok
    end;
check_no_early_completion(_) ->
    ok.

answer_writes(completion, Wire) -> [Wire, Wire];
answer_writes(_, Wire) -> Wire.

check_completion(Kind) when Kind =:= completion; Kind =:= timeout_completion ->
    receive
        spike_packet_completion -> ok
    after 1000 ->
        ct:fail(packet_completion_missing)
    end,
    receive
        spike_completion -> ok
    after 1000 ->
        ct:fail(completion_missing)
    end,
    receive
        spike_packet_completion -> ct:fail(duplicate_packet_completion);
        spike_completion -> ct:fail(duplicate_completion)
    after 250 ->
        ok
    end;
check_completion(_) ->
    ok.

service_options() ->
    [
        {'Origin-Host', <<"proxy.example.net">>},
        {'Origin-Realm', <<"example.net">>},
        {'Host-IP-Address', [{127, 0, 0, 1}]},
        {'Vendor-Id', 10415},
        {'Product-Name', <<"proxy-spike">>},
        {'Auth-Application-Id', [16777251]},
        {restrict_connections, false},
        {string_decode, false},
        {application, [
            {alias, base},
            {dictionary, diameter_gen_base_rfc6733},
            {module, ?MODULE}
        ]},
        {application, [
            {alias, s6a},
            {dictionary, opendsc_s6a},
            {module, ?MODULE},
            {answer_errors, callback}
        ]}
    ].

connect_peer(Port, Host) ->
    {ok, Socket} = connect(Port, 100),
    CER = [
        'CER',
        {'Origin-Host', Host},
        {'Origin-Realm', <<"example.net">>},
        {'Host-IP-Address', [{127, 0, 0, 1}]},
        {'Vendor-Id', 10415},
        {'Product-Name', <<"synthetic-peer">>},
        {'Auth-Application-Id', [16777251]}
    ],
    ok = gen_tcp:send(Socket, opendsc_test_peer:packet(CER)),
    {ok, #diameter_packet{msg = CEA}} = opendsc_test_peer:recv(Socket, 2000),
    ?assertEqual(2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA)),
    {ok, Socket}.

connect(_, 0) ->
    {error, listener_not_ready};
connect(Port, Attempts) ->
    case gen_tcp:connect({127, 0, 0, 1}, Port, [binary, {active, false}], 2000) of
        {error, econnrefused} ->
            timer:sleep(20),
            connect(Port, Attempts - 1);
        Result ->
            Result
    end.

free_port() ->
    {ok, Socket} = gen_tcp:listen(0, [{ip, {127, 0, 0, 1}}]),
    {ok, {{127, 0, 0, 1}, Port}} = inet:sockname(Socket),
    ok = gen_tcp:close(Socket),
    Port.

wait_for_peers(_, _, 0) ->
    ct:fail(peers_not_ready);
wait_for_peers(Service, Count, Attempts) ->
    case diameter:service_info(Service, connections) of
        Connections when is_list(Connections), length(Connections) >= Count ->
            ok;
        _ ->
            timer:sleep(20),
            wait_for_peers(Service, Count, Attempts - 1)
    end.

optional_unknown(#diameter_packet{avps = Avps} = Packet) ->
    Packet#diameter_packet{
        avps = [
            case Avp of
                #diameter_avp{code = Code} when Code =:= 9998; Code =:= 9999 ->
                    Avp#diameter_avp{is_mandatory = false};
                _ ->
                    Avp
            end
         || Avp <- Avps
        ]
    }.

signature_without_route_record(#diameter_packet{avps = Avps} = Packet) ->
    signature(Packet#diameter_packet{
        avps = [Avp || Avp <- Avps, (opendsc_routing:header(Avp))#diameter_avp.code =/= 282]
    }).

signature(#diameter_packet{avps = Avps}) ->
    [
        {
            Avp#diameter_avp.code,
            Avp#diameter_avp.vendor_id,
            Avp#diameter_avp.is_mandatory,
            Avp#diameter_avp.data
        }
     || Entry <- Avps, Avp <- [opendsc_routing:header(Entry)]
    ].

peer_up(_, _, State) -> State.
peer_down(_, _, State) -> State.
pick_peer(Local, _, {?MODULE, _, Kind, Owner}, _) when
    Kind =:= result_code;
    Kind =:= disconnect;
    Kind =:= timeout;
    Kind =:= timeout_completion;
    Kind =:= deny_alt
->
    Owner !
        {spike_candidates, [
            Host
         || {_, #diameter_caps{origin_host = {_, Host}}} <- Local
        ]},
    case
        [
            Peer
         || {_, #diameter_caps{origin_host = {_, <<"hss.example.net">>}}} = Peer <- Local
        ]
    of
        [Peer | _] ->
            {ok, Peer};
        [] when Kind =:= deny_alt ->
            false;
        [] ->
            case Local of
                [Peer | _] ->
                    {ok, Peer};
                [] ->
                    false
            end
    end;
pick_peer([Peer | _], _, _, _) ->
    {ok, Peer};
pick_peer([], _, _, _) ->
    false.
pick_peer(Local, Remote, Service, State, _) ->
    pick_peer(Local, Remote, Service, State).
prepare_request(Packet, _, _) -> {send, Packet}.
prepare_request(Packet, Service, Peer, _) -> prepare_request(Packet, Service, Peer).
prepare_retransmit(Packet, _, _) -> {send, Packet}.
prepare_retransmit(_, _, _, _) -> {discard, failover}.
handle_answer(#diameter_packet{errors = Errors} = Packet, _, {?MODULE, _, result_code, Owner}, _) ->
    Owner ! {spike_result_answer_errors, Errors},
    Packet;
handle_answer(#diameter_packet{bin = Bin} = Packet, _, {?MODULE, _, malformed, Owner}, _) ->
    #diameter_packet{errors = Errors} = diameter_codec:decode(opendsc_s6a, Bin),
    Owner ! {spike_answer_validation, Errors =/= []},
    case Errors of
        [] -> Packet;
        _ -> discard
    end;
handle_answer(Packet, _, _, _) ->
    Packet.
handle_answer(Packet, Request, Service, _, initial) ->
    case {Service, opendsc_s6a_peer:values(268, Packet)} of
        {{?MODULE, _, retry_result, _}, [#diameter_avp{data = <<3002:32>>}]} ->
            retry_from_callback(Request, Service);
        _ ->
            Packet
    end;
handle_answer(Packet, _, _, _, final) ->
    Packet;
handle_answer(Packet, _, _, _, {drain, Ref, Fallback}) ->
    case opendsc_lifecycle:complete_request(Ref, answer) of
        ok ->
            Packet;
        {error, deadline_expired} ->
            ok = opendsc_lifecycle:complete_request(Ref, error),
            Fallback
    end.
handle_error(Reason, _, _, _) -> {error, Reason}.
handle_error(timeout, Request, {?MODULE, _, retry_timeout, _} = Service, _, initial) ->
    retry_from_callback(Request, Service);
handle_error(Reason, _, _, _, {drain, Ref, _}) ->
    ok = opendsc_lifecycle:complete_request(Ref, error),
    {error, Reason};
handle_error(Reason, _, _, _, _) ->
    {error, Reason}.

retry_from_callback([#diameter_header{} = Header | Avps], Service) ->
    Request = [Header#diameter_header{is_retransmitted = true} | Avps],
    diameter:call(Service, s6a, Request, [
        {filter, {host, <<"alternate.example.net">>}},
        {timeout, 1000},
        {extra, [final]}
    ]).

handle_request(#diameter_packet{avps = Avps} = Packet, {?MODULE, Mode, Kind, Owner}, _) ->
    case Kind of
        malformed ->
            Owner !
                {spike_proxy_info_grouped, [
                    is_list(Entry)
                 || Entry <- Avps, (opendsc_routing:header(Entry))#diameter_avp.code =:= 284
                ]};
        _ ->
            ok
    end,
    Filter =
        case Kind of
            Kind0 when
                Kind0 =:= result_code;
                Kind0 =:= disconnect;
                Kind0 =:= timeout;
                Kind0 =:= timeout_completion;
                Kind0 =:= deny_alt
            ->
                {any, [
                    {host, <<"hss.example.net">>},
                    {host, <<"alternate.example.net">>}
                ]};
            _ ->
                {host, <<"hss.example.net">>}
        end,
    Timeout =
        case Kind of
            timeout -> [{timeout, 500}];
            timeout_completion -> [{timeout, 500}];
            retry_timeout -> [{timeout, 500}];
            drain_timeout -> [{timeout, 2000}];
            _ -> []
        end,
    Extra =
        case Kind of
            retry_result -> [{extra, [initial]}];
            retry_timeout -> [{extra, [initial]}];
            DrainKind when DrainKind =:= drain_completion; DrainKind =:= drain_timeout ->
                Ref = make_ref(),
                ok = opendsc_lifecycle:admit_request(Ref),
                Owner ! {spike_admitted, Ref},
                Fallback0 = result_code_answer(optional_unknown(opendsc_s6a_peer:answer(Packet))),
                Fallback = local_error_origin(Fallback0),
                Encoded = Fallback#diameter_packet{bin = opendsc_s6a_peer:encode(Fallback)},
                [{extra, [{drain, Ref, Encoded}]}];
            _ -> []
        end,
    Action = {Mode, [{filter, Filter} | Timeout ++ Extra]},
    case Kind of
        Kind1 when Kind1 =:= completion; Kind1 =:= timeout_completion ->
            {eval,
                {eval_packet, Action, fun(_) ->
                    Owner ! spike_packet_completion,
                    discard
                end},
                fun() ->
                    Owner ! spike_completion
                end};
        _ ->
            Action
    end.

local_error_origin(#diameter_packet{avps = Avps} = Packet) ->
    Packet#diameter_packet{avps = [
        case Avp of
            #diameter_avp{code = 264} -> Avp#diameter_avp{data = <<"proxy.example.net">>};
            #diameter_avp{code = 296} -> Avp#diameter_avp{data = <<"example.net">>};
            _ -> Avp
        end
     || Avp <- Avps
    ]}.
