"""Muse: text command lengths and the packed 12-bit EEG samples."""

import yaml

SPEC = yaml.safe_load(open("device-specs/devices/muse-headband.yaml"))


def test_command_length_counts_the_text_and_newline():
    commands = next(
        c["commands"]
        for s in SPEC["services"]
        for c in s["characteristics"]
        if c["uuid"].startswith("273e0001")
    )
    for name, command in commands.items():
        frame = bytes(command["value"])
        assert frame[0] == len(frame) - 1 <= 19, name
        assert frame[-1] == 0x0A, name


def test_eeg_example_is_zero_microvolts():
    data = bytes.fromhex(SPEC["payload_formats"]["Eeg"]["example"].split(" and ")[0])
    first = data[2] << 4 | data[3] >> 4
    second = (data[3] & 0x0F) << 8 | data[4]
    assert first == second == 0x800
