#!/usr/bin/env python3
"""Check CER/CEA header correlation without real peer traffic."""

import ipaddress
import pathlib
import sys
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts" / "interop"))
import verify_startup


DSC = ipaddress.IPv4Address("192.0.2.10").packed
MME = ipaddress.IPv4Address("192.0.2.20").packed
HSS = ipaddress.IPv4Address("192.0.2.30").packed


def header(request, identifier):
    flags = 0x80 if request else 0
    return b"\x01\x00\x00\x14" + bytes([flags]) + b"\x00\x01\x01" + b"\x00" * 4 + \
        b"\x00" * 4 + identifier.to_bytes(4, "big")


def packet(src, dst, request, identifier):
    return {"src": src, "dst": dst, "header": header(request, identifier)}


class StartupCaptureTests(unittest.TestCase):
    def setUp(self):
        self.headers = [
            packet(MME, DSC, True, 11), packet(DSC, MME, False, 11),
            packet(HSS, DSC, True, 22), packet(DSC, HSS, False, 22),
        ]

    def test_requires_correlated_cer_and_cea_from_each_peer(self):
        self.assertTrue(verify_startup.validate_headers(
            self.headers, "192.0.2.10", ("192.0.2.20", "192.0.2.30")
        ))

    def test_rejects_missing_or_mismatched_response(self):
        with self.assertRaises(ValueError):
            verify_startup.validate_headers(
                self.headers[:-1], "192.0.2.10", ("192.0.2.20", "192.0.2.30")
            )
        mismatch = list(self.headers)
        mismatch[-1] = packet(DSC, HSS, False, 23)
        with self.assertRaises(ValueError):
            verify_startup.validate_headers(
                mismatch, "192.0.2.10", ("192.0.2.20", "192.0.2.30")
            )

    def test_rejects_unconfigured_endpoint_duplicate_and_error_flag(self):
        wrong_peer = list(self.headers)
        wrong_peer[0] = packet(ipaddress.IPv4Address("192.0.2.99").packed, DSC, True, 11)
        with self.assertRaises(ValueError):
            verify_startup.validate_headers(
                wrong_peer, "192.0.2.10", ("192.0.2.20", "192.0.2.30")
            )
        with self.assertRaises(ValueError):
            verify_startup.validate_headers(
                self.headers + [self.headers[0]], "192.0.2.10", ("192.0.2.20", "192.0.2.30")
            )
        bad_flags = list(self.headers)
        bad_flags[0] = dict(bad_flags[0], header=header(True, 11)[:4] + b"\xc0" +
                            header(True, 11)[5:])
        with self.assertRaises(ValueError):
            verify_startup.validate_headers(
                bad_flags, "192.0.2.10", ("192.0.2.20", "192.0.2.30")
            )


if __name__ == "__main__":
    unittest.main()
