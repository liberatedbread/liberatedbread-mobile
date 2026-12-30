"""Checks of the MYVU glasses' opening messages (stdlib + yaml only).

The encoders here are written from the frame rules in payload_formats, so a
wrong byte in the spec's example frame or a broken message shows up.
"""

import json
import re
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/meizu-myvu-glasses.yaml").read_text(
        encoding="utf-8"
    )
)
DETAILS = SPEC["protocol_details"]
BURST = DETAILS["init_burst"]
LAUNCHER = "com.upuphone.star.launcher"


def varint(value):
    out = bytearray()
    while value > 0x7F:
        out.append(value & 0x7F | 0x80)
        value >>= 7
    out.append(value)
    return bytes(out)


def text_field(number, text):
    raw = text.encode()
    return varint(number << 3 | 2) + varint(len(raw)) + raw


def st_message(source, target, body, message_id):
    parts = [text_field(2, source), text_field(3, target), text_field(4, body)]
    return b"".join(parts) + varint(6 << 3) + varint(message_id)


def tlv(tag, value):
    return bytes([tag]) + len(value).to_bytes(2, "big") + value


def relay_frame(body, relay_id, need_callback=1):
    inner = tlv(100, b"\x03") + tlv(101, relay_id.to_bytes(4, "big"))
    inner += tlv(103, bytes([need_callback])) + tlv(109, b"\x01") + tlv(105, body)
    return b"\x01" + tlv(112, b"\x03") + tlv(113, inner)


def test_encoder_agrees_with_the_published_vector():
    action = '{"action":"system","data":{"action":"set_brightness","value":"5"}}'
    body = st_message(LAUNCHER, LAUNCHER, action, 5001)
    assert len(body) == 127
    rules = " ".join(SPEC["payload_formats"]["StMessage"]["parse_rules"])
    assert body.hex() in rules
    assert len(relay_frame(body, 1)) == 157


def test_the_burst_is_complete_and_in_order():
    messages = BURST["messages"]
    assert BURST["message_count"] == len(messages) == 29
    assert [m["n"] for m in messages] == list(range(1, 30))
    assert all(m["need_callback"] in (0, 1) for m in messages)
    for message in messages:
        if "body_hex" in message:
            assert bytes.fromhex(message["body_hex"]) == varint(4 << 3) + varint(8)
            assert "json" not in message
        else:
            assert isinstance(json.loads(message["json"]), dict)
            assert message["source"].startswith("com.upuphone.")
            assert message["target"].startswith("com.upuphone.")
    # The stale clock and settings snapshot must stay out.
    text = json.dumps(messages)
    assert "SyncOffSetTime" not in text and "sync_clone_data" not in text


def test_first_frame():
    first = BURST["messages"][0]
    frame = relay_frame(bytes.fromhex(first["body_hex"]), 1, first["need_callback"])
    assert frame.hex() == BURST["first_frame_hex"]


def test_no_owner_values_in_the_burst():
    text = " ".join(m.get("json", "") for m in BURST["messages"])
    assert sorted(set(re.findall(r"\{[a-z_]+\}", text))) == ["{account_id}", "{glasses_id}"]
    assert not re.search(r"\b[0-9a-fA-F]{12}\b", text)
    sport = next(m for m in BURST["messages"] if '"sport"' in m.get("json", ""))
    assert json.loads(sport["json"])["data"]["stepCount"] == 0


def test_ability_json():
    identity = bytes.fromhex("00005e005301")
    template = DETAILS["ability_handshake"]["ability_json_template"]
    values = {
        "device_id_hex": identity.hex(),
        "device_name": "MyClient",
        "session": str(int.from_bytes(identity[-2:], "big")),
    }
    assert set(values) == set(DETAILS["ability_handshake"]["placeholders"])
    for name, value in values.items():
        assert template.count("{" + name + "}") == 1
        template = template.replace("{" + name + "}", value)
    ability = json.loads(template)
    assert ability["session"] == "21249"
    assert ability["ability"] == [
        "abilityRelay",
        "abilityRelayBypass",
        "abilityAir",
        "abilityShare",
    ]
    # Two more layers of JSON inside strings.
    inner = {
        name: json.loads(json.loads(text)["json"])
        for name, text in ability["abilityAttributes"]["abilityAttributes"].items()
    }
    assert inner["abilityRelay"] == {"isSupportMapping": False, "metaInfo": [], "metaMap": {}}
    assert inner["abilityAir"]["airMapping"]["1"] == LAUNCHER


def test_screen_off_reply():
    (reply,) = DETAILS["query_replies"]["replies"]
    filled = reply["json_template"].replace("{" + reply["value"]["name"] + "}", "60")
    assert json.loads(filled) == {"screen_off_time": 60}
