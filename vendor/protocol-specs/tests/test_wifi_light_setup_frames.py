"""Wi-Fi hand-over and generation checks of four Wi-Fi light controllers.

Frames are built here from the written rules (docs pages and published
documents) and compared with the worked examples in the specs.
"""

import json
from pathlib import Path

import pytest
import yaml

DEVICES = Path(__file__).parents[1] / "device-specs/devices"


def load(stem):
    return yaml.safe_load((DEVICES / f"{stem}.yaml").read_text(encoding="utf-8"))


def xor(data, key):
    return bytes(b ^ key for b in data)


# --- SP108E ------------------------------------------------------------------

SP108E = load("led-shop-sp108e")
SP_SETUP = SP108E["protocol_details"]["sp108e_protocol"]["provisioning"]


def test_sp108e_network_frame():
    example = SP_SETUP["example"]
    ssid, password, token = (example[k].encode() for k in ("ssid", "password", "token"))
    k0, k1 = example["k0"], example["k1"]
    frame = bytes([0x38, len(ssid), len(password), len(token), 0x26, 0x83])
    frame += bytes([k0]) + xor(ssid, k0) + bytes([k1]) + xor(password, k1) + token
    assert frame.hex() == example["request_hex"]


def test_sp108e_layout_reads_the_frame_back():
    example = SP_SETUP["example"]
    data = bytes.fromhex(example["request_hex"])
    seen, at = {}, 0
    for field in SP_SETUP["request_layout"]:
        size = field.get("length") or seen[field["length_from"]][0]
        raw = data[at : at + size]
        if "xor_with" in field:
            raw = xor(raw, seen[field["xor_with"]][0])
        if "value" in field:
            assert raw == bytes([field["value"]])
        seen[field["name"]] = raw
        at += size
    assert at == len(data)
    assert [seen[k].decode() for k in ("ssid", "password", "token")] == [
        example["ssid"],
        example["password"],
        example["token"],
    ]


def test_sp108e_token_reply():
    example = SP_SETUP["example"]
    token = example["token"].encode()
    reply = bytes([0x38, 0, 192, 0, 2, 10, len(token)]) + token
    assert reply.hex() == example["reply_hex"]
    fields = {f["name"]: f for f in SP_SETUP["reply_layout"]}
    assert reply[fields["token_length"]["offset"]] == len(token)
    assert reply[fields["token"]["offset"] :] == token
    assert bytes.fromhex(SP_SETUP["confirm_hex"]) == bytes([0x38, 1, 2, 3, 0x27, 0x83])


# --- Magic Home --------------------------------------------------------------


@pytest.mark.parametrize(
    ("module", "wire_key"),
    [("AK001-ZJ2101", "a=b,c"), ("HF-LPB100-ZJ200", r"a\\3Db\\2Cc")],
)
def test_magic_home_commands(module, wire_key):
    setup = load("magic-home-zengge-wifi")["protocol_details"]["zengge_lan_protocol"]["wifi_setup"]
    key = "a=b,c"
    if not module.startswith("AK"):
        for char, escaped in setup["key_escaping"]["other_modules"].items():
            key = key.replace(char, escaped)
    row = next(r for r in setup["auth_and_cipher"] if r["network"] == "WPA2-PSK")
    values = {"ssid": "HomeNet", "auth": row["auth"], "cipher": "AES", "key": key}
    sent = []
    for step in setup["steps"]:
        text = step["send"]
        for name, value in values.items():
            text = text.replace("{" + name + "}", value)
        sent += [text] * step.get("repeat", 1)
    assert sent == [
        "HF-A11ASSISTHREAD",
        "+ok",
        "AT+WSSSID=HomeNet\r",
        f"AT+WSKEY=WPA2PSK,AES,{wire_key}\r",
        "AT+WMODE=STA\r",
        "AT+Z\r",
        "AT+Z\r",
        "AT+Z\r",
    ]


# --- WLED --------------------------------------------------------------------


def test_wled_json_hand_over():
    spec = load("wled-controller")
    commands = spec["commands"]
    steps = [
        step
        for method in spec["device"]["setup"]["methods"]
        for step in method.get("steps", [])
        if "request" in step
    ]
    assert [s["request"]["command"] for s in steps] == ["join_wifi", "reboot"]
    for step in steps:
        command = commands[step["request"]["command"]]
        assert step["request"]["action"] == f"{command['method']} {command['path']}"
    body = commands["join_wifi"]["body"]
    for name, value in {"ssid": 'My "Net"', "psk": "secret12"}.items():
        body = body.replace('"{' + name + '}"', json.dumps(value))
    assert json.loads(body) == {"nw": {"ins": [{"ssid": 'My "Net"', "psk": "secret12"}]}}
    assert json.loads(commands["reboot"]["body"]) == {"rb": True}
    names = {a["name"]: a.get("role") for a in steps[0]["request"]["arguments"]}
    assert names == {"ssid": "ssid", "psk": "passphrase"}


# --- Mi-Light ----------------------------------------------------------------


def test_milight_generation_check():
    v6 = load("limitlessled-milight-bridge")["protocol_details"]["limitlessled_protocol"]["v6"]
    check = v6["generation_check"]
    request = bytes.fromhex(check["request_hex"])
    assert request == bytes.fromhex(v6["session_init"])
    # Byte 4 counts what follows it; the reply's type is the request's plus 8.
    assert len(request) == 27 and request[4] == len(request) - 5
    prefix = bytes.fromhex(check["reply_prefix_hex"])
    assert prefix[0] == request[0] + 8
    assert prefix[4] == check["reply_length"] - 5
    # An invented reply in the published shape.
    mac = bytes.fromhex("00005e005301")
    reply = prefix + mac + bytes(4) + b"\x00\x01" + b"\x17\x01" + b"\x00"
    assert len(reply) == check["reply_length"]
    fields = {
        f["name"]: reply[f["offset"] : f["offset"] + f["length"]] for f in check["reply_fields"]
    }
    assert fields == {"mac": mac, "session_id1": b"\x17", "session_id2": b"\x01"}
