"""Check Magic Display bitmap packing and command encryption vectors."""

from pathlib import Path

import pytest
import yaml
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load(
    (ROOT / "device-specs" / "devices" / "magic-display.yaml").read_text(encoding="utf-8")
)
DETAILS = SPEC["protocol_details"]
LAYOUTS = DETAILS["bitmap_layouts"]


def pack_5(lit: set, columns: int) -> bytes:
    return bytes(sum(0x10 >> r for r in range(5) if (c, r) in lit) for c in range(columns))


def pack_12(lit: set, columns: int) -> bytes:
    out = bytearray()
    for c in range(0, columns, 2):
        for column in (c, c + 1):
            top = sum(0x80 >> r for r in range(8) if (column, r) in lit)
            if column == c:
                shared = sum(0x80 >> r for r in range(4) if (c, 8 + r) in lit)
                shared |= sum(0x08 >> r for r in range(4) if (c + 1, 8 + r) in lit)
                out += bytes([top, shared])
            else:
                out.append(top)
    return bytes(out)


def pack_16(lit: set, columns: int) -> bytes:
    return b"".join(
        sum(0x8000 >> r for r in range(16) if (c, r) in lit).to_bytes(2, "big")
        for c in range(columns)
    )


@pytest.mark.parametrize(
    ("name", "pack", "columns"), [("5x36", pack_5, 36), ("12x48", pack_12, 48), ("16x64", pack_16, 64)]
)
def test_packer_examples(name, pack, columns):
    example = LAYOUTS["packers"][name]["example"]
    packed = pack({tuple(p) for p in example["lit_column_row"]}, columns)
    first = bytes.fromhex(example["first_bytes_hex"])
    assert packed == first + bytes(len(packed) - len(first))
    assert len(packed) == LAYOUTS["sizes"][f"STYPE{name.upper()}"]["image_bytes"]


def test_5x36n_uses_the_12x48_packer():
    sizes = LAYOUTS["sizes"]
    assert sizes["STYPE5X36N"]["packer"] == "12x48"
    assert sizes["STYPE5X36N"]["image_bytes"] == sizes["STYPE12X48"]["image_bytes"] == 72


def test_encryption_vectors():
    command = SPEC["services"][0]["characteristics"][0]
    key = bytes.fromhex(command["encryption"]["static_key"])
    vectors = {k: v for k, v in DETAILS["encryption_vectors"].items() if isinstance(v, dict)}
    assert len(vectors) == 3
    for vector in vectors.values():
        encryptor = Cipher(algorithms.AES(key), modes.ECB()).encryptor()
        plain = bytes.fromhex(vector["plaintext_hex"])
        assert len(plain) == 16
        assert (encryptor.update(plain) + encryptor.finalize()).hex() == vector["ciphertext_hex"]

    start = bytes.fromhex(vectors["start_1368_bytes"]["plaintext_hex"])
    template = command["commands"]["data_transfer_start"]["template"]
    assert list(start[:5]) == template[:5]
    assert int.from_bytes(start[5:7], "big") == 1368
