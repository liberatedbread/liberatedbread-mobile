"""Check the made-up PIN Genie message against length, mask and check byte."""

import pathlib

import yaml

SPEC = yaml.safe_load(
    (
        pathlib.Path(__file__).parents[1] / "device-specs/devices/pin-genie-smart-lock.yaml"
    ).read_text()
)


def crc8(data):
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc << 1 ^ 0x31 if crc & 0x80 else crc << 1) & 0xFF
    return crc


def test_example_message():
    message = bytes.fromhex(SPEC["payload_formats"]["LockMessage"]["example"])
    code = bytes.fromhex("123456")
    assert message[:4] == bytes.fromhex("a1b2c3d4")
    assert int.from_bytes(message[4:6], "little") == len(message)
    assert message[-1] == crc8(message[:-1])
    body = bytes(byte ^ code[i % 3] for i, byte in enumerate(message[6:-2]))
    assert body == bytes([4, 3]) + code + b"\0"


def unmask(message, key):
    return bytes(byte ^ key[i % len(key)] for i, byte in enumerate(message[6:-2]))


def test_key_and_command_examples():
    """Owner code digits XOR device id, then the open and state bodies."""
    examples = SPEC["protocol_details"]["examples"]
    device_id = bytes(range(0x10, 0x1C))
    key = bytes(digit ^ device_id[i] for i, digit in enumerate(range(1, 9)))
    assert bytes.fromhex(examples["key"]) == key
    bodies = {
        "read_state_at_2027_01_01_12_00_00": bytes([9, 8]) + key + bytes([27, 1, 1, 12, 0, 0]),
        "open": bytes([7, 8]) + key + bytes([2, 1, 2, 3, 4, 0, 1]),
    }
    for name, body in bodies.items():
        message = bytes.fromhex(examples[name])
        assert int.from_bytes(message[4:6], "little") == len(message)
        assert message[-1] == crc8(message[:-1])
        assert unmask(message, key) == body
