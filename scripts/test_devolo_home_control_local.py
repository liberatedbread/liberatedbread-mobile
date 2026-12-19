"""Offline fake-session checks for devolo's bounded local gateway profile."""

import base64
from pathlib import Path
from urllib.parse import urljoin, urlsplit

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = REPO_ROOT / "device-specs" / "devices" / "devolo-home-control.yaml"
GATEWAY = "192.168.1.50"
ACCOUNT_UUID = "00000000-0000-0000-0000-000000000000"
LOCAL_PASSKEY = "synthetic-passkey"


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def local_gateway(spec: dict) -> dict:
    return spec["protocol_details"]["local_gateway"]


class FakeResponse:
    def __init__(
        self,
        status_code: int,
        url: str,
        json_body: dict | None = None,
        headers: dict | None = None,
    ) -> None:
        self.status_code = status_code
        self.url = url
        self._json_body = json_body
        self.headers = headers or {}

    def json(self) -> dict:
        if self._json_body is None:
            raise ValueError("response has no JSON body")
        return self._json_body


class FakeSession:
    """A cookie-retaining offline transport; no socket is opened."""

    def __init__(
        self,
        local_gateway: dict,
        portal_status: int = 200,
        link_host: str = GATEWAY,
    ) -> None:
        session = local_gateway["session"]
        self.local_gateway = local_gateway
        self.portal_url = (
            f"{session['scheme']}://{GATEWAY}:{session['port']}{session['portal_path']}"
        )
        self.link_url = (
            f"{session['scheme']}://{link_host}:{session['port']}"
            "/portal/bootstrap/synthetic"
        )
        self.final_url = (
            f"{session['scheme']}://{link_host}:{session['port']}/root/index.html"
        )
        self.portal_status = portal_status
        self.cookies: dict[str, str] = {}
        self.calls: list[dict] = []

    def _headers(self, supplied: dict | None) -> dict:
        headers = dict(supplied or {})
        if self.cookies:
            headers["Cookie"] = "; ".join(
                f"{name}={value}" for name, value in self.cookies.items()
            )
        return headers

    def get(self, url: str, headers: dict | None = None) -> FakeResponse:
        headers = self._headers(headers)
        self.calls.append({"method": "GET", "url": url, "headers": headers})
        if url == self.portal_url:
            return FakeResponse(
                self.portal_status,
                url,
                {"link": self.link_url},
            )
        if url == self.link_url:
            self.cookies["mprm_session"] = "synthetic-cookie"
            return FakeResponse(302, url, headers={"Location": self.final_url})
        if url == self.final_url:
            return FakeResponse(200, url, {})
        raise AssertionError(f"unexpected offline GET: {url}")

    def post(self, url: str, json: dict) -> FakeResponse:
        headers = self._headers(None)
        self.calls.append(
            {"method": "POST", "url": url, "headers": headers, "json": json}
        )
        expected_url = urljoin(
            f"{urlsplit(url).scheme}://{urlsplit(url).netloc}/",
            self.local_gateway["session"]["rpc_path"],
        )
        assert url == expected_url
        assert json["method"] == self.local_gateway["session"]["read_only_probe"]
        assert headers.get("Cookie") == "mprm_session=synthetic-cookie"
        return FakeResponse(200, url, {"jsonrpc": "2.0", "id": 1, "result": []})


def assert_same_gateway(candidate_url: str, pinned_origin: str) -> None:
    candidate = urlsplit(candidate_url)
    pinned = urlsplit(pinned_origin)
    candidate_endpoint = (candidate.scheme, candidate.hostname, candidate.port)
    pinned_endpoint = (pinned.scheme, pinned.hostname, pinned.port)
    if candidate_endpoint != pinned_endpoint:
        raise ValueError("portal link or redirect escaped the pinned gateway")


def establish_local_session(
    transport: FakeSession,
    gateway_host: str,
    account_uuid: str,
    local_passkey: str,
    local_gateway: dict,
) -> str:
    """Transcribe protocol_details.local_gateway.session."""
    session = local_gateway["session"]
    origin = f"{session['scheme']}://{gateway_host}:{session['port']}"
    basic = base64.b64encode(
        f"{account_uuid}:{local_passkey}".encode("utf-8")
    ).decode("ascii")
    portal = transport.get(
        origin + session["portal_path"],
        headers={"Authorization": f"Basic {basic}"},
    )
    if not 200 <= portal.status_code < 300:
        raise ValueError("portal authentication failed")

    link = portal.json()["link"]
    for _ in range(4):
        assert_same_gateway(link, origin)
        response = transport.get(link)
        if 300 <= response.status_code < 400:
            link = urljoin(link, response.headers["Location"])
            continue
        if not 200 <= response.status_code < 300:
            raise ValueError("link did not establish a session")
        final = urlsplit(response.url)
        assert_same_gateway(response.url, origin)
        return f"{final.scheme}://{final.netloc}/"
    raise ValueError("too many portal redirects")


def test_cached_pair_establishes_cookie_session_without_cloud(
    local_gateway: dict,
) -> None:
    transport = FakeSession(local_gateway)
    base = establish_local_session(
        transport,
        GATEWAY,
        ACCOUNT_UUID,
        LOCAL_PASSKEY,
        local_gateway,
    )
    assert base == "http://192.168.1.50:80/"

    expected_basic = base64.b64encode(
        f"{ACCOUNT_UUID}:{LOCAL_PASSKEY}".encode("utf-8")
    ).decode("ascii")
    assert transport.calls[0]["url"] == transport.portal_url
    assert transport.calls[0]["headers"]["Authorization"] == (
        f"Basic {expected_basic}"
    )
    assert [call["url"] for call in transport.calls[:3]] == [
        transport.portal_url,
        transport.link_url,
        transport.final_url,
    ]
    assert transport.calls[2]["headers"]["Cookie"] == (
        "mprm_session=synthetic-cookie"
    )

    session = local_gateway["session"]
    probe = transport.post(
        urljoin(base, session["rpc_path"]),
        json={
            "jsonrpc": "2.0",
            "id": 1,
            "method": session["read_only_probe"],
            "params": [],
        },
    )
    assert probe.json()["result"] == []
    assert transport.calls[-1]["headers"]["Cookie"] == (
        "mprm_session=synthetic-cookie"
    )
    assert urljoin(base, session["events_path"]) == (
        "http://192.168.1.50:80/remote/events/"
    )
    assert all(call["url"].startswith(base) for call in transport.calls)


def test_portal_http_error_is_not_accepted_even_with_a_link(
    local_gateway: dict,
) -> None:
    transport = FakeSession(local_gateway, portal_status=503)
    with pytest.raises(ValueError, match="portal authentication failed"):
        establish_local_session(
            transport,
            GATEWAY,
            ACCOUNT_UUID,
            LOCAL_PASSKEY,
            local_gateway,
        )
    assert len(transport.calls) == 1
    assert not transport.cookies


def test_returned_link_cannot_escape_the_pinned_gateway(
    local_gateway: dict,
) -> None:
    transport = FakeSession(local_gateway, link_host="192.168.1.51")
    with pytest.raises(ValueError, match="escaped the pinned gateway"):
        establish_local_session(
            transport,
            GATEWAY,
            ACCOUNT_UUID,
            LOCAL_PASSKEY,
            local_gateway,
        )
    assert len(transport.calls) == 1
    assert not transport.cookies


def test_cloud_dependency_export_and_recovery_boundaries(
    spec: dict, local_gateway: dict
) -> None:
    assert spec["cloud"]["required"] is False
    dependency = local_gateway["cloud_dependency"]
    assert dependency["cached_credential_local_management"] is False
    assert dependency["fresh_credential_acquisition"] is True
    assert "No recovered path in the shipped client" in dependency["local_mint_or_rotation"]

    minimal = local_gateway["credentials"]["minimal_independent_client_export"]
    assert minimal["required"] == ["gateway_id", "account_uuid", "local_passkey"]
    stock = local_gateway["credentials"]["stock_app_restore"]
    assert "complete default preferences file" in stock["preserve"]
    assert "Insufficient" in stock["pair_only_result"]
    cache_risks = " ".join(local_gateway["credentials"]["cache_loss_and_handling"])
    assert "logout" in cache_risks
    assert "empty/invalid" in cache_risks

    recovery = local_gateway["stock_app_recovery"]
    assert recovery["cold_login_budget_ms"] == 1500
    assert "401/403/500/503" in recovery["http_error_fallback"]
    assert "non-HTTP" in recovery["http_error_fallback"]


def test_discovery_port_and_operation_scope(local_gateway: dict) -> None:
    discovery = local_gateway["discovery"]
    assert discovery["app_evidence"]["service_type"] == "_http._tcp.local."
    assert discovery["app_evidence"]["app_query_literal"] == "_http._tcp."
    assert discovery["app_evidence"]["advertised_port_used"] is False
    assert discovery["app_evidence"]["effective_port"] == 80
    assert discovery["independent_client_evidence"]["service_type"] == (
        "_dvl-deviceapi._tcp.local."
    )
    assert discovery["selection"]["pin_required"] is True
    assert "never accept the first" in discovery["selection"]["rule"]

    session = local_gateway["session"]
    assert session["port"] == 80
    assert session["portal_path"] == "/dhlp/portal/full"
    assert session["rpc_path"] == "remote/json-rpc"
    assert session["events_path"] == "/remote/events/"
    assert session["retain_cookies"] is True
    assert session["read_only_probe"] == "FIM/getItemsMetadata"

    excluded = " ".join(local_gateway["excluded_operations"])
    for operation in ("pairing", "reset", "unregistration", "credential"):
        assert operation in excluded
    assert "commands" not in local_gateway
    assert "http_endpoints" not in local_gateway


def test_no_new_generic_gateway_command_surface(spec: dict) -> None:
    assert not spec.get("commands")
    assert not spec.get("http_endpoints")
    assert not spec.get("websocket")
