"""Independent offline proof for the bounded QuietCool V1/V2 BLE spec.

Protocol operations below use only the Python standard library and are
transcribed from the YAML. PyYAML reads the document and pytest runs the
checks; no repository helper, public integration, BLE stack or fan is used.
"""

from __future__ import annotations

import json
import math
from pathlib import Path

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = REPO_ROOT / "device-specs" / "devices" / "quietcool-smart-attic-fan.yaml"
SERVICE_UUID = "000000ff-0000-1000-8000-00805f9b34fb"
CHARACTERISTIC_UUID = "0000ff01-0000-1000-8000-00805f9b34fb"


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def details(spec) -> dict:
    return spec["protocol_details"]


@pytest.fixture(scope="module")
def vectors(details) -> dict:
    return details["test_vectors"]


@pytest.fixture(scope="module")
def commands(spec) -> dict[str, dict]:
    return {
        name: command
        for service in spec["services"]
        for characteristic in service.get("characteristics", [])
        for name, command in characteristic.get("commands", {}).items()
    }


def match_method(candidate: dict, method: dict) -> bool:
    """Transcription of device.discovery.methods for the declared matchers."""
    ble = method["ble"]
    local_name = candidate.get("local_name")
    name_matcher = ble.get("local_name")
    if name_matcher and local_name is not None:
        needle = name_matcher["value"]
        kind = name_matcher.get("match", "prefix")
        if kind == "prefix" and local_name.startswith(needle):
            return True
        if kind == "exact" and local_name == needle:
            return True

    advertised = set(candidate.get("service_uuids") or [])
    if advertised.intersection(ble.get("service_uuids") or []):
        return True

    manufacturer = ble.get("manufacturer_data")
    if manufacturer:
        payloads = candidate.get("manufacturer_data") or {}
        payload_hex = payloads.get(manufacturer["company_id"])
        if payload_hex is None:
            return False
        payload = bytes.fromhex(payload_hex)
        pattern = bytes.fromhex(manufacturer["pattern"])
        kind = manufacturer.get("match", "prefix")
        if kind == "prefix":
            return payload.startswith(pattern)
        if kind == "exact":
            return payload == pattern
        raise AssertionError(f"unsupported test matcher {kind}")
    return False


def matches_quietcool(candidate: dict, methods: list[dict]) -> bool:
    return any(match_method(candidate, method) for method in methods)


def test_discovery_vectors_include_named_collision_negatives(spec, vectors):
    methods = spec["device"]["discovery"]["methods"]
    assert len(methods) == 2
    for vector in vectors["discovery"]:
        assert matches_quietcool(vector["candidate"], methods) is vector["expected"], (
            vector["name"]
        )

    by_name = {vector["name"]: vector for vector in vectors["discovery"]}
    positive = by_name["named_controller_with_shared_uuids"]
    assert positive["expected"] is True
    assert matches_quietcool(positive["candidate"], methods) is True
    assert by_name["looi_shared_service_collision"]["expected"] is False
    assert by_name["spider_farmer_shared_service_collision"]["expected"] is False
    for name in (
        "looi_shared_service_collision",
        "spider_farmer_shared_service_collision",
        "service_alone",
        "ff01_alone",
    ):
        assert not matches_quietcool(by_name[name]["candidate"], methods)


def test_shared_uuids_are_not_identity_matchers(spec):
    identification = spec["device"]["identification"]
    assert "service_uuids" not in identification
    assert "manufacturer_data" not in identification
    for method in spec["device"]["discovery"]["methods"]:
        assert "service_uuids" not in method["ble"]

    manufacturer_method = spec["device"]["discovery"]["methods"][1]["ble"][
        "manufacturer_data"
    ]
    assert manufacturer_method["company_id"] == 0x6133
    assert bytes.fromhex(manufacturer_method["pattern"]) == b"tticfan"
    assert spec["services"][0]["uuid"] == SERVICE_UUID
    assert spec["services"][0]["characteristics"][0]["uuid"] == CHARACTERISTIC_UUID


class JsonReassembler:
    """Transcription of protocol_details.transport.receive_rules."""

    def __init__(self, maximum: int = 1024):
        self.maximum = maximum
        self.buffer = bytearray()
        self.awaiting_object = False
        self.decoder = json.JSONDecoder(parse_constant=self.reject_constant)

    @staticmethod
    def reject_constant(value: str) -> None:
        raise ValueError(f"non-JSON numeric constant {value}")

    def reject(self, message: str) -> None:
        self.buffer.clear()
        self.awaiting_object = False
        raise ValueError(message)

    def feed(self, data: bytes, *, final: bool = False) -> list[dict]:
        self.buffer.extend(data)
        if len(self.buffer) > self.maximum:
            self.reject("receive buffer overflow")
        messages = []
        while self.buffer or self.awaiting_object:
            if self.awaiting_object:
                if not self.buffer:
                    if final:
                        self.reject("QQ prefix without JSON")
                    break
                if self.buffer[0] != ord("{"):
                    self.reject("QQ prefix is not followed by an object")
                self.awaiting_object = False

            self.buffer = bytearray(bytes(self.buffer).lstrip(b" \t\r\n"))
            if not self.buffer:
                break
            if self.buffer.startswith(b"Q"):
                if len(self.buffer) == 1:
                    if final:
                        self.reject("truncated QQ prefix")
                    break
                if not self.buffer.startswith(b"QQ"):
                    self.reject("invalid response prefix")
                del self.buffer[:2]
                self.awaiting_object = True
                continue
            if self.buffer[0] != ord("{"):
                self.reject("response is not a JSON object")
            try:
                text = bytes(self.buffer).decode("utf-8")
            except UnicodeDecodeError as error:
                if final:
                    self.reject("invalid or truncated UTF-8")
                    raise AssertionError from error
                break
            try:
                value, end = self.decoder.raw_decode(text)
            except json.JSONDecodeError as error:
                if final:
                    self.reject("malformed or incomplete JSON")
                    raise AssertionError from error
                break
            if not isinstance(value, dict):
                self.reject("response JSON is not an object")
            messages.append(value)
            self.buffer = bytearray(text[end:].encode("utf-8"))
        return messages


def decode_chunks(chunks: list[bytes]) -> list[dict]:
    decoder = JsonReassembler()
    messages = []
    for chunk in chunks:
        messages.extend(decoder.feed(chunk))
    messages.extend(decoder.feed(b"", final=True))
    return messages


def test_fragmentation_and_coalescing_vectors(vectors):
    for vector in vectors["fragmentation"]:
        chunks = [chunk.encode("utf-8") for chunk in vector["chunks"]]
        assert decode_chunks(chunks) == vector["expected"], vector["name"]


def test_every_byte_boundary_including_utf8(vectors):
    for vector in vectors["fragmentation"]:
        raw = "".join(vector["chunks"]).encode("utf-8")
        assert decode_chunks([bytes([byte]) for byte in raw]) == vector["expected"], (
            vector["name"]
        )

    raw = '{"Name":"Attic ☀","Model":"TEST-MODEL"}'.encode()
    assert decode_chunks([bytes([byte]) for byte in raw]) == [
        {"Name": "Attic ☀", "Model": "TEST-MODEL"}
    ]


def test_incomplete_json_can_finish_but_final_input_is_strict(vectors):
    decoder = JsonReassembler()
    assert decoder.feed(b'{"A":1') == []
    assert decoder.feed(b"}", final=True) == [{"A": 1}]

    for raw in vectors["invalid_json"]:
        with pytest.raises(ValueError):
            decode_chunks([raw.encode("utf-8")])


def test_truncated_or_repeated_qq_is_fragmentation_independent(vectors):
    for raw in (b"QQ", b"QQQQ{}", b'{"A":1}QQ'):
        assert raw.decode("ascii") in vectors["invalid_json"]
        with pytest.raises(ValueError):
            decode_chunks([raw])
        for split in range(len(raw) + 1):
            with pytest.raises(ValueError):
                decode_chunks([raw[:split], raw[split:]])
        with pytest.raises(ValueError):
            decode_chunks([bytes([byte]) for byte in raw])


def test_invalid_utf8_nonfinite_json_and_overflow_fail_closed():
    with pytest.raises(ValueError):
        decode_chunks([b'{"Name":"\xff"}'])
    with pytest.raises(ValueError):
        decode_chunks([b'{"T":NaN}'])
    decoder = JsonReassembler(maximum=16)
    with pytest.raises(ValueError):
        decoder.feed(b'{"Name":"too long for this bound"}')
    assert decoder.buffer == bytearray()


def test_transport_publishes_the_bounds(details):
    transport = details["transport"]
    assert transport["max_receive_buffer_bytes"] == 1024
    assert transport["response_timeout_seconds"] == 10
    assert transport["subscribe_before_write"] is True
    assert transport["write_with_response"] is True


def parse_login(raw: str) -> dict:
    messages = decode_chunks([raw.encode("utf-8")])
    if len(messages) != 1:
        raise ValueError("Login needs exactly one response object")
    response = messages[0]
    protocol = (
        "v2"
        if response.get("A") == 13 or "R" in response or "P" in response
        else "v1"
    )
    result = response.get("Result", response.get("R"))
    return {"protocol": protocol, "authenticated": result == "Success"}


def test_v1_v2_login_detection_vectors(vectors):
    for vector in vectors["login"]:
        assert parse_login(vector["raw"]) == vector["expected"], vector["name"]


def enrollment_exchanges(pairing: dict, login_results: list[str]) -> list[dict]:
    exchanges = []
    attempts = pairing["attempt_order"]
    assert len(login_results) == len(attempts)
    for attempt, login_result in zip(attempts, login_results, strict=True):
        exchanges.extend(pairing[attempt["dialect"]])
        assert attempt["verify_connection"] == "fresh"
        exchanges.append(pairing["fresh_login_request"])
        if login_result == "Success":
            break
    return exchanges


def test_new_phone_id_pair_attempts_verify_before_selecting_v2(details):
    pairing = details["login"]["pairing"]
    assert [attempt["dialect"] for attempt in pairing["attempt_order"]] == ["v1", "v2"]
    v1_success = enrollment_exchanges(pairing, ["Success", "not reached"])
    assert v1_success == [pairing["v1"][0], pairing["fresh_login_request"]]
    assert not any(request.get("A") in {14, 15} for request in v1_success)

    v2_success = enrollment_exchanges(pairing, ["Fail", "Success"])
    assert v2_success == [
        pairing["v1"][0],
        pairing["fresh_login_request"],
        pairing["v2"][0],
        pairing["v2"][1],
        pairing["fresh_login_request"],
    ]
    assert v2_success[2]["A"] == 15
    assert v2_success[3]["A"] == 14
    assert v2_success[1] == v2_success[4]


def finite_number(value: object) -> float | None:
    if isinstance(value, bool) or not isinstance(value, (int, float, str)):
        return None
    try:
        number = float(value)
    except (TypeError, ValueError):
        return None
    return number if math.isfinite(number) else None


def decode_work_state(response: dict, protocol: str, response_maps: dict) -> dict:
    if protocol == "v1":
        if response.get("Api") != "GetWorkState":
            raise ValueError("not a V1 GetWorkState response")
    elif protocol == "v2":
        if type(response.get("A")) is not int or response["A"] != 1:
            raise ValueError("not a V2 A=1 response")
    else:
        raise ValueError("unknown dialect")

    key_map = response_maps["get_work_state"][protocol]
    values = {semantic: response[key] for key, semantic in key_map.items() if key in response}
    mode = values.get("mode")
    if mode not in {"Idle", "Timer", "TH"}:
        raise ValueError("missing or unknown Mode")
    fan_range = values.get("range")
    if "range" in values and fan_range not in {"LOW", "MEDIUM", "HIGH"}:
        raise ValueError("unknown or null Range")
    sensor_state = values.get("sensor_state")
    if "sensor_state" in values and sensor_state not in {"Normal", "Error"}:
        raise ValueError("unknown or null SensorState")

    raw_temperature = finite_number(values.get("temperature_raw"))
    raw_humidity = finite_number(values.get("humidity_percent"))
    return {
        "protocol": protocol,
        "temperature_f": (
            raw_temperature / 10
            if raw_temperature is not None and 0 <= raw_temperature <= 2000
            else None
        ),
        "humidity_percent": (
            raw_humidity if raw_humidity is not None and 0 <= raw_humidity <= 100 else None
        ),
        "mode": mode,
        "range": fan_range,
        "sensor_state": sensor_state,
    }


def parse_work_state(raw: str, protocol: str, details: dict) -> dict:
    messages = decode_chunks([raw.encode("utf-8")])
    if len(messages) != 1:
        raise ValueError("work state needs one response")
    return decode_work_state(messages[0], protocol, details["response_maps"])


def test_v1_v2_work_state_vectors(details, vectors):
    for name in ("v1", "v2", "numeric_strings"):
        vector = vectors["work_state"][name]
        protocol = "v2" if name == "v2" else "v1"
        decoded = parse_work_state(vector["raw"], protocol, details)
        assert decoded == vector["expected"]
        if name in {"v1", "v2", "numeric_strings"}:
            assert decoded["temperature_f"] == pytest.approx(90.8)
            assert decoded["humidity_percent"] == 23
            assert decoded["mode"] == "TH"
            assert decoded["range"] == "HIGH"


def test_absent_optional_state_fields_decode_to_null(details, vectors):
    for name, protocol in (("optional_absent", "v1"), ("optional_absent_v2", "v2")):
        vector = vectors["work_state"][name]
        decoded = parse_work_state(vector["raw"], protocol, details)
        assert decoded == vector["expected"]
        assert decoded["range"] is None
        assert decoded["sensor_state"] is None


def test_present_null_optional_state_fields_are_rejected(details, vectors):
    for vector in vectors["work_state"]["present_null_optional_state"]:
        with pytest.raises(ValueError):
            parse_work_state(vector["raw"], vector["protocol"], details)


def test_invalid_measurements_are_unavailable_not_zero(details, vectors):
    for vector in vectors["work_state"]["invalid_measurements"]:
        decoded = parse_work_state(vector["raw"], "v1", details)
        assert decoded["temperature_f"] is vector["temperature_f"]
        assert decoded["humidity_percent"] is vector["humidity_percent"]


def test_invalid_state_values_are_rejected(details, vectors):
    for raw in vectors["work_state"]["invalid_states"]:
        protocol = "v2" if raw.startswith("QQ") or raw.startswith('{"A"') else "v1"
        with pytest.raises(ValueError):
            parse_work_state(raw, protocol, details)


def test_parameter_compact_keys_are_scoped_by_operation(details):
    maps = details["response_maps"]["get_parameter"]
    response = {
        "A": 2,
        "G": 90,
        "H": 70,
        "I": "HIGH",
        "C": "THREE",
        "J": 6,
        "K": 30,
        "L": "HIGH",
    }
    long_values = {
        maps["v2"][key]["maps_to"]: value
        for key, value in response.items()
        if key in maps["v2"]
    }
    decoded = {
        maps["v1"][key]["meaning"]: value
        for key, value in long_values.items()
        if key in maps["v1"]
    }
    assert decoded["humidity_cutout"] == 90
    assert decoded["humidity_trigger"] == 70
    assert decoded["timer_hours"] == 6
    assert decoded["timer_minutes"] == 30
    assert decoded["fan_type"] == "THREE"

    work = parse_work_state('QQ{"A":1,"T":908,"H":23,"M":"TH","R":"HIGH"}', "v2", details)
    assert work["humidity_percent"] == 23
    assert build_save_timer("v2", 6, 30, "HIGH", "TWO")["H"] == 6


def validate_speed(speed: str, fan_type: object) -> str:
    allowed = {"LOW", "MEDIUM", "HIGH"} if fan_type == "THREE" else {"LOW", "HIGH"}
    if speed not in allowed:
        raise ValueError("speed is not enabled by the live FanType")
    return speed


def validate_duration(hours: int, minutes: int) -> None:
    if type(hours) is not int or type(minutes) is not int:
        raise ValueError("duration fields are integers")
    if not 0 <= hours <= 23 or not 0 <= minutes <= 59:
        raise ValueError("duration is outside the published bounds")


def build_save_timer(
    protocol: str, hours: int, minutes: int, speed: str, fan_type: object
) -> dict:
    validate_duration(hours, minutes)
    validate_speed(speed, fan_type)
    if protocol == "v1":
        return {
            "Api": "SetTime",
            "SetHour": hours,
            "SetMinute": minutes,
            "SetTime_Range": speed,
        }
    if protocol == "v2":
        return {"A": 7, "H": hours, "M": minutes, "R": speed}
    raise ValueError("unknown dialect")


def build_set_mode(protocol: str, mode: str) -> dict:
    if mode not in {"Idle", "Timer", "TH"}:
        raise ValueError("unknown mode")
    if protocol == "v1":
        return {"Api": "SetMode", "Mode": mode}
    if protocol == "v2":
        return {"A": 9, "M": mode}
    raise ValueError("unknown dialect")


def is_set_time_success(protocol: str, response: object) -> bool:
    if not isinstance(response, dict):
        return False
    if protocol == "v1":
        return response.get("Result") == "Success" and response.get(
            "Api", "SetTime"
        ) == "SetTime"
    if protocol == "v2":
        return (
            type(response.get("A")) is int
            and response["A"] == 7
            and response.get("F") == "TRUE"
        )
    raise ValueError("unknown dialect")


def build_start_timer(
    protocol: str,
    hours: int,
    minutes: int,
    speed: str,
    fan_type: object,
    set_time_response: object = None,
) -> list[dict]:
    save = build_save_timer(protocol, hours, minutes, speed, fan_type)
    if not is_set_time_success(protocol, set_time_response):
        return [save]
    return [save, build_set_mode(protocol, "Timer")]


def test_timer_save_is_separate_from_gated_start(details, vectors):
    operations = details["operations"]
    success_responses = {
        "v1": {"Result": "Success"},
        "v2": {"A": 7, "F": "TRUE"},
    }
    for protocol in ("v1", "v2"):
        save = build_save_timer(protocol, 6, 30, "HIGH", "TWO")
        assert save == vectors["commands"][f"save_{protocol}"]
        assert save == operations["save_timer"][protocol]
        assert save.get("Api") != "SetMode"
        assert save.get("A") != 9

        sequence = build_start_timer(
            protocol, 6, 30, "HIGH", "TWO", success_responses[protocol]
        )
        assert sequence == [
            save,
            vectors["commands"][f"start_second_{protocol}"],
        ]
        assert sequence[1] == operations["start_timer"]["sequence"][1][protocol]
        assert "SetTime" in json.dumps(sequence[0]) or sequence[0].get("A") == 7
        assert sequence[1].get("Mode", sequence[1].get("M")) == "Timer"

    gate = operations["start_timer"]["sequence"][0]["await"]
    assert gate["timeout_seconds"] == 10
    assert gate["v1"] == {
        "correlation": {
            "outstanding_operation": "SetTime",
            "response_api": "SetTime when present; absence is the pinned V1 response shape",
        },
        "success": {"Result": "Success"},
    }
    assert gate["v2"] == {"correlation": {"A": 7}, "success": {"F": "TRUE"}}
    assert is_set_time_success("v1", {"Api": "SetTime", "Result": "Success"})


def test_set_time_failures_never_emit_timer_mode(details):
    outcomes = {
        "v1": {
            "timeout": None,
            "malformed": "{not json",
            "failure": {"Api": "SetTime", "Result": "Fail"},
            "wrong_operation": {"Api": "SetMode", "Result": "Success"},
            "missing_result": {"PairState": "No"},
        },
        "v2": {
            "timeout": None,
            "malformed": "{not json",
            "failure": {"A": 7, "F": "FALSE"},
            "wrong_operation": {"A": 9, "F": "TRUE"},
            "missing_correlation": {"F": "TRUE"},
        },
    }
    for protocol, responses in outcomes.items():
        expected_save = build_save_timer(protocol, 6, 30, "HIGH", "TWO")
        for outcome, response in responses.items():
            emitted = build_start_timer(protocol, 6, 30, "HIGH", "TWO", response)
            assert emitted == [expected_save], f"{protocol} {outcome}"
            assert emitted[0].get("Api") != "SetMode"
            assert emitted[0].get("A") != 9


def test_invalid_timer_values_emit_no_start(details):
    for fan_type in (None, "TWO", "three", "UNKNOWN", 3):
        with pytest.raises(ValueError):
            build_start_timer("v1", 6, 30, "MEDIUM", fan_type)
    assert build_start_timer("v2", 6, 30, "MEDIUM", "THREE")[0]["R"] == "MEDIUM"
    for hours, minutes in ((24, 0), (0, 60), (-1, 0), (True, 0)):
        with pytest.raises(ValueError):
            build_start_timer("v1", hours, minutes, "LOW", "TWO")


def build_thresholds(
    protocol: str,
    *,
    temp_h: int,
    temp_m: int,
    temp_l: int,
    hum_h_cutout: int,
    hum_l_trigger: int,
    hum_range: str,
    fan_type: object,
) -> dict:
    for value in (temp_h, temp_m, temp_l):
        if type(value) is not int or not 20 <= value <= 140:
            raise ValueError("temperature threshold outside published bounds")
    if type(hum_h_cutout) is not int or not 0 <= hum_h_cutout <= 100:
        raise ValueError("invalid humidity cutout")
    if type(hum_l_trigger) is not int or not 0 <= hum_l_trigger <= 255:
        raise ValueError("invalid humidity trigger")
    if 100 < hum_l_trigger != 255:
        raise ValueError("only 255 is the disabled humidity-trigger sentinel")
    validate_speed(hum_range, fan_type)
    if protocol == "v1":
        return {
            "Api": "SetTempHumidity",
            "SetTemp_H": temp_h,
            "SetTemp_M": temp_m,
            "SetTemp_L": temp_l,
            "SetHum_H": hum_h_cutout,
            "SetHum_L": hum_l_trigger,
            "SetHum_Range": hum_range,
        }
    if protocol == "v2":
        return {
            "A": 6,
            "B": temp_h,
            "C": temp_m,
            "D": temp_l,
            "E": hum_h_cutout,
            "F": hum_l_trigger,
            "G": hum_range,
        }
    raise ValueError("unknown dialect")


def threshold_inputs() -> dict:
    return {
        "temp_h": 90,
        "temp_m": 80,
        "temp_l": 70,
        "hum_h_cutout": 90,
        "hum_l_trigger": 70,
        "hum_range": "HIGH",
        "fan_type": "TWO",
    }


def test_complete_threshold_write_and_h_cutout_l_trigger_mapping(details, vectors):
    for protocol in ("v1", "v2"):
        request = build_thresholds(protocol, **threshold_inputs())
        assert request == vectors["commands"][f"thresholds_{protocol}"]
        assert request == details["operations"]["write_thresholds"][protocol]
        if protocol == "v1":
            assert request["SetHum_H"] == 90
            assert request["SetHum_L"] == 70
        else:
            assert request["E"] == 90
            assert request["F"] == 70

    values = threshold_inputs()
    values["hum_range"] = "MEDIUM"
    with pytest.raises(ValueError):
        build_thresholds("v2", **values)
    values["fan_type"] = "THREE"
    assert build_thresholds("v2", **values)["G"] == "MEDIUM"


def test_humidity_trigger_allowed_set_excludes_101_through_254(commands):
    parameter = commands["write_thresholds"]["parameters"]["hum_l_trigger"]
    assert "min" not in parameter and "max" not in parameter
    assert parameter["allowed"] == [*range(101), 255]

    for rejected in (101, 254):
        values = threshold_inputs()
        values["hum_l_trigger"] = rejected
        for protocol in ("v1", "v2"):
            with pytest.raises(ValueError):
                build_thresholds(protocol, **values)

    values = threshold_inputs()
    values["hum_l_trigger"] = 255
    assert build_thresholds("v1", **values)["SetHum_L"] == 255
    assert build_thresholds("v2", **values)["F"] == 255


def humidity_decision(sample: int, cutout: int, trigger: int) -> str:
    if sample >= cutout:
        return "stop"
    if trigger != 255 and sample > trigger:
        return "run_at_humidity_speed"
    return "no_humidity_trigger"


def test_humidity_cutout_precedes_strictly_above_trigger(vectors):
    for vector in vectors["humidity"]:
        assert humidity_decision(
            vector["sample"], vector["cutout"], vector["trigger"]
        ) == vector["expected"], vector


def test_th_and_idle_bodies(vectors):
    for protocol in ("v1", "v2"):
        assert build_set_mode(protocol, "TH") == vectors["commands"][f"th_{protocol}"]
        assert build_set_mode(protocol, "Idle") == vectors["commands"][f"stop_{protocol}"]


def test_fan_commands_are_ordinary_and_starts_carry_notes(commands):
    for name in ("start_timer", "activate_th", "write_thresholds"):
        assert not commands[name].get("advanced")
        assert commands[name]["notes"]
    assert commands["stop_idle"].get("advanced", False) is False
    assert commands["save_timer"].get("advanced", False) is False


def walk_dicts(value):
    if isinstance(value, dict):
        yield value
        for child in value.values():
            yield from walk_dicts(child)
    elif isinstance(value, list):
        for child in value:
            yield from walk_dicts(child)


def test_identify_only_has_no_executable_or_excluded_surface(spec, details, commands):
    assert spec["device"]["integration"] == "identify_only"
    assert spec["device"]["testing"]["status"] == "untested"
    for key in ("commands", "entities", "protocol_handler"):
        assert key not in spec
    features = spec.get("features", [])
    assert len(features) == 1 and features[0]["type"] == "firmware_update"
    dfu = features[0]["dfu"]
    assert dfu["mechanisms"] == ["custom"]
    assert dfu["enter"]["how"] == "in_place"
    assert "No update command or payload is declared here" in " ".join(dfu["enter"]["notes"].split())
    assert dfu["image"]["signing"] == "unknown"
    assert dfu["recovery"]["interrupted"] == "unknown"
    assert "command" not in dfu["enter"] and "endpoint" not in dfu
    assert dfu["image"]["source"] == "public_url"
    assert "edf3251c49db5cd6c89d8727ebce65bda66702b3f0b0d23bf19c5dbb1fa8b94a" in dfu["image"]["notes"]
    assert details["consumer_limitations"]["generic_light_controls"] is False

    forbidden_name_parts = ("light", "led", "set_speed", "router", "reset", "upgrade", "ota")
    for name, command in commands.items():
        assert not any(part in name for part in forbidden_name_parts)
        assert "locate" not in command
        for executable in ("value", "template", "payload"):
            assert executable not in command

    allowed_numeric_apis = {1, 2, 3, 6, 7, 8, 9, 13, 14, 15, 17}
    for node in walk_dicts(details["operations"]):
        if "A" in node:
            assert node["A"] in allowed_numeric_apis
        api = node.get("Api")
        if api is not None:
            assert not any(part in api.lower() for part in forbidden_name_parts)
    for node in walk_dicts(details["login"]):
        if "A" in node:
            assert node["A"] in allowed_numeric_apis


def test_examples_are_synthetic(details):
    login = details["login"]
    assert login["request"]["PhoneID"] == "TESTPHONE-0001"
    assert login["pairing"]["v1"][0]["PhoneID"] == "TESTPHONE-0001"
    assert login["pairing"]["v2"][1]["P"] == "TESTPHONE-0001"
    provenance = details["test_vectors"]["provenance"]
    assert "synthetic" in provenance
