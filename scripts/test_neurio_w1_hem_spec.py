"""Independent offline conformance for the Neurio W1-HEM /current-sample spec.

A minimal client, channel selector and energy converter are transcribed here
from the YAML using only the standard library, then run against the spec's own
examples and test vectors and against a loopback HTTP server serving invented
JSON. Nothing here imports project helpers, talks to a real sensor or uses a
captured reply.
"""

from __future__ import annotations

import base64
import json
import re
import threading
import urllib.error
import urllib.request
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = ROOT / "device-specs" / "devices" / "neurio-w1-hem.yaml"
DOC_PATH = ROOT / "docs" / "devices" / "neurio-w1-hem.md"
PATH = "/current-sample"
WS_PER_KWH = 3_600_000
CHANNEL_TYPES = {
    "PHASE_A_CONSUMPTION",
    "PHASE_B_CONSUMPTION",
    "PHASE_C_CONSUMPTION",
    "NET",
    "GENERATION",
    "CONSUMPTION",
    "SUBMETER",
}
SENSOR_ID = re.compile(r"^0x[0-9A-Fa-f]{16}$")


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


# ---------------------------------------------------------------------------
# Transcribed client
# ---------------------------------------------------------------------------


def first_present(obj: dict, *names: str):
    for name in names:
        if name in obj:
            return obj[name]
    return None


def validate_sample(sample: object) -> dict:
    if not isinstance(sample, dict):
        raise ValueError("sample must be a JSON object")
    if not isinstance(sample.get("sensorId"), str) or not SENSOR_ID.match(sample["sensorId"]):
        raise ValueError("sensorId must be 0x plus 16 hex digits")
    if not isinstance(sample.get("timestamp"), str):
        raise ValueError("timestamp must be a string")
    if not isinstance(sample.get("channels"), list) or not isinstance(sample.get("cts"), list):
        raise ValueError("channels and cts must be arrays")
    for channel in sample["channels"]:
        if channel.get("type") not in CHANNEL_TYPES:
            raise ValueError(f"unknown channel type {channel.get('type')!r}")
    return sample


def clock_synchronised(sample: dict) -> bool:
    return sample["timestamp"] != "NOT_SYNCHRONIZED"


def select_channel(sample: dict, channel_type: str, label: str | None = None) -> dict | None:
    for channel in sample["channels"]:
        if channel["type"] != channel_type:
            continue
        if label is not None and channel.get("label") != label:
            continue
        return channel
    return None


def select_ct(sample: dict, number: int) -> dict | None:
    for ct in sample["cts"]:
        if ct.get("ct") == number:
            return ct
    return None


def decode_channel(channel: dict) -> dict:
    return {
        "import_kwh": channel["eImp_Ws"] / WS_PER_KWH,
        "export_kwh": channel["eExp_Ws"] / WS_PER_KWH,
        "power_w": channel["p_W"],
        "voltage_v": first_present(channel, "v_V", "V_V"),
    }


def resolve_path(obj, path: str):
    """state_mapping dotted path with [n] array indices."""
    for part in path.split("."):
        match = re.fullmatch(r"([A-Za-z_][A-Za-z0-9_]*)(?:\[(\d+)\])?", part)
        assert match, f"unparseable path segment {part!r}"
        key, index = match.groups()
        if not isinstance(obj, dict) or key not in obj:
            return None
        obj = obj[key]
        if index is not None:
            if not isinstance(obj, list) or int(index) >= len(obj):
                return None
            obj = obj[int(index)]
    return obj


def entity_value(entity: dict, sample: dict):
    mapping = entity["state_mapping"]
    value = resolve_path(sample, mapping["value"])
    if value is None and "value_fallback" in mapping:
        value = resolve_path(sample, mapping["value_fallback"]["path"])
    return value


def fetch(base: str, credentials: tuple[str, str] | None = None) -> dict:
    request = urllib.request.Request(base + PATH, headers={"Accept": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=5) as response:
            return validate_sample(json.loads(response.read()))
    except urllib.error.HTTPError as error:
        if error.code != 401 or credentials is None:
            raise
    token = base64.b64encode(":".join(credentials).encode()).decode()
    request.add_header("Authorization", f"Basic {token}")
    with urllib.request.urlopen(request, timeout=5) as response:
        return validate_sample(json.loads(response.read()))


# ---------------------------------------------------------------------------
# Loopback server
# ---------------------------------------------------------------------------


@contextmanager
def serve(body: dict, basic: str | None = None):
    seen: list[dict] = []

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):  # noqa: N802 - stdlib name
            seen.append({"path": self.path, "headers": dict(self.headers)})
            if self.path != PATH:
                self.send_response(404)
                self.end_headers()
                return
            if basic is not None and self.headers.get("Authorization") != f"Basic {basic}":
                self.send_response(401)
                self.send_header("WWW-Authenticate", 'Basic realm="sensor"')
                self.end_headers()
                return
            data = json.dumps(body).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def log_message(self, *args):
            pass

    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        yield f"http://127.0.0.1:{server.server_address[1]}", seen
    finally:
        server.shutdown()
        server.server_close()


# ---------------------------------------------------------------------------
# Tests
# ---------------------------------------------------------------------------


def endpoint_example(spec: dict) -> dict:
    (endpoint,) = spec["http_endpoints"]
    return json.loads(endpoint["response_body"]["example"])


def test_endpoint_and_command_agree(spec):
    (endpoint,) = spec["http_endpoints"]
    command = spec["commands"]["read_current_sample"]
    assert endpoint["method"] == command["method"] == "GET"
    assert endpoint["path"] == command["path"] == PATH
    assert spec["device"]["identification"]["default_port"] == 80
    assert spec["protocol_details"]["local_http"]["port"] == 80
    assert "Authorization" not in command.get("headers", {})


def test_examples_parse(spec):
    validate_sample(endpoint_example(spec))
    validate_sample(json.loads(spec["payload_formats"]["CurrentSample"]["example"]))


def test_channel_enum_matches_payload_format(spec):
    field = next(
        f for f in spec["payload_formats"]["CurrentSample"]["fields"]
        if f["name"] == "channels[].type"
    )
    for name in CHANNEL_TYPES:
        assert name in field["description"]


def test_test_vectors(spec):
    vectors = spec["protocol_details"]["test_vectors"]
    assert vectors
    for vector in vectors:
        got = decode_channel(vector["input_channel"])
        for key, expected in vector["expect"].items():
            assert got[key] == pytest.approx(expected), (vector["name"], key)


def test_energy_divisor_is_ws_per_kwh(spec):
    conv = spec["protocol_details"]["energy_conversion"]
    assert conv["divisor"] == WS_PER_KWH
    assert (conv["unit_in"], conv["unit_out"]) == ("Ws", "kWh")


def test_channels_select_by_type_not_position(spec):
    sample = endpoint_example(spec)
    consumption = select_channel(sample, "CONSUMPTION")
    assert consumption is not None and consumption["ch"] == 3
    # The same data reordered must give the same answer.
    reordered = dict(sample, channels=list(reversed(sample["channels"])))
    assert select_channel(reordered, "CONSUMPTION") == consumption

    alt = json.loads(spec["payload_formats"]["CurrentSample"]["example"])
    assert select_channel(alt, "CONSUMPTION") is None
    sub = select_channel(alt, "SUBMETER", label="Heat pump")
    assert sub is not None and decode_channel(sub)["import_kwh"] == pytest.approx(0.5)
    assert not clock_synchronised(alt)
    assert clock_synchronised(sample)


def test_every_entity_resolves_against_the_examples(spec):
    observed = endpoint_example(spec)
    documented = json.loads(spec["payload_formats"]["CurrentSample"]["example"])
    names = [e["name"] for e in spec["entities"]]
    assert len(names) == len(set(names))
    for entity in spec["entities"]:
        assert entity["state_command"] in spec["commands"]
        index = int(re.search(r"cts\[(\d)\]", entity["state_mapping"]["value"]).group(1))
        assert entity["name"].startswith(f"CT {index + 1} ")
        for sample in (observed, documented):
            ct = select_ct(sample, index + 1)
            assert ct is sample["cts"][index]
            value = entity_value(entity, sample)
            if entity["device_class"] == "current" and "i_A" not in ct:
                assert value is None  # i_A absent is unavailable, not zero
                continue
            assert isinstance(value, (int, float)), (entity["name"], value)


def test_reactive_power_fallback_spelling(spec):
    documented = json.loads(spec["payload_formats"]["CurrentSample"]["example"])
    entity = next(e for e in spec["entities"] if e["name"] == "CT 1 Reactive Power")
    assert "q_VAR" not in documented["cts"][0]
    assert entity_value(entity, documented) == 10


def test_loopback_read_without_credentials(spec):
    body = endpoint_example(spec)
    with serve(body) as (base, seen):
        sample = fetch(base)
    assert sample == body
    assert len(seen) == 1
    assert "Authorization" not in seen[0]["headers"]
    assert seen[0]["path"] == PATH


def test_loopback_basic_auth_retry_only_after_401(spec):
    body = endpoint_example(spec)
    creds = ("owner", "example-password")
    token = base64.b64encode(b"owner:example-password").decode()
    with serve(body, basic=token) as (base, seen):
        with pytest.raises(urllib.error.HTTPError) as info:
            fetch(base)
        assert info.value.code == 401
        assert fetch(base, creds) == body
    assert "Authorization" not in seen[0]["headers"]
    assert "Authorization" not in seen[1]["headers"]
    assert seen[2]["headers"]["Authorization"] == f"Basic {token}"


def test_rejects_malformed_samples():
    for bad in (
        [],
        {"sensorId": "abc", "timestamp": "x", "channels": [], "cts": []},
        {"sensorId": "0x0000AABBCCDDEEFF", "timestamp": "x", "channels": {}, "cts": []},
        {"sensorId": "0x0000AABBCCDDEEFF", "timestamp": "x",
         "channels": [{"type": "SOLAR"}], "cts": []},
    ):
        with pytest.raises(ValueError):
            validate_sample(bad)


def test_no_owner_identifiers_leak():
    text = SPEC_PATH.read_text(encoding="utf-8") + DOC_PATH.read_text(encoding="utf-8")
    for sensor_id in re.findall(r"0x[0-9A-Fa-f]{16}", text):
        assert sensor_id.upper().endswith("AABBCCDDEEFF"), sensor_id
    for address in re.findall(r"\b(?:\d{1,3}\.){3}\d{1,3}\b", text):
        if address.startswith("127."):
            continue
        assert re.fullmatch(r"192\.168\.1\.5\d", address), address
