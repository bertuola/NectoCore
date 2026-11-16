"""Validate opt-in base/S6a endpoint answer observations before any persistence."""

import json

from results import unique_object

PREFIX = b"F7_ENDPOINT="
ERROR = b"F7_ENDPOINT_ERROR="
FIELDS = {"event", "command_code", "application_id", "hop_by_hop_id",
          "end_to_end_id", "result_code"}
COMMAND_APPLICATIONS = {257: 0, 280: 0, 282: 0, 316: 16777251, 318: 16777251}


def parse(line):
    """Ignore upstream diagnostics; reject malformed or failed observer output."""
    if line.startswith(ERROR):
        raise ValueError("independent endpoint observer reported failure")
    if not line.startswith(PREFIX):
        return None
    if len(line) > 288 or not line.endswith(b"\n"):
        raise ValueError("invalid independent endpoint observation")
    try:
        value = json.loads(line[len(PREFIX):].decode("ascii"), object_pairs_hook=unique_object)
    except (UnicodeDecodeError, json.JSONDecodeError, ValueError) as error:
        raise ValueError("invalid independent endpoint observation") from error
    if (not isinstance(value, dict) or set(value) != FIELDS or
            value["event"] != "f7.endpoint.answer_received" or
            any(type(value[field]) is not int or not 0 <= value[field] <= 0xffffffff
                for field in FIELDS - {"event"}) or
            COMMAND_APPLICATIONS.get(value["command_code"]) != value["application_id"]):
        raise ValueError("invalid independent endpoint observation")
    return value
