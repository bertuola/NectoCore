-module(opendsc_alarm_history_frame).
-moduledoc <<
    "Frame bounded alarm history payloads with integrity checks.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-export([encode/1, decode/1, read/1]).
-define(MAX_RECORD_BYTES, 65536).

-doc "Create a length-prefixed, SHA-256-checked frame for one nonempty payload. Introduced in F5 (unreleased).".
-spec encode(term()) -> {ok, binary()} | {error, invalid_record | record_too_large}.
encode(Payload) when is_binary(Payload), byte_size(Payload) > ?MAX_RECORD_BYTES ->
    {error, record_too_large};
encode(Payload) when is_binary(Payload), byte_size(Payload) > 0 ->
    Size = byte_size(Payload),
    Digest = crypto:hash(sha256, Payload),
    {ok, <<Size:32/unsigned-big, Payload/binary, Digest/binary>>};
encode(_) ->
    {error, invalid_record}.

-doc "Decode one complete frame, preserving any following bytes. Introduced in F5 (unreleased).".
-spec decode(binary()) ->
    {ok, binary(), binary()} | {error, invalid_record | record_too_large | truncated | corrupt}.
decode(<<Size:32/unsigned-big, _/binary>>) when Size > ?MAX_RECORD_BYTES ->
    {error, record_too_large};
decode(<<0:32, _/binary>>) ->
    {error, invalid_record};
decode(<<Size:32/unsigned-big, Payload:Size/binary, Digest:32/binary, Rest/binary>>) ->
    case crypto:hash(sha256, Payload) =:= Digest of
        true -> {ok, Payload, Rest};
        false -> {error, corrupt}
    end;
decode(_) ->
    {error, truncated}.

-doc "Read and validate one bounded frame from a raw binary file. Introduced in F5 (unreleased).".
-spec read(file:io_device()) ->
    {ok, binary()}
    | eof
    | {error, invalid_record | record_too_large | truncated | corrupt | {read, term()}}.
read(File) ->
    case read_exact(File, 4, []) of
        eof ->
            eof;
        {ok, <<Size:32/unsigned-big>>} when Size > ?MAX_RECORD_BYTES ->
            {error, record_too_large};
        {ok, <<0:32>>} ->
            {error, invalid_record};
        {ok, <<Size:32/unsigned-big>>} ->
            case read_exact(File, Size + 32, []) of
                {ok, Bytes} ->
                    case decode(<<Size:32/unsigned-big, Bytes/binary>>) of
                        {ok, Payload, <<>>} -> {ok, Payload};
                        {error, _} = Error -> Error
                    end;
                eof ->
                    {error, truncated};
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

read_exact(File, Remaining, Acc) ->
    case file:read(File, Remaining) of
        {ok, Bytes} when byte_size(Bytes) =:= Remaining ->
            {ok, iolist_to_binary(lists:reverse([Bytes | Acc]))};
        {ok, Bytes} when byte_size(Bytes) > 0 ->
            read_exact(File, Remaining - byte_size(Bytes), [Bytes | Acc]);
        {ok, <<>>} ->
            {error, truncated};
        eof when Acc =:= [] ->
            eof;
        eof ->
            {error, truncated};
        {error, Reason} ->
            {error, {read, Reason}}
    end.
