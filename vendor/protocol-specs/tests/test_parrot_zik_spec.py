"""Independent transcription tests for parrot-zik.yaml.

The Zik control link is a length-prefixed frame carrying an ASCII request
("GET /api/...") one way and an XML document the other. This file
re-implements that framing with nothing but the standard library, imports no
project or upstream code, and checks it against every pre-framed command,
every template and the spec's own synthetic vectors. PyYAML is used only to
read the spec. No headset is contacted.
"""

from __future__ import annotations

import re
import xml.etree.ElementTree as ET
from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC_PATH = ROOT / "device-specs" / "devices" / "parrot-zik.yaml"
DOC_PATH = ROOT / "docs" / "devices" / "parrot-zik.md"

TYPE_OPEN = 0x00
TYPE_CLOSE = 0x01
TYPE_DATA = 0x80
REPLY_XML_OFFSET = 7

UUIDS = {
    "Zik 1": "0ef0f502-f0ee-46c9-986c-54ed027807fb",
    "Zik 2.0": "8b6814d3-6ce7-4498-9700-9312c1711f63",
    "Zik 3": "8b6814d3-6ce7-4498-9700-9312c1711f64",
}


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


def hx(text: str) -> bytes:
    return bytes.fromhex(text)


# --- transcription ----------------------------------------------------------


def frame(msg_type: int, payload: bytes = b"") -> bytes:
    total = 3 + len(payload)
    if total > 0xFFFF:
        raise ValueError("frame too long for a uint16 length")
    return total.to_bytes(2, "big") + bytes([msg_type]) + payload


def request(text: str) -> bytes:
    return frame(TYPE_DATA, text.encode("ascii"))


def render_template(template: list, parameters: dict, values: dict) -> bytes:
    """Fill a byte-stream template: literal ints, a string hole, then the
    auto packet_length hole, which counts the whole encoded frame."""
    pieces: list = []
    length_hole = None
    for item in template:
        if isinstance(item, int):
            pieces.append(bytes([item]))
            continue
        name = item.strip("{}")
        param = parameters[name]
        if param.get("auto") == "packet_length":
            assert param["type"] == "uint16" and param["endianness"] == "big"
            length_hole = len(pieces)
            pieces.append(b"\x00\x00")
        else:
            assert param["type"] == "string"
            value = values[name]
            if "allowed" in param:
                assert value in param["allowed"], (name, value)
            if "min_length" in param:
                assert len(value) >= param["min_length"]
            pieces.append(value.encode("ascii"))
    assert length_hole is not None, "template carries no length"
    total = sum(len(piece) for piece in pieces)
    pieces[length_hole] = total.to_bytes(2, "big")
    return b"".join(pieces)


def split_frames(chunks) -> list[bytes]:
    """Split an RFCOMM byte stream on the outer length, across any reads."""
    buffer = bytearray()
    frames = []
    for chunk in chunks:
        buffer.extend(chunk)
        while len(buffer) >= 2:
            total = int.from_bytes(buffer[:2], "big")
            if total < 3:
                raise ValueError("impossible frame length")
            if len(buffer) < total:
                break
            frames.append(bytes(buffer[:total]))
            del buffer[:total]
    if buffer:
        raise ValueError("truncated trailing frame")
    return frames


def reply_frame(xml_text: str) -> bytes:
    body = xml_text.encode("utf-8")
    inner = (4 + len(body)).to_bytes(2, "big")
    return frame(TYPE_DATA, b"\x01\x01" + inner + body)


def parse_reply(data: bytes) -> ET.Element:
    if int.from_bytes(data[:2], "big") != len(data):
        raise ValueError("length mismatch")
    if data[2] != TYPE_DATA or data[3:5] != b"\x01\x01":
        raise ValueError("not a data reply")
    return ET.fromstring(data[REPLY_XML_OFFSET:].decode("utf-8"))


def follow_up(root: ET.Element) -> str | None:
    """What the clients send when a notify arrives: GET on the named path."""
    if root.tag == "notify":
        return "GET " + root.attrib["path"]
    return None


def upload_packet(chunk: bytes, packet_id: int) -> bytes:
    inner = (
        b"\x01\x01"
        + (len(chunk) + 9).to_bytes(2, "big")
        + b"\x00"
        + packet_id.to_bytes(2, "big")
        + chunk
    )
    or_check = 0
    xor_check = 0
    for byte in inner:
        or_check |= byte
        xor_check ^= byte
    return frame(TYPE_DATA, inner + bytes([or_check, xor_check]))


# --- tests ------------------------------------------------------------------


def test_session_frames(spec):
    commands = spec["commands"]
    assert bytes(commands["open_session"]["value"]) == frame(TYPE_OPEN) == hx("00 03 00")
    assert bytes(commands["close_session"]["value"]) == frame(TYPE_CLOSE) == hx("00 03 01")
    assert hx(spec["protocol_details"]["test_vectors"]["open_session_hex"]) == frame(TYPE_OPEN)
    assert spec["initialization"][0]["command"] == "open_session"


def test_every_fixed_request_reframes_from_its_text(spec):
    requests = spec["protocol_details"]["requests"]
    commands = spec["commands"]
    checked = 0
    for name, text in requests.items():
        command = commands[name]
        assert command["transport"] == "rfcomm"
        assert text.startswith("GET /api/"), name
        if "value" in command:
            assert bytes(command["value"]) == request(text), name
            checked += 1
    assert checked >= 30


def test_every_template_renders_to_its_text(spec):
    requests = spec["protocol_details"]["requests"]
    commands = spec["commands"]
    samples = {
        "set_room_size": "jazz",
        "set_angle": "150",
        "set_auto_power_off": "30",
        "set_audio_delay": "120",
        "set_friendly_name": "Example Zik",
    }
    for name, value in samples.items():
        text = requests[name]
        assert text.endswith("{arg}"), name
        command = commands[name]
        rendered = render_template(command["template"], command["parameters"], {"arg": value})
        assert rendered == request(text.replace("{arg}", value)), name
    upload = commands["firmware_upload_start"]
    rendered = render_template(upload["template"], upload["parameters"], {"arg": "1048576"})
    assert rendered == request("GET /api/software/download_size/set?arg=1048576")


def test_every_data_command_is_in_the_request_table(spec):
    requests = spec["protocol_details"]["requests"]
    for name in spec["commands"]:
        if name in {"open_session", "close_session", "firmware_upload_start"}:
            continue
        assert name in requests, f"{name} has bytes but no request text"


def test_set_requests_use_get_and_arg(spec):
    for name, text in spec["protocol_details"]["requests"].items():
        assert text.split(" ", 1)[0] == "GET", name
        if "/set?" in text:
            assert "?arg=" in text, name
    assert "/api/flight_mode/enable" in spec["protocol_details"]["requests"]["flight_mode_on"]


def test_battery_request_and_answer_vectors(spec):
    vectors = spec["protocol_details"]["test_vectors"]
    assert hx(vectors["battery_request_hex"]) == bytes(spec["commands"]["get_battery"]["value"])
    answer = vectors["battery_answer"]
    data = reply_frame(answer["xml"])
    assert len(data) == answer["frame_length"]
    assert int.from_bytes(data[:2], "big") == answer["frame_length"]
    assert int.from_bytes(data[5:7], "big") == answer["inner_length"] == len(data) - 3
    root = parse_reply(data)
    assert root.tag == "answer"
    assert root.attrib["path"] == answer["expected"]["path"]
    battery = root.find("./system/battery")
    assert battery.attrib["state"] == answer["expected"]["state"]
    assert int(battery.attrib["percent"]) == answer["expected"]["percent"]


def test_notify_triggers_a_get_on_its_path(spec):
    vector = spec["protocol_details"]["test_vectors"]["notify"]
    root = parse_reply(reply_frame(vector["xml"]))
    assert follow_up(root) == vector["expected_follow_up"]
    assert request(follow_up(root)) == bytes(spec["commands"]["get_noise_control"]["value"])


def test_stream_splitting_survives_any_read_boundary(spec):
    vectors = spec["protocol_details"]["test_vectors"]
    stream = (
        frame(TYPE_OPEN)
        + reply_frame(vectors["notify"]["xml"])
        + reply_frame(vectors["battery_answer"]["xml"])
    )
    whole = split_frames([stream])
    assert len(whole) == 3
    for cut in range(len(stream) + 1):
        assert split_frames([stream[:cut], stream[cut:]]) == whole
    assert split_frames([bytes([byte]) for byte in stream]) == whole
    with pytest.raises(ValueError, match="truncated"):
        split_frames([stream[:-1]])
    with pytest.raises(ValueError, match="impossible"):
        split_frames([b"\x00\x01\x80"])


def test_set_angle_vector(spec):
    vectors = spec["protocol_details"]["test_vectors"]
    command = spec["commands"]["set_angle"]
    rendered = render_template(command["template"], command["parameters"], {"arg": "150"})
    assert rendered == hx(vectors["set_angle_150_hex"])
    with pytest.raises(AssertionError):
        render_template(command["template"], command["parameters"], {"arg": "45"})


def test_firmware_upload_packet_vector(spec):
    vector = spec["protocol_details"]["test_vectors"]["upload_packet"]
    packet = upload_packet(hx(vector["chunk_hex"]), vector["packet_id"])
    assert packet == hx(vector["frame_hex"])
    full = upload_packet(bytes(990), 300)
    assert int.from_bytes(full[:2], "big") == 990 + 12 == len(full)
    assert int.from_bytes(full[5:7], "big") == 990 + 9
    assert int.from_bytes(full[8:10], "big") == 300
    upload = spec["protocol_details"]["firmware_upload"]
    assert upload["advanced"] is True and upload["advanced_reason"]
    assert set(upload["status_codes"]) >= {0x11, 0x22, 0x33, 0x35}


def test_capability_bitmask_is_consistent(spec):
    bitmask = spec["protocol_details"]["features_bitmask"]
    bits = bitmask["bits"]
    for bit in bits:
        assert bit & (bit - 1) == 0, hex(bit)
    names = set(bits.values())
    defaults = bitmask["generation_defaults"]
    assert set(defaults["zik_1"]) < set(defaults["zik_2_0"]) < set(defaults["zik_3"]) <= names


def test_classic_profiles_and_host_verdicts(spec):
    profiles = [p for p in spec["bluetooth_classic"]["profiles"] if p["role"] == "control"]
    assert {p["variants"][0]: p["uuid"] for p in profiles} == UUIDS
    assert {v["model"] for v in spec["device"]["variants"]} == set(UUIDS)
    inquiry = {m["bt_classic"]["service_uuids"][0] for m in spec["device"]["discovery"]["methods"]}
    assert inquiry == set(UUIDS.values())
    verdict = next(
        v
        for v in spec["device"]["host_compatibility"]
        if v["stack"] == "corebluetooth"
    )
    assert verdict["status"] == "incompatible"
    assert verdict["cause"] == {"missing_api": "rfcomm"}
    assert spec["device"]["testing"]["status"] == "untested"


def test_factory_reset_is_advanced(spec):
    command = spec["commands"]["factory_reset"]
    assert command["advanced"] is True and command["advanced_reason"]
    assert spec["commands"]["firmware_upload_start"]["advanced"] is True


@pytest.mark.parametrize("path", [SPEC_PATH, DOC_PATH])
def test_no_vendor_app_internals_or_unit_identifiers(path):
    text = path.read_text(encoding="utf-8")
    lowered = text.lower()
    for needle in ("elinext", "btmanager", "connectedthread", "inmessage", "parrotaudiosuite"):
        assert needle not in lowered, needle
    for mac in re.findall(r"\b(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}\b", text):
        assert mac.lower() == "aa:bb:cc:dd:ee:ff", mac
