"""EnvisaLink DSC TPI checksum, transcribed from the spec's own vectors.

The DSC dialect frames a command as a 3-digit ASCII command, ASCII data, then a
two-character uppercase-hex checksum and CR LF. The checksum is the 8-bit sum of
the byte values of every command+data character. The spec publishes two vectors:
command 654 data "3" -> D2, and the login prompt 505 data "3" -> the full line
"5053CD" (checksum CD). This reproduces both with nothing but the standard library.
"""


def dsc_checksum(command_and_data: str) -> str:
    total = sum(ord(ch) for ch in command_and_data) & 0xFF
    return f"{total:02X}"


def test_vendor_example_654_3():
    assert dsc_checksum("654" + "3") == "D2"


def test_login_prompt_line_is_5053cd():
    body = "505" + "3"
    assert dsc_checksum(body) == "CD"
    assert body + dsc_checksum(body) == "5053CD"
