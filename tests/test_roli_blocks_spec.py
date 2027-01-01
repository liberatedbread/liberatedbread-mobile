"""ROLI Blocks messages: 7-bit packing and the checksum."""

import yaml

SPEC = yaml.safe_load(open("device-specs/devices/roli-blocks.yaml"))
HEADER = bytes.fromhex("f000211077")


def build(index: int, fields: list[tuple[int, int]]) -> bytes:
    value = width = 0
    for number, bits in fields:
        value |= number << width
        width += bits
    packed = bytes((value >> shift) & 0x7F for shift in range(0, width, 7))
    check = len(packed)
    for byte in packed:
        check = (3 * check + byte) & 0xFF
    return HEADER + bytes([index]) + packed + bytes([check & 0x7F, 0xF7])


def test_examples_match_the_packing_rule():
    examples = SPEC["protocol_details"]["examples"]
    event = build(22, [(3, 7), (0x424C4544, 32), (2, 32), (0x7FFFFFFF, 32)])
    assert event == bytes.fromhex(examples["program_event"]["frame"])
    touch = build(0x40, [(1000, 32), (0x10, 7), (2, 5), (1, 5), (2048, 12), (1024, 12), (128, 8)])
    assert touch == bytes.fromhex(examples["touch"]["frame"])


def test_block_commands_are_wrapped_in_a_midi_packet():
    commands = SPEC["services"][0]["characteristics"][0]["commands"]
    for name, number in (("begin_api_mode", 0), ("request_topology", 1),
                         ("end_api_mode", 2), ("ping", 3)):
        message = build(0, [(1, 7), (number, 9)])
        assert bytes(commands[name]["value"]) == b"\x80\x80" + message[:-1] + b"\x80\xf7"
