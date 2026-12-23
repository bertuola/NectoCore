-module(opendsc_doic_sequence_store).
-moduledoc """
Versioned DOIC reporting-sequence ledger format and comparison.

These pure helpers neither read nor write files, authenticate evidence,
reserve counters, or enable Diameter. A live authenticated authority and
the audited, crash-consistent publication path remain required.

## Configuration

This module reads no configuration.
""".

-export([
    encode_ledger/1,
    decode_ledger/1,
    compare_ledger/3,
    next_sequence/2,
    validate_reservation/4,
    recovery_relation/2
]).

-define(MAX_SEQUENCE, 16#FFFFFFFFFFFFFFFF).
-define(MAX_LEDGER_BYTES, 65536).

-doc "Encode a validated version-1 sequence ledger in deterministic, uncompressed form. Introduced in 0.1.0.".
-spec encode_ledger(map()) -> {ok, binary()} | {error, invalid_ledger}.
encode_ledger(Ledger) ->
    case valid_ledger(Ledger) of
        true ->
            Bytes = term_to_binary(Ledger, [deterministic]),
            case byte_size(Bytes) =< ?MAX_LEDGER_BYTES of
                true -> {ok, Bytes};
                false -> {error, invalid_ledger}
            end;
        false ->
            {error, invalid_ledger}
    end.

-doc "Decode a bounded canonical version-1 ledger without creating atoms or accepting compressed terms. Introduced in 0.1.0.".
-spec decode_ledger(binary()) -> {ok, map()} | {error, invalid_ledger}.
decode_ledger(<<131, Tag, _/binary>> = Bytes) when
    Tag =/= 80, byte_size(Bytes) =< ?MAX_LEDGER_BYTES
->
    try binary_to_term(Bytes, [safe]) of
        Ledger ->
            case encode_ledger(Ledger) of
                {ok, Bytes} -> {ok, Ledger};
                _ -> {error, invalid_ledger}
            end
    catch
        error:badarg -> {error, invalid_ledger}
    end;
decode_ledger(_) ->
    {error, invalid_ledger}.

-doc """
Compare a validated ledger against an expected identity and complete live
authority vector. Equality is not proof of authentication or fencing.
Introduced in 0.1.0.
""".
-spec compare_ledger(map(), binary(), map()) -> ok | {error, invalid_ledger | ledger_mismatch}.
compare_ledger(Ledger, Identity, Evidence) ->
    case valid_ledger(Ledger) of
        false ->
            {error, invalid_ledger};
        true ->
            case Ledger of
                #{
                    identity := Identity, generation := Generation, owner := Owner, marks := Marks
                } when
                    Evidence =:= #{generation => Generation, owner => Owner, marks => Marks}
                ->
                    ok;
                _ ->
                    {error, ledger_mismatch}
            end
    end.

-doc """
Calculate the next candidate sequence for one application without reserving
or committing it. Never use a candidate for an OLR before authority reservation
and durable local publication. Introduced in 0.1.0.
""".
-spec next_sequence(map(), non_neg_integer()) ->
    {ok, non_neg_integer()} | {error, invalid_ledger | invalid_application | sequence_exhausted}.
next_sequence(Ledger, Application) when is_integer(Application, 0, 16#FFFFFFFF) ->
    case valid_ledger(Ledger) of
        false -> {error, invalid_ledger};
        true -> next_mark(maps:get(marks, Ledger), Application)
    end;
next_sequence(_, _) ->
    {error, invalid_application}.

next_mark([], _) ->
    {ok, 0};
next_mark([#{application_id := Application, sequence := ?MAX_SEQUENCE} | _], Application) ->
    {error, sequence_exhausted};
next_mark([#{application_id := Application, sequence := Sequence} | _], Application) ->
    {ok, Sequence + 1};
next_mark([#{application_id := Existing} | _], Application) when Existing > Application ->
    {ok, 0};
next_mark([_ | Rest], Application) ->
    next_mark(Rest, Application).

-doc """
Check that a live authority reservation advanced only the requested mark by
exactly one generation, retaining every other historical key. This pure
comparison neither authenticates the authority nor persists the result.
Introduced in 0.1.0.
""".
-spec validate_reservation(map(), non_neg_integer(), non_neg_integer(), map()) ->
    {ok, map()}
    | {error,
        invalid_ledger
        | invalid_application
        | sequence_exhausted
        | generation_exhausted
        | reservation_mismatch
        | ledger_too_large}.
validate_reservation(Ledger, Application, Sequence, Evidence) ->
    case next_sequence(Ledger, Application) of
        {error, _} = Error ->
            Error;
        {ok, _} when map_get(generation, Ledger) =:= ?MAX_SEQUENCE ->
            {error, generation_exhausted};
        {ok, Sequence} ->
            NewMarks = put_mark(maps:get(marks, Ledger), Application, Sequence),
            Generation = maps:get(generation, Ledger) + 1,
            Owner = maps:get(owner, Ledger),
            case Evidence =:= #{generation => Generation, owner => Owner, marks => NewMarks} of
                false ->
                    {error, reservation_mismatch};
                true ->
                    Updated = Ledger#{generation => Generation, marks => NewMarks},
                    case encode_ledger(Updated) of
                        {ok, _} -> {ok, Updated};
                        {error, invalid_ledger} -> {error, ledger_too_large}
                    end
            end;
        {ok, _} ->
            {error, reservation_mismatch}
    end.

put_mark([], Application, Sequence) ->
    [#{application_id => Application, report_type => peer, sequence => Sequence}];
put_mark([#{application_id := Application} | Rest], Application, Sequence) ->
    [#{application_id => Application, report_type => peer, sequence => Sequence} | Rest];
put_mark([#{application_id := Existing} | _] = Marks, Application, Sequence) when
    Existing > Application
->
    [#{application_id => Application, report_type => peer, sequence => Sequence} | Marks];
put_mark([Mark | Rest], Application, Sequence) ->
    [Mark | put_mark(Rest, Application, Sequence)].

-doc """
Classify a same-owner authority vector as identical, non-regressingly ahead,
or conflicting with the local ledger. The generation advance must cover
every sequence reservation implied by the vector. Owner transfer requires
a separate verified-fencing decision and is never approved by this comparison.
Introduced in 0.1.0.
""".
-spec recovery_relation(map(), map()) ->
    {ok, equal | authority_ahead}
    | {error, invalid_ledger | invalid_evidence | owner_changed | conflict}.
recovery_relation(Ledger, Evidence) ->
    case valid_ledger(Ledger) of
        false ->
            {error, invalid_ledger};
        true ->
            compare_recovery(Ledger, Evidence)
    end.

compare_recovery(
    Ledger,
    #{
        generation := Generation, owner := Owner, marks := Marks
    } = Evidence
) when map_size(Evidence) =:= 3 ->
    Candidate = Ledger#{generation => Generation, owner => Owner, marks => Marks},
    case valid_ledger(Candidate) of
        false ->
            {error, invalid_evidence};
        true ->
            PreviousGeneration = maps:get(generation, Ledger),
            PreviousMarks = maps:get(marks, Ledger),
            case
                {
                    Owner =:= maps:get(owner, Ledger),
                    Generation,
                    Marks =:= PreviousMarks,
                    reservation_count(PreviousMarks, Marks)
                }
            of
                {false, _, _, _} ->
                    {error, owner_changed};
                {true, PreviousGeneration, true, {ok, 0}} ->
                    {ok, equal};
                {true, New, _, {ok, Required}} when
                    New > PreviousGeneration, Required =< New - PreviousGeneration
                ->
                    {ok, authority_ahead};
                _ ->
                    {error, conflict}
            end
    end;
compare_recovery(_, _) ->
    {error, invalid_evidence}.

reservation_count(Old, New) ->
    reservation_count(Old, New, 0).

reservation_count([], [], Count) ->
    {ok, Count};
reservation_count([], [#{sequence := New} | Rest], Count) ->
    reservation_count([], Rest, Count + New + 1);
reservation_count([_ | _], [], _) ->
    conflict;
reservation_count(
    [#{application_id := Application, sequence := Old} | Rest],
    [#{application_id := Application, sequence := New} | NewRest],
    Count
) when New >= Old ->
    reservation_count(Rest, NewRest, Count + New - Old);
reservation_count(
    [#{application_id := Application} | _] = Old,
    [#{application_id := NewApplication, sequence := Sequence} | Rest],
    Count
) when NewApplication < Application ->
    reservation_count(Old, Rest, Count + Sequence + 1);
reservation_count(_, _, _) ->
    conflict.

valid_ledger(
    #{
        format_version := 1,
        identity := Identity,
        generation := Generation,
        owner := Owner,
        marks := Marks
    } = Ledger
) when
    map_size(Ledger) =:= 5,
    is_binary(Identity),
    is_integer(Generation, 0, ?MAX_SEQUENCE),
    is_binary(Owner)
->
    opendsc_config_schema:valid_identity(Identity) andalso
        Identity =:= string:lowercase(Identity) andalso
        opendsc_doic_evidence:valid_writer_identity(Owner) andalso valid_marks(Marks, -1);
valid_ledger(_) ->
    false.

valid_marks([], _) ->
    true;
valid_marks(
    [
        #{
            application_id := Application, report_type := peer, sequence := Sequence
        } = Mark
        | Rest
    ],
    Previous
) when
    map_size(Mark) =:= 3,
    is_integer(Application),
    Application > Previous,
    Application =< 16#FFFFFFFF,
    is_integer(Sequence, 0, ?MAX_SEQUENCE)
->
    valid_marks(Rest, Application);
valid_marks(_, _) ->
    false.
