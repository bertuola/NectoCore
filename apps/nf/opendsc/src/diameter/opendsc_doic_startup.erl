-module(opendsc_doic_startup).
-moduledoc """
Preliminary comparison of the local DOIC sequence ledger with a live authority.

This module does not authenticate the authority's client binding, verify
infrastructure fencing, lock the ledger, provision state, or enable Diameter.
Callers must independently establish those prerequisites and serialize ledger
access throughout startup and subsequent reservations.

## Configuration

This module reads no configuration.
The supplied cold settings contain the authority endpoint, CA, server identity,
client credential, and bounded connection and request timeouts.
""".

-export([compare_live_ledger/4]).

-doc """
Open an existing ledger, compare its identity and owner against the supplied
identity and client credential, inspect the authority, and compare the complete
vector. Reopen and compare the ledger again after the network request. This is
only a consistency check: a successful result is not authorization to enable
Diameter or emit reports. The caller must serialize access to the ledger.
Introduced in 0.1.0.
""".
-spec compare_live_ledger(file:filename_all(), file:filename_all(), map(), binary()) ->
    {ok, map(), map()} | {error, term()}.
compare_live_ledger(Directory, Release, Settings, Identity) ->
    case opendsc_config_store:open_doic_sequence(Directory, Release) of
        {ok, Ledger, _} ->
            inspect_ledger(Directory, Release, Settings, Identity, Ledger);
        {error, _} = Error ->
            Error
    end.

inspect_ledger(Directory, Release, Settings, Identity, Ledger) ->
    case Ledger of
        #{identity := Identity, owner := Owner} ->
            inspect_owner(Directory, Release, Settings, Identity, Ledger, Owner);
        _ ->
            {error, ledger_mismatch}
    end.

inspect_owner(Directory, Release, Settings, Identity, Ledger, Owner) ->
    case opendsc_doic_tls:writer_identity(Settings) of
        {ok, Owner} ->
            case opendsc_doic_authority:request(Settings, Identity, inspect, #{}, Owner) of
                {ok, Evidence} ->
                    compare_open_ledger(Directory, Release, Identity, Ledger, Evidence);
                {error, _} = Error ->
                    Error
            end;
        {ok, _} ->
            {error, writer_mismatch};
        {error, _} = Error ->
            Error
    end.

compare_open_ledger(Directory, Release, Identity, Ledger, Evidence) ->
    case opendsc_doic_sequence_store:compare_ledger(Ledger, Identity, Evidence) of
        ok ->
            case opendsc_config_store:open_doic_sequence(Directory, Release) of
                {ok, Ledger, Store} -> {ok, Ledger, Store};
                {ok, _, _} -> {error, ledger_mismatch};
                {error, _} = Error -> Error
            end;
        {error, _} = Error ->
            Error
    end.
