-module(opendsc_doic_evidence_fuzz_SUITE).
-include_lib("stdlib/include/assert.hrl").

-export([all/0, suite/0, malformed_evidence/1]).

suite() -> [{timetrap, {seconds, 120}}].
all() -> [malformed_evidence].

malformed_evidence(_) ->
    Generator = proper_types:tuple([
        proper_types:elements([leading_zero, wrong_nonce, wrong_owner, duplicate_mark, extra_field]),
        proper_types:integer(0, 16#FFFFFFFF)
    ]),
    Property = proper:forall(Generator, fun({Kind, Application}) ->
        Invalid = invalid_response(Kind, Application),
        Bytes = iolist_to_binary(json:encode(Invalid)),
        opendsc_doic_evidence:decode_response(Bytes, expected()) =:= {error, invalid_response}
    end),
    ?assertEqual(true, proper:quickcheck(Property, [{numtests, 2000}])).

invalid_response(leading_zero, Application) ->
    (response(Application))#{<<"generation">> => <<"00">>};
invalid_response(wrong_nonce, Application) ->
    (response(Application))#{<<"nonce">> => <<"11111111111111111111111111111111">>};
invalid_response(wrong_owner, Application) ->
    (response(Application))#{<<"owner">> => <<"different-writer">>};
invalid_response(duplicate_mark, Application) ->
    Mark = mark(Application),
    (response(Application))#{<<"marks">> => [Mark, Mark]};
invalid_response(extra_field, Application) ->
    (response(Application))#{<<"private-payload">> => <<"not-evidence">>}.

response(Application) ->
    #{
        <<"version">> => 1,
        <<"operation">> => <<"inspect">>,
        <<"identity">> => <<"dra.example.net">>,
        <<"nonce">> => <<"00000000000000000000000000000000">>,
        <<"result">> => <<"ok">>,
        <<"generation">> => <<"1">>,
        <<"owner">> => binary:copy(<<"0">>, 64),
        <<"marks">> => [mark(Application)]
    }.

mark(Application) ->
    #{
        <<"application_id">> => Application,
        <<"report_type">> => <<"peer">>,
        <<"sequence">> => <<"0">>
    }.

expected() ->
    #{
        operation => <<"inspect">>,
        identity => <<"dra.example.net">>,
        nonce => <<"00000000000000000000000000000000">>,
        owner => binary:copy(<<"0">>, 64)
    }.
