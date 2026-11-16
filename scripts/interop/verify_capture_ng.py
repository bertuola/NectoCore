#!/usr/bin/env python3
"""Verify pcapng packet boundaries and separately retained header fragments."""

import json
import re
import struct
from contextlib import nullcontext


class VerificationError(Exception):
    pass


def ensure(value, reason):
    if not value:
        raise VerificationError(reason)


def u16(data, at):
    return int.from_bytes(data[at:at + 2], "big")


def u32(data, at):
    return int.from_bytes(data[at:at + 4], "big")


def unique(pairs):
    result = {}
    for key, value in pairs:
        ensure(key not in result, "duplicate comment field")
        result[key] = value
    return result


def diameter_length(header):
    ensure(len(header) == 20 and header[0] == 1, "invalid Diameter common header")
    length = int.from_bytes(header[1:4], "big")
    ensure(length >= 20 and length % 4 == 0, "invalid Diameter length")
    return length


def fragments_from_options(data):
    ensure(len(data) >= 8, "missing packet comment")
    code, length = struct.unpack_from("<HH", data)
    padded = (length + 3) & ~3
    ensure(code == 1 and len(data) == 4 + padded + 4, "unexpected packet options")
    ensure(not any(data[4 + length:4 + padded]) and data[4 + padded:] == b"\0" * 4,
           "invalid packet option padding")
    try:
        meta = json.loads(data[4:4 + length].decode("ascii"), object_pairs_hook=unique)
    except (UnicodeError, json.JSONDecodeError):
        raise VerificationError("invalid packet comment") from None
    ensure(isinstance(meta, dict) and set(meta) == {"format", "fragments"} and
           meta["format"] == "opendsc-diameter-header-v1" and isinstance(meta["fragments"], list),
           "invalid packet comment schema")
    result = []
    for item in meta["fragments"]:
        ensure(isinstance(item, list) and len(item) == 2 and
               type(item[0]) is int and item[0] >= 0 and isinstance(item[1], str) and
               re.fullmatch(r"(?:[0-9a-f]{2}){1,20}", item[1]) is not None,
               "invalid header fragment")
        result.append((item[0], bytes.fromhex(item[1])))
    return result


def record_header(headers, frame, ip, transport, header, timestamp, timestamp_us):
    if headers is not None:
        ensure(len(headers) < 100000, "too many Diameter headers")
        observed = {
            "src": frame[ip + 12:ip + 16], "dst": frame[ip + 16:ip + 20],
            "src_port": u16(frame, transport), "dst_port": u16(frame, transport + 2),
            "header": header, "timestamp": timestamp, "timestamp_us": timestamp_us,
        }
        if frame[ip + 9] == 132:
            observed["sctp_verification_tag"] = u32(frame, transport + 4)
        headers.append(observed)


def verify_packet(frame, original, fragments, streams, expected_transport=None, headers=None,
                  timestamp=None, timestamp_us=None):
    size = len(frame)
    ensure(size >= 14 and size <= original, "invalid Ethernet packet")
    ip = 14
    ethernet = u16(frame, 12)
    tags = 0
    while ethernet in (0x8100, 0x88A8):
        ensure(tags < 2 and size >= ip + 4, "invalid VLAN header")
        ethernet = u16(frame, ip + 2)
        ip += 4
        tags += 1
    ensure(ethernet == 0x0800 and size >= ip + 20, "unsupported network header")
    ihl = (frame[ip] & 15) * 4
    ensure(frame[ip] >> 4 == 4 and ihl >= 20 and size >= ip + ihl, "invalid IPv4 header")
    total = u16(frame, ip + 2)
    ensure(total >= ihl and ip + total <= original and u16(frame, ip + 6) & 0xBFFF == 0,
           "invalid IPv4 length or fragmentation")
    ensure(not any(frame[ip + 20:ip + ihl]), "unsanitized IPv4 options")
    start = ip + ihl
    wire_end = ip + total
    ensure(expected_transport is None or
           frame[ip + 9] == {"tcp": 6, "sctp": 132}[expected_transport],
           "capture transport does not match")
    if frame[ip + 9] == 6:
        ensure(size >= start + 20 and wire_end >= start + 20, "truncated TCP header")
        thl = (frame[start + 12] >> 4) * 4
        ensure(thl >= 20 and size == start + thl and wire_end >= size,
               "unsafe TCP captured length")
        ensure(not any(frame[start + 20:size]), "unsanitized TCP options")
        payload_length = wire_end - size
        key = (frame[ip + 12:ip + 20], frame[start:start + 4])
        sequence = u32(frame, start + 4)
        if frame[start + 13] & 2:
            ensure(payload_length == 0 and not fragments and key not in streams, "ambiguous TCP SYN")
            streams[key] = {"next": (sequence + 1) & 0xFFFFFFFF, "header": b"", "remaining": 0}
            return 0
        if key not in streams and frame[start + 13] & 4:
            reverse = (key[0][4:] + key[0][:4], key[1][2:] + key[1][:2])
            ensure(payload_length == 0 and not fragments and reverse in streams, "unanchored TCP reset")
            return 0
        ensure(key in streams, "unanchored TCP stream")
        state = streams[key]
        if payload_length:
            ensure(sequence == state["next"], "discontinuous TCP stream")
            state["next"] = (sequence + payload_length) & 0xFFFFFFFF
        cursor = 0
        fragment_index = 0
        complete = 0
        while cursor < payload_length:
            if state["remaining"]:
                count = min(state["remaining"], payload_length - cursor)
                state["remaining"] -= count
            else:
                ensure(fragment_index < len(fragments), "missing TCP header fragment")
                offset, fragment = fragments[fragment_index]
                fragment_index += 1
                ensure(offset == cursor and len(fragment) <= 20 - len(state["header"]) and
                       cursor + len(fragment) <= payload_length, "invalid TCP header offset")
                state["header"] += fragment
                count = len(fragment)
                if len(state["header"]) == 20:
                    state["remaining"] = diameter_length(state["header"]) - 20
                    record_header(headers, frame, ip, start, state["header"], timestamp, timestamp_us)
                    state["header"] = b""
                    complete += 1
            cursor += count
        ensure(fragment_index == len(fragments), "unexpected TCP header fragment")
        return complete
    if frame[ip + 9] == 132:
        ensure(size >= start + 12 and wire_end >= start + 16, "invalid SCTP header")
        chunk = start + 12
        wire_chunk = chunk
        complete = 0
        while chunk < size:
            ensure(chunk + 4 <= size, "truncated SCTP chunk metadata")
            length = u16(frame, chunk + 2)
            padded = (length + 3) & ~3
            ensure(length >= 4 and wire_chunk + padded <= wire_end,
                   "invalid SCTP chunk length")
            if frame[chunk] == 0:
                ensure(complete == 0 and chunk + 16 <= size and
                       frame[chunk + 1] & 3 == 3 and frame[chunk + 1] & 0xF0 == 0 and
                       u32(frame, chunk + 12) in (0, 46), "unsafe SCTP DATA header")
                ensure(length >= 36 and len(fragments) == 1 and
                       fragments[0][0] == wire_chunk - start - 12 and
                       diameter_length(fragments[0][1]) == length - 16,
                       "invalid SCTP Diameter framing")
                record_header(headers, frame, ip, start, fragments[0][1], timestamp, timestamp_us)
                complete = 1
                chunk += 16
            else:
                ensure(frame[chunk] in (1, 2, 3, 4, 5, 6, 7, 8, 10, 11, 14),
                       "unsupported SCTP control metadata")
                permitted_flags = 1 if frame[chunk] in (6, 14) else 0
                ensure(frame[chunk + 1] & ~permitted_flags == 0,
                       "invalid SCTP control metadata")
                chunk += 4
            wire_chunk += padded
        ensure(wire_chunk == wire_end and (complete == 1 or not fragments),
               "incomplete SCTP chunk metadata")
        return complete
    raise VerificationError("unsupported transport")


def verify(source, expected_transport=None, headers=None, transport=None):
    streams = {}
    complete = 0
    first_timestamp = last_timestamp = None
    with nullcontext(source) as file:
        section = False
        interface = False
        while True:
            prefix = file.read(8)
            if not prefix:
                break
            ensure(len(prefix) == 8, "truncated pcapng block")
            kind, length = struct.unpack("<II", prefix)
            ensure(12 <= length <= 16777216 and length % 4 == 0, "invalid pcapng block length")
            body = file.read(length - 12)
            suffix = file.read(4)
            ensure(len(body) == length - 12 and len(suffix) == 4 and
                   struct.unpack("<I", suffix)[0] == length, "truncated pcapng block")
            if kind == 0x0A0D0D0A:
                ensure(not section and not interface and body == struct.pack("<IHHq", 0x1A2B3C4D, 1, 0, -1),
                       "invalid pcapng section")
                section = True
            elif kind == 1:
                ensure(section and not interface and len(body) == 20, "invalid pcapng interface")
                link, reserved, snaplen = struct.unpack_from("<HHI", body)
                ensure(link == 1 and reserved == 0 and 0 < snaplen <= 16777216 and
                       body[8:12] == b"\x09\x00\x01\x00" and body[12] in (6, 9) and
                       body[13:] == bytes(7), "unsupported pcapng interface")
                resolution = body[12]
                interface = True
            elif kind == 6:
                ensure(interface and len(body) >= 28, "invalid enhanced packet block")
                ident, high, low, captured, original = struct.unpack_from("<IIIII", body)
                padded = (captured + 3) & ~3
                ensure(ident == 0 and captured <= snaplen and 20 + padded <= len(body),
                       "invalid enhanced packet lengths")
                ensure(not any(body[20 + captured:20 + padded]), "invalid packet padding")
                frame = body[20:20 + captured]
                metadata = fragments_from_options(body[20 + padded:])
                timestamp = ((high << 32) | low) // 10 ** resolution
                timestamp_us = ((high << 32) | low) * 1000000 // 10 ** resolution
                complete += verify_packet(frame, original, metadata, streams, expected_transport, headers,
                                          timestamp, timestamp_us)
                if transport is not None:
                    ensure(expected_transport in ("tcp", "sctp") and len(transport) < 100000,
                           "unsupported or excessive transport observations")
                    ip = 14
                    ethernet = u16(frame, 12)
                    while ethernet in (0x8100, 0x88A8):
                        ethernet = u16(frame, ip + 2)
                        ip += 4
                    start = ip + (frame[ip] & 15) * 4
                    packet = {
                        "src": frame[ip + 12:ip + 16], "dst": frame[ip + 16:ip + 20],
                        "src_port": u16(frame, start), "dst_port": u16(frame, start + 2),
                        "timestamp_us": timestamp_us,
                    }
                    if expected_transport == "tcp":
                        packet["flags"] = frame[start + 13]
                    else:
                        chunk = start + 12
                        packet["chunk_type"] = frame[chunk] if len(frame) >= chunk + 4 else None
                        packet["flags"] = frame[chunk + 1] if len(frame) >= chunk + 4 else None
                    transport.append(packet)
                first_timestamp = timestamp if first_timestamp is None else min(first_timestamp, timestamp)
                last_timestamp = timestamp if last_timestamp is None else max(last_timestamp, timestamp)
            else:
                raise VerificationError("unsupported pcapng block")
        ensure(section and interface and complete > 0, "capture contains no Diameter headers")
        ensure(all(not state["header"] and not state["remaining"] for state in streams.values()),
               "incomplete TCP Diameter message")
        return {"format": "pcapng", "snap_length": snaplen,
                "first_timestamp": first_timestamp, "last_timestamp": last_timestamp}


def extract(source, expected_transport=None):
    headers = []
    verify(source, expected_transport, headers)
    return headers


def extract_transport(source, expected_transport):
    """Return verified common headers and in-memory transport observations."""
    ensure(expected_transport in ("tcp", "sctp"), "supported transport observations required")
    headers, transport = [], []
    verify(source, expected_transport, headers, transport)
    return headers, transport
