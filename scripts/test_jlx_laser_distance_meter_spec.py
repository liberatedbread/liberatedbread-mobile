"""Independent checks of the Johnson JLX laser meter spec (stdlib + yaml only).

The commands are rebuilt from the stated frame layout, and the notifications,
which are the ones a vendor-app capture of an LDM330 holds, are decoded with
the `format_match`, `format` and unit table the YAML declares.
"""

from itertools import pairwise
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/jlx-laser-distance-meter.yaml").read_text(encoding="utf-8")
)
FRAME = SPEC["payload_formats"]["Precaster_Measurement_Frame"]
COMMAND = SPEC["payload_formats"]["Precaster_Command_Frame"]
CHARS = {
    (service["uuid"][4:8], char["uuid"][4:8]): char
    for service in SPEC["services"]
    for char in service["characteristics"]
}
COMMANDS = CHARS["f150", "f151"]["commands"]
NOTIFY = CHARS["f150", "f154"]
UNITS = next(f["values"] for f in NOTIFY["format"] if f["name"] == "display_unit")
CAPTURED = SPEC["protocol_details"]["test_vectors"]["notifications"]


def leading_hex(text):
    """The bytes of an `example`, which may have a comment after them."""
    return bytes.fromhex(text.split("(")[0])


def decode(frame):
    """The declared `format`, or None for a frame `format_match` excludes."""
    match = NOTIFY["format_match"]
    if frame[match["offset"]] != match["value"]:
        return None
    raw = {f["name"]: frame[f["offset"] : f["offset"] + f["length"]] for f in NOTIFY["format"]}
    return raw["frame_prefix"].decode("ascii"), float(raw["distance_m"]), UNITS[raw["display_unit"][0]]


def command(text):
    body = (b"#\n" + text.encode("ascii")).ljust(12, b"\0")
    return body + bytes([sum(body) & 0xFF])


def test_commands_follow_the_checksummed_layout():
    assert bytes(COMMANDS["measure"]["value"]) == command("m") == leading_hex(COMMAND["example"])
    assert bytes(COMMANDS["link_keepalive"]["value"]) == command("Link")
    assert bytes(COMMANDS["init"]["value"]) == bytes.fromhex("03 0d 0a 03 0d 0a")


def test_captured_notifications_decode_as_stated():
    readings = 0
    for vector in CAPTURED:
        frame = bytes.fromhex(vector["hex"])
        assert len(frame) == 10
        if "control" in vector:
            assert frame == vector["control"].encode("ascii").ljust(10, b"\0")
            assert decode(frame) is None
        else:
            assert decode(frame) == (vector["prefix"], vector["value_m"], vector["unit"])
            readings += 1
    assert readings == 5
    assert decode(leading_hex(FRAME["example"])) == ("A", 2.509, "ft")
    assert all(decode(f"error{n}".encode().ljust(10, b"\0")) is None for n in range(1, 7))


def test_connect_steps_subscribe_then_send_init():
    service = next(s for s in SPEC["services"] if s["uuid"][4:8] == "f150")
    subscribe, write = service["initialization"]
    assert (subscribe["characteristic"][4:8], subscribe["subscribe"]) == ("f154", True)
    assert (write["characteristic"][4:8], write["write"]) == ("f151", COMMANDS["init"]["value"])


def test_entities_are_bound():
    entities = {e["name"]: e for e in SPEC["entities"]}
    names = {f["name"] for f in NOTIFY["format"]}
    for name in ("Distance", "Display Unit"):
        assert entities[name]["state_characteristic"] == NOTIFY["uuid"]
        assert entities[name]["state_mapping"]["value"] in names
    assert entities["Measure"]["commands"]["press"] in COMMANDS


def test_unit_table_covers_the_documented_letters():
    assert "".join(map(chr, UNITS)) == "abcdefghij"
    assert len(set(UNITS.values())) == len(UNITS)


def test_keep_alive_gaps_match_the_notes():
    """5.0-5.2 s when idle, 6.0-8.5 s when a reading falls in between."""
    idle, busy = [], []
    controls = [i for i, v in enumerate(CAPTURED) if "control" in v]
    for a, b in pairwise(controls):
        gap = CAPTURED[b]["at_s"] - CAPTURED[a]["at_s"]
        (idle if b == a + 1 else busy).append(round(gap, 1))
    assert (min(idle), max(idle)) == (5.0, 5.2)
    assert (min(busy), max(busy)) == (6.0, 8.5)


def test_appearance_is_declared_although_the_meter_denies_it_by_type():
    assert CHARS["1800", "2a01"]["properties"] == ["read"]
