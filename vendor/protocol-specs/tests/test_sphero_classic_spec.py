"""Sphero Classic packets: DLEN, checksum and the power reply."""

import yaml

SPEC = yaml.safe_load(open("device-specs/devices/sphero-classic.yaml"))
EXAMPLES = SPEC["protocol_details"]["examples"]
SIZES = {"uint8": 1, "uint16": 2, "int16": 2, "uint32": 4}


def checksum(body: bytes) -> int:
    return ~sum(body) & 0xFF


def test_examples_carry_a_valid_length_and_checksum():
    for text, length_at in (
        (EXAMPLES["ping"]["command"], 5),
        (EXAMPLES["stop"], 5),
        (EXAMPLES["ping"]["reply"], 4),
        (EXAMPLES["power_state"]["reply"], 4),
    ):
        frame = bytes.fromhex(text)
        assert frame[length_at] == len(frame) - length_at - 1
        assert checksum(frame[2:-1]) == frame[-1]


def test_every_template_states_its_own_length():
    for name, command in SPEC["commands"].items():
        size = 0
        for item in command["template"][6:]:
            size += (
                1
                if isinstance(item, int)
                else SIZES[command["parameters"][item.strip("{}")]["type"]]
            )
        assert command["template"][5] == size, name


def test_power_reply_decodes_as_described():
    frame = bytes.fromhex(EXAMPLES["power_state"]["reply"])
    values = {
        f["name"]: int.from_bytes(frame[f["offset"] : f["offset"] + f["length"]], "big")
        for f in SPEC["commands"]["get_power_state"]["response"]["format"]
    }
    assert values == {
        "record_version": 1,
        "power_state": 2,
        "battery_voltage": 810,
        "charge_count": 16,
        "awake_since_charge": 60,
    }
