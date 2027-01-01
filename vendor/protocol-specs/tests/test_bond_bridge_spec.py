"""The Bond ID packed into six bytes of the advertisement."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/bond-bridge.yaml").read_text(
        encoding="utf-8"
    )
)


def decode(data: bytes) -> str:
    number = int.from_bytes(data[:3], "little")
    text = ""
    while number:
        number, digit = divmod(number, 27)
        text += chr(ord("A") + digit - 1)
    number, pair = divmod(int.from_bytes(data[3:], "little"), 145)
    text += "XX" if pair == 144 else chr(65 + pair % 12) + chr(65 + pair // 12)
    return text + f"{number:05d}"[::-1]


def test_bond_id_example():
    example = SPEC["protocol_details"]["ble_advertisement"]["example"]
    assert decode(bytes.fromhex(example["bond_id_hex"])) == example["bond_id"]
