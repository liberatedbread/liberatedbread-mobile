"""Independent checks of the Jambox control-frame header in jawbone-jambox.yaml.

The header rule (0xa0 signature, command id, 16-bit tag, attribute, size in
16-bit words) is transcribed here with the standard library only; PyYAML only
reads the spec. Nothing contacts hardware, and no repository client is
imported. The tag is big-endian, and a reply has its own header with no
signature byte; both come from static analysis, not a capture.
"""

from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC_PATH = ROOT / "device-specs" / "devices" / "jawbone-jambox.yaml"
DOC_PATH = ROOT / "docs" / "devices" / "jawbone-jambox.md"
SIGNATURE = 0xA0
HEADER_BYTES = 6


@pytest.fixture(scope="module")
def spec():
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def control(spec):
    return spec["protocol_details"]["control_protocol"]


def hx(value: str) -> bytes:
    return bytes.fromhex(value)


def frame(command_id: int, tag: int, payload: bytes, attribute: int = 0) -> bytes:
    if len(payload) % 2:
        raise ValueError("payload is counted in 16-bit words")
    words = len(payload) // 2
    if words > 0xFF:
        raise ValueError("size byte overflow")
    return (
        bytes([SIGNATURE, command_id])
        + (tag & 0xFFFF).to_bytes(2, "big")
        + bytes([attribute, words])
        + payload
    )


def frame_length(header: bytes) -> int:
    if header[0] != SIGNATURE:
        raise ValueError("bad signature")
    return header[5] * 2 + HEADER_BYTES


def test_first_tag_is_0xfeee(control):
    """The counter starts at -275 (0xfeed) but is incremented before it is used."""
    vectors = control["test_vectors"]
    assert vectors["tag_counter_initial_signed"] == -275
    assert vectors["first_tag_signed"] == vectors["tag_counter_initial_signed"] + 1
    assert (vectors["first_tag_signed"] & 0xFFFF) == int(vectors["first_tag_unsigned_hex"], 16)
    assert vectors["first_tag_unsigned_hex"] == "feee"


def test_read_version_frame(control):
    vector = control["test_vectors"]["read_version_empty_payload"]
    read_version = next(c["id"] for c in control["command_ids"] if c["role"] == "read_version")
    built = frame(read_version, control["test_vectors"]["first_tag_signed"], b"")
    assert built == hx(vector["frame_hex"]) == hx("a0 01 fe ee 00 00")
    assert [key for key in vector if key.startswith("frame_hex")] == ["frame_hex"]
    assert len(built) == vector["total_bytes"] == frame_length(built)


def test_size_counts_words_not_bytes(control):
    vector = control["test_vectors"]["two_word_payload"]
    payload = hx(vector["payload_hex"])
    built = frame(vector["command_id"], 0, payload)
    assert built[5] == vector["size_words"] == len(payload) // 2
    assert frame_length(built) == vector["total_bytes"] == len(built)
    with pytest.raises(ValueError):
        frame(vector["command_id"], 0, payload + b"\x00")


def test_max_frame_bytes_matches_size_byte(spec, control):
    largest = 0xFF * 2 + HEADER_BYTES
    assert control["test_vectors"]["max_frame_bytes"] == largest
    assert spec["bluetooth_classic"]["serial"]["framing"]["max_frame_bytes"] == largest


def test_serial_framing_does_not_assert_a_byte_count_length_field(spec):
    """length_adjust would say total = size + adjust, which the word scaling breaks."""
    framing = spec["bluetooth_classic"]["serial"]["framing"]
    assert framing["tx_start_bytes"] == "a0"
    for key in ("length_offset", "length_size", "length_adjust"):
        assert key not in framing


def test_command_table_is_unique_and_roles_are_paraphrased(control):
    ids = [c["id"] for c in control["command_ids"]]
    roles = [c["role"] for c in control["command_ids"]]
    assert len(ids) == len(set(ids))
    assert len(roles) == len(set(roles))
    assert all(0 < i <= 0xFF for i in ids)
    # Roles are this project's snake_case paraphrases, not the app's identifiers.
    assert all(r == r.lower() and " " not in r for r in roles)


def test_persistent_key_write_is_flagged_advanced(control):
    write = next(c for c in control["command_ids"] if c["role"] == "write_persistent_key")
    assert write["id"] == 0x03
    assert write.get("advanced") is True
    assert "reflash" in write["notes"]


def test_tag_is_big_endian_in_both_headers(control):
    request = {f["field"]: f for f in control["request_header"]}
    reply = {f["field"]: f for f in control["reply"]["fields"]}
    for tag, offset in ((request["tag"], 2), (reply["tag"], 0)):
        assert (tag["offset"], tag["size"], tag["endianness"]) == (offset, 2, "big")


def test_reply_header_has_no_signature(spec, control):
    """A client that waits for 0xa0 in a reply would reject every real unit."""
    offsets = {f["field"]: f["offset"] for f in control["reply"]["fields"]}
    assert offsets == {
        "tag": 0,
        "command_id": 2,
        "result_code": 3,
        "attribute": 4,
        "size_words": 5,
        "payload": HEADER_BYTES,
    }
    assert "rx_start_bytes" not in spec["bluetooth_classic"]["serial"]["framing"]


def test_identify_only_until_a_capture_exists(spec):
    device = spec["device"]
    assert device["integration"] == "identify_only"
    assert device["testing"]["status"] == "untested"
    assert "commands" not in spec
    assert "snoop" in device["notes"]


def test_usb_update_path_is_declared(spec):
    (feature,) = [f for f in spec["features"] if f["type"] == "firmware_update"]
    dfu = feature["dfu"]
    assert dfu["transport"] == "usb"
    assert dfu["image"]["source"] == "public_url"
    assert "jbz" in dfu["image"]["format"] and "dfu" in dfu["image"]["format"]


@pytest.mark.parametrize("path", [SPEC_PATH, DOC_PATH])
def test_no_vendor_package_paths_or_enum_names(path):
    text = path.read_text(encoding="utf-8")
    forbidden = [
        "com.jawbone.jci",
        "com/jawbone",
        "MyTalkClient",
        "GetHeadsetVersion",
        "WritePSKey",
        "ReadHeadsetInternalData",
        "CommandResult",
    ]
    for needle in forbidden:
        assert needle not in text, f"{path.name} carries {needle!r}"
