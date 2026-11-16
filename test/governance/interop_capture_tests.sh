#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"

mkdir -p interop-evidence
tmp="$(mktemp -d interop-evidence/capture-test.XXXXXXXX)"
cleanup() {
    rm -f -- "$tmp/config" "$tmp/safe.pcap" "$tmp/malformed.pcap" \
        "$tmp/safe.pcapng" "$tmp/tampered.pcapng"
    rmdir "$tmp"
}
trap cleanup EXIT
cp scripts/interop/interop.local.env.example "$tmp/config"
chmod 600 "$tmp/config"

generate() {
    python3 - "$1" <<'PY'
import struct
import sys

case = sys.argv[1]
sentinel = b"PRIVATE-AVP-SENTINEL-0123456789"
avp = struct.pack("!IB", 1, 0x40) + (8 + len(sentinel)).to_bytes(3, "big") + sentinel
avp += b"\0" * ((-len(avp)) % 4)
diameter = (b"\x01" + (20 + len(avp)).to_bytes(3, "big") + b"\x80"
            + (316).to_bytes(3, "big") + struct.pack("!III", 16777251, 10, 20)
            + avp)

def frame(payload, protocol, options=False, sequence=101, flags=0x18):
    ethernet = b"\x00" * 12 + b"\x08\x00"
    ip_options = (sentinel + b"\0" * ((-len(sentinel)) % 4)) if options else b""
    if protocol == 6:
        tcp_options = (sentinel + b"\0" * ((-len(sentinel)) % 4)) if options else b""
        transport = (struct.pack("!HHII", 2001, 3868, sequence, 0)
                     + bytes([(5 + len(tcp_options) // 4) << 4, flags])
                     + struct.pack("!HHH", 4096, 0, 0) + tcp_options + payload)
    else:
        data = struct.pack("!IHHI", 1, 0, 0, 46) + payload
        chunk = b"\x00\x03" + struct.pack("!H", 4 + len(data)) + data
        chunk += b"\0" * ((-len(chunk)) % 4)
        transport = struct.pack("!HHII", 2001, 3868, 0, 0) + chunk
    ip = (bytes([0x45 + len(ip_options) // 4, 0])
          + struct.pack("!HHHBBH", 20 + len(ip_options) + len(transport),
                        1, 0, 64, protocol, 0)
          + b"\xc0\x00\x02\x01\xc0\x00\x02\x02" + ip_options)
    return ethernet + ip + transport

syn = frame(b"", 6, sequence=100, flags=0x02)
if case == "tcp":
    packets = [syn, frame(diameter, 6, options=True)]
elif case == "tcp_plain":
    packets = [syn, frame(diameter, 6)]
elif case == "vlan":
    packets = [packet[:12] + b"\x81\x00\x00\x01" + packet[12:]
               for packet in [syn, frame(diameter, 6, options=True)]]
elif case == "sctp":
    packets = [frame(diameter, 132, options=True)]
elif case in ("sctp_unspecified", "sctp_encrypted", "sctp_other_ppid",
              "sctp_unspecified_bad_length", "sctp_unspecified_fragmented"):
    packet = bytearray(frame(diameter, 132))
    chunk = 14 + 20 + 12
    ppid = {"sctp_encrypted": 47, "sctp_other_ppid": 17}.get(case, 0)
    struct.pack_into("!I", packet, chunk + 12, ppid)
    if case == "sctp_unspecified_bad_length":
        packet[chunk + 16 + 3] ^= 4
    if case == "sctp_unspecified_fragmented":
        packet[chunk + 1] = 2
    packets = [bytes(packet)]
elif case == "sctp_control":
    control = bytearray(frame(diameter, 132))
    control[14 + 20 + 12] = 1
    packets = [bytes(control), frame(diameter, 132)]
elif case in ("sctp_bundled", "sctp_control_first", "sctp_bad_bundle",
              "sctp_multiple_data", "sctp_unknown_chunk"):
    packet = bytearray(frame(diameter, 132))
    data_chunk = bytes(packet[14 + 20 + 12:])
    body = sentinel + bytes((-len(sentinel)) % 4)
    control = b"\x03\x00" + struct.pack("!H", 4 + len(body)) + body
    if case == "sctp_bad_bundle":
        control = b"\x03\x00\xff\xff" + body
    if case == "sctp_unknown_chunk":
        control = b"\xff" + control[1:]
    chunks = (control + data_chunk if case == "sctp_control_first"
              else data_chunk + (data_chunk if case == "sctp_multiple_data" else control))
    packet = packet[:14 + 20 + 12] + chunks
    struct.pack_into("!H", packet, 14 + 2, len(packet) - 14)
    packets = [bytes(packet)]
elif case == "segmented":
    packets = [syn, frame(diameter[:12], 6),
               frame(diameter[12:], 6, sequence=113)]
elif case == "segmented_body":
    packets = [syn, frame(diameter[:24], 6),
               frame(diameter[24:], 6, sequence=125)]
elif case == "incomplete":
    packets = [syn, frame(diameter[:24], 6)]
elif case == "coalesced":
    packets = [syn, frame(diameter + diameter, 6)]
elif case == "unanchored":
    packets = [frame(diameter, 6)]
elif case == "malformed":
    packets = [frame(diameter, 6)[:25]]
elif case == "fragmented_ip":
    packet = bytearray(frame(diameter, 6))
    packet[20] = 0x20
    packets = [syn, bytes(packet)]
elif case == "fragmented_sctp":
    packet = bytearray(frame(diameter, 132))
    packet[14 + 20 + 12 + 1] = 2
    packets = [bytes(packet)]
else:
    raise SystemExit("unknown case")

out = sys.stdout.buffer
out.write(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
for packet in packets:
    out.write(struct.pack("<IIII", 1, 0, len(packet), len(packet)))
    out.write(packet)
PY
}

check_no_payload() {
    python3 - "$1" <<'PY'
import pathlib
import sys

data = pathlib.Path(sys.argv[1]).read_bytes()
if (b"PRIVATE-AVP-SENTINEL-0123456789" in data
        or b"\x00\x00\x00\x01\x40\x00\x00" in data):
    raise SystemExit("AVP payload persisted in capture")
PY
}

check_headers() {
    python3 - "$1" "$2" <<'PY'
import pathlib
import struct
import sys

data = pathlib.Path(sys.argv[1]).read_bytes()
case = sys.argv[2]
if len(data) < 24 or data[:4] != b"\xd4\xc3\xb2\xa1":
    raise SystemExit("invalid pcap")
pos = 24
payload = bytearray()
while pos < len(data):
    if len(data) - pos < 16:
        raise SystemExit("truncated packet record")
    _, _, captured, _ = struct.unpack_from("<IIII", data, pos)
    pos += 16
    packet = data[pos:pos + captured]
    if len(packet) != captured or len(packet) < 34:
        raise SystemExit("truncated packet")
    pos += captured
    ip = 14
    if packet[12:14] == b"\x81\x00":
        ip += 4
    transport = ip + (packet[ip] & 15) * 4
    if packet[ip + 9] == 6:
        start = transport + (packet[transport + 12] >> 4) * 4
    elif packet[ip + 9] == 132:
        start = transport + 12 + 16
    else:
        raise SystemExit("unexpected transport")
    payload.extend(packet[start:])

length = 20 + 8 + len(b"PRIVATE-AVP-SENTINEL-0123456789")
length += (-length) % 4
header = (b"\x01" + length.to_bytes(3, "big") + b"\x80"
          + (316).to_bytes(3, "big") + struct.pack("!III", 16777251, 10, 20))
expected = header * (2 if case == "coalesced" else 1)
if payload != expected:
    raise SystemExit("capture lost headers or retained non-header bytes")
PY
}

for case in tcp sctp sctp_unspecified sctp_control vlan segmented_body segmented coalesced; do
    if generate "$case" | INTEROP_ENV="$root/$tmp/config" \
        bash scripts/interop/capture.sh filter >"$tmp/safe.pcap"; then
        check_no_payload "$tmp/safe.pcap"
        check_headers "$tmp/safe.pcap" "$case"
        bash scripts/interop/verify-capture.sh "$tmp/safe.pcap"
    else
        check_no_payload "$tmp/safe.pcap"
        if [[ "$case" == tcp || "$case" == sctp || "$case" == vlan || "$case" == segmented_body ]]; then
            printf 'Required %s capture was rejected\n' "$case" >&2
            exit 1
        fi
    fi
done

for case in fragmented_ip fragmented_sctp; do
    if generate "$case" | bash scripts/interop/capture.sh filter >"$tmp/malformed.pcap"; then
        printf 'Unsupported %s capture was accepted\n' "$case" >&2
        exit 1
    fi
    check_no_payload "$tmp/malformed.pcap"
done

if generate incomplete | INTEROP_ENV="$root/$tmp/config" \
    bash scripts/interop/capture.sh filter >"$tmp/malformed.pcap"; then
    printf 'An incomplete Diameter stream was accepted\n' >&2
    exit 1
fi
check_no_payload "$tmp/malformed.pcap"
if bash scripts/interop/verify-capture.sh "$tmp/malformed.pcap" >/dev/null 2>&1; then
    printf 'Verifier accepted an incomplete Diameter stream\n' >&2
    exit 1
fi

if generate unanchored | INTEROP_ENV="$root/$tmp/config" \
    bash scripts/interop/capture.sh filter >"$tmp/malformed.pcap"; then
    printf 'TCP traffic without a verified stream boundary was accepted\n' >&2
    exit 1
fi
check_no_payload "$tmp/malformed.pcap"

if generate malformed | INTEROP_ENV="$root/$tmp/config" \
    bash scripts/interop/capture.sh filter >"$tmp/malformed.pcap"; then
    printf 'Malformed packet was accepted\n' >&2
    exit 1
fi
check_no_payload "$tmp/malformed.pcap"
printf 'invalid pcap' >"$tmp/malformed.pcap"
if bash scripts/interop/verify-capture.sh "$tmp/malformed.pcap" >/dev/null 2>&1; then
    printf 'Verifier accepted a malformed capture\n' >&2
    exit 1
fi
if generate tcp_plain | bash scripts/interop/verify-capture.sh /dev/stdin >/dev/null 2>&1; then
    printf 'Verifier accepted a complete synthetic payload capture\n' >&2
    exit 1
fi

for case in tcp sctp sctp_unspecified sctp_bundled sctp_control_first \
    vlan segmented_body segmented coalesced; do
    generate "$case" | bash scripts/interop/capture.sh filter-ng >"$tmp/safe.pcapng"
    check_no_payload "$tmp/safe.pcapng"
    bash scripts/interop/verify-capture.sh "$tmp/safe.pcapng"
    python3 - "$tmp/safe.pcapng" "$case" <<'PY'
import json
import pathlib
import struct
import sys

data = pathlib.Path(sys.argv[1]).read_bytes()
assert b"PRIVATE-AVP-SENTINEL-0123456789".hex().encode() not in data
position = 0
headers = bytearray()
while position < len(data):
    kind, length = struct.unpack_from("<II", data, position)
    assert length >= 12 and length % 4 == 0
    assert struct.unpack_from("<I", data, position + length - 4)[0] == length
    if kind == 6:
        captured = struct.unpack_from("<I", data, position + 20)[0]
        options = position + 28 + ((captured + 3) & ~3)
        code, size = struct.unpack_from("<HH", data, options)
        assert code == 1
        meta = json.loads(data[options + 4:options + 4 + size])
        assert meta["format"] == "opendsc-diameter-header-v1"
        for offset, fragment in meta["fragments"]:
            assert isinstance(offset, int)
            headers.extend(bytes.fromhex(fragment))
        if sys.argv[2] == "sctp_control_first":
            sys.path.insert(0, "scripts/interop")
            import verify_capture_ng
            frame = data[position + 28:position + 28 + captured]
            original = struct.unpack_from("<I", data, position + 24)[0]
            fragments = [[offset, bytes.fromhex(fragment)]
                         for offset, fragment in meta["fragments"]]
            assert verify_capture_ng.verify_packet(frame, original, fragments, {}) == 1
            chunk = 14 + 20 + 12
            forged_length = bytearray(frame)
            struct.pack_into("!H", forged_length, chunk + 2, 4)
            encrypted = bytearray(frame)
            struct.pack_into("!I", encrypted, chunk + 4 + 12, 47)
            leaked = frame[:chunk + 4] + b"PRIVATE-AVP-SENTINEL" + frame[chunk + 4:]
            for unsafe, metadata in (
                (forged_length, fragments), (encrypted, fragments), (leaked, fragments),
                (frame, [[0, fragments[0][1]]]),
            ):
                try:
                    verify_capture_ng.verify_packet(unsafe, original, metadata, {})
                except verify_capture_ng.VerificationError:
                    pass
                else:
                    raise SystemExit("Verifier accepted unsafe bundled SCTP metadata")
    position += length
assert position == len(data)
sentinel = b"PRIVATE-AVP-SENTINEL-0123456789"
length = 20 + 8 + len(sentinel)
length += (-length) % 4
header = (b"\x01" + length.to_bytes(3, "big") + b"\x80"
          + (316).to_bytes(3, "big") + struct.pack("!III", 16777251, 10, 20))
assert headers == header * (2 if sys.argv[2] == "coalesced" else 1)
PY
    python3 -B - "$tmp/safe.pcapng" "$case" <<'PY'
import struct
import sys

sys.path.insert(0, "scripts/interop")
import verify_capture_ng

with open(sys.argv[1], "rb") as capture:
    headers = verify_capture_ng.extract(capture)
assert len(headers) == (2 if sys.argv[2] == "coalesced" else 1)
for message in headers:
    assert message["src"] == b"\xc0\x00\x02\x01"
    assert message["dst"] == b"\xc0\x00\x02\x02"
    assert (message["src_port"], message["dst_port"]) == (2001, 3868)
    assert message["header"][0] == 1
    assert int.from_bytes(message["header"][5:8], "big") == 316
    assert struct.unpack_from("!III", message["header"], 8) == (16777251, 10, 20)
PY
done
cat "$tmp/safe.pcapng" | bash scripts/interop/verify-capture.sh /dev/stdin
python3 - "$tmp/safe.pcapng" "$tmp/tampered.pcapng" <<'PY'
import pathlib
import sys
data = pathlib.Path(sys.argv[1]).read_bytes()
old = b'"fragments":[[0,'
new = b'"fragments":[[1,'
assert old in data
pathlib.Path(sys.argv[2]).write_bytes(data.replace(old, new, 1))
PY
if bash scripts/interop/verify-capture.sh "$tmp/tampered.pcapng" >/dev/null 2>&1; then
    printf 'Verifier accepted a forged header offset\n' >&2
    exit 1
fi
for case in incomplete unanchored fragmented_ip fragmented_sctp malformed \
    sctp_encrypted sctp_other_ppid sctp_unspecified_bad_length sctp_unspecified_fragmented \
    sctp_bad_bundle sctp_multiple_data sctp_unknown_chunk; do
    if generate "$case" | bash scripts/interop/capture.sh filter-ng >"$tmp/safe.pcapng"; then
        printf 'Unsafe %s pcapng was accepted\n' "$case" >&2
        exit 1
    fi
    check_no_payload "$tmp/safe.pcapng"
done
printf 'Interop capture privacy checks passed\n'
