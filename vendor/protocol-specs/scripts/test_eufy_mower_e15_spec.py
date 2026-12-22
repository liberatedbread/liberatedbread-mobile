"""Independent offline proofs for the bounded eufy E15/T2880 LAN spec.

Only PyYAML and cryptography's AES-GCM primitive are external dependencies. No
TinyTuya, Home Assistant integration or repository protocol implementation is
imported. The parsers below are transcribed from the YAML, not from client code.
"""

from __future__ import annotations

import base64
import binascii
import json
import struct
from dataclasses import dataclass
from pathlib import Path

import pytest
import yaml
from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load(
    (ROOT / "device-specs" / "devices" / "eufy-mower-e15.yaml").read_text(
        encoding="utf-8"
    )
)
DETAILS = SPEC["protocol_details"]
TUYA = DETAILS["tuya35_lan"]
VECTOR = TUYA["synthetic_dock_vector"]


class MalformedPayload(ValueError):
    pass


def encode_tuya35_frame(
    key: bytes, iv: bytes, sequence: int, command: int, plaintext: bytes
) -> bytes:
    """Transcribe protocol_details.tuya35_lan.framing without a Tuya library."""
    assert len(key) == 16
    assert len(iv) == 12
    header = struct.pack(">IHIII", 0x6699, 0, sequence, command, len(plaintext) + 28)
    return header + iv + AESGCM(key).encrypt(iv, plaintext, header[4:18]) + bytes.fromhex(
        "00009966"
    )


def decode_tuya35_frame(key: bytes, frame: bytes) -> tuple[int, int, bytes]:
    if len(frame) < 50:
        raise ValueError("truncated 0x6699 frame")
    prefix, unknown, sequence, command, length = struct.unpack(">IHIII", frame[:18])
    if prefix != 0x6699 or unknown != 0:
        raise ValueError("invalid 0x6699 header")
    if length != len(frame) - 22 or length < 28:
        raise ValueError("invalid 0x6699 length")
    if frame[-4:] != bytes.fromhex("00009966"):
        raise ValueError("invalid 0x6699 suffix")
    plaintext = AESGCM(key).decrypt(frame[18:30], frame[30:-4], frame[4:18])
    return sequence, command, plaintext


def strict_base64(value: str) -> bytes:
    if not isinstance(value, str):
        raise MalformedPayload("Base64 value must be a string")
    try:
        return base64.b64decode(value, validate=True)
    except (binascii.Error, ValueError, TypeError) as error:
        raise MalformedPayload("invalid Base64") from error


def read_varint(data: bytes, position: int) -> tuple[int, int]:
    value = 0
    for index in range(10):
        if position >= len(data):
            raise MalformedPayload("truncated varint")
        byte = data[position]
        position += 1
        if index == 9 and byte > 0x01:
            raise MalformedPayload("uint64 varint overflow")
        value |= (byte & 0x7F) << (7 * index)
        if not byte & 0x80:
            return value, position
    raise MalformedPayload("varint exceeds ten bytes")


def decode_varint_message(data: bytes) -> dict[int, int]:
    if data in (b"", b"\x00"):
        return {}
    fields: dict[int, int] = {}
    position = 0
    while position < len(data):
        tag, position = read_varint(data, position)
        field_number, wire_type = tag >> 3, tag & 0x07
        if not 1 <= field_number <= 536_870_911:
            raise MalformedPayload("invalid field number")
        if wire_type != 0:
            raise MalformedPayload("non-varint wire type")
        if field_number in fields:
            raise MalformedPayload("repeated field")
        fields[field_number], position = read_varint(data, position)
    return fields


@dataclass(frozen=True)
class Mission:
    mission: int = 0
    phase: int = 0
    state: int = 0
    power_mode: int = 0
    error: bool = False
    saving_data: bool = False
    explicit_default: bool = False


def decode_dp107(value: str) -> Mission:
    raw = strict_base64(value)
    explicit_default = raw in (b"", b"\x00")
    fields = decode_varint_message(raw)
    return Mission(
        mission=fields.get(1, 0),
        phase=fields.get(2, 0),
        state=fields.get(3, 0),
        power_mode=fields.get(4, 0),
        error=bool(fields.get(5, 0)),
        saving_data=bool(fields.get(6, 0)),
        explicit_default=explicit_default,
    )


def decode_dp108(value: str) -> dict[str, int | bool]:
    fields = decode_varint_message(strict_base64(value))
    contact = fields.get(2, 0)
    if contact not in (0, 1):
        raise MalformedPayload("invalid charger contact")
    return {
        "charge_state": fields.get(1, 0),
        "charger_connected": bool(contact),
    }


DP107 = DETAILS["raw_dp_parser"]["dp107"]
MISSION_NAMES = {int(number): name for number, name in DP107["missions"]["values"].items()}
MOWING_MISSIONS = set(DP107["missions"]["mowing_values"])


def mission_name(mission: Mission) -> str:
    return MISSION_NAMES.get(mission.mission, "other")


def derive_activity(mission: Mission | None, charger_connected: bool | None) -> str | None:
    """Transcribe raw_dp_parser.activity_derivation, preserving ambiguity."""
    if mission is not None:
        if mission.error:
            return "error"
        if mission.mission in MOWING_MISSIONS:
            if mission.state == 2:
                return "paused"
            if mission.state in (0, 1):
                return "mowing"
            if mission.state in (3, 4):
                return "docked" if charger_connected is True else None
        if mission.mission == 1 and mission.state != 2:
            return "docked" if charger_connected is True else "returning"
        if (
            mission.mission == 0
            and (mission.phase == 5 or mission.saving_data)
            and charger_connected is not True
        ):
            return None
        if mission.mission == 0:
            if charger_connected is True:
                return "docked"
            if charger_connected is False and mission.explicit_default:
                return "idle"
            return None
    return "docked" if charger_connected is True else None


class ActivityReducer:
    """Stateful idle-settle and charger rules from raw_dp_parser."""

    def __init__(self) -> None:
        self.mission: Mission | None = None
        self.charger_connected: bool | None = None
        self.activity: str | None = None
        self.idle_deadline: float | None = None

    def handle_dp107(self, value: str, now: float) -> None:
        mission = decode_dp107(value)
        self.mission = mission
        if mission.mission in MOWING_MISSIONS or mission.mission == 1:
            self.charger_connected = False
        self._update_activity(now)

    def handle_dp108(self, value: str, now: float) -> None:
        charger = decode_dp108(value)
        self.charger_connected = charger["charger_connected"]
        self._update_activity(now)

    def _update_activity(self, now: float) -> None:
        candidate = derive_activity(self.mission, self.charger_connected)
        if candidate == "idle" and self.activity in {"mowing", "paused"}:
            if self.idle_deadline is None:
                self.idle_deadline = now + 15
            return
        if candidate is not None:
            self.idle_deadline = None
            self.activity = candidate

    def settle(self, now: float) -> None:
        if self.idle_deadline is None or now < self.idle_deadline:
            return
        self.idle_deadline = None
        if derive_activity(self.mission, self.charger_connected) == "idle":
            self.activity = "idle"


def b64_hex(value: str) -> str:
    return base64.b64encode(bytes.fromhex(value)).decode("ascii")


def test_dock_vector_reproduces_expected_frame_exactly() -> None:
    key = VECTOR["local_key_ascii"].encode("latin-1")
    iv = VECTOR["iv_ascii"].encode("latin-1")
    body = VECTOR["plaintext_json"].encode("utf-8")
    plaintext = b"3.5" + bytes(12) + body
    assert TUYA["plaintext"]["control_version_header"]["hex"] == (b"3.5" + bytes(12)).hex()
    assert plaintext.hex() == VECTOR["plaintext_hex"]
    assert json.loads(body) == {
        "protocol": 5,
        "t": VECTOR["timestamp"],
        "data": {"dps": VECTOR["dps"]},
    }
    frame = encode_tuya35_frame(key, iv, VECTOR["sequence"], 13, plaintext)
    assert frame.hex() == VECTOR["tuya35_dock_expected_hex"]
    assert len(frame) == 121
    assert struct.unpack(">IHIII", frame[:18]) == (0x6699, 0, 42, 13, 99)


def test_dock_vector_independently_decrypts_and_rejects_tampering() -> None:
    key = VECTOR["local_key_ascii"].encode("latin-1")
    frame = bytes.fromhex(VECTOR["tuya35_dock_expected_hex"])
    sequence, command, plaintext = decode_tuya35_frame(key, frame)
    assert (sequence, command) == (42, 13)
    assert plaintext[:15] == b"3.5" + bytes(12)
    document = json.loads(plaintext[15:])
    assert document["protocol"] == 5
    assert document["data"]["dps"] == {"1": False}

    tampered = bytearray(frame)
    tampered[35] ^= 1
    with pytest.raises(InvalidTag):
        decode_tuya35_frame(key, bytes(tampered))


def test_only_required_synthetic_raw_dp_vectors_decode() -> None:
    vectors = DETAILS["raw_dp_parser"]["synthetic_vectors"]
    assert {(row["dp"], row["base64"]) for row in vectors} == {
        (107, "CAIYAQ=="),
        (108, "CAIQAQ=="),
        (107, "EAUYAQ=="),
    }
    mowing = decode_dp107(vectors[0]["base64"])
    assert strict_base64(vectors[0]["base64"]).hex() == vectors[0]["decoded_hex"]
    assert mowing == Mission(mission=2, state=1)
    assert mission_name(mowing) == "whole_lawn"
    assert derive_activity(mowing, None) == "mowing"

    charger = decode_dp108(vectors[1]["base64"])
    assert charger == {"charge_state": 2, "charger_connected": True}

    saving = decode_dp107(vectors[2]["base64"])
    assert saving == Mission(phase=5, state=1)
    assert derive_activity(saving, False) is None


def test_explicit_empty_mission_is_not_an_absent_mission() -> None:
    explicit_empty = decode_dp107("AA==")
    assert explicit_empty == Mission(explicit_default=True)
    assert decode_dp107("").explicit_default is True
    assert derive_activity(explicit_empty, False) == "idle"
    assert derive_activity(explicit_empty, True) == "docked"
    assert derive_activity(None, False) is None
    assert derive_activity(None, None) is None
    assert derive_activity(None, True) == "docked"
    assert derive_activity(Mission(mission=99), False) is None


def test_non_default_zero_mission_payloads_remain_unknown() -> None:
    rows = DETAILS["raw_dp_parser"]["non_default_idle_vectors"]
    assert {row["base64"] for row in rows} == {"GAE=", "CAA="}
    for row in rows:
        mission = decode_dp107(row["base64"])
        assert strict_base64(row["base64"]).hex() == row["decoded_hex"]
        assert mission.mission == row["expected"]["mission"]
        assert mission.state == row["expected"]["state"]
        assert mission.explicit_default is False
        assert derive_activity(mission, False) is None
        assert derive_activity(mission, True) == "docked"

    reducer = ActivityReducer()
    reducer.handle_dp107("CAIYAQ==", 0)
    reducer.handle_dp107("GAE=", 1)
    assert reducer.activity == "mowing"
    assert reducer.idle_deadline is None


def test_activity_preserves_transition_ambiguity() -> None:
    assert derive_activity(Mission(mission=2, state=4), False) is None
    assert derive_activity(Mission(mission=2, state=4), True) == "docked"
    assert derive_activity(Mission(mission=1, state=1), False) == "returning"
    assert derive_activity(Mission(mission=1, state=1), True) == "docked"
    assert derive_activity(Mission(saving_data=True), False) is None
    assert derive_activity(Mission(mission=2, state=1, error=True), False) == "error"


def test_idle_settle_preserves_paused_and_rechecks_at_deadline() -> None:
    rules = DETAILS["raw_dp_parser"]["activity_derivation"]["idle_settle"]
    assert rules["seconds"] == 15
    assert rules["applies_to_previous_activities"] == ["mowing", "paused"]
    reducer = ActivityReducer()
    reducer.handle_dp107("CAIYAg==", 0)
    assert reducer.activity == "paused"

    reducer.handle_dp107("AA==", 100)
    assert reducer.activity == "paused"
    assert reducer.idle_deadline == 115
    reducer.handle_dp107("AA==", 105)
    assert reducer.idle_deadline == 115, "repeated default must not extend the deadline"

    with pytest.raises(MalformedPayload):
        reducer.handle_dp107("not base64!", 106)
    assert reducer.activity == "paused"
    assert reducer.idle_deadline == 115

    reducer.settle(114.999)
    assert reducer.activity == "paused"
    assert reducer.idle_deadline == 115
    reducer.settle(115)
    assert reducer.activity == "idle"
    assert reducer.idle_deadline is None


def test_recharge_invalidates_stale_contact_and_cancels_idle() -> None:
    reducer = ActivityReducer()
    reducer.handle_dp108("CAIQAQ==", 0)
    assert reducer.activity == "docked"
    assert reducer.charger_connected is True

    reducer.handle_dp107("CAIYAQ==", 1)
    assert reducer.activity == "mowing"
    assert reducer.charger_connected is False
    reducer.handle_dp107("AA==", 2)
    assert reducer.activity == "mowing"
    assert reducer.idle_deadline == 17

    reducer.handle_dp107("CAE=", 5)
    assert reducer.charger_connected is False
    assert reducer.activity == "returning"
    assert reducer.activity != "docked"
    assert reducer.idle_deadline is None
    reducer.settle(17)
    assert reducer.activity == "returning"

    reducer.handle_dp108("CAIQAQ==", 18)
    assert reducer.activity == "docked"


def test_retained_empty_then_recharge_sequence_has_no_transient_idle() -> None:
    regression = DETAILS["raw_dp_parser"]["activity_derivation"]["idle_settle"][
        "regression_sequence"
    ]
    times = [0, 1, 2, 3, 6, 7, 8, 9, 10, 11, 12]
    reducer = ActivityReducer()
    initial = regression["initial"]
    reducer.handle_dp108(initial["base64"], -1)
    assert reducer.activity == initial["expected_activity"]
    seen = [reducer.activity]

    for now, step in zip(times, regression["steps"], strict=True):
        if step["dp"] == 107:
            reducer.handle_dp107(step["base64"], now)
        else:
            reducer.handle_dp108(step["base64"], now)
        seen.append(reducer.activity)
        assert reducer.activity == step["expected_activity"]
        if "charger_connected" in step:
            assert reducer.charger_connected == step["charger_connected"]
        if "idle_pending" in step:
            assert (reducer.idle_deadline is not None) == step["idle_pending"]
        assert reducer.activity != regression["forbidden_transient_activity"]

    assert seen[4] == "mowing", "AA== must leave mowing pending, not publish idle"
    assert seen[5] == "returning", "recharge must cancel the pending idle"
    assert regression["forbidden_transient_activity"] not in seen
    assert seen[-1] == "docked"


@pytest.mark.parametrize(
    "value",
    ["not base64!", "CAIYAQ==\n", "CAIYAQ", "CAIYAQ-_", "!!!!", 107],
)
def test_strict_base64_rejects_malformed_input(value) -> None:
    with pytest.raises(MalformedPayload):
        strict_base64(value)


def test_documented_malformed_vectors_are_rejected() -> None:
    rows = DETAILS["raw_dp_parser"]["malformed_vectors"]
    assert {row["name"] for row in rows} == {
        "invalid_base64",
        "truncated_varint",
        "non_varint_wire_type",
        "repeated_field",
        "varint_over_ten_bytes",
        "uint64_overflow",
        "field_zero_not_default",
        "invalid_charger_contact",
    }
    for row in rows:
        if "decoded_hex" not in row:
            with pytest.raises(MalformedPayload):
                strict_base64(row["input"])
            continue
        raw = bytes.fromhex(row["decoded_hex"])
        if row.get("dp") == 108:
            with pytest.raises(MalformedPayload):
                decode_dp108(b64_hex(row["decoded_hex"]))
        else:
            with pytest.raises(MalformedPayload):
                decode_varint_message(raw)


@pytest.mark.parametrize("wire_type", range(1, 8))
def test_every_non_varint_wire_type_is_rejected(wire_type: int) -> None:
    with pytest.raises(MalformedPayload):
        decode_varint_message(bytes([(1 << 3) | wire_type, 0]))


def test_varint_boundaries_and_unknown_fields() -> None:
    maximum = b"\x08" + (b"\xff" * 9) + b"\x01"
    assert decode_varint_message(maximum) == {1: 2**64 - 1}
    assert decode_varint_message(b"\x08\x96\x01") == {1: 150}
    assert decode_varint_message(b"\x98\x06\x01") == {99: 1}
    with pytest.raises(MalformedPayload, match="repeated"):
        decode_varint_message(b"\x98\x06\x01\x98\x06\x02")


def select_start(activity: str | None) -> str:
    if activity is None:
        raise ValueError("unknown activity")
    return "resume" if activity == "paused" else "start"


def checked_write(
    name: str,
    *,
    activity: str | None,
    map_progress: int,
    control_enabled: bool = False,
    stale: bool = False,
) -> dict[str, bool]:
    if not control_enabled or stale:
        raise ValueError("control unavailable")
    if name == "start" and activity == "paused":
        name = "resume"
    if name in {"start", "resume", "dock"} and 0 < map_progress < 100:
        raise ValueError("map save active")
    if name == "pause" and activity != "mowing":
        raise ValueError("pause requires mowing")
    if name == "resume" and activity != "paused":
        raise ValueError("resume requires paused")
    if name in {"start", "dock"} and activity is None:
        raise ValueError("known activity required")
    return COMMANDS[name]["dp_write"]


COMMANDS = DETAILS["control_surface"]["commands"]


def test_scope_is_original_e15_with_manual_identity_and_no_generic_entities() -> None:
    device = SPEC["device"]
    assert device["integration"] == "identify_only"
    assert device["testing"]["status"] == "untested"
    assert device["protocol"] == "wifi"
    assert device["transport"] == "tcp"
    assert {variant["model"] for variant in device["variants"]} == {
        "E15 / E15 Solo (T2880)",
        "E15 / E15 Solo (T2880B)",
    }
    assert "entities" not in SPEC
    assert "commands" not in SPEC
    assert device["discovery"]["static_ip_required"] is True
    assert "methods" not in device["discovery"]
    assert device["setup"]["credentials"]["wifi_passphrase_protection"] == "unknown"
    assert device["setup"]["methods"][0]["type"] == "cloud_account"
    limitations = DETAILS["consumer_limitations"]
    assert limitations["generic_entities"] is False
    assert limitations["generic_commands"] is False
    assert limitations["observe_only_default"] is True
    assert limitations["required_handler"]["exact_models"] == ["T2880", "T2880B"]


def test_session_framing_and_reconnect_contract() -> None:
    assert TUYA["connection"]["port"] == 6668
    assert TUYA["connection"]["protocol_version"] == "3.5"
    assert TUYA["connection"]["local_key"]["length_characters"] == 16
    assert TUYA["message_ids"]["control"]["decimal"] == 13
    assert TUYA["message_ids"]["control"]["hex"] == "0x0D"
    assert TUYA["message_ids"]["status_push"]["decimal"] == 8
    assert TUYA["message_ids"]["updatedps"]["requested_dps"] == [107, 108]
    policy = TUYA["session_policy"]
    assert policy["persistent_sessions"] == 1
    assert policy["heartbeat_interval_seconds"] == 10
    assert policy["status_interval_seconds"] == 60
    assert policy["write_queue"]["serialized_on_session_thread"] is True
    assert policy["write_queue"]["fail_pending_on_disconnect"] is True
    assert policy["write_queue"]["replay_after_reconnect"] is False
    assert policy["reconnect"]["stale_after_seconds"] == 90
    assert policy["actuation_retries"] == 0
    assert TUYA["session_negotiation"]["required_before_status"] is True


def test_exact_command_set_advanced_flags_and_no_dp3() -> None:
    assert set(COMMANDS) == {"start", "pause", "resume", "dock"}
    assert COMMANDS["start"]["dp_write"] == {"1": True}
    assert COMMANDS["pause"]["dp_write"] == {"2": True}
    assert COMMANDS["resume"]["dp_write"] == {"2": False}
    assert COMMANDS["dock"]["dp_write"] == {"1": False}
    for name in ("start", "resume", "dock"):
        command = COMMANDS[name]
        assert command["advanced"] is True
        assert command["attended"] is True
        assert command["advanced_reason"]
        assert {
            "clear_lawn",
            "direct_observation",
            "physical_stop_access",
        } <= set(command["guards"])
    assert COMMANDS["pause"]["advanced"] is False
    assert COMMANDS["pause"]["ordinary_safety_control"] is True
    assert COMMANDS["pause"]["required_activity"] == "mowing"
    assert COMMANDS["dock"]["not_stop_in_place"] is True
    assert all("3" not in command["dp_write"] for command in COMMANDS.values())
    common = DETAILS["control_surface"]["common_requirements"]
    assert common["subsequent_dp_confirmation_required"] is True
    assert common["socket_write_is_actuation_proof"] is False
    assert common["automatic_actuation_retries"] == 0


def test_observe_only_default_and_command_guards() -> None:
    assert DETAILS["control_surface"]["default_mode"] == "observe_only"
    for name in COMMANDS:
        with pytest.raises(ValueError, match="control unavailable"):
            checked_write(name, activity="mowing" if name == "pause" else "paused", map_progress=0)
        with pytest.raises(ValueError, match="control unavailable"):
            checked_write(
                name,
                activity="mowing" if name == "pause" else "paused",
                map_progress=0,
                control_enabled=True,
                stale=True,
            )
    assert checked_write("pause", activity="mowing", map_progress=50, control_enabled=True) == {
        "2": True
    }
    for activity in (None, "docked", "paused"):
        with pytest.raises(ValueError, match="pause requires mowing"):
            checked_write("pause", activity=activity, map_progress=0, control_enabled=True)


@pytest.mark.parametrize("name", ["start", "resume", "dock"])
@pytest.mark.parametrize("progress", [1, 50, 99])
def test_map_save_guard_refuses_movement_commands(name: str, progress: int) -> None:
    activity = "paused" if name == "resume" else "docked"
    with pytest.raises(ValueError, match="map save active"):
        checked_write(name, activity=activity, map_progress=progress, control_enabled=True)


@pytest.mark.parametrize("name", ["start", "resume", "dock"])
def test_map_save_guard_boundaries(name: str) -> None:
    activity = "paused" if name == "resume" else "docked"
    for progress in (0, 100):
        assert checked_write(
            name, activity=activity, map_progress=progress, control_enabled=True
        ) == COMMANDS[name]["dp_write"]


def test_paused_start_selects_resume_not_dp1() -> None:
    assert select_start("paused") == "resume"
    assert COMMANDS[select_start("paused")]["dp_write"] == {"2": False}
    direct = checked_write("start", activity="paused", map_progress=0, control_enabled=True)
    assert direct == {"2": False}
    assert direct != {"1": True}
    assert select_start("docked") == "start"
    with pytest.raises(ValueError, match="unknown activity"):
        select_start(None)
    with pytest.raises(ValueError, match="known activity required"):
        checked_write("start", activity=None, map_progress=0, control_enabled=True)
    with pytest.raises(ValueError, match="resume requires paused"):
        checked_write("resume", activity="mowing", map_progress=0, control_enabled=True)


def test_dp_registry_ranges_access_and_optional_writes() -> None:
    rows = {row["dp"]: row for row in DETAILS["data_points"]["table"]}
    assert set(rows) == {1, 2, 8, 26, 47, 101, 107, 108, 109, 110, 118, 125, 126, 132, 134, 141}
    for dp in (8, 26, 109, 118):
        assert (rows[dp]["min"], rows[dp]["max"], rows[dp]["unit"]) == (0, 100, "%")
    assert (rows[110]["min"], rows[110]["max"], rows[110]["step"], rows[110]["unit"]) == (
        25,
        75,
        5,
        "mm",
    )
    for dp in (125, 126):
        assert rows[dp]["unit"] == "min"
        assert rows[dp]["min"] == 0
    for dp in (107, 108):
        assert rows[dp]["access"] == "pushed_only"
    for dp in (26, 110, 132, 141):
        assert rows[dp]["access"] == "ro"
    assert {row["dp"] for row in DETAILS["control_surface"]["optional_writes_deferred"]} == {
        26,
        110,
        132,
        141,
    }
    assert DETAILS["data_points"]["forbidden"][0]["dp"] == 3
    assert "stop_in_place" in DETAILS["data_points"]["forbidden"][1]["operation"]


def test_cloud_and_repairing_boundaries_are_explicit() -> None:
    assert SPEC["cloud"]["required"] is False
    failure = SPEC["cloud"]["failure_mode"].lower()
    assert "already-keyed" in failure
    assert "prevents new" in failure
    pairing = SPEC["device"]["pairing"]
    assert pairing["exclusivity"]["single_connection"] is True
    assert pairing["unpair"]["requires_factory_reset"] is True
    setup = SPEC["device"]["setup"]
    assert setup["rejoin"]["requires_factory_reset"] is False
    assert setup["factory_reset"]["procedures"][0]["verified"] is False
    assert setup["factory_reset"]["procedures"][0]["basis"]
    helper_links = [entry for entry in SPEC["helpful_urls"] if "get-local-key.sh" in entry["title"]]
    assert len(helper_links) == 1
    assert helper_links[0]["url"].startswith("https://github.com/")
    manual = next(entry for entry in SPEC["helpful_urls"] if entry.get("kind") == "manual")
    assert "E15/E15 Solo" in manual["title"]
    assert manual["url"].endswith("000024835.pdf")
