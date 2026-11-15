#!/usr/bin/env python3
"""Pure evidence oracles; inputs are verified headers and sanitized observations."""

import datetime
import ipaddress
import struct


def validate_endpoints(endpoints):
    if (not isinstance(endpoints, dict) or set(endpoints) != {"dsc", "mme", "hss", "alternate"} or
            any(not isinstance(value, bytes) or len(value) != 4 for value in endpoints.values()) or
            len(set(endpoints.values())) != 4):
        raise ValueError("invalid private endpoint mapping")


def inputs(observation, endpoints, command):
    if command not in (316, 318):
        raise ValueError("unsupported S6a command")
    if (not isinstance(observation, dict) or set(observation) != {
            "source", "result_code", "request_avps_preserved", "answer_avps_preserved",
            "end_to_end_id"} or
            observation["source"] != "independent-mme-hss" or
            type(observation["result_code"]) is not int or observation["result_code"] != 2001 or
            observation["request_avps_preserved"] is not True or
            observation["answer_avps_preserved"] is not True or
            type(observation["end_to_end_id"]) is not int or
            not 0 <= observation["end_to_end_id"] <= 0xFFFFFFFF):
        return None
    validate_endpoints(endpoints)
    return observation["end_to_end_id"]


def matching_headers(headers, endpoints, command, end):
    matched = []
    for item in headers:
        header = item["header"]
        if len(header) != 20 or header[0] != 1:
            raise ValueError("invalid verified header")
        app, hop, identifier = struct.unpack_from("!III", header, 8)
        if (app == 16777251 and int.from_bytes(header[5:8], "big") == command and
                identifier == end and (item["src"] == endpoints["dsc"] or
                                       item["dst"] == endpoints["dsc"])):
            matched.append((item, header[4], hop))
    return matched


def s6a_relay(headers, events, observation, endpoints, target, command):
    """Verify one normal ULR/ULA or AIR/AIA relay without persisting payload."""
    if target not in ("hss", "alternate"):
        raise ValueError("unsupported S6a relay target")
    end = inputs(observation, endpoints, command)
    if end is None:
        return "failed"
    matched = matching_headers(headers, endpoints, command, end)
    expected = [
        (endpoints["mme"], endpoints["dsc"], 0xC0),
        (endpoints["dsc"], endpoints[target], 0xC0),
        (endpoints[target], endpoints["dsc"], 0x40),
        (endpoints["dsc"], endpoints["mme"], 0x40),
    ]
    if len(matched) != len(expected):
        return "failed"
    for (item, flags, _), (src, dst, wanted_flags) in zip(matched, expected):
        if (item["src"], item["dst"], flags) != (src, dst, wanted_flags):
            return "failed"
    ingress, outbound, inbound, answer = (entry[0] for entry in matched)
    if (matched[0][2] != matched[3][2] or matched[1][2] != matched[2][2] or
            (ingress["src_port"], ingress["dst_port"]) != (answer["dst_port"], answer["src_port"]) or
            (outbound["src_port"], outbound["dst_port"]) != (inbound["dst_port"], inbound["src_port"])):
        return "failed"
    expected_peer = "external-hss" if target == "hss" else "external-hss-alt"
    required = ("diameter.routing.selected", "diameter.routing.forwarded")
    matching = []
    for event in events:
        msg = event.get("msg", {})
        if (event.get("event") in required and msg.get("command_code") == command and
                msg.get("application_id") == 16777251 and msg.get("end_to_end_id") == end and
                msg.get("hop_by_hop_id") == matched[0][2]):
            if msg.get("route_peer_id") != expected_peer:
                return "failed"
            matching.append(event["event"])
    if matching != list(required):
        return "failed"
    return "passed"


def s6a_connection_failover(headers, events, observation, endpoints, command):
    """Verify the RFC 6733 section 5.5.4 retry after connection failure."""
    end = inputs(observation, endpoints, command)
    if end is None:
        return "failed"
    matched = matching_headers(headers, endpoints, command, end)
    expected = [
        (endpoints["mme"], endpoints["dsc"], 0xC0),
        (endpoints["dsc"], endpoints["hss"], 0xC0),
        (endpoints["dsc"], endpoints["alternate"], 0xD0),
        (endpoints["alternate"], endpoints["dsc"], 0x40),
        (endpoints["dsc"], endpoints["mme"], 0x40),
    ]
    if len(matched) != len(expected):
        return "failed"
    for (item, flags, _), (src, dst, wanted_flags) in zip(matched, expected):
        if (item["src"], item["dst"], flags) != (src, dst, wanted_flags):
            return "failed"
    ingress, _, retry, response, answer = (entry[0] for entry in matched)
    if (matched[0][2] != matched[4][2] or matched[2][2] != matched[3][2] or
            (ingress["src_port"], ingress["dst_port"]) != (answer["dst_port"], answer["src_port"]) or
            (retry["src_port"], retry["dst_port"]) != (response["dst_port"], response["src_port"])):
        return "failed"
    expected_events = [
        ("diameter.routing.selected", "external-hss"),
        ("diameter.routing.forwarded", "external-hss"),
        ("diameter.routing.selected", "external-hss-alt"),
        ("diameter.routing.failover", "external-hss-alt"),
        ("diameter.routing.forwarded", "external-hss-alt"),
    ]
    relevant = []
    for event in events:
        msg = event.get("msg", {})
        if (event.get("event") in {name for name, _ in expected_events} and
                msg.get("command_code") == command and msg.get("application_id") == 16777251 and
                msg.get("end_to_end_id") == end and msg.get("hop_by_hop_id") == matched[0][2]):
            if (event["event"] == "diameter.routing.failover" and
                    event.get("reason", {}).get("category") != "connection_failure"):
                return "failed"
            relevant.append((event["event"], msg.get("route_peer_id")))
    return "passed" if relevant == expected_events else "failed"


def direct_connection_failover(headers, events, observation, endpoints, command):
    """Verify F6 FR-003's direct-host connection-failure exception."""
    if (not isinstance(observation, dict) or set(observation) != {
            "relay", "destination_host_is_primary", "destination_realm_matches"} or
            observation["destination_host_is_primary"] is not True or
            observation["destination_realm_matches"] is not True or
            s6a_connection_failover(headers, events, observation["relay"], endpoints, command) != "passed"):
        return "failed"
    end = observation["relay"]["end_to_end_id"]
    selected = [event for event in events if event.get("event") == "diameter.routing.selected" and
                event.get("msg", {}).get("end_to_end_id") == end]
    return "passed" if (len(selected) == 2 and
                        selected[0].get("details", {}).get("route_tier") == "direct") else "failed"


def unknown_peer(headers, events, observation, endpoints):
    """Verify an unconfigured peer's CER rejection under RFC 6733 section 5.3."""
    if (not isinstance(observation, dict) or set(observation) != {
            "source", "result_code", "transport_closed", "peer_admitted", "end_to_end_id"} or
            observation["source"] != "independent-unknown" or
            type(observation["result_code"]) is not int or observation["result_code"] != 3010 or
            observation["transport_closed"] is not True or
            observation["peer_admitted"] is not False or type(observation["end_to_end_id"]) is not int or
            not 0 <= observation["end_to_end_id"] <= 0xFFFFFFFF):
        return "failed"
    return rejected_cer(headers, events, endpoints, observation["end_to_end_id"], None, "unknown_address")


def admission_rejection(headers, events, observation, endpoints, scenario):
    """Verify F1 host/realm mismatch and wrong-direction admission rejection."""
    scenarios = {
        "identity-host": (False, True, "inbound", "identity_mismatch"),
        "identity-realm": (True, False, "inbound", "identity_mismatch"),
        "wrong-direction": (True, True, "outbound", "wrong_direction"),
    }
    if scenario not in scenarios:
        raise ValueError("unsupported admission scenario")
    host, realm, direction, reason = scenarios[scenario]
    if (not isinstance(observation, dict) or set(observation) != {
            "source", "result_code", "transport_closed", "peer_admitted", "end_to_end_id",
            "host_matches", "realm_matches", "configured_direction"} or
            observation["source"] != "independent-mme" or
            type(observation["result_code"]) is not int or observation["result_code"] != 3010 or
            observation["transport_closed"] is not True or observation["peer_admitted"] is not False or
            observation["host_matches"] is not host or observation["realm_matches"] is not realm or
            observation["configured_direction"] != direction or
            type(observation["end_to_end_id"]) is not int or
            not 0 <= observation["end_to_end_id"] <= 0xFFFFFFFF):
        return "failed"
    validate_endpoints(endpoints)
    return rejected_cer(headers, events, endpoints, observation["end_to_end_id"], endpoints["mme"], reason)


def rejected_cer(headers, events, endpoints, identifier, source, reason):
    """Check a rejected CER/CEA and absence of admission in a complete event window."""
    validate_endpoints(endpoints)
    matched = []
    for item in headers:
        header = item["header"]
        if len(header) != 20 or header[0] != 1:
            raise ValueError("invalid verified header")
        app, hop, end = struct.unpack_from("!III", header, 8)
        if (app == 0 and int.from_bytes(header[5:8], "big") == 257 and
                end == identifier):
            matched.append((item, header[4], hop))
    if len(matched) != 2:
        return "failed"
    request, answer = matched
    r, a = request[0], answer[0]
    if (request[1] != 0x80 or answer[1] != 0x20 or request[2] != answer[2] or
            (r["src"] in endpoints.values() if source is None else r["src"] != source) or
            r["dst"] != endpoints["dsc"] or
            a["src"] != r["dst"] or a["dst"] != r["src"] or
            (r["src_port"], r["dst_port"]) != (a["dst_port"], a["src_port"])):
        return "failed"
    if any(event.get("event") == "diameter.peer.up" for event in events):
        return "failed"
    if not any(event.get("event") == "diameter.peer.admission_rejected" and
               event.get("reason", {}).get("category") == reason for event in events):
        return "failed"
    return "passed"


def duplicate_connection(headers, events, observation, endpoints, capture_complete):
    """Verify F1 duplicate rejection without disrupting the original connection."""
    fields = {"source", "original_connected_before", "duplicate_closed", "no_cea", "original_healthy",
              "duplicate_end_to_end_id", "watchdog_end_to_end_id"}
    if (not isinstance(observation, dict) or set(observation) != fields or
            observation["source"] != "independent-mme" or capture_complete is not True or
            any(observation[key] is not True for key in (
                "original_connected_before", "duplicate_closed", "no_cea", "original_healthy")) or
            any(type(observation[key]) is not int or not 0 <= observation[key] <= 0xFFFFFFFF
                for key in ("duplicate_end_to_end_id", "watchdog_end_to_end_id"))):
        return "failed"
    validate_endpoints(endpoints)
    duplicates = []
    watchdogs = []
    for position, item in enumerate(headers):
        header = item["header"]
        if len(header) != 20 or header[0] != 1:
            raise ValueError("invalid verified header")
        app, hop, end = struct.unpack_from("!III", header, 8)
        if app != 0:
            continue
        command = int.from_bytes(header[5:8], "big")
        if (command == 257 and end == observation["duplicate_end_to_end_id"] and
                {item["src"], item["dst"]} == {endpoints["mme"], endpoints["dsc"]}):
            duplicates.append((item, header[4], hop, position))
        if (command == 280 and end == observation["watchdog_end_to_end_id"] and
                {item["src"], item["dst"]} == {endpoints["mme"], endpoints["dsc"]}):
            watchdogs.append((item, header[4], hop, position))
    if len(duplicates) != 1 or len(watchdogs) != 2:
        return "failed"
    duplicate, first, second = duplicates[0], watchdogs[0], watchdogs[1]
    d, request, answer = duplicate[0], first[0], second[0]
    if (duplicate[3] >= first[3] or first[3] >= second[3] or
            duplicate[1] != 0x80 or d["src"] != endpoints["mme"] or d["dst"] != endpoints["dsc"] or
            first[1] != 0x80 or second[1] != 0 or first[2] != second[2] or
            request["src"] != endpoints["mme"] or request["dst"] != endpoints["dsc"] or
            answer["src"] != request["dst"] or answer["dst"] != request["src"] or
            (request["src_port"], request["dst_port"]) != (answer["dst_port"], answer["src_port"]) or
            (d["src_port"], d["dst_port"]) == (request["src_port"], request["dst_port"])):
        return "failed"
    for item in headers:
        header = item["header"]
        if (len(header) == 20 and int.from_bytes(header[5:8], "big") == 257 and
                not header[4] & 0x80 and item["src"] == endpoints["dsc"] and
                item["dst"] == endpoints["mme"] and
                (item["src_port"], item["dst_port"]) == (d["dst_port"], d["src_port"])):
            return "failed"
    if (any(event.get("event") in ("diameter.peer.up", "diameter.peer.down") and
            event.get("peer", {}).get("id") == "external-mme" for event in events) or
            not any(event.get("event") == "diameter.peer.admission_rejected" and
                    event.get("reason", {}).get("category") == "duplicate_connection" for event in events)):
        return "failed"
    return "passed"


def tcp_connection(packets, source, target):
    """Return one complete verified TCP handshake and its connection packets."""
    if any(type(packet.get("timestamp_us")) is not int for packet in packets):
        return None
    if any(a["timestamp_us"] > b["timestamp_us"] for a, b in zip(packets, packets[1:])):
        return None
    syns = [packet for packet in packets if packet["src"] == source and
            packet["dst"] == target and packet["flags"] & 0x02 and
            not packet["flags"] & 0x10]
    if len(syns) != 1:
        return None
    syn = syns[0]
    client = (syn["src"], syn["src_port"])
    server = (syn["dst"], syn["dst_port"])
    flow = [packet for packet in packets if
            ((packet["src"], packet["src_port"]), (packet["dst"], packet["dst_port"])) in
            ((client, server), (server, client))]
    if len(flow) < 4:
        return None
    syn_ack, ack = flow[1], flow[2]
    if (flow[0] is not syn or (syn_ack["src"], syn_ack["src_port"]) != server or
            syn_ack["flags"] & 0x17 != 0x12 or
            (ack["src"], ack["src_port"]) != client or ack["flags"] & 0x17 != 0x10):
        return None
    return client, server, ack, flow


def sctp_association(packets, source, target):
    """Return one verified single-homed SCTP association and its packets."""
    if any(type(packet.get("timestamp_us")) is not int for packet in packets):
        return None
    if any(a["timestamp_us"] > b["timestamp_us"] for a, b in zip(packets, packets[1:])):
        return None
    inits = [packet for packet in packets if packet["src"] == source and packet["dst"] == target and
             packet.get("chunk_type") == 1]
    if len(inits) != 1:
        return None
    initial = inits[0]
    client = (initial["src"], initial["src_port"])
    server = (initial["dst"], initial["dst_port"])
    flow = [packet for packet in packets if
            ((packet["src"], packet["src_port"]), (packet["dst"], packet["dst_port"])) in
            ((client, server), (server, client))]
    if (len(flow) < 5 or flow[0] is not initial or any(packet.get("chunk_type") is None for packet in flow)):
        return None
    expected = ((1, client), (2, server), (10, client), (11, server))
    for packet, (chunk, sender) in zip(flow[:4], expected):
        if packet["chunk_type"] != chunk or (packet["src"], packet["src_port"]) != sender:
            return None
    if any(packet["chunk_type"] in (1, 2, 10, 11) for packet in flow[4:]):
        return None
    return client, server, flow[3], flow


def connection_close(flow, transport):
    if transport == "tcp":
        return [packet for packet in flow[3:] if packet["flags"] & 0x05]
    return [packet for packet in flow[4:] if packet["chunk_type"] in (6, 7)]


def inbound_capabilities_timeout(headers, packets, events, observation, endpoints, capture_complete,
                                 transport="tcp"):
    """Verify F1 inbound CER timeout on a fully observed transport connection."""
    fields = {"source", "transport_closed", "no_cer_sent", "peer_admitted", "deadline_met", "deadline_ms"}
    if (not isinstance(observation, dict) or set(observation) != fields or
            observation["source"] != "independent-mme" or capture_complete is not True or
            observation["transport_closed"] is not True or observation["no_cer_sent"] is not True or
            observation["peer_admitted"] is not False or observation["deadline_met"] is not True or
            type(observation["deadline_ms"]) is not int or
            not 1 <= observation["deadline_ms"] <= 0xFFFFFFFF):
        return "failed"
    validate_endpoints(endpoints)
    if transport not in ("tcp", "sctp"):
        raise ValueError("unsupported transport")
    connection = (tcp_connection(packets, endpoints["mme"], endpoints["dsc"]) if transport == "tcp"
                  else sctp_association(packets, endpoints["mme"], endpoints["dsc"]))
    if connection is None:
        return "failed"
    client, server, ack, flow = connection
    closes = connection_close(flow, transport)
    if (not closes or (closes[0]["src"], closes[0]["src_port"]) != server or
            closes[0]["timestamp_us"] - ack["timestamp_us"] < observation["deadline_ms"] * 1000):
        return "failed"
    for item in headers:
        header = item["header"]
        if len(header) != 20 or header[0] != 1:
            raise ValueError("invalid verified header")
        if (((item["src"], item["src_port"]), (item["dst"], item["dst_port"])) in
                ((client, server), (server, client))):
            return "failed"
    if (any(event.get("event") == "diameter.peer.up" and
            event.get("peer", {}).get("id") == "external-mme" for event in events) or
            not any(event.get("event") == "diameter.peer.capx_timeout" and
                    event.get("peer", {}).get("direction") == "inbound" and
                    event.get("reason", {}).get("deadline_ms") == observation["deadline_ms"]
                    for event in events)):
        return "failed"
    return "passed"


def outbound_capabilities_timeout(headers, packets, events, observation, endpoints, capture_complete,
                                  transport="tcp"):
    """Verify F1 unanswered outbound CER closes and schedules a Tc retry."""
    fields = {"source", "transport_closed", "no_cea_sent", "peer_admitted", "deadline_met",
              "deadline_ms", "tc_ms"}
    if (not isinstance(observation, dict) or set(observation) != fields or
            observation["source"] != "independent-hss" or capture_complete is not True or
            observation["transport_closed"] is not True or observation["no_cea_sent"] is not True or
            observation["peer_admitted"] is not False or observation["deadline_met"] is not True or
            any(type(observation[key]) is not int or not 1 <= observation[key] <= 0xFFFFFFFF
                for key in ("deadline_ms", "tc_ms"))):
        return "failed"
    validate_endpoints(endpoints)
    if transport not in ("tcp", "sctp"):
        raise ValueError("unsupported transport")
    connection = (tcp_connection(packets, endpoints["dsc"], endpoints["hss"]) if transport == "tcp"
                  else sctp_association(packets, endpoints["dsc"], endpoints["hss"]))
    if connection is None:
        return "failed"
    client, server, ack, flow = connection
    flow_headers = []
    for item in headers:
        header = item["header"]
        if len(header) != 20 or header[0] != 1:
            raise ValueError("invalid verified header")
        if (((item["src"], item["src_port"]), (item["dst"], item["dst_port"])) in
                ((client, server), (server, client))):
            flow_headers.append(item)
    if len(flow_headers) != 1:
        return "failed"
    cer = flow_headers[0]
    header = cer["header"]
    if ((cer["src"], cer["src_port"]) != client or header[4] != 0x80 or
            int.from_bytes(header[5:8], "big") != 257 or header[8:12] != b"\0" * 4 or
            type(cer.get("timestamp_us")) is not int or cer["timestamp_us"] < ack["timestamp_us"]):
        return "failed"
    closes = connection_close(flow, transport)
    if (not closes or (closes[0]["src"], closes[0]["src_port"]) != client or
            closes[0]["timestamp_us"] - cer["timestamp_us"] < observation["deadline_ms"] * 1000):
        return "failed"
    timeouts = [index for index, event in enumerate(events)
                if event.get("event") == "diameter.peer.capx_timeout" and
                event.get("peer", {}).get("direction") == "outbound" and
                event.get("reason", {}).get("deadline_ms") == observation["deadline_ms"]]
    tc = observation["tc_ms"]
    retry_timing = {"timer_kind": "tc", "timing_kind": "exact" if tc >= 1000 else "bounded",
                    "delay_min_ms": tc, "delay_max_ms": max(tc, 1000)}
    retries = [index for index, event in enumerate(events)
               if event.get("event") == "diameter.peer.reconnect_scheduled" and
               event.get("peer", {}).get("id") == "external-hss" and
               event.get("connection", {}) == retry_timing]
    if (not timeouts or not retries or not any(a < b for a in timeouts for b in retries) or
            any(event.get("event") == "diameter.peer.up" and
                event.get("peer", {}).get("id") == "external-hss" for event in events)):
        return "failed"
    return "passed"


def outbound_connect_failure(headers, packets, events, observation, endpoints, capture_complete, transport):
    """Verify a refused outbound connection and subsequent Tc retry."""
    fields = {"source", "transport_refused", "peer_admitted", "tc_ms"}
    if (not isinstance(observation, dict) or set(observation) != fields or
            observation["source"] != "independent-hss" or capture_complete is not True or
            observation["transport_refused"] is not True or observation["peer_admitted"] is not False or
            type(observation["tc_ms"]) is not int or not 1 <= observation["tc_ms"] <= 0xFFFFFFFF):
        return "failed"
    if transport not in ("tcp", "sctp"):
        raise ValueError("unsupported transport")
    validate_endpoints(endpoints)
    if (any(type(packet.get("timestamp_us")) is not int for packet in packets) or
            any(a["timestamp_us"] > b["timestamp_us"] for a, b in zip(packets, packets[1:])) or
            any({item["src"], item["dst"]} == {endpoints["dsc"], endpoints["hss"]} for item in headers)):
        return "failed"
    starts = [packet for packet in packets if packet["src"] == endpoints["dsc"] and
              packet["dst"] == endpoints["hss"] and
              (packet["flags"] & 0x17 == 0x02 if transport == "tcp" else packet.get("chunk_type") == 1)]
    if len(starts) < 2:
        return "failed"
    first, retry_packet = starts[:2]
    client, server = (first["src"], first["src_port"]), (first["dst"], first["dst_port"])
    flow = [packet for packet in packets if
            ((packet["src"], packet["src_port"]), (packet["dst"], packet["dst_port"])) in
            ((client, server), (server, client))]
    if (len(flow) < 2 or flow[0] is not first or
            (flow[1]["src"], flow[1]["src_port"]) != server or
            not (flow[1]["flags"] & 0x04 if transport == "tcp" else flow[1].get("chunk_type") == 6) or
            transport == "sctp" and any(packet.get("chunk_type") is None for packet in flow)):
        return "failed"
    tc = observation["tc_ms"]
    retry = {"timer_kind": "tc", "timing_kind": "exact" if tc >= 1000 else "bounded",
             "delay_min_ms": tc, "delay_max_ms": max(tc, 1000)}
    relevant = [event for event in events if event.get("peer", {}).get("id") == "external-hss" and
                event.get("event") in ("diameter.peer.up", "diameter.peer.connect_failed",
                                       "diameter.peer.reconnect_scheduled")]
    if ([event["event"] for event in relevant] != [
            "diameter.peer.connect_failed", "diameter.peer.reconnect_scheduled"] or
            relevant[1].get("connection") != retry or retry_packet["dst_port"] != server[1] or
            not max(tc - 200, 0) * 1000 <= retry_packet["timestamp_us"] - flow[1]["timestamp_us"] <
            (max(tc, 1000) + 1000) * 1000):
        return "failed"
    return "passed"


def outbound_identity_mismatch(headers, packets, events, observation, endpoints, scenario,
                               capture_complete, transport):
    """Verify an outbound peer's mismatched CEA identity and Tc retry."""
    scenarios = {"host": (False, True), "realm": (True, False)}
    if scenario not in scenarios or transport not in ("tcp", "sctp"):
        raise ValueError("unsupported outbound mismatch scenario")
    fields = {"source", "result_code", "peer_admitted", "transport_closed",
              "host_matches", "realm_matches", "tc_ms"}
    host, realm = scenarios[scenario]
    if (not isinstance(observation, dict) or set(observation) != fields or
            observation["source"] != "independent-hss" or capture_complete is not True or
            type(observation["result_code"]) is not int or observation["result_code"] != 2001 or
            observation["peer_admitted"] is not False or observation["transport_closed"] is not True or
            observation["host_matches"] is not host or observation["realm_matches"] is not realm or
            type(observation["tc_ms"]) is not int or not 1 <= observation["tc_ms"] <= 0xFFFFFFFF):
        return "failed"
    validate_endpoints(endpoints)
    if not base_exchange(headers, endpoints, "hss", 257, "dsc"):
        return "failed"
    exchange = [item for item in headers if
                {item["src"], item["dst"]} == {endpoints["dsc"], endpoints["hss"]} and
                int.from_bytes(item["header"][5:8], "big") == 257 and item["header"][8:12] == bytes(4)]
    request, answer = exchange
    if (type(request.get("timestamp_us")) is not int or type(answer.get("timestamp_us")) is not int or
            answer["timestamp_us"] < request["timestamp_us"] or
            any(type(packet.get("timestamp_us")) is not int for packet in packets) or
            any(a["timestamp_us"] > b["timestamp_us"] for a, b in zip(packets, packets[1:]))):
        return "failed"
    client, server = (request["src"], request["src_port"]), (request["dst"], request["dst_port"])
    flow = [packet for packet in packets if
            ((packet["src"], packet["src_port"]), (packet["dst"], packet["dst_port"])) in
            ((client, server), (server, client))]
    if transport == "sctp" and any(packet.get("chunk_type") is None for packet in flow):
        return "failed"
    closes = [packet for packet in flow if
              (packet["flags"] & 0x05 if transport == "tcp" else packet["chunk_type"] in (6, 7))]
    if not closes or closes[0]["timestamp_us"] < answer["timestamp_us"]:
        return "failed"
    relevant = [event for event in events if event.get("peer", {}).get("id") == "external-hss" and
                event.get("event") in ("diameter.peer.up", "diameter.peer.admission_rejected",
                                       "diameter.peer.reconnect_scheduled")]
    tc = observation["tc_ms"]
    retry = {"timer_kind": "tc", "timing_kind": "exact" if tc >= 1000 else "bounded",
             "delay_min_ms": tc, "delay_max_ms": max(tc, 1000)}
    if ([event["event"] for event in relevant] != [
            "diameter.peer.admission_rejected", "diameter.peer.reconnect_scheduled"] or
            relevant[0].get("reason", {}).get("category") != "identity_mismatch" or
            relevant[1].get("connection") != retry):
        return "failed"
    attempts = [packet for packet in packets if packet["src"] == endpoints["dsc"] and
                packet["dst"] == endpoints["hss"] and packet["timestamp_us"] >= request["timestamp_us"] and
                (packet["flags"] & 0x17 == 0x02 if transport == "tcp"
                 else packet.get("chunk_type") == 1)]
    if (not attempts or attempts[0]["dst_port"] != server[1] or
            not max(tc - 200, 0) * 1000 <= attempts[0]["timestamp_us"] - closes[0]["timestamp_us"] <
            (max(tc, 1000) + 1000) * 1000):
        return "failed"
    return "passed"


def capabilities(headers, events, observation, endpoints, initiators=None):
    """Verify configured peer CER/CEA and admissions under RFC 6733 section 5.3."""
    fields = {
        "source", "mme_result_code", "hss_result_code", "identities_match",
        "mme_s6a_advertised", "hss_s6a_advertised", "dsc_relay_advertised",
    }
    if (not isinstance(observation, dict) or set(observation) != fields or
            observation["source"] != "independent-mme-hss" or
            any(type(observation[key]) is not int or observation[key] != 2001
                for key in ("mme_result_code", "hss_result_code")) or
            any(observation[key] is not True for key in (
                "identities_match", "mme_s6a_advertised", "hss_s6a_advertised", "dsc_relay_advertised"
            ))):
        return "failed"
    validate_endpoints(endpoints)
    if initiators is None:
        initiators = {"mme": "mme", "hss": "hss"}
    if (not isinstance(initiators, dict) or set(initiators) != {"mme", "hss"} or
            any(initiators[role] not in (role, "dsc") for role in initiators)):
        return "failed"
    for role, peer_id in (("mme", "external-mme"), ("hss", "external-hss")):
        if (not base_exchange(headers, endpoints, role, 257, initiators[role]) or
                not any(event.get("event") == "diameter.peer.up" and
                        event.get("peer", {}).get("id") == peer_id for event in events)):
            return "failed"
    return "passed"


def outbound_capabilities(headers, events, observation, endpoints, configured_port):
    """Verify outbound CER/CEA, peer admission, and advertised local bind."""
    fields = {"source", "result_code", "identities_match", "capabilities_match",
              "host_ip_matches_local_bind"}
    if (not isinstance(observation, dict) or set(observation) != fields or
            observation["source"] != "independent-hss" or
            type(observation["result_code"]) is not int or observation["result_code"] != 2001 or
            any(observation[key] is not True for key in
                ("identities_match", "capabilities_match", "host_ip_matches_local_bind")) or
            type(configured_port) is not int or not 1 <= configured_port <= 65535):
        return "failed"
    validate_endpoints(endpoints)
    if not base_exchange(headers, endpoints, "hss", 257, "dsc"):
        return "failed"
    if not any(item["src"] == endpoints["dsc"] and item["dst"] == endpoints["hss"] and
               item["dst_port"] == configured_port and item["header"][4] == 0x80 and
               int.from_bytes(item["header"][5:8], "big") == 257 and item["header"][8:12] == bytes(4)
               for item in headers):
        return "failed"
    transitions = [event.get("event") for event in events if
                   event.get("peer", {}).get("id") == "external-hss" and
                   event.get("event") in ("diameter.peer.connecting", "diameter.peer.up",
                                          "diameter.peer.down", "diameter.peer.admission_rejected")]
    return "passed" if transitions == ["diameter.peer.connecting", "diameter.peer.up"] else "failed"


def structured_logging(headers, events, raw_events, observation, endpoints, initiators):
    """Correlate F4 connection, relay, and rejection events with independent wire evidence."""
    fields = {"source", "capabilities", "ulr", "air", "unknown_peer"}
    if (not isinstance(observation, dict) or set(observation) != fields or
            observation["source"] != "independent-mme-hss" or
            not isinstance(events, list) or not isinstance(raw_events, list) or
            len(events) != 7 or len(raw_events) != len(events)):
        return "failed"
    expected_counts = {
        "diameter.peer.up": 2, "diameter.routing.selected": 2,
        "diameter.routing.forwarded": 2, "diameter.peer.admission_rejected": 1,
    }
    if any(not isinstance(event, dict) for event in events + raw_events):
        return "failed"
    for collection in (events, raw_events):
        counts = {}
        for event in collection:
            name = event.get("event")
            counts[name] = counts.get(name, 0) + 1
        if counts != expected_counts:
            return "failed"
    if capabilities(headers, events, observation["capabilities"], endpoints, initiators) != "passed":
        return "failed"
    for data, command in ((observation["ulr"], 316), (observation["air"], 318)):
        if s6a_relay(headers, events, data, endpoints, "hss", command) != "passed":
            return "failed"
    rejection_events = [event for event in events
                        if event.get("event") == "diameter.peer.admission_rejected"]
    if unknown_peer(headers, rejection_events, observation["unknown_peer"], endpoints) != "passed":
        return "failed"

    def close_in_time(event, packet):
        try:
            event_time = datetime.datetime.strptime(
                event["ts"], "%Y-%m-%dT%H:%M:%S.%fZ"
            ).replace(tzinfo=datetime.timezone.utc).timestamp()
        except (KeyError, TypeError, ValueError):
            return False
        return abs(event_time - packet["timestamp"]) <= 5

    for role, peer_id in (("mme", "external-mme"), ("hss", "external-hss")):
        address = str(ipaddress.IPv4Address(endpoints[role]))
        admitted = [raw for raw in raw_events if raw.get("event") == "diameter.peer.up" and
                    raw.get("peer", {}).get("id") == peer_id and
                    raw.get("transport", {}).get("remote_address") == address]
        flags = 0x80 if initiators[role] == role else 0
        exchanges = [
            item for item in headers
            if item.get("src") == endpoints[role] and item.get("dst") == endpoints["dsc"] and
            len(item.get("header", b"")) == 20 and
            int.from_bytes(item["header"][5:8], "big") == 257 and item["header"][4] == flags
        ]
        if (len(admitted) != 1 or len(exchanges) != 1 or
                not close_in_time(admitted[0], exchanges[0])):
            return "failed"

    unknown_end = observation["unknown_peer"]["end_to_end_id"]
    rejected = [item for item in raw_events if
                item.get("event") == "diameter.peer.admission_rejected" and
                item.get("reason", {}).get("category") == "unknown_address"]
    requests = []
    answers = []
    for item in headers:
        header = item.get("header", b"")
        if (len(header) != 20 or int.from_bytes(header[5:8], "big") != 257 or
                int.from_bytes(header[8:12], "big") != 0 or
                int.from_bytes(header[16:20], "big") != unknown_end):
            continue
        if header[4] == 0x80 and item["dst"] == endpoints["dsc"] and item["src"] not in endpoints.values():
            requests.append(item)
        if header[4] == 0x20 and item["src"] == endpoints["dsc"] and item["dst"] not in endpoints.values():
            answers.append(item)
    if len(rejected) != 1 or len(requests) != 1 or len(answers) != 1:
        return "failed"
    request, answer = requests[0], answers[0]
    try:
        rejected_source = ipaddress.IPv4Address(rejected[0]["transport"]["remote_address"]).packed
    except (KeyError, ipaddress.AddressValueError, TypeError):
        return "failed"
    if (rejected_source != request["src"] or request["dst"] != answer["src"] or
            request["src"] != answer["dst"] or
            (request["src_port"], request["dst_port"]) != (answer["dst_port"], answer["src_port"]) or
            int.from_bytes(request["header"][12:16], "big") != int.from_bytes(answer["header"][12:16], "big") or
            not close_in_time(rejected[0], request) or not close_in_time(rejected[0], answer)):
        return "failed"
    return "passed"


def base_exchange(headers, endpoints, role, command, initiator, multiple=False):
    matched = {}
    for item in headers:
        header = item["header"]
        if len(header) != 20 or header[0] != 1:
            raise ValueError("invalid verified header")
        app, hop, end = struct.unpack_from("!III", header, 8)
        if (app == 0 and int.from_bytes(header[5:8], "big") == command and
                {item["src"], item["dst"]} == {endpoints["dsc"], endpoints[role]}):
            matched.setdefault((hop, end), []).append((item, header[4]))
    if not matched or not multiple and len(matched) != 1:
        return False
    for pair in matched.values():
        if len(pair) != 2:
            return False
        request, answer = pair
        r, a = request[0], answer[0]
        if (request[1] != 0x80 or answer[1] != 0 or
                initiator is not None and r["src"] != endpoints[initiator] or
                a["src"] != r["dst"] or a["dst"] != r["src"] or
                (r["src_port"], r["dst_port"]) != (a["dst_port"], a["src_port"])):
            return False
    return True


def watchdog(headers, events, observation, endpoints):
    """Verify peer watchdog exchange under RFC 6733 section 5.5.1."""
    if (not isinstance(observation, dict) or set(observation) != {
            "source", "mme_result_code", "hss_result_code", "peers_healthy"} or
            observation["source"] != "independent-mme-hss" or
            any(type(observation[key]) is not int or observation[key] != 2001
                for key in ("mme_result_code", "hss_result_code")) or
            observation["peers_healthy"] is not True):
        return "failed"
    validate_endpoints(endpoints)
    for role, peer in (("mme", "external-mme"), ("hss", "external-hss")):
        if (not base_exchange(headers, endpoints, role, 280, None, multiple=True) or
                not any(event.get("event") == "diameter.peer.up" and
                        event.get("peer", {}).get("id") == peer for event in events)):
            return "failed"
        if any(event.get("peer", {}).get("id") == peer and
               (event.get("event") == "diameter.peer.down" or
                event.get("event") == "diameter.peer.watchdog" and
                (event.get("state", {}).get("to") != "okay" or
                 event.get("state", {}).get("from") not in ("initial", "okay"))) for event in events):
            return "failed"
    return "passed"


def event_timestamp_us(event):
    epoch = datetime.datetime(1970, 1, 1, tzinfo=datetime.timezone.utc)
    return ((datetime.datetime.fromisoformat(event["ts"].replace("Z", "+00:00")) - epoch) //
            datetime.timedelta(microseconds=1))


def watchdog_failure(headers, packets, events, observation, endpoints, capture_complete, transport):
    """Verify an unanswered outbound watchdog and Tw recovery (RFC 3539)."""
    fields = {"source", "no_dwa_sent", "transport_closed", "mme_healthy",
              "idle_before_dwr", "idle_since_us", "tw_ms"}
    if (not isinstance(observation, dict) or set(observation) != fields or
            observation["source"] != "independent-mme-hss" or capture_complete is not True or
            any(observation[key] is not True for key in
                ("no_dwa_sent", "transport_closed", "mme_healthy", "idle_before_dwr")) or
            type(observation["idle_since_us"]) is not int or observation["idle_since_us"] < 0 or
            type(observation["tw_ms"]) is not int or
            not 6000 <= observation["tw_ms"] <= 0xFFFFFFFF - 2000):
        return "failed"
    if transport not in ("tcp", "sctp"):
        raise ValueError("unsupported transport")
    validate_endpoints(endpoints)
    requests = []
    for item in headers:
        header = item["header"]
        if len(header) != 20 or header[0] != 1:
            raise ValueError("invalid verified header")
        if (item["src"] == endpoints["dsc"] and item["dst"] == endpoints["hss"] and
                header[4] == 0x80 and int.from_bytes(header[5:8], "big") == 280 and
                header[8:12] == bytes(4)):
            requests.append(item)
    if len(requests) != 1 or type(requests[0].get("timestamp_us")) is not int:
        return "failed"
    request = requests[0]
    client = (request["src"], request["src_port"])
    server = (request["dst"], request["dst_port"])
    flow_headers = [item for item in headers if
                    ((item["src"], item["src_port"]), (item["dst"], item["dst_port"])) in
                    ((client, server), (server, client)) and
                    item.get("timestamp_us", -1) >= observation["idle_since_us"]]
    if flow_headers != [request]:
        return "failed"
    flow = [packet for packet in packets if
            ((packet["src"], packet["src_port"]), (packet["dst"], packet["dst_port"])) in
            ((client, server), (server, client))]
    if (any(type(packet.get("timestamp_us")) is not int for packet in flow) or
            any(a["timestamp_us"] > b["timestamp_us"] for a, b in zip(flow, flow[1:])) or
            transport == "sctp" and any(packet.get("chunk_type") is None for packet in flow)):
        return "failed"
    closes = [packet for packet in flow if packet["timestamp_us"] >= observation["idle_since_us"] and
              (packet["flags"] & 0x05 if transport == "tcp" else packet["chunk_type"] in (6, 7))]
    if (not closes or closes[0]["timestamp_us"] < request["timestamp_us"] or
            (closes[0]["src"], closes[0]["src_port"]) != client):
        return "failed"
    relevant = [event for event in events if event.get("peer", {}).get("id") == "external-hss" and
                event.get("event") in ("diameter.peer.watchdog", "diameter.peer.down",
                                       "diameter.peer.reconnect_scheduled")]
    if ([event["event"] for event in relevant] != [
            "diameter.peer.watchdog", "diameter.peer.watchdog",
            "diameter.peer.reconnect_scheduled", "diameter.peer.down"] or
            relevant[0].get("state") != {"from": "okay", "to": "suspect"} or
            relevant[1].get("state") != {"from": "suspect", "to": "down"}):
        return "failed"
    tw = observation["tw_ms"]
    if relevant[2].get("connection") != {
            "timer_kind": "tw", "timing_kind": "bounded", "delay_min_ms": tw - 2000,
            "delay_max_ms": tw + 2000}:
        return "failed"
    try:
        times = [event_timestamp_us(event) for event in relevant]
    except (KeyError, ValueError, TypeError, OverflowError):
        return "failed"
    if any(a > b for a, b in zip(times, times[1:])):
        return "failed"
    # Match the F1 watchdog test's 200 ms early / 1 s late scheduler tolerance.
    low, high = (tw - 2200) * 1000, (tw + 3000) * 1000
    if (not low <= request["timestamp_us"] - observation["idle_since_us"] < high or
            not low <= times[0] - request["timestamp_us"] < high or
            not low <= times[1] - times[0] < high or
            not -200000 <= closes[0]["timestamp_us"] - times[1] < 1000000):
        return "failed"
    if any(type(packet.get("timestamp_us")) is not int for packet in packets):
        return "failed"
    retries = [packet for packet in packets if packet["src"] == endpoints["dsc"] and
               packet["dst"] == endpoints["hss"] and packet["dst_port"] == server[1] and
               packet["timestamp_us"] >= request["timestamp_us"] and
               (packet["flags"] & 0x17 == 0x02 if transport == "tcp"
                else packet.get("chunk_type") == 1)]
    if (not retries or not low <= retries[0]["timestamp_us"] - closes[0]["timestamp_us"] < high):
        return "failed"
    return "passed"


def disconnect(headers, events, observation, endpoints):
    """Verify a peer-initiated DPR/DPA under RFC 6733 section 5.4."""
    if (not isinstance(observation, dict) or set(observation) != {
            "source", "mme_result_code", "mme_closed", "hss_healthy"} or
            observation["source"] != "independent-mme-hss" or
            type(observation["mme_result_code"]) is not int or observation["mme_result_code"] != 2001 or
            observation["mme_closed"] is not True or observation["hss_healthy"] is not True):
        return "failed"
    validate_endpoints(endpoints)
    if not base_exchange(headers, endpoints, "mme", 282, "mme"):
        return "failed"
    observed = [event.get("event") for event in events
                if event.get("peer", {}).get("id") == "external-mme" and
                event.get("event") in ("diameter.peer.dpr_received", "diameter.peer.down")]
    return "passed" if observed == ["diameter.peer.dpr_received", "diameter.peer.down"] else "failed"


def disconnect_cause(headers, packets, events, observation, endpoints, role, cause, capture_complete, transport):
    """Verify peer-initiated DPR for each RFC 6733 section 5.4.3 cause."""
    if role not in ("mme", "hss") or cause not in (0, 1, 2) or transport not in ("tcp", "sctp"):
        raise ValueError("unsupported disconnect scenario")
    fields = {"source", "disconnect_cause", "result_code", "transport_closed", "other_peer_healthy"}
    if role == "hss":
        fields.add("tc_ms")
    if (not isinstance(observation, dict) or set(observation) != fields or
            observation["source"] != "independent-mme-hss" or
            type(observation["disconnect_cause"]) is not int or observation["disconnect_cause"] != cause or
            type(observation["result_code"]) is not int or observation["result_code"] != 2001 or
            observation["transport_closed"] is not True or observation["other_peer_healthy"] is not True or
            capture_complete is not True or
            role == "hss" and (type(observation["tc_ms"]) is not int or
                               not 1 <= observation["tc_ms"] <= 0xFFFFFFFF)):
        return "failed"
    validate_endpoints(endpoints)
    if not base_exchange(headers, endpoints, role, 282, role):
        return "failed"
    exchange = [item for item in headers if
                {item["src"], item["dst"]} == {endpoints["dsc"], endpoints[role]} and
                int.from_bytes(item["header"][5:8], "big") == 282 and item["header"][8:12] == bytes(4)]
    request, answer = exchange
    if (type(request.get("timestamp_us")) is not int or type(answer.get("timestamp_us")) is not int or
            answer["timestamp_us"] < request["timestamp_us"] or
            any(type(packet.get("timestamp_us")) is not int for packet in packets) or
            any(a["timestamp_us"] > b["timestamp_us"] for a, b in zip(packets, packets[1:]))):
        return "failed"
    peer = (request["src"], request["src_port"])
    dsc = (request["dst"], request["dst_port"])
    flow = [packet for packet in packets if
            ((packet["src"], packet["src_port"]), (packet["dst"], packet["dst_port"])) in
            ((peer, dsc), (dsc, peer))]
    if transport == "sctp" and any(packet.get("chunk_type") is None for packet in flow):
        return "failed"
    closes = [packet for packet in flow if
              (packet["flags"] & 0x05 if transport == "tcp" else packet["chunk_type"] in (6, 7))]
    if not closes or closes[0]["timestamp_us"] < answer["timestamp_us"]:
        return "failed"
    peer_id = "external-mme" if role == "mme" else "external-hss"
    relevant = [event for event in events if event.get("peer", {}).get("id") == peer_id and
                event.get("event") in ("diameter.peer.dpr_received", "diameter.peer.down",
                                       "diameter.peer.reconnect_scheduled")]
    expected = ["diameter.peer.dpr_received", "diameter.peer.down"]
    if role == "hss":
        expected.insert(1, "diameter.peer.reconnect_scheduled")
    if ([event["event"] for event in relevant] != expected or
            relevant[0].get("reason", {}).get("disconnect_cause") != cause or
            type(relevant[0].get("reason", {}).get("disconnect_cause")) is not int):
        return "failed"
    attempts = [packet for packet in packets if packet["src"] == endpoints["dsc"] and
                packet["dst"] == endpoints[role] and packet["timestamp_us"] >= request["timestamp_us"] and
                (packet["flags"] & 0x17 == 0x02 if transport == "tcp"
                 else packet.get("chunk_type") == 1)]
    if role == "mme":
        return "failed" if attempts else "passed"
    tc = observation["tc_ms"]
    retry = {"timer_kind": "tc", "timing_kind": "exact" if tc >= 1000 else "bounded",
             "delay_min_ms": tc, "delay_max_ms": max(tc, 1000)}
    if (relevant[1].get("connection") != retry or not attempts or
            attempts[0]["dst_port"] != peer[1] or
            not max(tc - 200, 0) * 1000 <= attempts[0]["timestamp_us"] - closes[0]["timestamp_us"] <
            (max(tc, 1000) + 1000) * 1000):
        return "failed"
    return "passed"


def shutdown(headers, packets, events, observation, endpoints, capture_complete, transport):
    """Verify concurrent shutdown DPRs and a per-peer DPA timeout."""
    fields = {"source", "mme_disconnect_cause", "hss_disconnect_cause", "hss_result_code",
              "mme_no_dpa", "mme_closed", "hss_closed", "shutdown_completed",
              "only_two_connected", "dpa_timeout_ms"}
    if (not isinstance(observation, dict) or set(observation) != fields or
            observation["source"] != "independent-mme-hss" or capture_complete is not True or
            any(type(observation[key]) is not int or observation[key] != value for key, value in (
                ("mme_disconnect_cause", 2), ("hss_disconnect_cause", 2), ("hss_result_code", 2001))) or
            any(observation[key] is not True for key in ("mme_no_dpa", "mme_closed", "hss_closed",
                                                         "shutdown_completed", "only_two_connected")) or
            type(observation["dpa_timeout_ms"]) is not int or
            not 1 <= observation["dpa_timeout_ms"] <= 0xFFFFFFFF):
        return "failed"
    if transport not in ("tcp", "sctp"):
        raise ValueError("unsupported transport")
    validate_endpoints(endpoints)
    selected = {}
    for role in ("mme", "hss"):
        peer = endpoints[role]
        matched = []
        for item in headers:
            header = item["header"]
            if len(header) != 20 or header[0] != 1:
                raise ValueError("invalid verified header")
            if ({item["src"], item["dst"]} == {endpoints["dsc"], peer} and header[8:12] == bytes(4) and
                    int.from_bytes(header[5:8], "big") == 282):
                matched.append(item)
        if len(matched) != (1 if role == "mme" else 2):
            return "failed"
        request = matched[0]
        if (request["src"] != endpoints["dsc"] or request["header"][4] != 0x80 or
                type(request.get("timestamp_us")) is not int):
            return "failed"
        if role == "hss":
            answer = matched[1]
            if (answer["src"] != peer or answer["header"][4] != 0 or
                    answer["header"][12:20] != request["header"][12:20] or
                    (answer["src_port"], answer["dst_port"]) != (request["dst_port"], request["src_port"]) or
                    type(answer.get("timestamp_us")) is not int or
                    answer["timestamp_us"] < request["timestamp_us"]):
                return "failed"
            selected["answer"] = answer
        selected[role] = request
    mme, hss, answer = selected["mme"], selected["hss"], selected["answer"]
    if (abs(mme["timestamp_us"] - hss["timestamp_us"]) >= 1000000 or
            answer["timestamp_us"] < max(mme["timestamp_us"], hss["timestamp_us"]) or
            any(type(packet.get("timestamp_us")) is not int for packet in packets) or
            any(a["timestamp_us"] > b["timestamp_us"] for a, b in zip(packets, packets[1:]))):
        return "failed"
    closes = {}
    for role, request in (("mme", mme), ("hss", hss)):
        dsc, peer = (request["src"], request["src_port"]), (request["dst"], request["dst_port"])
        flow = [packet for packet in packets if
                ((packet["src"], packet["src_port"]), (packet["dst"], packet["dst_port"])) in
                ((dsc, peer), (peer, dsc))]
        if transport == "sctp" and any(packet.get("chunk_type") is None for packet in flow):
            return "failed"
        closing = [packet for packet in flow if
                   (packet["flags"] & 0x05 if transport == "tcp" else packet["chunk_type"] in (6, 7))]
        if not closing or closing[0]["timestamp_us"] < request["timestamp_us"]:
            return "failed"
        closes[role] = closing[0]["timestamp_us"]
    timeout = observation["dpa_timeout_ms"] * 1000
    if (not timeout - 20000 <= closes["mme"] - mme["timestamp_us"] < timeout + 1500000 or
            not 0 <= closes["hss"] - answer["timestamp_us"] < 1000000):
        return "failed"
    if any(event.get("event") in ("diameter.peer.reconnect_scheduled", "diameter.peer.connecting",
                                  "diameter.peer.up") for event in events):
        return "failed"
    if any(event.get("event") in ("diameter.peer.dpr_sent", "diameter.peer.dpa_timeout", "diameter.peer.down") and
           event.get("peer", {}).get("id") not in ("external-mme", "external-hss") for event in events):
        return "failed"
    starts = [event for event in events if event.get("event") == "node.shutdown_started"]
    sent = {role: [event for event in events if event.get("event") == "diameter.peer.dpr_sent" and
                   event.get("peer", {}).get("id") == "external-" + role] for role in ("mme", "hss")}
    down = {role: [event for event in events if event.get("event") == "diameter.peer.down" and
                   event.get("peer", {}).get("id") == "external-" + role] for role in ("mme", "hss")}
    timeouts = [event for event in events if event.get("event") == "diameter.peer.dpa_timeout"]
    if (len(starts) != 1 or any(len(sent[role]) != 1 or len(down[role]) != 1 for role in ("mme", "hss")) or
            len(timeouts) != 1 or timeouts[0].get("peer", {}).get("id") != "external-mme" or
            timeouts[0].get("reason", {}).get("deadline_ms") != observation["dpa_timeout_ms"] or
            type(timeouts[0].get("reason", {}).get("deadline_ms")) is not int or
            any(type(sent[role][0].get("reason", {}).get("disconnect_cause")) is not int or
                sent[role][0]["reason"]["disconnect_cause"] != 2 for role in ("mme", "hss"))):
        return "failed"
    try:
        start = event_timestamp_us(starts[0])
        mme_sent, hss_sent = event_timestamp_us(sent["mme"][0]), event_timestamp_us(sent["hss"][0])
        timeout_at = event_timestamp_us(timeouts[0])
        mme_down, hss_down = event_timestamp_us(down["mme"][0]), event_timestamp_us(down["hss"][0])
    except (KeyError, ValueError, TypeError, OverflowError):
        return "failed"
    if (start > min(mme_sent, hss_sent) or abs(mme_sent - mme["timestamp_us"]) >= 1000000 or
            abs(hss_sent - hss["timestamp_us"]) >= 1000000 or
            not timeout - 20000 <= timeout_at - mme_sent < timeout + 1500000 or
            mme_down < mme_sent or hss_down < hss_sent or
            abs(mme_down - closes["mme"]) >= 1500000 or abs(hss_down - closes["hss"]) >= 1500000):
        return "failed"
    attempts = [packet for packet in packets if packet["src"] == endpoints["dsc"] and
                packet["dst"] in (endpoints["mme"], endpoints["hss"], endpoints["alternate"]) and
                packet["timestamp_us"] >= start and
                (packet["flags"] & 0x17 == 0x02 if transport == "tcp" else packet.get("chunk_type") == 1)]
    return "failed" if attempts else "passed"


def peer_alarm(headers, events, observation, endpoints, initiator="hss"):
    """Verify an HSS down alarm, recovery and fresh capabilities exchange."""
    if (not isinstance(observation, dict) or set(observation) != {
            "source", "hss_offline", "hss_recovered", "mme_healthy", "hss_result_code"} or
            observation["source"] != "independent-mme-hss" or
            any(observation[key] is not True for key in ("hss_offline", "hss_recovered", "mme_healthy")) or
            type(observation["hss_result_code"]) is not int or observation["hss_result_code"] != 2001):
        return "failed"
    validate_endpoints(endpoints)
    if initiator not in ("hss", "dsc") or not base_exchange(headers, endpoints, "hss", 257, initiator):
        return "failed"
    transitions = []
    for event in events:
        name = event.get("event")
        if (name in ("diameter.peer.down", "diameter.peer.up") and
                event.get("peer", {}).get("id") == "external-hss"):
            transitions.append(name)
        details = event.get("details", {})
        if (name in ("alarm.raised", "alarm.cleared") and details == {
                "alarm_type": "peer_down", "alarm_object_kind": "peer",
                "alarm_object_id": "external-hss", "alarm_replayed": False}):
            transitions.append(name)
    return "passed" if transitions == [
        "diameter.peer.down", "alarm.raised", "diameter.peer.up", "alarm.cleared"
    ] else "failed"


def end_to_end(headers, events, observation, endpoints, directions=None):
    """Verify ordered peer establishment, S6a relay, alarm recovery and resumed relay."""
    fields = {"capabilities", "ulr", "air", "recovered_ulr", "alarm"}
    if not isinstance(observation, dict) or set(observation) != fields:
        return "failed"
    if directions is None:
        directions = {"mme": "inbound", "hss": "inbound"}
    if (not isinstance(directions, dict) or set(directions) != {"mme", "hss"} or
            any(value not in ("inbound", "outbound") for value in directions.values())):
        return "failed"
    initiators = {role: role if direction == "inbound" else "dsc"
                  for role, direction in directions.items()}
    validate_endpoints(endpoints)
    if (any(type(item.get("timestamp_us")) is not int for item in headers) or
            any(a["timestamp_us"] > b["timestamp_us"] for a, b in zip(headers, headers[1:]))):
        return "failed"
    try:
        event_times = [event_timestamp_us(event) for event in events]
    except (KeyError, ValueError, TypeError, OverflowError):
        return "failed"
    if any(a > b for a, b in zip(event_times, event_times[1:])):
        return "failed"
    if any(event.get("peer", {}).get("id") == "external-mme" and
           (event.get("event") == "diameter.peer.down" or
            event.get("event") == "diameter.peer.watchdog" and
            event.get("state", {}).get("to") != "okay") for event in events):
        return "failed"
    transitions = []
    for event, timestamp in zip(events, event_times):
        name, peer, details = event.get("event"), event.get("peer", {}), event.get("details", {})
        if (name == "diameter.peer.down" and peer.get("id") == "external-hss" or
                name in ("alarm.raised", "alarm.cleared") and details == {
                    "alarm_type": "peer_down", "alarm_object_kind": "peer",
                    "alarm_object_id": "external-hss", "alarm_replayed": False}):
            transitions.append((name, timestamp))
        elif name == "diameter.peer.up" and peer.get("id") == "external-hss" and transitions:
            transitions.append((name, timestamp))
    if [name for name, _ in transitions] != [
            "diameter.peer.down", "alarm.raised", "diameter.peer.up", "alarm.cleared"]:
        return "failed"
    down, raised, up, cleared = (item[1] for item in transitions)
    if not down <= raised <= up <= cleared:
        return "failed"
    before_headers = [item for item in headers if item["timestamp_us"] < down]
    recovery_headers = [item for item in headers if down <= item["timestamp_us"] <= up]
    after_headers = [item for item in headers if item["timestamp_us"] > cleared]
    before_events = [event for event, timestamp in zip(events, event_times) if timestamp < down]
    recovery_events = [event for event, timestamp in zip(events, event_times) if down <= timestamp <= cleared]
    after_events = [event for event, timestamp in zip(events, event_times) if timestamp > cleared]
    if (capabilities(before_headers, before_events, observation["capabilities"], endpoints, initiators) != "passed" or
            s6a_relay(before_headers, before_events, observation["ulr"], endpoints, "hss", 316) != "passed" or
            s6a_relay(before_headers, before_events, observation["air"], endpoints, "hss", 318) != "passed" or
            peer_alarm(recovery_headers, recovery_events, observation["alarm"], endpoints, initiators["hss"])
            != "passed" or
            s6a_relay(after_headers, after_events, observation["recovered_ulr"], endpoints, "hss", 316)
            != "passed"):
        return "failed"
    identifiers = [data["end_to_end_id"] for data in
                   (observation["ulr"], observation["air"], observation["recovered_ulr"])]
    if len(set(identifiers)) != 3:
        return "failed"
    ulr = matching_headers(before_headers, endpoints, 316, identifiers[0])
    air = matching_headers(before_headers, endpoints, 318, identifiers[1])
    initial_capabilities = [
        item for item in before_headers
        if int.from_bytes(item["header"][5:8], "big") == 257 and
        {item["src"], item["dst"]} in (
            {endpoints["dsc"], endpoints["mme"]}, {endpoints["dsc"], endpoints["hss"]})
    ]
    first_request = min(item[0]["timestamp_us"] for item in ulr)
    if (max(item["timestamp_us"] for item in initial_capabilities) > first_request or
            any(timestamp > first_request for event, timestamp in zip(events, event_times)
                if timestamp < down and event.get("event") == "diameter.peer.up" and
                event.get("peer", {}).get("id") in ("external-mme", "external-hss")) or
            max(item[0]["timestamp_us"] for item in ulr) > min(item[0]["timestamp_us"] for item in air)):
        return "failed"
    def connection(item):
        return frozenset(((item["src"], item["src_port"]), (item["dst"], item["dst_port"])))

    initial = {
        role: connection(next(item for item in initial_capabilities if endpoints[role] in (item["src"], item["dst"])))
        for role in ("mme", "hss")
    }
    recovered = connection(next(
        item for item in recovery_headers
        if int.from_bytes(item["header"][5:8], "big") == 257 and
        endpoints["hss"] in (item["src"], item["dst"])
    ))
    resumed = matching_headers(after_headers, endpoints, 316, identifiers[2])
    for flow in (ulr, air):
        if connection(flow[0][0]) != initial["mme"] or connection(flow[1][0]) != initial["hss"]:
            return "failed"
    if connection(resumed[0][0]) != initial["mme"] or connection(resumed[1][0]) != recovered:
        return "failed"
    return "passed"


def precedence(headers, events, observation, endpoints):
    """Verify exact-realm routing and direct Destination-Host precedence."""
    if not isinstance(observation, dict) or set(observation) != {"realm", "host"}:
        return "failed"
    realm, host = observation["realm"], observation["host"]
    if (inputs(realm, endpoints, 316) is None or inputs(host, endpoints, 316) is None or
            realm["end_to_end_id"] == host["end_to_end_id"]):
        return "failed"
    for data, tier in ((realm, "exact"), (host, "direct")):
        if s6a_relay(headers, events, data, endpoints, "hss", 316) != "passed":
            return "failed"
        selected = [
            event for event in events
            if event.get("event") == "diameter.routing.selected" and
            event.get("msg", {}).get("end_to_end_id") == data["end_to_end_id"]
        ]
        if len(selected) != 1 or selected[0].get("details", {}).get("route_tier") != tier:
            return "failed"
    return "passed"


def unavailable_pool(headers, events, observation, endpoints, capture_complete):
    """Verify F6 3002; caller must independently verify capture completeness."""
    if (not isinstance(observation, dict) or set(observation) != {
            "source", "result_code", "targets_not_delivered", "end_to_end_id"} or
            observation["source"] != "independent-mme-hss" or
            type(observation["result_code"]) is not int or observation["result_code"] != 3002 or
            capture_complete is not True or
            observation["targets_not_delivered"] is not True or
            type(observation["end_to_end_id"]) is not int or
            not 0 <= observation["end_to_end_id"] <= 0xFFFFFFFF):
        return "failed"
    validate_endpoints(endpoints)
    end = observation["end_to_end_id"]
    matched = matching_headers(headers, endpoints, 316, end)
    if len(matched) != 2:
        return "failed"
    request, answer = matched
    r, a = request[0], answer[0]
    if (request[1] != 0xC0 or answer[1] != 0x60 or request[2] != answer[2] or
            r["src"] != endpoints["mme"] or r["dst"] != endpoints["dsc"] or
            a["src"] != r["dst"] or a["dst"] != r["src"] or
            (r["src_port"], r["dst_port"]) != (a["dst_port"], a["src_port"])):
        return "failed"
    if not any(event.get("event") == "diameter.routing.rejected" and
               event.get("msg", {}).get("command_code") == 316 and
               event.get("msg", {}).get("application_id") == 16777251 and
               event.get("msg", {}).get("end_to_end_id") == end and
               event.get("msg", {}).get("hop_by_hop_id") == request[2] and
               event.get("msg", {}).get("result_code") == 3002 for event in events):
        return "failed"
    return "passed"


def direct_no_failover(headers, events, observation, endpoints, capture_complete):
    """Verify F6 FR-003; caller must independently verify capture completeness."""
    fields = {
        "source", "trigger", "result_code", "target_result_code", "answer_avps_preserved",
        "alternate_not_delivered", "destination_realm_matches", "alternate_available", "end_to_end_id",
    }
    if (not isinstance(observation, dict) or set(observation) != fields or
            observation["source"] != "independent-mme-hss" or
            observation["trigger"] not in ("timeout", "result_code") or
            capture_complete is not True or
            any(observation[key] is not True for key in (
                "alternate_not_delivered", "destination_realm_matches", "alternate_available")) or
            type(observation["end_to_end_id"]) is not int or
            not 0 <= observation["end_to_end_id"] <= 0xFFFFFFFF):
        return "failed"
    timeout = observation["trigger"] == "timeout"
    code = observation["result_code"]
    if (type(code) is not int or
            (timeout and (code != 3002 or observation["target_result_code"] is not None or
                          observation["answer_avps_preserved"] is not None)) or
            (not timeout and (not 3000 <= code <= 5999 or
                              type(observation["target_result_code"]) is not int or
                              observation["target_result_code"] != code or
                              observation["answer_avps_preserved"] is not True))):
        return "failed"
    validate_endpoints(endpoints)
    end = observation["end_to_end_id"]
    matched = matching_headers(headers, endpoints, 316, end)
    expected = [
        (endpoints["mme"], endpoints["dsc"], 0xC0),
        (endpoints["dsc"], endpoints["hss"], 0xC0),
    ]
    if not timeout:
        expected.append((endpoints["hss"], endpoints["dsc"], 0x60))
    expected.append((endpoints["dsc"], endpoints["mme"], 0x60))
    if len(matched) != len(expected):
        return "failed"
    for (item, flags, _), (src, dst, wanted_flags) in zip(matched, expected):
        if (item["src"], item["dst"], flags) != (src, dst, wanted_flags):
            return "failed"
    ingress, outbound, answer = matched[0][0], matched[1][0], matched[-1][0]
    if (matched[0][2] != matched[-1][2] or
            (ingress["src_port"], ingress["dst_port"]) != (answer["dst_port"], answer["src_port"])):
        return "failed"
    if not timeout:
        response = matched[2][0]
        if (matched[1][2] != matched[2][2] or
                (outbound["src_port"], outbound["dst_port"]) !=
                (response["dst_port"], response["src_port"])):
            return "failed"
    relevant = []
    for event in events:
        msg = event.get("msg", {})
        if (event.get("event") in {
                "diameter.routing.selected", "diameter.routing.forwarded",
                "diameter.routing.failover", "diameter.routing.rejected"} and
                msg.get("command_code") == 316 and msg.get("application_id") == 16777251 and
                msg.get("end_to_end_id") == end and msg.get("hop_by_hop_id") == matched[0][2]):
            relevant.append(event)
    expected_events = ["diameter.routing.selected", "diameter.routing.forwarded"]
    if timeout:
        expected_events.append("diameter.routing.rejected")
    if ([event["event"] for event in relevant] != expected_events or
            relevant[0].get("details", {}).get("route_tier") != "direct" or
            any(event.get("msg", {}).get("route_peer_id") != "external-hss"
                for event in relevant[:2]) or
            timeout and relevant[-1].get("msg", {}).get("result_code") != 3002):
        return "failed"
    return "passed"
