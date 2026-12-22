-module(necto_diameter_doic_local).
-moduledoc """
Pure transition decisions for one shared local Peer reporting OCS.

This module neither reserves sequences nor sends reports. Its caller must
serialize decisions, durable authority-first reservations and emissions, and
must fence Diameter if reservation outcomes are uncertain. A reserved sequence
is supplied only after its local ledger publication is known durable.

## Configuration

This module reads no configuration. The caller supplies the validated local
reduction and validity settings and a monotonic millisecond clock.
""".

-export([reconstruct/2, plan/3, emit/4]).

-define(MAX_SEQUENCE, 16#FFFFFFFFFFFFFFFF).
-define(RESTART_RETENTION_MS, 86400000).

-doc """
Reconstruct a withdrawal obligation from a durable historical sequence.
No active report is restored, and a newer sequence must be committed before
the first withdrawal is emitted. Introduced in 0.1.0.
""".
-spec reconstruct(term(), term()) -> {ok, map()} | {error, invalid_input}.
reconstruct(Sequence, Now) when is_integer(Sequence, 0, ?MAX_SEQUENCE), is_integer(Now) ->
    {ok, #{
        record_version => 1,
        mode => reconstructed,
        sequence => Sequence,
        last_at => Now,
        retain_until => Now + ?RESTART_RETENTION_MS
    }};
reconstruct(_, _) ->
    {error, invalid_input}.

-doc """
Decide whether an eligible answer needs a fresh durable sequence, can reuse
the current sequence, or carries no local report. This does not mutate state
and does not authorize emission. Introduced in 0.1.0.
""".
-spec plan(term(), term(), term()) -> reserve | reuse | suppress | {error, invalid_input}.
plan(State, Desired, Now) when is_integer(Now) ->
    case valid_state(State, Now) andalso valid_desired(Desired) of
        true -> decide(State, Desired, Now);
        false -> {error, invalid_input}
    end;
plan(_, _, _) ->
    {error, invalid_input}.

-doc """
Record an emission after the caller has durably committed a new sequence, or
record an unchanged retransmission. Decisions and emissions must be serialized
by the owner; a failed reservation must not call this function. Returns the
new versioned state and the report fields, or an explicit error. The caller
must encode and send only to an authorized Peer-Report-capable transaction.
Introduced in 0.1.0.
""".
-spec emit(term(), term(), term(), term()) ->
    {ok, map(), map()}
    | {error,
        invalid_input
        | invalid_transition
        | invalid_sequence
        | sequence_not_newer
        | reservation_required}.
emit(State, Desired, Now, Reservation) ->
    case {plan(State, Desired, Now), Reservation} of
        {{error, invalid_input}, _} ->
            {error, invalid_input};
        {reserve, reuse} ->
            {error, reservation_required};
        {reserve, {reserved, Sequence}} when is_integer(Sequence, 0, ?MAX_SEQUENCE) ->
            case newer_sequence(State, Sequence) of
                true -> emit_reserved(State, Desired, Now, Sequence);
                false -> {error, sequence_not_newer}
            end;
        {reserve, {reserved, _}} ->
            {error, invalid_sequence};
        {reuse, reuse} ->
            emit_reuse(State, Now);
        _ ->
            {error, invalid_transition}
    end.

valid_desired({active, Reduction, Validity}) ->
    is_integer(Reduction, 1, 100) andalso is_integer(Validity, 1, 86400);
valid_desired({inactive, Reduction}) ->
    is_integer(Reduction, 1, 100);
valid_desired(_) ->
    false.

valid_state(undefined, _) ->
    true;
valid_state(
    #{
        record_version := 1,
        mode := active,
        sequence := Sequence,
        reduction := Reduction,
        validity := Validity,
        first_at := First,
        last_at := Last,
        advertised_until := Until
    },
    Now
) ->
    is_integer(Sequence, 0, ?MAX_SEQUENCE) andalso
        valid_desired({active, Reduction, Validity}) andalso
        is_integer(First) andalso is_integer(Last) andalso is_integer(Until) andalso
        First =< Last andalso Last =< Now andalso Until >= Last;
valid_state(
    #{
        record_version := 1,
        mode := withdrawn,
        sequence := Sequence,
        reduction := Reduction,
        last_at := Last,
        retain_until := Until
    },
    Now
) ->
    is_integer(Sequence, 0, ?MAX_SEQUENCE) andalso valid_desired({inactive, Reduction}) andalso
        is_integer(Last) andalso is_integer(Until) andalso Last =< Now;
valid_state(
    #{
        record_version := 1,
        mode := reconstructed,
        sequence := Sequence,
        last_at := Last,
        retain_until := Until
    },
    Now
) ->
    is_integer(Sequence, 0, ?MAX_SEQUENCE) andalso is_integer(Last) andalso
        is_integer(Until) andalso Last =< Now andalso Until > Last;
valid_state(_, _) ->
    false.

decide(undefined, {inactive, _}, _) ->
    suppress;
decide(State, {active, Reduction, Validity}, Now) ->
    decide_active(State, Reduction, Validity, Now);
decide(#{mode := active, advertised_until := Until}, {inactive, _}, Now) ->
    case Now < Until of
        true -> reserve;
        false -> suppress
    end;
decide(#{mode := withdrawn, retain_until := Until}, {inactive, _}, Now) ->
    case Now < Until of
        true -> reuse;
        false -> suppress
    end;
decide(#{mode := reconstructed, retain_until := Until}, {inactive, _}, Now) ->
    case Now < Until of
        true -> reserve;
        false -> suppress
    end.

decide_active(
    #{mode := active, reduction := Reduction, validity := Validity, first_at := First},
    Reduction,
    Validity,
    Now
) ->
    case (Now - First) * 2 < Validity * 1000 of
        true -> reuse;
        false -> reserve
    end;
decide_active(_, _, _, _) ->
    reserve.

newer_sequence(undefined, _) ->
    true;
newer_sequence(#{sequence := Previous}, Sequence) ->
    Sequence > Previous.

emit_reserved(State, {active, Reduction, Validity}, Now, Sequence) ->
    Until = max(advertised_until(State, Now), Now + Validity * 1000),
    Updated = #{
        record_version => 1,
        mode => active,
        sequence => Sequence,
        reduction => Reduction,
        validity => Validity,
        first_at => Now,
        last_at => Now,
        advertised_until => Until
    },
    {ok, Updated, report(Sequence, Reduction, Validity)};
emit_reserved(State, {inactive, Reduction}, Now, Sequence) ->
    Updated = #{
        record_version => 1,
        mode => withdrawn,
        sequence => Sequence,
        reduction => Reduction,
        last_at => Now,
        retain_until => advertised_until(State, Now)
    },
    {ok, Updated, report(Sequence, Reduction, 0)}.

advertised_until(#{mode := active, advertised_until := Until}, _) -> Until;
advertised_until(#{retain_until := Until}, _) -> Until;
advertised_until(undefined, Now) -> Now.

emit_reuse(#{mode := active, validity := Validity} = State, Now) ->
    Updated = State#{
        last_at => Now,
        advertised_until => max(maps:get(advertised_until, State), Now + Validity * 1000)
    },
    {ok, Updated, report(maps:get(sequence, State), maps:get(reduction, State), Validity)};
emit_reuse(#{mode := withdrawn} = State, Now) ->
    Updated = State#{last_at => Now},
    {ok, Updated, report(maps:get(sequence, State), maps:get(reduction, State), 0)}.

report(Sequence, Reduction, Validity) ->
    #{sequence => Sequence, reduction => Reduction, validity => Validity}.
