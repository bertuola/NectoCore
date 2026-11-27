-module(opendsc_doic_ledger_fuzz_SUITE).
-include_lib("stdlib/include/assert.hrl").

-export([
    all/0,
    suite/0,
    malformed_ledger/1,
    invalid_ledger_values/1,
    reservation_properties/1,
    recovery_properties/1
]).

suite() -> [{timetrap, {seconds, 120}}].
all() -> [malformed_ledger, invalid_ledger_values, reservation_properties, recovery_properties].

malformed_ledger(_) ->
    Property = proper:forall(proper_types:binary(), fun(Bytes) ->
        case opendsc_doic_sequence_store:decode_ledger(Bytes) of
            {error, invalid_ledger} ->
                true;
            {ok, Ledger} ->
                opendsc_doic_sequence_store:encode_ledger(Ledger) =:= {ok, Bytes}
        end
    end),
    ?assertEqual(true, proper:quickcheck(Property, [{numtests, 5000}])).

invalid_ledger_values(_) ->
    Generator = proper_types:tuple([
        proper_types:elements([version, sequence, duplicate, extra, identity]),
        proper_types:integer(0, 16#FFFFFFFF)
    ]),
    Property = proper:forall(Generator, fun({Kind, Application}) ->
        Ledger = invalid_ledger(Kind, Application),
        Bytes = term_to_binary(Ledger, [deterministic]),
        opendsc_doic_sequence_store:decode_ledger(Bytes) =:= {error, invalid_ledger}
    end),
    ?assertEqual(true, proper:quickcheck(Property, [{numtests, 2000}])).

reservation_properties(_) ->
    Generator = proper_types:tuple([
        proper_types:integer(0, 16#FFFFFFFF),
        proper_types:integer(0, 16#FFFFFFFFFFFFFFFE),
        proper_types:integer(0, 16#FFFFFFFFFFFFFFFE)
    ]),
    Property = proper:forall(Generator, fun({Application, Sequence, Generation}) ->
        Ledger = (ledger(Application))#{
            generation => Generation,
            marks => [mark(Application, Sequence)]
        },
        Next = Sequence + 1,
        Evidence = #{
            generation => Generation + 1,
            owner => binary:copy(<<"0">>, 64),
            marks => [mark(Application, Next)]
        },
        opendsc_doic_sequence_store:next_sequence(Ledger, Application) =:= {ok, Next} andalso
            opendsc_doic_sequence_store:validate_reservation(Ledger, Application, Next, Evidence) =:=
                {ok, Ledger#{generation => Generation + 1, marks => [mark(Application, Next)]}} andalso
            opendsc_doic_sequence_store:validate_reservation(
                Ledger, Application, Next, Evidence#{generation => Generation}
            ) =:= {error, reservation_mismatch}
    end),
    ?assertEqual(true, proper:quickcheck(Property, [{numtests, 2000}])).

recovery_properties(_) ->
    Generator = proper_types:tuple([
        proper_types:integer(1, 16#FFFFFFFE),
        proper_types:integer(1, 16#FFFFFFFFFFFFFFFE),
        proper_types:integer(0, 16#FFFFFFFFFFFFFFFC)
    ]),
    Property = proper:forall(Generator, fun({Application, Sequence, Generation}) ->
        Ledger = (ledger(Application))#{
            generation => Generation,
            marks => [mark(Application, Sequence)]
        },
        Evidence = #{
            generation => Generation + 3,
            owner => binary:copy(<<"0">>, 64),
            marks => [
                mark(Application - 1, 0),
                mark(Application, Sequence + 1),
                mark(Application + 1, 0)
            ]
        },
        opendsc_doic_sequence_store:recovery_relation(Ledger, Evidence) =:=
            {ok, authority_ahead} andalso
            opendsc_doic_sequence_store:recovery_relation(
                Ledger, Evidence#{generation => Generation + 2}
            ) =:= {error, conflict} andalso
            opendsc_doic_sequence_store:recovery_relation(
                Ledger, Evidence#{marks => [mark(Application, Sequence - 1)]}
            ) =:= {error, conflict} andalso
            opendsc_doic_sequence_store:recovery_relation(
                Ledger, Evidence#{marks => [mark(Application - 1, 0), mark(Application + 1, 0)]}
            ) =:= {error, conflict} andalso
            opendsc_doic_sequence_store:recovery_relation(
                Ledger, Evidence#{generation => Generation}
            ) =:= {error, conflict}
    end),
    ?assertEqual(true, proper:quickcheck(Property, [{numtests, 2000}])).

invalid_ledger(version, Application) ->
    (ledger(Application))#{format_version => 2};
invalid_ledger(sequence, Application) ->
    (ledger(Application))#{marks => [mark(Application, 18446744073709551616)]};
invalid_ledger(duplicate, Application) ->
    Mark = mark(Application, 0),
    (ledger(Application))#{marks => [Mark, Mark]};
invalid_ledger(extra, Application) ->
    (ledger(Application))#{extra => <<"synthetic-private-data">>};
invalid_ledger(identity, Application) ->
    (ledger(Application))#{identity => <<"DRA.example.net">>}.

ledger(Application) ->
    #{
        format_version => 1,
        identity => <<"dra.example.net">>,
        owner => binary:copy(<<"0">>, 64),
        generation => 1,
        marks => [mark(Application, 0)]
    }.

mark(Application, Sequence) ->
    #{application_id => Application, report_type => peer, sequence => Sequence}.
