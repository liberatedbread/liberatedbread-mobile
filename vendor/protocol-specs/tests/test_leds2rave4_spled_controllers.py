"""Check the SP107E and SP110E replies documented for Dream LED Skin v1."""

from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load(
    (ROOT / "device-specs" / "devices" / "leds2rave4-lunchbox-led.yaml").read_text(
        encoding="utf-8"
    )
)
SPLED = SPEC["protocol_details"]["spled_controllers"]
COMMANDS = SPEC["services"][0]["characteristics"][0]["commands"]


def decode(raw: bytes, fields: dict) -> dict:
    return {
        name: int.from_bytes(raw[f["offset"] : f["offset"] + f["length"]], "big")
        for name, f in fields.items()
    }


def test_check_keys():
    d0, d1, d2, opcode = bytes.fromhex(SPLED["sp107e_check"]["example"]["request_hex"])
    key = (d0 | ((d1 << 1) & 0x82) | ((d2 >> 2) & 0x3F)) & 0xFF
    assert opcode == SPLED["sp107e_check"]["opcode"]
    assert f"{key:02x}" == SPLED["sp107e_check"]["example"]["key_hex"]

    request = bytes.fromhex(SPLED["sp110e_check"]["example"]["request_hex"])
    d0, d1, d2, opcode = request
    key = (d2 | ((d0 << 1) & 0x68) | d1) & 0xFF
    assert opcode == SPLED["sp110e_check"]["opcode"]
    assert f"{key:02x}" == SPLED["sp110e_check"]["example"]["key_hex"]
    assert COMMANDS["sp110e_check_device"]["value"] == list(request)


def test_sp107e_status_joins_two_packets():
    status = SPLED["sp107e_status"]
    packets = [bytes.fromhex(p) for p in status["example"]["packets_hex"]]
    assert [(len(p), p[1]) for p in packets] == [(15, 1), (15, 2)]
    raw = b"".join(p[2:] for p in packets)
    assert len(raw) == sum(f["length"] for f in status["fields"].values()) == 26
    decoded = decode(raw, status["fields"])
    expected = status["example"]["expected"]
    assert {name: decoded[name] for name in expected} == expected


def test_sp110e_status_starts_with_power_not_ic_model():
    status = SPLED["sp110e_status"]
    raw = bytes.fromhex(status["example"]["packet_hex"])
    assert len(raw) == sum(f["length"] for f in status["fields"].values()) == 12
    decoded = decode(raw, status["fields"])
    expected = status["example"]["expected"]
    assert {name: decoded[name] for name in expected} == expected
    assert decoded["static_rgb"] == 0x0A141E
    # The check reply is a key byte and then the same record.
    check = SPLED["sp110e_check"]
    assert check["reply_bytes"] == check["status_offset"] + len(raw)
