"""CoolLEDX pictures and animations, against an encoder written from the layout."""

from functools import reduce
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load(
    (ROOT / "device-specs" / "devices" / "coolledx-led-sign.yaml").read_text(encoding="utf-8")
)
UPLOAD = SPEC["protocol_details"]["content_upload"]
BLACK, WHITE, RED, BLUE = (0, 0, 0), (255, 255, 255), (255, 0, 0), (0, 0, 255)


def plane(rows, colour):
    out = bytearray()
    for x in range(len(rows[0])):
        for top in range(0, len(rows), 8):
            bits = "".join("1" if rows[top + n][x][colour] >= 128 else "0" for n in range(8))
            out.append(int(bits, 2))
    return bytes(out)


def frame(payload):
    escaped = bytearray()
    for byte in len(payload).to_bytes(2, "big") + payload:
        escaped += bytes([2, byte + 4]) if byte in (1, 2, 3) else bytes([byte])
    return b"\x01" + bytes(escaped) + b"\x03"


def chunks(command, content):
    out = []
    for index, start in enumerate(range(0, len(content), 128)):
        data = content[start : start + 128]
        body = b"\x00" + len(content).to_bytes(2, "big") + index.to_bytes(2, "big")
        body += bytes([len(data)]) + data
        body += bytes([reduce(lambda a, b: a ^ b, body)])
        out.append(frame(bytes([command]) + body))
    return out


def picture(rows):
    planes = b"".join(plane(rows, colour) for colour in range(3))
    return bytes(24) + len(planes).to_bytes(2, "big") + planes


def animation(frames, ms):
    planes = b"".join(plane(rows, colour) for colour in range(3) for rows in frames)
    return bytes(24) + bytes([len(frames)]) + ms.to_bytes(2, "big") + planes


def test_picture_example():
    example = UPLOAD["picture_example"]
    content = picture([[RED, WHITE if y == 0 else BLACK] for y in range(8)])
    assert content.hex() == example["content_hex"]
    assert [c.hex() for c in chunks(3, content)] == [example["frame_hex"]]


def test_text_example():
    example = UPLOAD["text_example"]
    slots = UPLOAD["text"]["character_slots"]
    count = example["characters"]
    used, unused = bytes.fromhex(slots["used_hex"]), bytes.fromhex(slots["unused_hex"])
    planes = picture([[RED, WHITE if y == 0 else BLACK] for y in range(8)])[24:]
    content = bytes(24) + bytes([count]) + used * count + unused * (slots["length"] - count) + planes
    assert content.hex() == example["content_hex"]
    assert [c.hex() for c in chunks(2, content)] == [example["frame_hex"]]


def test_animation_example():
    example = UPLOAD["animation_example"]
    content = animation([[[RED]] * 8, [[BLUE]] * 8], example["frame_ms"])
    assert content.hex() == example["content_hex"]
    assert [c.hex() for c in chunks(4, content)] == [example["frame_hex"]]


def test_size_limit_is_79_frames_at_64x16():
    dark = [[BLACK] * 64] * 16
    limit = UPLOAD["animation"]["max_content_bytes"]
    assert len(animation([dark] * 79, 1)) == 30363 <= limit
    assert len(animation([dark] * 80, 1)) == 30747 > limit


def test_a_64x16_picture_takes_four_chunks():
    # The public client reports four replies for one 64x16 picture.
    assert len(chunks(3, picture([[RED] * 64] * 16))) == 4


def test_upload_feature_needs_no_opener():
    feature = next(f for f in SPEC["features"] if f["type"] == "image_upload")
    assert feature["session_open"] == []
    assert feature["max_payload_bytes"] == UPLOAD["animation"]["max_content_bytes"]
    assert feature["max_palette_colors"] == 2 ** len(UPLOAD["pixels"]["planes"])
    commands = SPEC["services"][0]["characteristics"][0]["commands"]
    assert commands[UPLOAD["picture"]["command"]]["template"][0] == 3
    assert commands[UPLOAD["animation"]["command"]]["template"][0] == 4
    assert commands[UPLOAD["text"]["command"]]["template"][0] == 2


def test_the_guide_does_not_escape_zero():
    guide = (ROOT / "docs" / "devices" / "coolledx-led-sign.md").read_text(encoding="utf-8")
    assert "| `0x00` | `0x02 0x04` |" not in guide
