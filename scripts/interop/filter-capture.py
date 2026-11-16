#!/usr/bin/env python3
"""Filter a pcap stream in memory, retaining only Diameter common headers."""

import struct
import sys


class CaptureError(Exception):
    pass


def require(condition, message):
    if not condition:
        raise CaptureError(message)


def read_exact(stream, length, eof_ok=False):
    data = stream.read(length)
    if eof_ok and not data:
        return None
    require(len(data) == length, "truncated capture")
    return data


def u16(data, offset):
    return struct.unpack_from("!H", data, offset)[0]


def u32(data, offset):
    return struct.unpack_from("!I", data, offset)[0]


def diameter_header(data, complete=True):
    require(len(data) >= 20 and data[0] == 1, "unsupported Diameter framing")
    length = int.from_bytes(data[1:4], "big")
    require(length >= 20 and length % 4 == 0 and len(data) <= length and
            (not complete or length == len(data)),
            "coalesced or malformed Diameter message")
    return data[:20], length


def filter_packet(packet, streams):
    require(len(packet) >= 14, "truncated Ethernet header")
    offset = 14
    ethertype = u16(packet, 12)
    tags = 0
    while ethertype in (0x8100, 0x88A8):
        require(tags < 2 and len(packet) >= offset + 4, "unsupported VLAN framing")
        ethertype = u16(packet, offset + 2)
        offset += 4
        tags += 1
    require(ethertype == 0x0800 and len(packet) >= offset + 20,
            "unsupported network framing")
    ip = offset
    require(packet[ip] >> 4 == 4, "invalid IPv4 header")
    ip_length = (packet[ip] & 15) * 4
    require(ip_length >= 20 and len(packet) >= ip + ip_length, "invalid IPv4 header length")
    total = u16(packet, ip + 2)
    require(total >= ip_length and ip + total <= len(packet), "truncated IPv4 packet")
    require(u16(packet, ip + 6) & 0xBFFF == 0, "fragmented IPv4 packet")
    transport = ip + ip_length
    end = ip + total
    clean = bytearray(packet[:transport])
    clean[ip + 20:transport] = bytes(ip_length - 20)
    protocol = packet[ip + 9]
    if protocol == 6:
        require(end >= transport + 20, "truncated TCP header")
        header_length = (packet[transport + 12] >> 4) * 4
        require(header_length >= 20 and transport + header_length <= end,
                "invalid TCP header length")
        payload_start = transport + header_length
        payload = packet[payload_start:end]
        flags = packet[transport + 13]
        seq = u32(packet, transport + 4)
        flow = (packet[ip + 12:ip + 20], packet[transport:transport + 4])
        header = b""
        if flags & 2:
            require(not payload and flow not in streams, "ambiguous TCP SYN")
            streams[flow] = ((seq + 1) & 0xFFFFFFFF, 0)
        else:
            require(flow in streams, "unanchored TCP stream")
            if payload:
                next_sequence, remaining = streams[flow]
                require(seq == next_sequence, "discontinuous TCP stream")
                if remaining:
                    require(len(payload) <= remaining, "coalesced TCP message boundary")
                    remaining -= len(payload)
                else:
                    header, message_length = diameter_header(payload, complete=False)
                    remaining = message_length - len(payload)
                streams[flow] = ((seq + len(payload)) & 0xFFFFFFFF, remaining)
        clean.extend(packet[transport:payload_start])
        clean[transport + 20:payload_start] = bytes(header_length - 20)
        clean.extend(header)
        return bytes(clean), bool(header)
    if protocol == 132:
        require(end >= transport + 12, "truncated SCTP header")
        clean.extend(packet[transport:transport + 12])
        chunk = transport + 12
        require(end >= chunk + 4, "missing SCTP chunk")
        chunk_length = u16(packet, chunk + 2)
        require(chunk_length >= 4 and chunk + ((chunk_length + 3) & ~3) == end,
                "unsupported SCTP chunks")
        if packet[chunk] != 0:
            return bytes(clean), False
        require(chunk_length >= 36 and packet[chunk + 1] & 3 == 3 and
                packet[chunk + 1] & 0xF0 == 0 and u32(packet, chunk + 12) in (0, 46),
                "unsupported SCTP DATA framing")
        payload = packet[chunk + 16:chunk + chunk_length]
        header, _ = diameter_header(payload)
        clean.extend(packet[chunk:chunk + 16])
        clean.extend(header)
        return bytes(clean), True
    raise CaptureError("unsupported transport")


def main():
    source = sys.stdin.buffer
    target = sys.stdout.buffer
    global_header = read_exact(source, 24)
    formats = {
        b"\xd4\xc3\xb2\xa1": "<",
        b"\xa1\xb2\xc3\xd4": ">",
        b"\x4d\x3c\xb2\xa1": "<",
        b"\xa1\xb2\x3c\x4d": ">",
    }
    require(global_header[:4] in formats, "unsupported pcap format")
    order = formats[global_header[:4]]
    major, minor, _, _, snaplen, linktype = struct.unpack_from(order + "HHIIII", global_header, 4)
    require((major, minor) == (2, 4) and linktype == 1 and 0 < snaplen <= 16777216,
            "unsupported pcap header")
    target.write(global_header)
    streams = {}
    headers = 0
    while True:
        record = read_exact(source, 16, eof_ok=True)
        if record is None:
            break
        sec, fraction, captured, original = struct.unpack(order + "IIII", record)
        require(0 < captured <= snaplen and captured == original,
                "truncated or invalid input packet")
        packet = read_exact(source, captured)
        clean, has_header = filter_packet(packet, streams)
        headers += int(has_header)
        target.write(struct.pack(order + "IIII", sec, fraction, len(clean), original))
        target.write(clean)
        target.flush()
    require(all(remaining == 0 for _, remaining in streams.values()),
            "incomplete TCP Diameter message")
    require(headers > 0, "capture contains no Diameter headers")
    target.flush()


if __name__ == "__main__":
    try:
        main()
    except (CaptureError, OSError, struct.error) as error:
        print(f"Capture filter refused input: {error}", file=sys.stderr)
        sys.exit(1)
