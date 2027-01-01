"""Paradox MG/SP 37-byte frame checksum, transcribed from the spec.

protocol_details.panel_messages.mg_sp says an MG/SP panel frame is 37 bytes and
byte 36 is the 8-bit sum of bytes 0-35. This reproduces that with the standard
library over an invented arm-area frame (0x40 command, action 4 = full arm).
"""


def mg_sp_checksum(frame35: list[int]) -> int:
    assert len(frame35) == 36
    return sum(frame35) & 0xFF


def build_arm_frame(area_index: int, user_id: int) -> list[int]:
    body = [0] * 36
    body[0] = 0x40          # action command
    body[3] = 4             # full arm
    body[4] = area_index    # 0-based target
    body[34] = 6            # source = IP module
    body[35] = user_id
    return body + [mg_sp_checksum(body)]


def test_frame_is_37_bytes_with_trailing_checksum():
    frame = build_arm_frame(area_index=0, user_id=1)
    assert len(frame) == 37
    assert frame[36] == (0x40 + 4 + 0 + 6 + 1) & 0xFF == 0x4B


def test_checksum_wraps_mod_256():
    body = [0xFF] * 36
    assert mg_sp_checksum(body) == (0xFF * 36) & 0xFF == 0xDC
