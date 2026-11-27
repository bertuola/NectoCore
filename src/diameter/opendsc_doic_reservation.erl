-module(opendsc_doic_reservation).
-moduledoc """
Authority-first reservation and durable publication of DOIC sequences.

The caller must serialize all access, independently verify authority
compliance, client identity binding and infrastructure fencing, and retain
the operation identifier across uncertain retries. This module does not
establish those prerequisites or authorize report emission.

## Configuration

This module reads no configuration.
The supplied cold settings contain the authority endpoint, CA, server
identity, client credential, and bounded connection and request timeouts.
""".

-export([reserve/4]).

-define(MAX_SEQUENCE, 16#FFFFFFFFFFFFFFFF).

-doc """
Reserve the next sequence at the authority and publish it durably to the
opened ledger. The caller supplies a cryptographically random 128-bit
lowercase hexadecimal operation identifier and must reuse it for a retry of
the same reservation. A reservation or local-commit uncertainty prohibits
emission and requires retry or reconciliation; it must not be interpreted as
evidence that the authority or the local write had no effect. This function
does not verify fencing or provide mutual exclusion. Introduced in 0.1.0.
""".
-spec reserve(map(), map(), non_neg_integer(), binary()) ->
    {ok, non_neg_integer(), map()} | {error, term()}.
reserve(
    Settings,
    #{
        doic_ledger := #{identity := Identity, owner := Owner, generation := Generation} = Ledger,
        doic_sequence := _,
        doic_sequence_identity := _,
        state_identity := _,
        release_root := _
    } = Store,
    Application,
    OperationId
) ->
    case opendsc_doic_sequence_store:next_sequence(Ledger, Application) of
        {ok, _} when Generation =:= ?MAX_SEQUENCE ->
            {error, generation_exhausted};
        {ok, Sequence} ->
            Parameters = #{
                expected_generation => Generation,
                application_id => Application,
                sequence => Sequence,
                operation_id => OperationId
            },
            case opendsc_doic_evidence:new_request(reserve, Identity, Parameters) of
                {ok, _} ->
                    request_and_commit(
                        Settings, Store, Ledger, Identity, Owner, Application, Sequence, Parameters
                    );
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end;
reserve(_, _, _, _) ->
    {error, invalid_store}.

request_and_commit(Settings, Store, Ledger, Identity, Owner, Application, Sequence, Parameters) ->
    case opendsc_doic_authority:request(Settings, Identity, reserve, Parameters, Owner) of
        {ok, Evidence} ->
            case
                opendsc_doic_sequence_store:validate_reservation(
                    Ledger, Application, Sequence, Evidence
                )
            of
                {ok, _} ->
                    case
                        opendsc_config_store:reserve_doic_sequence(
                            Store, Application, Sequence, Evidence
                        )
                    of
                        {ok, Updated} -> {ok, Sequence, Updated};
                        {error, Reason} -> {error, {local_commit_uncertain, Reason}}
                    end;
                {error, Reason} ->
                    {error, {reservation_uncertain, Reason}}
            end;
        {error, Reason} ->
            {error, {reservation_uncertain, Reason}}
    end.
