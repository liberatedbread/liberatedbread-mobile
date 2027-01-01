"""Checksum vectors for the Richmat HJ 5-byte command frame.

The frame is [0x6E, command, arg1, arg2, checksum], where the checksum is the
low 8 bits of the sum of the first four bytes. These vectors are the ones
recorded in device-specs/devices/richmat-bed.yaml.
"""


def checksum(frame4):
    return sum(frame4) & 0xFF


def test_end_of_movement_vector():
    # 6e 01 00 6e dd
    assert checksum([0x6E, 0x01, 0x00, 0x6E]) == 0xDD


def test_alarm_vector():
    # 6e 08 01 01 78
    assert checksum([0x6E, 0x08, 0x01, 0x01]) == 0x78


def test_head_up_single_press():
    # 6e 01 00 24 -> 0x6E+0x01+0x00+0x24 = 0x93
    assert checksum([0x6E, 0x01, 0x00, 0x24]) == 0x93


def test_checksum_is_low_byte_only():
    # A sum that overflows a byte must wrap.
    assert checksum([0xFF, 0xFF, 0x01, 0x01]) == 0x00
