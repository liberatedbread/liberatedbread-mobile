"""The Love Spouse broadcast encoder."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/love-spouse-toys.yaml").read_text(encoding="utf-8")
)


def flip(value, width=8):
    return int(f"{value:0{width}b}"[::-1], 2)


def crc16(data):
    crc = 0xFFFF
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021 if crc & 0x8000 else crc << 1) & 0xFFFF
    return flip(crc, 16) ^ 0xFFFF


def whiten(data, channel):
    reg = [1] + [(channel >> (5 - i)) & 1 for i in range(6)]
    out = bytearray()
    for byte in data:
        mask = 0
        for bit in range(8):
            last = reg[6]
            mask |= last << bit
            reg = [last, reg[0], reg[1], reg[2], reg[3] ^ last, reg[4], reg[5]]
        out.append(byte ^ mask)
    return bytes(out)


def encode(payload, address=b"wbMSE"):
    back = address[::-1]
    crc = crc16(back + bytes(flip(b) for b in payload))
    head = bytes(flip(b) for b in b"\x71\x0f\x55" + back)
    inner = head + payload + crc.to_bytes(2, "little")
    whole = bytes(15) + bytes(3) + whiten(inner[3:], 63)
    whole = bytes(15) + head[:3] + whole[18:]
    return whiten(whole, 37)[15:]


def test_broadcast_frames():
    broadcast = SPEC["protocol_details"]["broadcast"]
    codes = {"stop": 0x00, "low": 0x01, "medium": 0x02, "high": 0x03}
    codes |= {f"mode_{n}": n for n in range(4, 10)}
    codes |= {f"level_{n}": 0x10 + n for n in range(1, 10)} | {"level_10": 0x20}
    codes |= {"motor_1_stop": 0x30, "motor_2_low": 0x41, "motor_3_medium": 0x52}
    for name, code in codes.items():
        assert encode(bytes([code])).hex() == broadcast["head"] + broadcast["tails"][name], name
    longer = broadcast["longer_payload"]
    assert encode(bytes.fromhex(longer["payload"])).hex() == broadcast["head"] + longer["tail"]
