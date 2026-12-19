"""Independent offline conformance for the read-only Awair Local API spec.

The client, model router, parsers and loopback server are transcribed here with
only the standard library. PyYAML loads the document and pytest executes tests;
no production helper, vendor client, real capture or external network is used.
"""

from __future__ import annotations

import json
import threading
import urllib.error
import urllib.request
from contextlib import contextmanager
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit

import pytest
import yaml

ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = ROOT / "device-specs" / "devices" / "awair-local.yaml"
FIXTURE_DIR = ROOT / "scripts" / "fixtures" / "awair-local"
OLD_CONFIG_PATH = "/settings/config/data"
NEW_CONFIG_PATH = "/settings/data"
LATEST_PATH = "/air-data/latest"
FORBIDDEN_HEADERS = {
    "authorization",
    "proxy-authorization",
    "cookie",
    "x-api-key",
    "x-auth-token",
}
MODEL_PREFIXES = {
    "element": "awair-element_",
    "r2": "awair-r2_",
    "omni": "awair-omni_",
    "surface": "awair-omni_",
}


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


def load_fixture(name: str) -> dict:
    return json.loads((FIXTURE_DIR / f"{name}.json").read_text(encoding="utf-8"))


def version_tuple(version: str) -> tuple[int, int, int]:
    parts = version.split(".")
    if not 1 <= len(parts) <= 3 or any(not part.isdigit() for part in parts):
        raise ValueError(f"invalid numeric dotted firmware: {version!r}")
    values = tuple(int(part) for part in parts)
    return (values + (0, 0, 0))[:3]


def configuration_path(model: str, firmware: str) -> str:
    version = version_tuple(firmware)
    if model in {"element", "r2"}:
        return OLD_CONFIG_PATH
    if model == "omni":
        return NEW_CONFIG_PATH if version >= (1, 3, 1) else OLD_CONFIG_PATH
    if model == "surface":
        return NEW_CONFIG_PATH if version >= (1, 0, 1) else OLD_CONFIG_PATH
    raise ValueError(f"unsupported model: {model!r}")


def configuration_candidates(model: str, firmware: str | None = None) -> list[str]:
    if model not in MODEL_PREFIXES:
        raise ValueError(f"unsupported model: {model!r}")
    if firmware is not None:
        return [configuration_path(model, firmware)]
    if model in {"element", "r2"}:
        return [OLD_CONFIG_PATH]
    return [NEW_CONFIG_PATH, OLD_CONFIG_PATH]


def monitor_configuration(payload: dict) -> dict:
    if not isinstance(payload, dict):
        raise ValueError("configuration must be a JSON object")
    if "omni" in payload:
        monitor = payload["omni"]
        if not isinstance(monitor, dict):
            raise ValueError("omni configuration must be an object")
        backplate = payload.get("surface-mount")
        if backplate is not None and not isinstance(backplate, dict):
            raise ValueError("surface-mount configuration must be an object")
        return monitor
    return payload


def validate_configuration(payload: dict, expected_model: str) -> dict:
    if expected_model not in MODEL_PREFIXES:
        raise ValueError(f"unsupported model: {expected_model!r}")
    monitor = monitor_configuration(payload)
    device_uuid = monitor.get("device_uuid")
    if not isinstance(device_uuid, str):
        raise ValueError("configuration has no monitor device_uuid")
    prefix = MODEL_PREFIXES[expected_model]
    if not device_uuid.startswith(prefix) or len(device_uuid) == len(prefix):
        raise ValueError(f"identity is not supported {expected_model}: {device_uuid!r}")
    return monitor


def route_firmware(payload: dict, model: str, monitor: dict) -> str:
    if "omni" in payload or model == "surface":
        backplate = payload.get("surface-mount")
        if not isinstance(backplate, dict) or not isinstance(backplate.get("eth_fw_version"), str):
            raise ValueError("nested route needs surface-mount.eth_fw_version")
        return backplate["eth_fw_version"]
    firmware = monitor.get("fw_version")
    if not isinstance(firmware, str):
        raise ValueError("configuration has no monitor fw_version")
    return firmware


def parse_air_data(payload: dict) -> dict:
    if not isinstance(payload, dict):
        raise ValueError("air data must be a JSON object")
    timestamp = payload.get("timestamp")
    if not isinstance(timestamp, str) or not timestamp.endswith("Z"):
        raise ValueError("air data needs a UTC ISO-8601 timestamp")
    parsed_time = datetime.fromisoformat(timestamp.removesuffix("Z") + "+00:00")
    if parsed_time.utcoffset().total_seconds() != 0:
        raise ValueError("timestamp must be UTC")
    score = payload.get("score")
    if isinstance(score, bool) or not isinstance(score, (int, float)) or not 0 <= score <= 100:
        raise ValueError("score must be a JSON number from 0 to 100")
    for key, value in payload.items():
        if key != "timestamp" and (isinstance(value, bool) or not isinstance(value, (int, float))):
            raise ValueError(f"measurement {key} must be a JSON number")
    return dict(payload)


def read_json(base_url: str, path: str, extra_headers: dict[str, str] | None = None) -> dict:
    headers = {"Accept": "application/json"}
    if extra_headers:
        headers.update(extra_headers)
    request = urllib.request.Request(base_url + path, headers=headers, method="GET")
    with urllib.request.urlopen(request, timeout=2) as response:
        body = response.read()
    payload = json.loads(body.decode("utf-8"))
    if not isinstance(payload, dict):
        raise ValueError("expected a JSON object")
    return payload


def read_validated_configuration(
    base_url: str,
    model: str,
    firmware: str | None = None,
) -> tuple[dict, dict, str]:
    failures = []
    for path in configuration_candidates(model, firmware):
        try:
            payload = read_json(base_url, path)
        except urllib.error.HTTPError as error:
            failures.append(f"{path}: HTTP {error.code}")
            continue
        monitor = validate_configuration(payload, model)
        if model in {"element", "r2"}:
            return payload, monitor, path
        actual_firmware = route_firmware(payload, model, monitor)
        if path != configuration_path(model, actual_firmware):
            raise ValueError("configuration firmware does not agree with its path")
        return payload, monitor, path
    raise ValueError("no validated configuration candidate: " + ", ".join(failures))


class FakeAwairHandler(BaseHTTPRequestHandler):
    def record(self, rejected: bool = False) -> None:
        self.server.requests.append(
            {
                "method": self.command,
                "path": self.path,
                "headers": {key.lower(): value for key, value in self.headers.items()},
                "rejected": rejected,
            }
        )

    def reply_json(self, status: int, payload: dict, content_type: str = "application/json") -> None:
        body = json.dumps(payload, separators=(",", ":")).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self) -> None:
        forbidden = FORBIDDEN_HEADERS.intersection(key.lower() for key in self.headers)
        self.record(rejected=bool(forbidden))
        if forbidden:
            self.reply_json(403, {"error": "credentials are not accepted"})
            return
        split = urlsplit(self.path)
        if split.query or split.fragment:
            self.reply_json(400, {"error": "query-free profile only"})
            return
        fixture = self.server.fixture_data
        if split.path == fixture["config_path"]:
            self.reply_json(200, fixture["config"], fixture["config_content_type"])
            return
        if split.path == LATEST_PATH:
            self.reply_json(200, fixture["latest"], fixture["latest_content_type"])
            return
        self.reply_json(404, {"error": "not found"})

    def do_POST(self) -> None:
        self.record(rejected=True)
        self.reply_json(405, {"error": "read-only"})

    def log_message(self, format: str, *args: object) -> None:
        return


@contextmanager
def fake_awair(fixture: dict):
    server = ThreadingHTTPServer(("127.0.0.1", 0), FakeAwairHandler)
    server.daemon_threads = True
    server.fixture_data = fixture
    server.requests = []
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        host, port = server.server_address
        yield f"http://{host}:{port}", server
    finally:
        server.shutdown()
        thread.join(timeout=2)
        server.server_close()


def assert_no_auth_requests(server: ThreadingHTTPServer) -> None:
    assert server.requests
    for request in server.requests:
        headers = request["headers"]
        assert request["method"] == "GET"
        assert headers.get("accept") == "application/json"
        assert FORBIDDEN_HEADERS.isdisjoint(headers)
        assert not urlsplit(request["path"]).query
        assert request["rejected"] is False


@pytest.mark.parametrize(
    ("model", "firmware", "expected"),
    [
        ("element", "1.2.8", OLD_CONFIG_PATH),
        ("r2", "1.1.4", OLD_CONFIG_PATH),
        ("omni", "1.2.9", OLD_CONFIG_PATH),
        ("omni", "1.3.0", OLD_CONFIG_PATH),
        ("omni", "1.3.1", NEW_CONFIG_PATH),
        ("omni", "1.3.10", NEW_CONFIG_PATH),
        ("omni", "1.10.0", NEW_CONFIG_PATH),
        ("surface", "1.0.0", OLD_CONFIG_PATH),
        ("surface", "1.0.1", NEW_CONFIG_PATH),
        ("surface", "1.0.10", NEW_CONFIG_PATH),
    ],
)
def test_model_and_numeric_firmware_path_routing(model, firmware, expected):
    assert configuration_path(model, firmware) == expected


@pytest.mark.parametrize(
    ("model", "expected"),
    [
        ("element", [OLD_CONFIG_PATH]),
        ("r2", [OLD_CONFIG_PATH]),
        ("omni", [NEW_CONFIG_PATH, OLD_CONFIG_PATH]),
        ("surface", [NEW_CONFIG_PATH, OLD_CONFIG_PATH]),
    ],
)
def test_unknown_firmware_uses_only_bounded_read_candidates(model, expected):
    assert configuration_candidates(model) == expected


@pytest.mark.parametrize("model", ["v1", "glow", "glow-c", "mint", "unknown"])
def test_unsupported_models_have_no_route(model):
    with pytest.raises(ValueError):
        configuration_candidates(model)
    with pytest.raises(ValueError):
        configuration_path(model, "1.0.0")


@pytest.mark.parametrize("version", ["1", "1.2", "1.2.3", "01.03.01"])
def test_numeric_version_parser_accepts_documented_shapes(version):
    assert len(version_tuple(version)) == 3


@pytest.mark.parametrize("version", ["", "1.2.3.4", "1.3.x", "v1.3.1", "1..3"])
def test_numeric_version_parser_rejects_ambiguity(version):
    with pytest.raises(ValueError):
        version_tuple(version)


@pytest.mark.parametrize("name", ["element", "backplate", "omni"])
def test_synthetic_fixture_end_to_end_without_auth(name, spec):
    fixture = load_fixture(name)
    assert fixture["config_path"] == configuration_path(fixture["model"], fixture["firmware"])
    with fake_awair(fixture) as (base_url, server):
        payload, monitor, selected_path = read_validated_configuration(base_url, fixture["model"])
        latest = parse_air_data(read_json(base_url, LATEST_PATH))

    assert selected_path == fixture["config_path"]
    assert payload == fixture["config"]
    assert monitor["device_uuid"] == validate_configuration(payload, fixture["model"])["device_uuid"]
    assert latest == fixture["latest"]
    assert_no_auth_requests(server)
    candidates = configuration_candidates(fixture["model"])
    attempted_paths = candidates[: candidates.index(selected_path) + 1]
    assert [request["path"] for request in server.requests] == [*attempted_paths, LATEST_PATH]


def test_legacy_omni_falls_back_only_after_404_and_stays_unauthenticated():
    fixture = load_fixture("omni")
    with fake_awair(fixture) as (base_url, server):
        _, monitor, selected_path = read_validated_configuration(base_url, "omni")

    assert selected_path == OLD_CONFIG_PATH
    assert monitor["fw_version"] == "1.3.0"
    assert_no_auth_requests(server)
    assert [request["path"] for request in server.requests] == [NEW_CONFIG_PATH, OLD_CONFIG_PATH]


def test_element_without_fw_version_uses_fixed_config_path():
    fixture = load_fixture("element")
    del fixture["config"]["fw_version"]
    with fake_awair(fixture) as (base_url, server):
        payload, monitor, selected_path = read_validated_configuration(base_url, "element")

    assert selected_path == OLD_CONFIG_PATH
    assert payload == fixture["config"]
    assert "fw_version" not in monitor
    assert_no_auth_requests(server)
    assert [request["path"] for request in server.requests] == [OLD_CONFIG_PATH]


@pytest.mark.parametrize("model", ["surface", "omni"])
def test_nested_backplate_version_selects_legacy_path(model):
    fixture = load_fixture("backplate")
    fixture["firmware"] = "1.0.0"
    fixture["config_path"] = OLD_CONFIG_PATH
    fixture["config"]["surface-mount"]["eth_fw_version"] = "1.0.0"
    assert fixture["config"]["omni"]["fw_version"] == "1.3.1"
    with fake_awair(fixture) as (base_url, server):
        _, monitor, selected_path = read_validated_configuration(base_url, model)

    assert selected_path == OLD_CONFIG_PATH
    assert route_firmware(fixture["config"], model, monitor) == "1.0.0"
    assert monitor["fw_version"] == "1.3.1"
    assert_no_auth_requests(server)
    assert [request["path"] for request in server.requests] == [NEW_CONFIG_PATH, OLD_CONFIG_PATH]


def test_nested_backplate_uses_monitor_identity_and_backplate_firmware():
    fixture = load_fixture("backplate")
    monitor = validate_configuration(fixture["config"], "surface")
    assert monitor["device_uuid"] == "awair-omni_10002"
    assert monitor["fw_version"] == "1.3.1"
    assert route_firmware(fixture["config"], "surface", monitor) == "1.0.1"
    assert "device_uuid" not in fixture["config"]["surface-mount"]
    assert fixture["config_content_type"] == fixture["latest_content_type"] == "text/html"


@pytest.mark.parametrize(
    "device_uuid",
    ["awair_10001", "awair-glow_10001", "awair-glow-c_10001", "awair-mint_10001", "awair-omni_"],
)
def test_unsupported_or_empty_identities_are_rejected(device_uuid):
    with pytest.raises(ValueError):
        validate_configuration({"device_uuid": device_uuid, "fw_version": "1.3.0"}, "omni")


def test_element_identity_cannot_validate_as_another_model():
    payload = load_fixture("element")["config"]
    with pytest.raises(ValueError):
        validate_configuration(payload, "omni")


def test_surface_requires_backplate_version_for_route_confirmation():
    fixture = load_fixture("backplate")
    monitor = validate_configuration(fixture["config"], "surface")
    del fixture["config"]["surface-mount"]["eth_fw_version"]
    with pytest.raises(ValueError):
        route_firmware(fixture["config"], "surface", monitor)


def test_json_body_is_parsed_independently_of_text_html_content_type():
    fixture = load_fixture("omni")
    with fake_awair(fixture) as (base_url, server):
        latest = read_json(base_url, LATEST_PATH)
    assert latest["temp"] == 23.0
    assert_no_auth_requests(server)


def test_fake_device_rejects_an_authorization_header():
    fixture = load_fixture("element")
    with fake_awair(fixture) as (base_url, server):
        with pytest.raises(urllib.error.HTTPError) as caught:
            read_json(
                base_url,
                fixture["config_path"],
                {"Authorization": "Bearer synthetic-not-a-token"},
            )
    assert caught.value.code == 403
    assert server.requests[0]["rejected"] is True
    assert "authorization" in server.requests[0]["headers"]


def test_fake_device_rejects_query_credentials_and_writes():
    fixture = load_fixture("element")
    with fake_awair(fixture) as (base_url, server):
        with pytest.raises(urllib.error.HTTPError) as query_error:
            read_json(base_url, fixture["config_path"] + "?token=synthetic")
        request = urllib.request.Request(
            base_url + fixture["config_path"],
            data=b"{}",
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        with pytest.raises(urllib.error.HTTPError) as write_error:
            urllib.request.urlopen(request, timeout=2)
    assert query_error.value.code == 400
    assert write_error.value.code == 405
    assert [request["rejected"] for request in server.requests] == [False, True]


def test_air_data_parser_preserves_absence_and_rejects_invalid_values():
    fixture = load_fixture("omni")["latest"]
    parsed = parse_air_data(fixture)
    assert "co2_est" not in parsed
    assert parsed.get("co2_est") is None
    assert parsed["lux"] == 200.0
    for key, value in [("score", True), ("score", 101), ("temp", "23.0")]:
        invalid = dict(fixture)
        invalid[key] = value
        with pytest.raises(ValueError):
            parse_air_data(invalid)


@pytest.mark.parametrize("name", ["element", "backplate", "omni"])
def test_fixtures_use_only_invented_documentation_values(name):
    fixture = load_fixture(name)
    assert "synthetic" in fixture["description"].lower()
    serialized = json.dumps(fixture)
    assert "192.0.2." in serialized
    assert "02:00:00:" in serialized
    assert ".local" not in serialized
    assert "ExampleNet" in serialized or fixture["model"] == "surface"
    expected_suffix = {"element": "10001", "backplate": "10002", "omni": "10003"}[name]
    assert expected_suffix in serialized


def test_spec_declares_only_the_bounded_read_surface(spec):
    assert spec["device"]["testing"]["status"] == "untested"
    assert spec["device"]["integration"] == "identify_only"
    assert spec["device"]["identification"]["default_port"] == 80
    assert spec["device"]["discovery"]["none"]
    assert spec["device"]["pairing"]["required"] is False
    assert spec["cloud"]["required"] is False
    assert "commands" not in spec
    assert "entities" not in spec
    assert "features" not in spec
    assert "protocol_handler" not in spec
    assert {endpoint["method"] for endpoint in spec["http_endpoints"]} == {"GET"}
    assert {endpoint["path"] for endpoint in spec["http_endpoints"]} == {
        LATEST_PATH,
        OLD_CONFIG_PATH,
        NEW_CONFIG_PATH,
    }
    local_http = spec["protocol_details"]["local_http"]
    assert local_http["methods"] == ["GET"]
    assert local_http["query_parameters"] == []
    assert local_http["request_headers"]["Authorization"] == "omit"
    assert local_http["request_body"] == "none"
    assert spec["protocol_details"]["addressing"]["universal_mdns_assumed"] is False
    assert spec["protocol_details"]["excluded_surfaces"]["ble_token_installation"]["declared"] is False
    assert spec["protocol_details"]["excluded_surfaces"]["local_mqtt"]["declared"] is False
    assert spec["protocol_details"]["excluded_surfaces"]["offline_activation"]["declared"] is False
    backup = spec["protocol_details"]["excluded_surfaces"]["app_backup_token_recovery"]
    assert backup["declared"] is False
    assert backup["recoverable_device_token"] is False


def test_spec_model_activation_and_response_contract(spec):
    models = spec["protocol_details"]["model_routing"]["models"]
    assert models["element"]["local_api"] == "prior_activation_required"
    assert models["r2"]["local_api"] == "prior_activation_required"
    assert models["omni"]["local_api"] == "default_enabled"
    assert models["surface"]["local_api"] == "default_enabled"
    assert models["omni"]["unknown_firmware_candidates"] == [NEW_CONFIG_PATH, OLD_CONFIG_PATH]
    legacy_surface = models["surface"]["configuration_paths"][1]
    assert legacy_surface["path"] == OLD_CONFIG_PATH
    assert legacy_surface["verification"] == "hypothesis"
    assert spec["payload_formats"]["LocalConfiguration"]["parse_rules"]
    assert spec["payload_formats"]["AirDataLatest"]["parse_rules"]
    assert "text/html" in spec["protocol_details"]["response_compatibility"]["json_content_types_observed_in_public_fixtures"]
    assert {item["model"] for item in spec["protocol_details"]["model_routing"]["excluded_models"]} == {
        "Awair 1st Edition / v1",
        "Glow",
        "Glow C",
    }
