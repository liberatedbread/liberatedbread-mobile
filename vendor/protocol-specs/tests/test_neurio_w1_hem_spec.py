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


def flatten_dotted(obj: dict, prefix: str = "") -> dict:
    """The app's state-path semantics: object keys joined with dots, arrays
    kept whole under their own path, never indexed into."""
    out = {}
    for key, value in obj.items():
        path = f"{prefix}.{key}" if prefix else key
        if isinstance(value, dict):
            out.update(flatten_dotted(value, path))
        elif value is not None:
            out[path] = value
    return out


def test_no_entity_needs_an_array_index(spec):
    # A state_mapping value is a dotted JSON path with no index syntax, and
    # every reading in this reply lives inside an array, so none can bind.
    for entity in spec.get("entities", []):
        mapping = entity["state_mapping"]
        paths = [mapping["value"]]
        if "value_fallback" in mapping:
            paths.append(mapping["value_fallback"]["path"])
        for path in paths:
            assert "[" not in path, (entity["name"], path)
            for sample in (endpoint_example(spec), json.loads(
                spec["payload_formats"]["CurrentSample"]["example"]
            )):
                value = flatten_dotted(sample).get(path)
                assert isinstance(value, (int, float)), (entity["name"], path)
    # Every numeric reading is inside channels/cts, so the dotted flattening
    # of the examples has no numeric leaf an entity could name.
    flat = flatten_dotted(endpoint_example(spec))
    assert not [k for k, v in flat.items() if isinstance(v, (int, float))]
    assert "entities" not in spec
    assert "dotted JSON path" in spec["device"]["notes"]


def test_ct_selection_by_ct_field(spec):
    documented = json.loads(spec["payload_formats"]["CurrentSample"]["example"])
    ct1 = select_ct(documented, 1)
    assert "q_VAR" not in ct1
    assert first_present(ct1, "q_VAR", "q_Var") == 10
    assert select_ct(documented, 4)["p_W"] == 0
    assert "i_A" not in select_ct(documented, 4)


def test_breaker_steps_keep_the_panel_cover_closed(spec):
    steps = spec["device"]["setup"]["methods"]
    texts = [
        step["action"]
        for method in steps
        for step in method.get("steps", [])
        if "breaker" in step["action"]
    ]
    texts += [
        step["action"]
        for step in spec["device"]["setup"]["rejoin"]["steps"]
        if "breaker" in step["action"]
    ]
    assert texts
    for text in texts:
        assert "at its handle" in text and "do not open the panel cover" in text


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
        # 192.168.4.1 is the sensor's own setup address, the same on every unit.
        assert address == "192.168.4.1" or re.fullmatch(r"192\.168\.1\.5\d", address), address
