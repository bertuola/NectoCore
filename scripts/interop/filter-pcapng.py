#!/usr/bin/env python3
"""Stream pcapng packets with validated Diameter header-fragment comments."""

import json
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


def block(kind, body):
    require(len(body) % 4 == 0, "invalid pcapng block")
    size = len(body) + 12
    return struct.pack("<II", kind, size) + body + struct.pack("<I", size)


def option(code, value):
    return struct.pack("<HH", code, len(value)) + value + bytes((-len(value)) % 4)


def header_length(header):
    require(len(header) == 20 and header[0] == 1, "invalid Diameter common header")
    length = int.from_bytes(header[1:4], "big")
    require(length >= 20 and length % 4 == 0, "invalid Diameter message length")
    return length


def parse_packet(packet, streams):
    require(len(packet) >= 14, "truncated Ethernet header")
    ip = 14
    ethertype = u16(packet, 12)
    tags = 0
    while ethertype in (0x8100, 0x88A8):
        require(tags < 2 and len(packet) >= ip + 4, "unsupported VLAN framing")
        ethertype = u16(packet, ip + 2)
        ip += 4
        tags += 1
    require(ethertype == 0x0800 and len(packet) >= ip + 20, "unsupported network framing")
    ihl = (packet[ip] & 15) * 4
    require(packet[ip] >> 4 == 4 and ihl >= 20 and len(packet) >= ip + ihl,
            "invalid IPv4 header")
    total = u16(packet, ip + 2)
    require(total >= ihl and ip + total <= len(packet), "truncated IPv4 packet")
    require(u16(packet, ip + 6) & 0xBFFF == 0, "fragmented IPv4 packet")
    start = ip + ihl
    end = ip + total
    clean = bytearray(packet[:start])
    clean[ip + 20:start] = bytes(ihl - 20)
    fragments = []
    completed = 0
    if packet[ip + 9] == 6:
        require(end >= start + 20, "truncated TCP header")
        thl = (packet[start + 12] >> 4) * 4
        require(thl >= 20 and start + thl <= end, "invalid TCP header")
        payload_start = start + thl
        payload = packet[payload_start:end]
        flags = packet[start + 13]
        sequence = u32(packet, start + 4)
        key = (packet[ip + 12:ip + 20], packet[start:start + 4])
        if flags & 2:
            require(not payload and key not in streams, "ambiguous TCP SYN")
            streams[key] = {"next": (sequence + 1) & 0xFFFFFFFF, "header": b"", "remaining": 0}
        elif key not in streams and flags & 4:
            reverse = (key[0][4:] + key[0][:4], key[1][2:] + key[1][:2])
            require(not payload and reverse in streams, "unanchored TCP reset")
        else:
            require(key in streams, "unanchored TCP stream")
            state = streams[key]
            if payload:
                require(sequence == state["next"], "discontinuous TCP stream")
                state["next"] = (sequence + len(payload)) & 0xFFFFFFFF
                position = 0
                while position < len(payload):
                    if state["remaining"]:
                        count = min(state["remaining"], len(payload) - position)
                        state["remaining"] -= count
                    else:
                        count = min(20 - len(state["header"]), len(payload) - position)
                        fragment = payload[position:position + count]
                        fragments.append([position, fragment.hex()])
                        state["header"] += fragment
                        if len(state["header"]) == 20:
                            state["remaining"] = header_length(state["header"]) - 20
                            state["header"] = b""
                            completed += 1
                    position += count
        clean.extend(packet[start:payload_start])
        clean[start + 20:payload_start] = bytes(thl - 20)
    elif packet[ip + 9] == 132:
        require(end >= start + 16, "truncated SCTP header")
        clean.extend(packet[start:start + 12])
        chunk = start + 12
        while chunk < end:
            require(chunk + 4 <= end, "truncated SCTP chunk header")
            length = u16(packet, chunk + 2)
            padded = (length + 3) & ~3
            require(length >= 4 and chunk + padded <= end, "invalid SCTP chunk length")
            if packet[chunk] == 0:
                require(completed == 0, "multiple SCTP DATA chunks")
                require(length >= 36 and packet[chunk + 1] & 3 == 3 and
                        packet[chunk + 1] & 0xF0 == 0 and
                        u32(packet, chunk + 12) in (0, 46),
                        "unsupported SCTP DATA framing")
                header = packet[chunk + 16:chunk + 36]
                require(header_length(header) == length - 16, "invalid SCTP Diameter length")
                clean.extend(packet[chunk:chunk + 16])
                fragments.append([chunk - start - 12, header.hex()])
                completed = 1
            elif packet[chunk] in (1, 2, 3, 4, 5, 6, 7, 8, 10, 11, 14):
                permitted_flags = 1 if packet[chunk] in (6, 14) else 0
                require(packet[chunk + 1] & ~permitted_flags == 0, "invalid SCTP control flags")
                clean.extend(packet[chunk:chunk + 4])
            else:
                raise CaptureError("unsupported SCTP chunk type")
            chunk += padded
    else:
        raise CaptureError("unsupported transport")
    return bytes(clean), fragments, completed


def packet_block(clean, original, timestamp, fragments):
    comment = json.dumps(
        {"format": "opendsc-diameter-header-v1", "fragments": fragments},
        separators=(",", ":"), sort_keys=True,
    ).encode("ascii")
    require(len(comment) <= 65535, "too many header fragments in a packet")
    body = struct.pack("<IIIII", 0, timestamp >> 32, timestamp & 0xFFFFFFFF, len(clean), original)
    body += clean + bytes((-len(clean)) % 4)
    body += option(1, comment) + option(0, b"")
    return block(6, body)


def main():
    source, target = sys.stdin.buffer, sys.stdout.buffer
    header = read_exact(source, 24)
    formats = {
        b"\xd4\xc3\xb2\xa1": ("<", 6), b"\xa1\xb2\xc3\xd4": (">", 6),
        b"\x4d\x3c\xb2\xa1": ("<", 9), b"\xa1\xb2\x3c\x4d": (">", 9),
    }
    require(header[:4] in formats, "unsupported pcap format")
    order, resolution = formats[header[:4]]
    major, minor, _, _, snaplen, linktype = struct.unpack_from(order + "HHIIII", header, 4)
    require((major, minor) == (2, 4) and linktype == 1 and 0 < snaplen <= 16777216,
            "unsupported pcap header")
    target.write(block(0x0A0D0D0A, struct.pack("<IHHq", 0x1A2B3C4D, 1, 0, -1)))
    target.write(block(1, struct.pack("<HHI", 1, 0, snaplen) +
                       option(9, bytes([resolution])) + option(0, b"")))
    streams = {}
    pending = []
    pending_bytes = 0
    completed = 0
    while True:
        record = read_exact(source, 16, eof_ok=True)
        if record is None:
            break
        seconds, fraction, captured, original = struct.unpack(order + "IIII", record)
        require(fraction < 10 ** resolution and 0 < captured <= snaplen and captured == original,
                "invalid or truncated input packet")
        packet = read_exact(source, captured)
        clean, fragments, count = parse_packet(packet, streams)
        completed += count
        timestamp = seconds * (10 ** resolution) + fraction
        sanitized = packet_block(clean, original, timestamp, fragments)
        pending.append(sanitized)
        pending_bytes += len(sanitized)
        require(pending_bytes <= 8388608, "pending header buffer exceeded")
        if all(not state["header"] for state in streams.values()):
            for entry in pending:
                target.write(entry)
            target.flush()
            pending.clear()
            pending_bytes = 0
    require(all(not state["header"] and not state["remaining"] for state in streams.values()),
            "incomplete TCP Diameter message")
    require(completed > 0, "capture contains no Diameter headers")
    target.flush()


if __name__ == "__main__":
    try:
        main()
    except (CaptureError, OSError, struct.error, OverflowError) as error:
        print(f"Capture filter refused input: {error}", file=sys.stderr)
        sys.exit(1)
