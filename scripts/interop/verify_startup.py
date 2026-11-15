#!/usr/bin/env python3
"""Verify that startup capture contains correlated CER/CEA headers for both peers."""

import ipaddress
import os
import sys

import verify_capture_ng


def validate_headers(headers, dsc_addr, peers):
    dsc = ipaddress.IPv4Address(dsc_addr).packed
    expected = {ipaddress.IPv4Address(address).packed for address in peers}
    if len(expected) != 2 or dsc in expected:
        raise ValueError("startup endpoints must be distinct")
    exchanges = {}
    for item in headers:
        header = item["header"]
        if int.from_bytes(header[5:8], "big") != 257:
            continue
        if header[8:12] != b"\0\0\0\0":
            raise ValueError("capabilities exchange has an unexpected application id")
        request = bool(header[4] & 0x80)
        source, destination = item["src"], item["dst"]
        peer = source if request else destination
        if peer not in expected or (request and destination != dsc) or (
                not request and source != dsc):
            raise ValueError("capabilities exchange did not use a configured endpoint")
        if header[4] & 0x40:
            raise ValueError("capabilities exchange unexpectedly has the error bit")
        key = (peer, header[12:20], header[8:12])
        direction = "cer" if request else "cea"
        exchanges.setdefault((peer, direction), []).append(key)
    if any(len(exchanges.get((peer, direction), [])) != 1
           for peer in expected for direction in ("cer", "cea")):
        raise ValueError("startup capture does not contain one CER and CEA per peer")
    for peer in expected:
        if exchanges[(peer, "cer")][0] != exchanges[(peer, "cea")][0]:
            raise ValueError("CER and CEA identifiers do not match")
    return True


def verify(path, transport, dsc_addr, mme_addr, hss_addr):
    if transport not in ("tcp", "sctp"):
        raise ValueError("unsupported transport")
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
    with os.fdopen(fd, "rb") as capture:
        headers = verify_capture_ng.extract(capture, transport)
    return validate_headers(headers, dsc_addr, (mme_addr, hss_addr))


def main(argv):
    if len(argv) != 5:
        print("Usage: verify_startup.py CAPTURE TRANSPORT DSC_ADDR MME_ADDR HSS_ADDR", file=sys.stderr)
        return 2
    try:
        verify(*argv)
    except (OSError, ValueError, verify_capture_ng.VerificationError):
        print("Startup CER/CEA capture verification failed", file=sys.stderr)
        return 1
    print("Startup CER/CEA headers verified")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
