-module(opendsc_capture_pcapng_tests).
-include_lib("eunit/include/eunit.hrl").

tcp_records_use_synthetic_endpoints_and_valid_block_lengths_test() ->
    {ok, Capture} = necto_diameter_capture_pcapng:encode(
        tcp, diameter_message(), ingress, <<"peer-a">>, 7
    ),
    Blocks = blocks(Capture),
    ?assertEqual([16#0A0D0D0A, 1, 6], [maps:get(type, Block) || Block <- Blocks]),
    lists:foreach(
        fun(#{length := Length, trailer_length := TrailerLength}) ->
            ?assertEqual(Length, TrailerLength)
        end,
        Blocks
    ),
    Frame = packet_frame(lists:last(Blocks)),
    {ok, IpPacket} = ipv4_packet(Frame, 6),
    ?assertEqual(192, binary:at(IpPacket, 12)),
    ?assertEqual(0, binary:at(IpPacket, 13)),
    ?assertEqual(2, binary:at(IpPacket, 14)),
    ?assertEqual(1, binary:at(IpPacket, 15)),
    ?assertEqual(192, binary:at(IpPacket, 16)),
    ?assertEqual(0, binary:at(IpPacket, 17)),
    ?assertEqual(2, binary:at(IpPacket, 18)),
    ?assertEqual(2, binary:at(IpPacket, 19)),
    {40000, 3868, Payload} = tcp_segment(IpPacket),
    ?assertEqual(diameter_message(), Payload),
    ?assertNotEqual(nomatch, binary:match(Capture, <<"peer-a">>)),
    ?assertEqual(nomatch, binary:match(Capture, <<"subscriber-marker">>)).

sctp_records_use_unordered_diameter_data_and_valid_crc32c_test() ->
    {ok, Capture} = necto_diameter_capture_pcapng:encode(
        sctp, diameter_message(), ingress, <<"peer-a">>, 8
    ),
    Blocks = blocks(Capture),
    ?assertEqual([16#0A0D0D0A, 1, 6], [maps:get(type, Block) || Block <- Blocks]),
    Frame = packet_frame(lists:last(Blocks)),
    {ok, IpPacket} = ipv4_packet(Frame, 132),
    {40000, 3868, SctpPacket} = sctp_packet(IpPacket),
    <<_Common:12/binary, 0:8, Flags:8, ChunkLength:16/big, _Tsn:32/big, Stream:16/big,
        _Sequence:16/big, Ppid:32/big, Payload/binary>> = SctpPacket,
    ?assertEqual(7, Flags),
    ?assertEqual(16 + byte_size(Payload), ChunkLength),
    ?assertEqual(0, Stream),
    ?assertEqual(46, Ppid),
    ?assertEqual(diameter_message(), Payload),
    ?assertEqual(crc32c_with_zero_checksum(SctpPacket), checksum(SctpPacket)).

invalid_transport_message_and_peer_comment_fail_closed_test() ->
    ?assertMatch(
        {error, _},
        necto_diameter_capture_pcapng:encode(tls, diameter_message(), ingress, <<"peer-a">>, 1)
    ),
    ?assertMatch(
        {error, _},
        necto_diameter_capture_pcapng:encode(tcp, <<1, 2, 3>>, ingress, <<"peer-a">>, 1)
    ),
    ?assertMatch(
        {error, _},
        necto_diameter_capture_pcapng:encode(tcp, diameter_message(), ingress, <<"remote peer">>, 1)
    ).

diameter_message() ->
    <<1, 20:24, 16#80, 316:24, 16777251:32, 1:32, 2:32>>.

blocks(<<>>) ->
    [];
blocks(<<Type:32/little, Length:32/little, Rest/binary>>) when Length >= 12 ->
    BodyLength = Length - 12,
    <<Body:BodyLength/binary, TrailerLength:32/little, Tail/binary>> = Rest,
    [
        #{type => Type, length => Length, body => Body, trailer_length => TrailerLength}
        | blocks(Tail)
    ].

packet_frame(#{type := 6, body := Body}) ->
    <<_InterfaceId:32/little, _TimestampHigh:32/little, _TimestampLow:32/little,
        CapturedLength:32/little, _OriginalLength:32/little, Rest/binary>> = Body,
    <<Frame:CapturedLength/binary, _/binary>> = Rest,
    Frame.

ipv4_packet(<<16#45, _/binary>> = Frame, Protocol) ->
    <<16#45, _Tos:8, TotalLength:16/big, _Id:16/big, _FlagsOffset:16/big, _Ttl:8, Protocol:8,
        _Checksum:16/big, _Source:4/binary, _Destination:4/binary,
        _/binary>> =
        Frame,
    {ok, binary:part(Frame, 0, TotalLength)};
ipv4_packet(_, _) ->
    {error, invalid_ipv4}.

tcp_segment(
    <<16#45, _Tos:8, IpLength:16/big, _IpHeader:16/binary, TcpAndPayload/binary>>
) ->
    TcpLength = IpLength - 20,
    <<Tcp:TcpLength/binary, _/binary>> = TcpAndPayload,
    <<Source:16/big, Destination:16/big, _Sequence:32, _Ack:32, DataOffset:4, _Reserved:4, _Flags:8,
        _Window:16, _Checksum:16, _Urgent:16, Rest/binary>> = Tcp,
    HeaderLength = DataOffset * 4,
    PayloadLength = byte_size(Tcp) - HeaderLength,
    <<_:(HeaderLength - 20)/binary, Payload:PayloadLength/binary>> = Rest,
    {Source, Destination, Payload}.

sctp_packet(<<16#45, _Tos:8, IpLength:16/big, _IpHeader:16/binary, Sctp/binary>>) ->
    SctpLength = IpLength - 20,
    <<Packet:SctpLength/binary, _/binary>> = Sctp,
    <<Source:16/big, Destination:16/big, _/binary>> = Packet,
    {Source, Destination, Packet}.

checksum(<<_Header:8/binary, Checksum:32/little, _/binary>>) ->
    Checksum.

crc32c_with_zero_checksum(<<Head:8/binary, _Checksum:32, Tail/binary>>) ->
    crc32c(<<Head/binary, 0:32, Tail/binary>>).

crc32c(Bin) ->
    bnot (lists:foldl(fun crc32c_byte/2, 16#FFFFFFFF, binary_to_list(Bin))) band 16#FFFFFFFF.

crc32c_byte(Byte, Crc0) ->
    crc32c_bits(Byte bxor Crc0, 8).

crc32c_bits(Crc, 0) ->
    Crc;
crc32c_bits(Crc, Count) when Crc band 1 =:= 1 ->
    crc32c_bits((Crc bsr 1) bxor 16#82F63B78, Count - 1);
crc32c_bits(Crc, Count) ->
    crc32c_bits(Crc bsr 1, Count - 1).
