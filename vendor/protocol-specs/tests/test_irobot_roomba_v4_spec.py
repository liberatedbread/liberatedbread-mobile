"""Independent Roomba V4 signature, token-shape and command checks."""

import base64
import hashlib
import hmac
import json
from pathlib import Path

import yaml

import _token_flow as flow

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load(
    (ROOT / "device-specs/devices/irobot-roomba-v4.yaml").read_text(encoding="utf-8")
)
DETAILS = SPEC["protocol_details"]


def test_gigya_authenticated_request_signature_vector():
    vector = DETAILS["gigya_authenticated_requests"]["synthetic_vector"]
    secret = base64.b64decode(vector["session_secret_base64"])
    assert secret == b"synthetic-secret"
    signature = base64.urlsafe_b64encode(
        hmac.new(secret, vector["canonical"].encode("ascii"), hashlib.sha1).digest()
    ).decode("ascii")
    assert signature == vector["expected_sig"]
    assert vector["canonical"].startswith("POST&https%3A%2F%2F")


def test_exact_custom_authorizer_headers_and_transport():
    websocket = DETAILS["iot_custom_authorizer"]["websocket"]
    assert websocket["port"] == 443
    assert "alpn" not in websocket
    assert websocket["path"] == "/mqtt"
    direct_tls = DETAILS["iot_custom_authorizer"]["direct_tls"]
    assert direct_tls["port"] == 443
    assert direct_tls["alpn"] == "x-amzn-mqtt-ca"
    assert websocket["keepalive_seconds"] == 20
    assert set(websocket["headers"]) == {
        "x-irobot-auth",
        "X-Amz-CustomAuthorizer-Name",
        "X-Amz-CustomAuthorizer-Signature",
    }
    assert "User-Agent" not in websocket["headers"]
    assert websocket["forbidden_extra_headers"] == ["User-Agent"]
    lifecycle = DETAILS["iot_custom_authorizer"]["token_lifecycle"]
    assert lifecycle["refresh_interval_seconds"] < lifecycle["expected_lifetime_seconds"]


def mqtt_credentials(response, blid):
    """What the spec's own paths find for a robot in a /v2/login reply."""
    (method,) = SPEC["device"]["setup"]["methods"]
    found = flow._credentials(method, {"irobot_login": response}, {}, blid)
    return {name: value for name, value in found.items() if name.startswith("iot_") or name == "client_id"}


def token_for(*blids):
    """A made-up token. Like a real one, it is base64 of a JSON object that lists its robots."""
    claims = {"clientid": "synthetic-client", "devices": dict.fromkeys(blids, 1)}
    return base64.b64encode(json.dumps(claims).encode("utf-8")).decode("ascii")


def test_top_level_and_connection_token_response_shapes():
    top_level = {
        "iot_token": "top-token",
        "iot_signature": "top-signature",
        "iot_authorizer_name": "top-authorizer",
        "iot_clientid": "top-client",
    }
    assert mqtt_credentials(top_level, "BLID") == {
        "iot_token": "top-token",
        "iot_signature": "top-signature",
        "iot_authorizer_name": "top-authorizer",
        "client_id": "top-client",
    }

    listed = {
        "connection_tokens": [
            {
                "iot_token": token_for("OTHER"),
                "iot_signature": "other-signature",
                "iot_authorizer_name": "other-authorizer",
                "client_id": "other-client",
                "devices": ["OTHER"],
            },
            {
                "iot_token": token_for("BLID", "SECOND"),
                "iot_signature": "selected-signature",
                "iot_authorizer_name": "selected-authorizer",
                "client_id": "selected-client",
                "devices": ["BLID", "SECOND"],
            },
        ]
    }
    assert mqtt_credentials(listed, "BLID") == {
        "iot_token": token_for("BLID", "SECOND"),
        "iot_signature": "selected-signature",
        "iot_authorizer_name": "selected-authorizer",
        "client_id": "selected-client",
    }
    assert mqtt_credentials(listed, "UNKNOWN") == {}


def test_token_claims_are_json_not_a_client_derived_secret():
    claims = {
        "cognito_id": "synthetic-account",
        "clientid": "synthetic-client",
        "expires_ts": 1766330300,
        "devices": {"BLID": 1},
    }
    token = base64.urlsafe_b64encode(json.dumps(claims).encode("utf-8")).decode("ascii")
    decoded = json.loads(base64.urlsafe_b64decode(token))
    assert decoded["clientid"] == claims["clientid"]
    assert "BLID" in decoded["devices"]
    assert decoded["expires_ts"] > 1766330000
    assert "signature_boundary" in DETAILS["iot_custom_authorizer"]


def test_command_topics_examples_and_advanced_boundaries():
    topics = DETAILS["topics"]
    prefix = "v011-irbthbu"
    blid = "BLID"
    assert topics["commands"].format(irbtTopics=prefix, blid=blid) == (
        "v011-irbthbu/things/BLID/cmd"
    )
    assert topics["commands"] != topics["shadow_update"]
    for _name, command in SPEC["commands"].items():
        arguments = command["arguments"]
        assert arguments["initiator"] == "localApp"
        assert command["path"] == "{irbtTopics}/things/{blid}/cmd"
        assert command["parameters"]["irbtTopics"]["required"] is True
        assert command["parameters"]["blid"]["required"] is True
        if "example_body" in command:
            body = json.loads(command["example_body"])
            assert body["command"] == arguments["command"]
            assert body["initiator"] == "localApp"
            assert isinstance(body["time"], int)
    assert SPEC["commands"]["find"]["locate"] == "sound"
    assert "advanced" not in SPEC["commands"]["find"]
    assert not SPEC["commands"]["reset"].get("advanced")
    assert SPEC["commands"]["start_on_demand_ota"]["advanced"] is True


def test_firmware_entry_and_legacy_boundary():
    feature = SPEC["features"][0]
    dfu = feature["dfu"]
    assert dfu["mechanisms"] == ["vendor_cloud"]
    assert dfu["enter"]["command"] == "start_on_demand_ota"
    assert SPEC["commands"][dfu["enter"]["command"]]["advanced"] is True
    assert SPEC["local_access"]["status"] == "native"
    assert SPEC["local_access"]["internet_block_safe"] is False
    assert "w155040_local_mqtt" in DETAILS
    # The schema reserves "capture-verified" for captures this project holds, and
    # it holds none for this device.
    assert SPEC["device"]["testing"]["status"] == "untested"
    assert "detail" not in SPEC["device"]["testing"]
    assert DETAILS["aws_sigv4"]["not_mqtt"].startswith("Cognito SigV4 is for HTTPS")
