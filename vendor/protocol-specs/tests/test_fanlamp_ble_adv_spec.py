"""The scrambling and checksums of the FanLamp adverts."""

from binascii import crc_hqx
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/fanlamp-ble-adv.yaml").read_text(
        encoding="utf-8"
    )
)


def example(name):
    return bytes.fromhex(SPEC["payload_formats"][name]["example"])


def unscramble_v1(data):
    register, out = 0x0C, bytearray()
    for byte in data:
        for bit in range(8):
            register <<= 1
            if register & 0x80:
                register ^= 0x11
                byte ^= 1 << bit
            register &= 0x7F
        out.append(int(f"{byte:08b}"[::-1], 2))
    return bytes(out)


def test_version_1():
    body = unscramble_v1(example("FrameV1")[10:])
    seed = int.from_bytes(body[10:12], "big")
    assert crc_hqx(body[:12], seed ^ 0xFFFF) == int.from_bytes(body[12:14], "big")
    assert crc_hqx(body[:14], 0xA5BE) == int.from_bytes(body[14:16], "big")
    assert body[0] == 0x11
    # FanLamp repeats its own number in argument 3, not only when pairing.
    assert body[5] == 0x83


def test_version_2():
    frame = example("FrameV2")
    seed = int.from_bytes(frame[22:24], "little")
    assert crc_hqx(frame[2:24], seed ^ 0xFFFF) == int.from_bytes(frame[24:26], "little")
    table = bytes.fromhex(SPEC["protocol_details"]["table_hex"])
    low, block = seed & 0xFF, 32 * (frame[3] & 3)
    plain = bytes(
        value ^ low ^ table[((low + i + 9) & 0x1F) + block] for i, value in enumerate(frame[4:22])
    )
    assert plain[13 - 4] == 0x10
    assert plain[14 - 4] == 0
