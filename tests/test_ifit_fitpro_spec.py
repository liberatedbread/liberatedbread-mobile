"""Check the iFit / FitPro spec's message checksum and its unlock example.

Both algorithms are transcribed here with the standard library, separately from
the prose in the YAML. The transcription of the unlock was checked against three
public community captures in which the console accepted the token. No device is
contacted.
"""

from pathlib import Path

import yaml

SPEC = Path(__file__).resolve().parent.parent / "device-specs" / "devices" / "ifit-fitpro.yaml"


def _details() -> dict:
    return yaml.safe_load(SPEC.read_text())["protocol_details"]


def unlock_payload(serial: int, model: int, part: int, library: int) -> bytes:
    token = bytearray()
    for i in range(32):
        byte = i + 1
        if not (serial >> i) & 1:
            byte ^= (i + model) * (i + 1)
        elif i < 16:
            byte ^= ((part << 16) | (part >> 16)) >> i
        else:
            byte ^= part >> i
        token.append(byte & 0xFF)
    return bytes(token) + (library * 8).to_bytes(4, "little")


def test_message_length_and_sum8():
    frame = bytes.fromhex(_details()["test_vector"]["frame_hex"])
    assert frame[1] == len(frame)
    assert sum(frame[:-1]) & 0xFF == frame[-1]
    # Write section: mask bytes with only field 108 set, then the value 1.
    mask = frame[4 : 4 + frame[3]]
    assert [n for n in range(len(mask) * 8) if mask[n // 8] >> (n % 8) & 1] == [108]
    assert frame[4 + frame[3] : -1] == bytes((1, 0))


def test_unlock_example():
    ex = _details()["unlock"]["example"]
    got = unlock_payload(
        ex["serial_record"], ex["model_number"], ex["part_number"], ex["master_library_version"]
    )
    assert got == bytes.fromhex(ex["payload_hex"])
