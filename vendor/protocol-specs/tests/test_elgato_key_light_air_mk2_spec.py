"""Offline board-214 BLE framing and state-machine conformance.

The CRC, header, segmentation, receiver and installer below are independent
transcriptions of device-specs/devices/elgato-key-light-air-mk2.yaml. They use
only the Python standard library and import no project implementation. PyYAML
and pytest only load the document and run its published vectors. Every blob is
synthetic; no certificate, private key, vendor asset or device traffic is used.
"""

from __future__ import annotations

import hashlib
import json
import struct
from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).resolve().parent.parent
SPEC = yaml.safe_load(
    (ROOT / "device-specs/devices/elgato-key-light-air-mk2.yaml").read_text(
        encoding="utf-8"
    )
)
DETAILS = SPEC["protocol_details"]["certificate_install"]
TAGS = {"CACR": 0x52434143, "SRVC": 0x43565253, "TLSK": 0x4B534C54}
TAG_NAMES = {value: key for key, value in TAGS.items()}
FINAL_STATUS = "ACK_SRVC_1_CACR_1_TLSK_1"


def crc16_kermit(data: bytes) -> int:
    """Transcribe protocol_details.certificate_install.crc_algorithm.steps."""
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ (0x8408 if crc & 1 else 0)
    return crc & 0xFFFF


def build_header(tag: str, blob: bytes) -> bytes:
    """Build the 12-byte little-endian header declared by the spec."""
    if tag not in TAGS:
        raise ValueError("unknown certificate tag")
    if not 1 <= len(blob) <= 4080:
        raise ValueError("blob length outside the per-blob bound")
    first_ten = struct.pack("<IIH", TAGS[tag], len(blob), crc16_kermit(blob))
    return first_ten + struct.pack("<H", crc16_kermit(first_ten))


def segment_blob(tag: str, blob: bytes) -> list[bytes]:
    """Segment header || blob into callback-ordered GATT values."""
    stream = build_header(tag, blob) + blob
    writes = []
    for sequence, offset in enumerate(range(0, len(stream), 242)):
        payload = stream[offset : offset + 242]
        final = offset + 242 >= len(stream)
        flags = sequence | (0x80 if final else 0)
        writes.append(bytes((len(payload) + 2, flags)) + payload)
    return writes


def reassemble_blob(writes: list[bytes]) -> tuple[str, bytes]:
    """Strictly validate and reassemble one declared blob stream."""
    if not writes:
        raise ValueError("empty write sequence")
    stream = bytearray()
    for expected_sequence, write in enumerate(writes):
        if len(write) < 3:
            raise ValueError("short segment")
        if write[0] != len(write) or write[0] > 244:
            raise ValueError("segment length mismatch")
        payload = write[2:]
        if not 1 <= len(payload) <= 242 or write[0] != len(payload) + 2:
            raise ValueError("payload length mismatch")
        if write[1] & 0x7F != expected_sequence:
            raise ValueError("non-contiguous sequence")
        if write[1] & 0x80 and expected_sequence != len(writes) - 1:
            raise ValueError("final flag before the last write")
        if expected_sequence == len(writes) - 1 and not write[1] & 0x80:
            raise ValueError("missing final flag")
        expected_offset = expected_sequence * 242
        if expected_offset != len(stream):
            raise ValueError("segment offset mismatch")
        stream.extend(payload)
    if len(stream) < 13:
        raise ValueError("truncated header or blob")
    tag_value, file_size, file_crc, header_crc = struct.unpack("<IIHH", stream[:12])
    if tag_value not in TAG_NAMES:
        raise ValueError("unknown blob tag")
    if not 1 <= file_size <= 4080:
        raise ValueError("declared file size outside the bound")
    if len(stream) != 12 + file_size:
        raise ValueError("truncated blob or trailing bytes")
    if crc16_kermit(stream[:10]) != header_crc:
        raise ValueError("header CRC mismatch")
    blob = bytes(stream[12:])
    if crc16_kermit(blob) != file_crc:
        raise ValueError("file CRC mismatch")
    return TAG_NAMES[tag_value], blob


class Installer:
    """The spec's closed -> ready -> CACR -> SRVC -> TLSK -> complete rules."""

    def __init__(self) -> None:
        self.state = "closed"

    def _abort(self) -> None:
        self.state = "aborted"

    def disconnect(self) -> None:
        """End the failed BLE session; only this permits a fresh CMD_INIT."""
        if self.state != "aborted":
            raise ValueError("disconnect is only an abort recovery boundary")
        self.state = "closed"

    def begin(self, reply: str) -> None:
        if self.state != "closed" or reply != "ACK_READY":
            self._abort()
            raise ValueError("CMD_INIT did not enter ready")
        self.state = "ready"

    def send(self, tag: str, blob: bytes) -> list[bytes]:
        if self.state == "closed":
            self._abort()
            raise ValueError("blob outside the required order")
        expected = {
            "ready": "CACR",
            "cacr_sent": "SRVC",
            "srvc_sent": "TLSK",
        }
        if self.state not in expected or tag != expected[self.state]:
            self._abort()
            raise ValueError("blob outside the required order")
        try:
            writes = segment_blob(tag, blob)
            received_tag, received_blob = reassemble_blob(writes)
            if (received_tag, received_blob) != (tag, blob):
                raise ValueError("blob round trip changed")
        except ValueError:
            self._abort()
            raise
        self.state = {
            "ready": "cacr_sent",
            "cacr_sent": "srvc_sent",
            "srvc_sent": "tlsk_sent",
        }[self.state]
        return writes

    def finish(self, reply: str) -> None:
        if self.state != "tlsk_sent" or reply != FINAL_STATUS:
            self._abort()
            raise ValueError("certificate installation did not complete")
        self.state = "complete"


def test_standard_crc_check_and_little_endian_wire_value():
    vector = DETAILS["test_vectors"]["crc_check"]
    result = crc16_kermit(vector["input_ascii"].encode("ascii"))
    assert result == int(vector["expected_uint16_hex"], 16) == 0x2189
    assert struct.pack("<H", result).hex() == vector["expected_wire_le_hex"]


def test_published_multichunk_vector_rebuilds_exactly():
    vector = DETAILS["test_vectors"]["multichunk"]
    blob = vector["blob_ascii"].encode("ascii") * vector["repeat"]
    assert len(blob) == vector["file_size"] == 312
    assert b"PRIVATE KEY" not in blob
    assert crc16_kermit(blob) == int(vector["file_crc_hex"], 16)

    header = build_header(vector["type_ascii"], blob)
    assert header.hex() == vector["expected_header_hex"]
    assert crc16_kermit(header[:10]) == int(vector["header_crc_hex"], 16)
    assert hashlib.sha256(header + blob).hexdigest() == vector["expected_stream_sha256"]

    writes = segment_blob(vector["type_ascii"], blob)
    assert len(writes) == len(vector["expected_writes"]) == 2
    for write, expected in zip(writes, vector["expected_writes"], strict=True):
        assert len(write) == write[0] == expected["len"]
        assert write[1] == int(expected["sequence_flags_hex"], 16)
        assert len(write[2:]) == expected["payload_bytes"]
        assert hashlib.sha256(write).hexdigest() == expected["sha256"]
        assert write.hex() == expected["hex"]
    assert reassemble_blob(writes) == (vector["type_ascii"], blob)


@pytest.mark.parametrize(
    ("file_size", "write_lengths", "flags"),
    [
        (229, [243], [0x80]),
        (230, [244], [0x80]),
        (231, [244, 3], [0x00, 0x81]),
        (4080, [244] * 16 + [222], list(range(16)) + [0x90]),
    ],
)
def test_framing_boundaries(file_size, write_lengths, flags):
    writes = segment_blob("SRVC", bytes((index % 251 for index in range(file_size))))
    assert [len(write) for write in writes] == write_lengths
    assert [write[1] for write in writes] == flags
    assert reassemble_blob(writes)[1] == bytes((index % 251 for index in range(file_size)))


def test_header_and_stream_corruption_are_rejected():
    blob = b"invented bytes, not a credential"
    writes = segment_blob("TLSK", blob)

    bad_header_crc = bytearray(writes[0])
    bad_header_crc[12] ^= 1
    with pytest.raises(ValueError, match="header CRC"):
        reassemble_blob([bytes(bad_header_crc)])

    bad_file = bytearray(writes[0])
    bad_file[-1] ^= 1
    with pytest.raises(ValueError, match="file CRC"):
        reassemble_blob([bytes(bad_file)])

    bad_size = bytearray(writes[0])
    bad_size[6] += 1
    with pytest.raises(ValueError, match="truncated blob or trailing bytes"):
        reassemble_blob([bytes(bad_size)])

    bad_tag = bytearray(writes[0])
    bad_tag[2:6] = b"BAD!"
    with pytest.raises(ValueError, match="unknown blob tag"):
        reassemble_blob([bytes(bad_tag)])
    with pytest.raises(ValueError, match="truncated header or blob"):
        reassemble_blob([b"\x03\x80x"])


def test_segment_envelope_and_order_corruption_are_rejected():
    writes = segment_blob("CACR", b"x" * 300)

    bad_length = bytearray(writes[0])
    bad_length[0] -= 1
    with pytest.raises(ValueError, match="segment length mismatch"):
        reassemble_blob([bytes(bad_length), writes[1]])

    bad_sequence = bytearray(writes[1])
    bad_sequence[1] = 0x82
    with pytest.raises(ValueError, match="non-contiguous sequence"):
        reassemble_blob([writes[0], bytes(bad_sequence)])

    early_final = bytearray(writes[0])
    early_final[1] |= 0x80
    with pytest.raises(ValueError, match="final flag before the last write"):
        reassemble_blob([bytes(early_final), writes[1]])

    missing_final = bytearray(writes[-1])
    missing_final[1] &= 0x7F
    with pytest.raises(ValueError, match="missing final flag"):
        reassemble_blob([writes[0], bytes(missing_final)])

    with pytest.raises(ValueError, match="non-contiguous sequence"):
        reassemble_blob(list(reversed(writes)))


def test_successful_state_order_and_final_status():
    blobs = {"CACR": b"owner root", "SRVC": b"server chain", "TLSK": b"server key"}
    premature = Installer()
    with pytest.raises(ValueError, match="required order"):
        premature.send("CACR", blobs["CACR"])
    assert premature.state == "aborted"

    installer = Installer()
    installer.begin("ACK_READY")
    for tag in ("CACR", "SRVC", "TLSK"):
        writes = installer.send(tag, blobs[tag])
        assert reassemble_blob(writes) == (tag, blobs[tag])
    assert installer.state == "tlsk_sent"
    installer.finish(FINAL_STATUS)
    assert installer.state == "complete"


@pytest.mark.parametrize("first_tag", ["SRVC", "TLSK"])
def test_out_of_order_first_blob_aborts(first_tag):
    installer = Installer()
    installer.begin("ACK_READY")
    with pytest.raises(ValueError, match="required order"):
        installer.send(first_tag, b"synthetic")
    assert installer.state == "aborted"
    with pytest.raises(ValueError, match="required order"):
        installer.send("CACR", b"synthetic")


def test_duplicate_blob_and_early_final_query_abort():
    installer = Installer()
    installer.begin("ACK_READY")
    installer.send("CACR", b"root")
    with pytest.raises(ValueError, match="required order"):
        installer.send("CACR", b"root again")

    installer = Installer()
    installer.begin("ACK_READY")
    with pytest.raises(ValueError, match="did not complete"):
        installer.finish(FINAL_STATUS)
    assert installer.state == "aborted"


def test_failure_requires_disconnect_before_fresh_attended_cmd_init():
    blobs = {"CACR": b"root", "SRVC": b"chain", "TLSK": b"key"}
    installer = Installer()
    installer.begin("ACK_READY")
    installer.send("CACR", blobs["CACR"])
    with pytest.raises(ValueError, match="required order"):
        installer.send("CACR", b"duplicate")
    assert installer.state == "aborted"

    with pytest.raises(ValueError, match="did not enter ready"):
        installer.begin("ACK_READY")
    assert installer.state == "aborted"

    installer.disconnect()
    assert installer.state == "closed"
    installer.begin("ACK_READY")
    for tag in ("CACR", "SRVC", "TLSK"):
        installer.send(tag, blobs[tag])
    installer.finish(FINAL_STATUS)
    assert installer.state == "complete"
    recovery = next(
        transition
        for transition in DETAILS["state_machine"]["transitions"]
        if transition["from"] == "aborted"
    )
    assert recovery["to"] == "closed"
    assert "Disconnect" in recovery["action"]
    assert "fresh attended" in recovery["action"]


@pytest.mark.parametrize(
    ("command_name", "verify_enabled"),
    [("disable_client_verification", 0), ("enable_client_verification", 1)],
)
def test_verification_toggle_bodies_and_docs_have_complete_params(command_name, verify_enabled):
    command = SPEC["commands"][command_name]
    assert command["body"] == command["example_body"]
    request = json.loads(command["body"])
    assert request["params"] == {
        "client_verify_enable": verify_enabled,
        "idleTime": 30,
        "pingInterval": 30,
    }
    docs = (ROOT / "docs/devices/elgato-key-light-air-mk2.md").read_text(encoding="utf-8")
    assert (
        f'"client_verify_enable":{verify_enabled},"idleTime":30,"pingInterval":30'
        in docs
    )


def test_bad_ready_or_final_status_is_not_tls_success():
    installer = Installer()
    with pytest.raises(ValueError, match="did not enter ready"):
        installer.begin("NAK")
    assert installer.state == "aborted"

    installer = Installer()
    installer.begin("ACK_READY")
    for tag in ("CACR", "SRVC", "TLSK"):
        installer.send(tag, b"synthetic " + tag.encode("ascii"))
    with pytest.raises(ValueError, match="did not complete"):
        installer.finish("ACK_SRVC_1_CACR_0_TLSK_1")
    assert installer.state == "aborted"


@pytest.mark.parametrize("blob", [b"", b"x" * 4081])
def test_empty_and_oversize_blobs_abort(blob):
    installer = Installer()
    installer.begin("ACK_READY")
    with pytest.raises(ValueError, match="per-blob bound"):
        installer.send("CACR", blob)
    assert installer.state == "aborted"


def test_safety_scope_advanced_surfaces_and_full_state_commands():
    device = SPEC["device"]
    assert device["integration"] == "identify_only"
    assert device["testing"]["status"] == "untested"
    assert device["model"] == "20LAM9901"
    matchers = {item["key"]: item for item in device["identification"]["mdns_txt_match"]}
    assert matchers["dt"]["value"] == "214"
    assert matchers["tls"]["match"] == "present"
    assert device["pairing"]["security_mode"] == "app_layer"
    assert device["pairing"]["bonding"] == "unknown"
    assert device["pairing"]["exclusivity"]["single_bond"] == "unknown"
    assert SPEC["websocket"]["connect"]["tls"]["verification"] == "standard"

    classic = yaml.safe_load(
        (ROOT / "device-specs/devices/elgato-key-light.yaml").read_text(encoding="utf-8")
    )
    classic_tls = next(
        item
        for item in classic["device"]["identification"]["mdns_txt_match"]
        if item["key"] == "tls"
    )
    assert classic_tls["match"] == "absent"
    assert all("issuance path is unresolved" not in item for item in classic["remaining_unknowns"])

    advanced_names = {
        "disable_client_verification",
        "enable_client_verification",
        "factory_reset",
        "firmware_prepare",
        "firmware_execute",
    }
    for name in advanced_names:
        command = SPEC["commands"][name]
        assert command["advanced"] is True
        assert command["generic_binding"] is False
        assert "attend" in command["advanced_reason"].lower()
    for command in SPEC["services"][0]["characteristics"][-1]["commands"].values():
        assert command["advanced"] is True
        assert "attend" in command["advanced_reason"].lower()

    bound = {
        binding
        for entity in SPEC["entities"]
        for binding in entity.get("commands", {}).values()
    }
    assert bound.isdisjoint(advanced_names | {"restart"})
    assert not SPEC["commands"]["restart"].get("advanced")
    assert SPEC["commands"]["restart"]["generic_binding"] is False
    assert DETAILS["advanced"] is True
    assert DETAILS["attended"] is True
    assert DETAILS["generic_binding"] is False
    assert DETAILS["live_tls_acceptance"] == "unverified"
    assert SPEC["features"][0]["dfu"]["image"]["signing"] == "unknown"

    for name, command in SPEC["commands"].items():
        body = json.loads(command["example_body"])
        assert isinstance(body["id"], str), name
        assert body["jsonrpc"] == "2.0"
        assert body["method"] == command["action"]
    for name in ("turn_on", "turn_off", "set_brightness", "set_color_temperature"):
        command = SPEC["commands"][name]
        body = json.loads(command["example_body"])
        params = body["params"]
        assert params["numberOfLights"] == 1
        assert set(params["lights"][0]) == {"on", "brightness", "temperature"}
        for parameter_name in command["parameters"]:
            assert isinstance(parameter_name, str)
            assert "{" + parameter_name + "}" in command["body"]


def test_spec_declares_no_vendor_signing_material_or_overbroad_control_claim():
    text = (ROOT / "device-specs/devices/elgato-key-light-air-mk2.yaml").read_text(
        encoding="utf-8"
    )
    assert "-----BEGIN" not in text
    assert "intermediate.key.pem" not in text
    assert "100 ms spacing" not in text
    assert "time.sleep" not in text
    assert DETAILS["transfer_order"] == ["CACR", "SRVC", "TLSK"]
    assert DETAILS["limits"]["max_blob_bytes"] == 4080
    assert DETAILS["framing"]["payload_chunk_bytes"] == 242
    assert SPEC["remaining_unknowns"]


def test_onboarding_labels_and_field_names_are_snake_case_roles():
    """Labels are this project's role names, not the vendor's identifiers;
    only on-wire ASCII (CMD_INIT, ACK_READY, ...) stays upper case."""
    onboarding = SPEC["protocol_details"]["wifi_onboarding"]
    for code, label in onboarding["state_values"].items():
        if code == "notes":
            continue
        head = label.split(" ", 1)[0]
        if code < 100:
            assert head == head.lower(), label
            assert head.replace("_", "").isalpha(), label
    names = [f["name"] for f in onboarding["scan_results"]["entry_layout"]]
    names += [f["name"] for f in SPEC["protocol_details"]["certificate_install"]["header"]["fields"]]
    for name in names:
        assert name == name.lower(), name
