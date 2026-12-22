-module(necto_diameter_capture_pcapng).
-moduledoc """
Encode sanitized Diameter messages as pcapng records over synthetic IPv4.

## Configuration

This module reads no configuration.
""".

-export([encode/5, header/0, packet/5, packet/6]).

-define(MAX_IPV4_PACKET_BYTES, 65535).
-define(DIAMETER_PORT, 3868).
-define(CLIENT_PORT, 40000).

-doc """
Build a complete single-record pcapng file for TCP or SCTP.
Introduced in 0.1.0.
""".
-spec encode(tcp | sctp, binary(), ingress | egress, binary(), pos_integer()) ->
    {ok, binary()} | {error, atom()}.
encode(Transport, Diameter, Direction, PeerId, Sequence) ->
    case packet(Transport, Diameter, Direction, PeerId, Sequence) of
        {ok, PacketBlock} -> {ok, <<(header())/binary, PacketBlock/binary>>};
        {error, _} = Error -> Error
    end.

-doc """
Return the pcapng Section Header Block and raw-IP Interface Description Block.
Introduced in 0.1.0.
""".
-spec header() -> binary().
header() ->
    Section = block(16#0A0D0D0A, <<
        16#1A2B3C4D:32/little,
        1:16/little,
        0:16/little,
        -1:64/little-signed
    >>),
    Interface = block(1, <<
        101:16/little,
        0:16/little,
        ?MAX_IPV4_PACKET_BYTES:32/little,
        0:16/little,
        0:16/little
    >>),
    <<Section/binary, Interface/binary>>.

-doc """
Encode one enhanced packet block with a synthetic TCP or SCTP frame.
Introduced in 0.1.0.
""".
-spec packet(tcp | sctp, binary(), ingress | egress, binary(), pos_integer()) ->
    {ok, binary()} | {error, atom()}.
packet(Transport, Diameter, Direction, PeerId, Sequence) when
    is_integer(Sequence)
->
    packet(Transport, Diameter, Direction, PeerId, Sequence, Sequence);
packet(_, _, _, _, _) ->
    {error, invalid_packet_metadata}.

-doc """
Encode a packet with an explicit per-direction TCP byte sequence number.
Introduced in 0.1.0.
""".
-spec packet(tcp | sctp, binary(), ingress | egress, binary(), pos_integer(), non_neg_integer()) ->
    {ok, binary()} | {error, atom()}.
packet(Transport, Diameter, Direction, PeerId, Sequence, TcpSequence) when
    (Transport =:= tcp orelse Transport =:= sctp),
    (Direction =:= ingress orelse Direction =:= egress),
    is_binary(Diameter),
    is_binary(PeerId),
    is_integer(Sequence),
    Sequence > 0,
    Sequence =< 16#FFFFFFFF,
    is_integer(TcpSequence),
    TcpSequence >= 0,
    TcpSequence =< 16#FFFFFFFF
->
    case valid_diameter_message(Diameter) andalso safe_peer_id(PeerId) of
        true ->
            FrameSequence =
                case Transport of
                    tcp -> TcpSequence;
                    sctp -> Sequence
                end,
            case synthetic_frame(Transport, Diameter, Direction, FrameSequence) of
                {ok, Frame} -> {ok, enhanced_packet_block(Frame, Direction, PeerId, Sequence)};
                {error, _} = Error -> Error
            end;
        false ->
            {error, invalid_packet_metadata}
    end;
packet(_, _, _, _, _, _) ->
    {error, invalid_packet_metadata}.

valid_diameter_message(
    <<1, Length:24, _Flags:8, _Command:24, _Application:32, _Hop:32, _End:32, _/binary>> = Bin
) ->
    Length =:= byte_size(Bin) andalso Length >= 20 andalso Length rem 4 =:= 0;
valid_diameter_message(_) ->
    false.

safe_peer_id(PeerId) when byte_size(PeerId) > 0, byte_size(PeerId) =< 128 ->
    case re:run(PeerId, <<"\\A[A-Za-z0-9_.-]+\\z">>, [{capture, none}]) of
        match -> true;
        nomatch -> false
    end;
safe_peer_id(_) ->
    false.

synthetic_frame(Transport, Diameter, Direction, Sequence) ->
    {SourceAddress, DestinationAddress, SourcePort, DestinationPort} =
        case Direction of
            ingress -> {<<192, 0, 2, 1>>, <<192, 0, 2, 2>>, ?CLIENT_PORT, ?DIAMETER_PORT};
            egress -> {<<192, 0, 2, 2>>, <<192, 0, 2, 1>>, ?DIAMETER_PORT, ?CLIENT_PORT}
        end,
    case
        transport_segment(
            Transport,
            Diameter,
            SourceAddress,
            DestinationAddress,
            SourcePort,
            DestinationPort,
            Sequence
        )
    of
        {ok, Protocol, Segment} ->
            IpLength = 20 + byte_size(Segment),
            case IpLength =< ?MAX_IPV4_PACKET_BYTES of
                true ->
                    IpHeader = ipv4_header(
                        IpLength, Protocol, Sequence, SourceAddress, DestinationAddress
                    ),
                    {ok, <<IpHeader/binary, Segment/binary>>};
                false ->
                    {error, packet_too_large}
            end
    end.

transport_segment(tcp, Diameter, Source, Destination, SourcePort, DestinationPort, Sequence) ->
    Length = 20 + byte_size(Diameter),
    Header0 = <<
        SourcePort:16/big,
        DestinationPort:16/big,
        Sequence:32/big,
        0:32,
        5:4,
        0:4,
        16#18:8,
        65535:16/big,
        0:16,
        0:16
    >>,
    Checksum = tcp_checksum(Source, Destination, Header0, Diameter, Length),
    Segment =
        <<SourcePort:16/big, DestinationPort:16/big, Sequence:32/big, 0:32, 5:4, 0:4, 16#18:8,
            65535:16/big, Checksum:16/big, 0:16, Diameter/binary>>,
    {ok, 6, Segment};
transport_segment(sctp, Diameter, _Source, _Destination, SourcePort, DestinationPort, Sequence) ->
    ChunkLength = 16 + byte_size(Diameter),
    Chunk = <<
        0:8,
        7:8,
        ChunkLength:16/big,
        Sequence:32/big,
        0:16,
        0:16,
        46:32/big,
        Diameter/binary
    >>,
    Sctp0 = <<SourcePort:16/big, DestinationPort:16/big, 0:32, 0:32, Chunk/binary>>,
    Checksum = crc32c(Sctp0),
    Segment = <<SourcePort:16/big, DestinationPort:16/big, 0:32, Checksum:32/little, Chunk/binary>>,
    {ok, 132, Segment}.

ipv4_header(TotalLength, Protocol, Sequence, Source, Destination) ->
    Header0 = <<
        4:4,
        5:4,
        0:8,
        TotalLength:16/big,
        (Sequence band 16#FFFF):16/big,
        16#4000:16/big,
        64:8,
        Protocol:8,
        0:16,
        Source/binary,
        Destination/binary
    >>,
    Checksum = checksum16(Header0),
    <<
        4:4,
        5:4,
        0:8,
        TotalLength:16/big,
        (Sequence band 16#FFFF):16/big,
        16#4000:16/big,
        64:8,
        Protocol:8,
        Checksum:16/big,
        Source/binary,
        Destination/binary
    >>.

tcp_checksum(Source, Destination, TcpHeader, Payload, Length) ->
    PseudoHeader = <<Source/binary, Destination/binary, 0:8, 6:8, Length:16/big>>,
    checksum16(<<PseudoHeader/binary, TcpHeader/binary, Payload/binary>>).

checksum16(Data) ->
    Sum = checksum_words(Data, 0),
    Folded = fold_checksum(Sum),
    bnot (Folded) band 16#FFFF.

checksum_words(<<Word:16/big, Rest/binary>>, Sum) ->
    checksum_words(Rest, Sum + Word);
checksum_words(<<Byte:8>>, Sum) ->
    Sum + (Byte bsl 8);
checksum_words(<<>>, Sum) ->
    Sum.

fold_checksum(Sum) when Sum > 16#FFFF ->
    fold_checksum((Sum band 16#FFFF) + (Sum bsr 16));
fold_checksum(Sum) ->
    Sum.

crc32c(Data) ->
    bnot (crc32c_bytes(Data, 16#FFFFFFFF)) band 16#FFFFFFFF.

crc32c_bytes(<<>>, Crc) ->
    Crc;
crc32c_bytes(<<Byte:8, Rest/binary>>, Crc0) ->
    crc32c_bytes(Rest, crc32c_bits(Byte bxor Crc0, 8)).

crc32c_bits(Crc, 0) ->
    Crc;
crc32c_bits(Crc, Count) when Crc band 1 =:= 1 ->
    crc32c_bits((Crc bsr 1) bxor 16#82F63B78, Count - 1);
crc32c_bits(Crc, Count) ->
    crc32c_bits(Crc bsr 1, Count - 1).

enhanced_packet_block(Frame, Direction, PeerId, Sequence) ->
    Timestamp = erlang:system_time(microsecond),
    TimestampHigh = (Timestamp bsr 32) band 16#FFFFFFFF,
    TimestampLow = Timestamp band 16#FFFFFFFF,
    PacketPadding = padding(byte_size(Frame)),
    Comment = iolist_to_binary([
        <<"sequence=">>,
        integer_to_binary(Sequence),
        <<";direction=">>,
        atom_to_binary(Direction),
        <<";peer=">>,
        PeerId,
        <<";redaction=complete">>
    ]),
    CommentPadding = padding(byte_size(Comment)),
    Options = <<
        1:16/little,
        (byte_size(Comment)):16/little,
        Comment/binary,
        CommentPadding/binary,
        0:16/little,
        0:16/little
    >>,
    block(6, <<
        0:32/little,
        TimestampHigh:32/little,
        TimestampLow:32/little,
        (byte_size(Frame)):32/little,
        (byte_size(Frame)):32/little,
        Frame/binary,
        PacketPadding/binary,
        Options/binary
    >>).

padding(Size) ->
    binary:copy(<<0>>, (4 - (Size rem 4)) rem 4).

block(Type, Body) ->
    Length = 12 + byte_size(Body),
    <<Type:32/little, Length:32/little, Body/binary, Length:32/little>>.
