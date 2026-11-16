#!/usr/bin/env python3
"""Independently verify the persisted header-only pcap format."""

import json
import struct
import sys
from contextlib import nullcontext

import verify_capture_ng


class VerificationError(Exception):
    pass


def ensure(value, message):
    if not value:
        raise VerificationError(message)


def word(data, index):
    return int.from_bytes(data[index:index + 2], "big")


def dword(data, index):
    return int.from_bytes(data[index:index + 4], "big")


def main(source, expected_transport=None):
    with nullcontext(source) as stream:
        head = stream.read(24)
        ensure(len(head) == 24, "invalid pcap header")
        magics = {
            b"\xd4\xc3\xb2\xa1": ("<", 6), b"\xa1\xb2\xc3\xd4": (">", 6),
            b"\x4d\x3c\xb2\xa1": ("<", 9), b"\xa1\xb2\x3c\x4d": (">", 9),
        }
        ensure(head[:4] in magics, "unsupported pcap format")
        endian, resolution = magics[head[:4]]
        major, minor, _, _, maximum, link = struct.unpack(endian + "HHIIII", head[4:])
        ensure((major, minor) == (2, 4) and link == 1 and 0 < maximum <= 16777216,
               "unsupported pcap header")
        flows = {}
        header_count = 0
        first_timestamp = last_timestamp = None
        while True:
            record = stream.read(16)
            if not record:
                break
            ensure(len(record) == 16, "truncated pcap record")
            timestamp, fraction, size, original = struct.unpack(endian + "IIII", record)
            ensure(fraction < 10 ** resolution, "invalid packet timestamp")
            first_timestamp = timestamp if first_timestamp is None else min(first_timestamp, timestamp)
            last_timestamp = timestamp if last_timestamp is None else max(last_timestamp, timestamp)
            ensure(0 < size <= maximum and size <= original, "invalid packet lengths")
            frame = stream.read(size)
            ensure(len(frame) == size and size >= 14, "truncated Ethernet frame")
            index = 14
            ether = word(frame, 12)
            count = 0
            while ether in (0x8100, 0x88A8):
                ensure(count < 2 and size >= index + 4, "invalid VLAN header")
                ether = word(frame, index + 2)
                index += 4
                count += 1
            ensure(ether == 0x0800 and size >= index + 20, "unsupported network header")
            ip = index
            ihl = (frame[ip] & 15) * 4
            ensure(frame[ip] >> 4 == 4 and ihl >= 20 and size >= ip + ihl,
                   "invalid IPv4 header")
            total = word(frame, ip + 2)
            ensure(total >= ihl and ip + total <= original and word(frame, ip + 6) & 0xBFFF == 0,
                   "invalid or fragmented IPv4 packet")
            ensure(not any(frame[ip + 20:ip + ihl]), "IPv4 options were not sanitized")
            index = ip + ihl
            wire_end = ip + total
            protocol = frame[ip + 9]
            ensure(expected_transport is None or
                   protocol == {"tcp": 6, "sctp": 132}[expected_transport],
                   "capture transport does not match")
            if protocol == 6:
                ensure(size >= index + 20 and wire_end >= index + 20, "truncated TCP header")
                thl = (frame[index + 12] >> 4) * 4
                ensure(thl >= 20 and size >= index + thl and wire_end >= index + thl,
                       "invalid TCP header")
                ensure(not any(frame[index + 20:index + thl]), "TCP options were not sanitized")
                start = index + thl
                payload_length = wire_end - start
                flow = (frame[ip + 12:ip + 20], frame[index:index + 4])
                sequence = dword(frame, index + 4)
                if frame[index + 13] & 2:
                    ensure(payload_length == 0 and size == start and flow not in flows,
                           "ambiguous TCP SYN")
                    flows[flow] = ((sequence + 1) & 0xFFFFFFFF, 0)
                    continue
                ensure(flow in flows, "unanchored TCP stream")
                if payload_length == 0:
                    ensure(size == start, "unexpected TCP bytes")
                    continue
                next_sequence, remaining = flows[flow]
                ensure(sequence == next_sequence, "discontinuous TCP stream")
                if remaining:
                    ensure(size == start and payload_length <= remaining,
                           "unsafe TCP continuation")
                    flows[flow] = ((sequence + payload_length) & 0xFFFFFFFF,
                                   remaining - payload_length)
                    continue
                ensure(payload_length >= 20 and size == start + 20,
                       "unsafe TCP payload length or stream boundary")
                expected_length = int.from_bytes(frame[start + 1:start + 4], "big")
                ensure(payload_length <= expected_length, "coalesced TCP message")
                flows[flow] = ((sequence + payload_length) & 0xFFFFFFFF,
                               expected_length - payload_length)
                diameter = start
            elif protocol == 132:
                ensure(size >= index + 12 and wire_end >= index + 16, "invalid SCTP header")
                if size == index + 12:
                    continue
                chunk = index + 12
                ensure(size == chunk + 36 and frame[chunk] == 0 and
                       frame[chunk + 1] & 3 == 3 and frame[chunk + 1] & 0xF0 == 0 and
                       dword(frame, chunk + 12) in (0, 46),
                       "unsafe SCTP DATA")
                chunk_length = word(frame, chunk + 2)
                ensure(chunk_length >= 36 and chunk + ((chunk_length + 3) & ~3) == wire_end,
                       "invalid SCTP chunk length")
                expected_length = chunk_length - 16
                diameter = chunk + 16
            else:
                raise VerificationError("unsupported transport")
            ensure(frame[diameter] == 1 and
                   int.from_bytes(frame[diameter + 1:diameter + 4], "big") == expected_length and
                   expected_length >= 20 and expected_length % 4 == 0,
                   "invalid Diameter common header")
            header_count += 1
        ensure(all(remaining == 0 for _, remaining in flows.values()),
               "incomplete TCP Diameter message")
        ensure(header_count > 0, "capture contains no Diameter headers")
        return {"format": "pcap", "snap_length": maximum,
                "first_timestamp": first_timestamp, "last_timestamp": last_timestamp}


if __name__ == "__main__":
    metadata_requested = len(sys.argv) > 1 and sys.argv[1] == "--metadata"
    args = sys.argv[2:] if metadata_requested else sys.argv[1:]
    if len(args) == 1:
        expected, path = None, args[0]
    elif len(args) == 3 and args[0] == "--transport" and args[1] in ("tcp", "sctp"):
        expected, path = args[1], args[2]
    else:
        print("Usage: verify-capture.py [--metadata] [--transport tcp|sctp] FILE", file=sys.stderr)
        sys.exit(2)
    try:
        with open(path, "rb") as capture:
            magic = capture.peek(4)[:4]
            if magic == b"\x0a\x0d\x0d\x0a":
                metadata = verify_capture_ng.verify(capture, expected)
            else:
                metadata = main(capture, expected)
        if metadata_requested:
            print(json.dumps(metadata, sort_keys=True))
    except (VerificationError, verify_capture_ng.VerificationError, OSError, struct.error) as error:
        print(f"Capture verification failed: {error}", file=sys.stderr)
        sys.exit(1)
