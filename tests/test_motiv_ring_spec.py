"""Motiv Ring: the record checksum and the fixed message lengths."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (
        Path(__file__).resolve().parents[1] / "device-specs" / "devices" / "motiv-ring.yaml"
    ).read_text(encoding="utf-8")
)


def crc16_ccitt_false(data, crc=0xFFFF):
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021 if crc & 0x8000 else crc << 1) & 0xFFFF
    return crc


def test_record_checksum_matches_vector():
    record = bytes.fromhex(SPEC["protocol_details"]["records"]["test_vector"]["record"])
    kind, length = (int.from_bytes(record[i : i + 2], "little") for i in (0, 2))
    body = record[4:]
    assert (kind, length) == (0x22, len(body))
    assert int.from_bytes(body[:2], "little") == crc16_ccitt_false(b"\0\0" + body[2:])
    assert int.from_bytes(body[2:6], "little") == 100000000
    assert body[6] == 72


def test_messages_fit_one_write():
    commands = SPEC["services"][1]["characteristics"][0]["commands"]
    sizes = {"uint16": 2, "uint32": 4}
    lengths = {}
    for name, command in commands.items():
        total = 0
        for part in command.get("value") or command["template"]:
            if isinstance(part, int):
                total += 1
            else:
                param = command["parameters"][part.strip("{}")]
                total += sizes.get(param["type"]) or param["max_length"]
        lengths[name] = total
    assert max(lengths.values()) == 20
    assert lengths["hello"] == lengths["accept_sync"] == lengths["configuration_data"] == 20
    for name in (
        "get_versions",
        "connected",
        "accept_chunk",
        "resend_from",
        "chunk_complete",
        "disconnect",
    ):
        assert lengths[name] == 16, name
