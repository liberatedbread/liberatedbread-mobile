"""Offline conformance checks for Brava's recovered mobile protocol."""

from pathlib import Path
import re

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = REPO_ROOT / "device-specs" / "devices" / "brava-oven.yaml"


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def devicenet(spec: dict) -> dict:
    return spec["protocol_details"]["protocols"]["devicenet_socketio"]


def normalize_topic(topic: str) -> str:
    """Transcribe topics.normalization.ordered_operations."""
    return topic.replace(":", "").replace("-", "_").lower()


def ack_matches(publication: dict, acknowledgement: dict, rule: dict) -> bool:
    """Transcribe acknowledgement.match using its declared field names."""
    assert rule["match"] == "requestId == id"
    return acknowledgement[rule["ack_id_field"]] == publication[rule["request_id_field"]]


def test_mobile_auth_is_email_password_and_website_otp_is_separate(spec: dict) -> None:
    rest = spec["protocol_details"]["protocols"]["rest_api"]
    mobile = rest["mobile_auth"]
    website = rest["website_login"]

    assert mobile["method"] == "POST"
    assert mobile["path"] == "/auth/mobile/token"
    assert mobile["auth_base"] == "https://api-94063.brava.com/auth/mobile"
    assert mobile["auth_base"] + "/token" == mobile["auth_base"].replace(
        "/auth/mobile", mobile["path"]
    )
    assert mobile["request_json"] == "{email,password}"
    assert "unchanged" in mobile["token_use"]
    assert spec["cloud"]["auth"]["endpoint"] == mobile["path"]

    assert website["otp_path"] == "/account/otp/"
    assert website["otp_response_field"] == "onetime_token"
    assert website["devicenet_credential"] is False
    assert website["otp_path"] not in mobile["path"]


def test_complete_auth_json_is_a_sensitive_non_exhaustive_export(spec: dict) -> None:
    owner_export = spec["protocol_details"]["protocols"]["rest_api"]["mobile_auth"][
        "owner_export"
    ]

    assert owner_export["consumed_fields"] == [
        "actorId",
        "token",
        "expires",
        "roles",
        "links",
    ]
    assert owner_export["exhaustive_schema"] is False
    assert "complete raw JSON" in owner_export["preserve"]
    assert "unrecognised fields" in owner_export["preserve"]
    assert "bearer credential" in owner_export["sensitivity"]
    assert "never publish" in owner_export["sensitivity"]


def test_mobile_transport_is_eio3_websocket_only_at_devicenet(
    devicenet: dict,
) -> None:
    assert devicenet["socket_io_client_version"] == "1.7.2"
    assert devicenet["engine_io_client_version"] == "1.8.2"
    assert devicenet["engine_io_protocol"] == 3
    assert devicenet["transports"] == ["websocket"]
    assert devicenet["path"] == "/devicenet/"
    assert devicenet["endpoint"] == "wss://devicenet.brava.com/devicenet/"
    assert devicenet["query"]["EIO"] == 3
    assert devicenet["query"]["transport"] == "websocket"

    earlier_probe = devicenet["separate_eio4_probe"]
    assert earlier_probe["path"] == "/devicenet/socket.io/"
    assert "EIO=4" in earlier_probe["request"]
    assert "transport=polling" in earlier_probe["request"]
    assert "not the mobile client" in earlier_probe["relationship_to_mobile"]


def test_whole_topic_normalization_and_oven_actor_identity(devicenet: dict) -> None:
    topics = devicenet["topics"]
    normalization = topics["normalization"]
    assert normalization["scope"] == "whole_topic"
    assert normalization["ordered_operations"] == [
        "remove every ':'",
        "replace every '-' with '_'",
        "lowercase the complete result",
    ]

    example = normalization["example"]
    assert normalize_topic(example["raw"]) == example["normalized"]
    assert example["normalized"] == "status.request.ovenabcd_efgh_ijkl"
    assert normalize_topic("Production.Event.Actor:ABCD-EFGH") == (
        "production.event.actorabcd_efgh"
    )

    identity = topics["actor_identity"]
    actor = "oven:ABCD-EFGH-IJKL"
    assert re.fullmatch(identity["oven_actor_pattern"], actor)
    assert not re.fullmatch(identity["oven_actor_pattern"], "account:ABCD-EFGH-IJKL")
    assert identity["account_actor_field"] == "auth.actorId"
    assert identity["oven_actor_source"] == "auth.links[]"


def test_ack_framing_matches_request_id_and_has_a_bounded_wait(
    devicenet: dict,
) -> None:
    rule = devicenet["acknowledgement"]
    assert rule["event"] == "ACK"
    assert rule["fields"] == ["code", "topic", "requestId"]
    assert rule["default_timeout_ms"] == 20000
    assert rule["ready_auth_code"] == 200
    for field in ("id", "sentAt", "sequence", "sentAtDeviceEpoch"):
        assert field in devicenet["message_envelope"]

    publication = {
        "id": "synthetic-message-1",
        "sentAt": 0,
        "sequence": 1,
        "sentAtDeviceEpoch": 0,
    }
    acknowledgement = {
        "code": 200,
        "topic": "status.request.ovenabcd_efgh_ijkl",
        "requestId": "synthetic-message-1",
    }
    assert ack_matches(publication, acknowledgement, rule)
    assert not ack_matches(
        publication,
        {**acknowledgement, "requestId": "synthetic-message-2"},
        rule,
    )


def test_qr_linking_is_recovered_without_confusing_xtoken_with_auth(
    spec: dict,
) -> None:
    qr = spec["protocol_details"]["protocols"]["rest_api"]["qr_linking"]
    assert qr["deep_link_path"] == "/appstore/"
    assert qr["operation"] == "xlogin"
    assert qr["approval_path"] == "/auth/mobile/xtoken?deny=false"
    assert qr["rejection_path"] == "/auth/mobile/xtoken?deny=true"
    assert qr["approval_body"] == "{}"
    assert qr["persistent_xtoken"] is False


def test_no_executable_or_generic_oven_controls(spec: dict, devicenet: dict) -> None:
    assert not spec.get("commands")
    assert not spec.get("entities")
    assert not spec.get("http_endpoints")

    remote = devicenet["remote_control"]
    assert remote["documentary_only"] is True
    assert remote["executable"] is False
    assert remote["advanced"] is True
    assert remote["attended"] is True
    assert remote["generic_binding"] is False
    assert remote["physical_start_required"] is True
    assert "physical start" in remote["description"]
    assert "physical start" in spec["device"]["safety_advisory"]["detail"]
