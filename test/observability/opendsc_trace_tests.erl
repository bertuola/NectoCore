-module(opendsc_trace_tests).
-include_lib("eunit/include/eunit.hrl").

span_context_propagates_and_restores_test() ->
    ok = opendsc_trace:test_start_provider(),
    ?assertEqual(#{}, opendsc_trace:current_ids()),
    opendsc_trace:with_span(<<"opendsc.request">>, #{<<"stage">> => request}, fun(_) ->
        RootIds = opendsc_trace:current_ids(),
        ?assertMatch(#{trace_id := _, span_id := _}, RootIds),
        TraceId = maps:get(trace_id, RootIds),
        RootSpan = maps:get(span_id, RootIds),
        ?assertEqual(32, byte_size(TraceId)),
        ?assertEqual(16, byte_size(RootSpan)),
        opendsc_trace:with_span(<<"opendsc.validation">>,
            #{<<"stage">> => validation}, fun(_) ->
                ChildIds = opendsc_trace:current_ids(),
                ?assertEqual(TraceId, maps:get(trace_id, ChildIds)),
                ?assertNotEqual(RootSpan, maps:get(span_id, ChildIds)),
                Parent = self(),
                Context = opendsc_trace:current_context(),
                _ = spawn(fun() ->
                    opendsc_trace:with_context(Context, fun() ->
                        Parent ! {worker_trace_ids, opendsc_trace:current_ids()}
                    end)
                end),
                receive
                    {worker_trace_ids, WorkerIds} ->
                        ?assertEqual(ChildIds, WorkerIds)
                after 1000 ->
                    ?assert(false)
                end
            end),
        Event = opendsc_log:event(<<"diameter.routing.selected">>, #{}),
        ?assertEqual(TraceId, maps:get(trace_id, maps:get(details, Event))),
        ?assertEqual(RootSpan, maps:get(span_id, maps:get(details, Event)))
    end),
    ?assertEqual(#{}, opendsc_trace:current_ids()).

span_exception_restores_context_test() ->
    ok = opendsc_trace:test_start_provider(),
    ?assertError(
        deliberate_failure,
        opendsc_trace:with_span(<<"opendsc.request">>, #{}, fun(_) ->
            ?assert(maps:is_key(trace_id, opendsc_trace:current_ids())),
            erlang:error(deliberate_failure)
        end)
    ),
    ?assertEqual(#{}, opendsc_trace:current_ids()).

attributes_reject_unbounded_or_sensitive_values_test() ->
    Safe = opendsc_trace:test_safe_attributes(#{
        <<"peer.id">> => <<"configured-peer">>,
        <<"application">> => s6a,
        <<"command">> => update_location,
        <<"stage">> => route,
        <<"session.id_hash">> => binary:copy(<<"a">>, 64),
        <<"imsi">> => <<"001010123456789">>,
        <<"session.id">> => <<"raw-session">>,
        <<"host.name">> => <<"network.example">>,
        <<"outcome">> => <<"subscriber-controlled">>,
        <<"session.id_hash.invalid">> => <<"x">>
    }),
    ?assertEqual(
        #{
            <<"peer.id">> => <<"configured-peer">>,
            <<"application">> => <<"s6a">>,
            <<"command">> => <<"update_location">>,
            <<"stage">> => <<"route">>,
            <<"session.id_hash">> => binary:copy(<<"a">>, 64)
        },
        Safe
    ),
    ?assertEqual(
        #{<<"application">> => <<"configured-app">>},
        opendsc_trace:test_safe_attributes(#{<<"application">> => <<"configured-app">>})
    ),
    ?assertEqual(
        #{},
        opendsc_trace:test_safe_attributes(#{<<"application">> => <<"raw application data">>})
    ).

exporter_diagnostics_use_bounded_failure_categories_test() ->
    Event = opendsc_trace:test_report_export_unavailable(secret_unavailable),
    ?assertEqual(
        secret_unavailable,
        maps:get(category, maps:get(reason, Event))
    ).
