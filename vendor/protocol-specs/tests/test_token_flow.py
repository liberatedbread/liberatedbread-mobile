# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Proves a `token_flow` can be executed from the spec alone.

`token_flow` (schema `$defs.setup_method.token_flow`) is the executable form of
a `cloud_account` onboarding method: the ordered HTTP calls that turn an
account sign-in into the per-device credentials a client stores.

These run every flow in the repo through `scripts/_token_flow.py`, which knows
nothing about any vendor, with replies made up in the vendors' shape. They hold
the specs to two things: that each flow is consistent (no `capture:` used before
it is produced, no dangling `input:`/`handshake:`/request id), and that the
requests go out as the vendor wants them and yield the credentials their
`issues_credentials` promise. The runner carries somebody's account password, so
the last two parts check how it treats that: a reply can't point it at an odd
address, and no server gets it that can't prove who it is.

The ECDH seal in eufyMake's flow is stubbed, because the standard library has no
P-256. What the test holds that spec to is the wiring: the sealed password and
the ephemeral public key land in the right body fields. As with the rest of this
repo: self-consistent and implementable, not proven on the wire.
"""

from __future__ import annotations

import datetime
import ipaddress
import json
import re
import ssl
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs

import pytest

import _token_flow as flow
from catalogue import catalogue, load_spec

_PLACEHOLDER = re.compile(r"\{([a-zA-Z0-9_]+)\}")
_SOURCE_KINDS = ("input", "capture", "literal", "handshake", "credential")


# --------------------------------------------------------------------------- #
# Loading: find every method that carries a token_flow, across all specs.
# --------------------------------------------------------------------------- #
def _methods_with_flows():
    found = []
    for stem, spec in catalogue().items():
        methods = spec.get("device", {}).get("setup", {}).get("methods", []) or []
        found += [(stem, method) for method in methods if "token_flow" in method]
    return found


FLOWS = _methods_with_flows()
FLOW_IDS = [name for name, _ in FLOWS]


def _load(stem):
    return dict(FLOWS)[stem]


class Vendor:
    """Stands in for the vendor's servers: gives these replies in turn, and remembers what it was sent."""

    def __init__(self, *replies):
        self.replies = [reply if isinstance(reply, tuple) else (200, reply) for reply in replies]
        self.asked = []

    def __call__(self, method, url, headers, body):
        self.asked.append((method, url, headers, body))
        return self.replies[len(self.asked) - 1]


# --------------------------------------------------------------------------- #
# Generic consistency: holds for every token_flow in the repo.
# --------------------------------------------------------------------------- #
@pytest.mark.parametrize("method", [m for _, m in FLOWS], ids=FLOW_IDS)
def test_every_source_and_placeholder_resolves_in_order(method):
    flow = method["token_flow"]
    inputs = {i["name"] for i in flow.get("inputs", [])}
    handshakes = set(flow.get("handshakes", {}))
    produced = set()  # captures available so far, in request order
    req_ids = []

    def check_source(expr, where):
        kind, _, rest = expr.partition(":")
        assert kind in _SOURCE_KINDS, f"{where}: bad source {expr!r}"
        if kind == "input":
            assert rest in inputs, f"{where}: input:{rest} not declared"
        elif kind == "capture":
            assert rest in produced, f"{where}: capture:{rest} used before produced"
        elif kind == "handshake":
            name = rest.split(".", 1)[0]
            assert name in handshakes, f"{where}: handshake:{name} not declared"

    for req in flow["requests"]:
        rid = req["id"]
        for name in _PLACEHOLDER.findall(req["path"]):
            assert name in inputs or name in produced, (
                f"{rid}: path placeholder {{{name}}} not an input or prior capture"
            )
        host = req.get("host")
        if host and host.get("source") == "capture":
            assert host["capture"] in produced, f"{rid}: host capture used too early"
        for header in req.get("headers", []):
            if not header.get("optional"):
                check_source(header["source"], f"{rid} header {header['name']}")
        for field in req.get("body", []):
            if not field.get("optional"):
                check_source(field["source"], f"{rid} body {field['field']}")
            else:
                # Optional fields may name their own request's capture (a retry
                # value) or a not-required input; only the kind is checked.
                kind = field["source"].split(":", 1)[0]
                assert kind in _SOURCE_KINDS, f"{rid}: bad source {field['source']!r}"
            bare_handshake = field["source"].startswith("handshake:") and "." not in field["source"]
            assert bare_handshake == ("seal_input" in field), (
                f"{rid} body {field['field']}: seal_input must pair with a bare handshake source"
            )
            if "seal_input" in field:
                assert field["seal_input"].startswith("input:")
        for cap in req.get("captures", []):
            produced.add(cap["name"])
        req_ids.append(rid)

    assert len(req_ids) == len(set(req_ids)), f"duplicate request id in {req_ids}"
    # Optional values and prompt pictures may come from a retry, but some request
    # still has to produce them.
    retry_sources = [i["image"] for i in flow.get("inputs", []) if "image" in i]
    for req in flow["requests"]:
        fields = [*req.get("headers", []), *req.get("body", [])]
        retry_sources += [f["source"] for f in fields if f.get("optional")]
    for expr in retry_sources:
        kind, _, rest = expr.partition(":")
        known = {"capture": produced, "input": inputs}.get(kind)
        assert known is None or rest in known, f"nothing supplies {expr!r}"
    for req in flow["requests"]:
        for outcome in req.get("outcomes", []):
            unknown = set(outcome.get("clears", [])) - inputs - produced
            assert not unknown, f"{req['id']}: clears unknown {unknown}"

    result = flow.get("result")
    if result:
        assert result["from"] in req_ids, "result.from is not a request id"
        issues = method.get("issues_credentials", {})
        for name in result.get("per_device", []):
            assert name in issues, f"result.per_device {name!r} not in issues_credentials"
    for name, spec in method.get("issues_credentials", {}).items():
        if "request" in spec:
            assert spec["request"] in req_ids, f"{name}.request {spec['request']!r} unknown"


# --------------------------------------------------------------------------- #
# The iRobot flow, driven against replies shaped like the vendor's.
# --------------------------------------------------------------------------- #
BLID = "3176D6C8B1234567"
ROBOT = {"password": ":1:1486937829:gktkDoYpWaDxCfGh", "name": "Rosie", "sku": "R981020", "softwareVer": "3.x"}
ME = {"country_code": "US", "email": "me+robots@example.com", "password": "p&ss=w\u00f6rd %"}
DIRECTORY = {
    "gigya": {"api_key": "3_test_key", "datacenter_domain": "us1.gigya.com"},
    "current_deployment": "v0.11",
    "deployments": {
        "v005": {"httpBase": "https://old.example.com"},
        "v0.11": {"httpBase": "https://unauth3.prod.iot.irobotapi.com"},
    },
}
SIGNED_IN = {"errorCode": 0, "UID": "abc-uid", "UIDSignature": "sig==", "signatureTimestamp": "1700000000"}


def _roomba(*replies, **inputs):
    vendor = Vendor(*replies)
    return vendor, lambda: flow.run(_load("irobot-roomba"), ME | inputs, vendor)


def test_roomba_flow_yields_the_blid_and_password():
    vendor, run = _roomba(DIRECTORY, SIGNED_IN, {"robots": {BLID: ROBOT, "not a robot": None}})
    (robot,) = run()
    assert (robot.id, robot.entry["name"]) == (BLID, "Rosie")
    assert robot.credentials == {"blid": BLID, "password": ROBOT["password"]}
    assert ROBOT["password"] not in repr(robot)

    discover, gigya, irobot = vendor.asked
    assert discover == (
        "GET", "https://disc-prod.iot.irobotapi.com/v1/discover/endpoints?country_code=US", {}, None,
    )  # fmt: skip
    # A form, with the characters that mean something in one escaped.
    assert gigya[:3] == (
        "POST", "https://accounts.us1.gigya.com/accounts.login",
        {"Content-Type": "application/x-www-form-urlencoded"},
    )  # fmt: skip
    assert parse_qs(gigya[3].decode("ascii"), strict_parsing=True) == {
        "apiKey": ["3_test_key"], "loginID": [ME["email"]], "password": [ME["password"]], "targetEnv": ["mobile"],
    }  # fmt: skip
    # The API base is that of the deployment the directory calls current.
    assert irobot[:3] == (
        "POST", "https://unauth3.prod.iot.irobotapi.com/v2/login", {"Content-Type": "application/json"},
    )  # fmt: skip
    body = json.loads(irobot[3])
    assert body.pop("app_id").startswith("ANDROID-")
    assert body == {
        "assume_robot_ownership": 0,  # the number, as dorita980 sends it
        "gigya": {"uid": "abc-uid", "signature": "sig==", "timestamp": "1700000000"},
    }


def test_the_account_password_only_goes_to_the_sign_in():
    vendor, run = _roomba(DIRECTORY, SIGNED_IN, {"robots": {}})
    assert run() == []
    sent = [str(asked) for asked in vendor.asked]
    assert ["password" in text for text in sent] == [False, True, False]


@pytest.mark.parametrize(
    "replies, meaning, said",
    [
        ([{"current_deployment": "v0.11", "deployments": {}}], "", "gigya"),  # a country that isn't served
        ([DIRECTORY | {"deployments": {}}, SIGNED_IN], "", "http_base"),
        ([DIRECTORY, {"errorCode": 403042, "errorDetails": "invalid loginID or password"}],
         "bad_credentials", 'accounts.us1.gigya.com says "invalid loginID or password"'),
        ([DIRECTORY, {"errorCode": 403120, "errorMessage": "Account temporarily locked out"}],
         "account_locked", "locked out"),
        ([DIRECTORY, {"errorCode": 500001, "errorDetails": "General Server Error"}], "", "General Server Error"),
        ([DIRECTORY, SIGNED_IN, (401, {})], "reauthenticate", "HTTP 401"),
        ([DIRECTORY, SIGNED_IN, (500, {"reason": "no \x1b[2Jrobots"})], "other", "no [2Jrobots"),
        ([DIRECTORY, SIGNED_IN, {"errorMessage": "No mqtt slot"}], "", "No mqtt slot"),  # with a status of 200
        ([DIRECTORY, SIGNED_IN, ["not", "an", "object"]], "", "HTTP 200"),
    ],
)  # fmt: skip
def test_a_refusal_is_told_in_the_vendors_own_words(replies, meaning, said):
    _, run = _roomba(*replies)
    with pytest.raises(flow.FlowError) as stopped:
        run()
    assert stopped.value.meaning == meaning
    assert said in str(stopped.value)
    assert ME["password"] not in str(stopped.value)


def test_the_country_cannot_add_anything_to_the_address():
    vendor = Vendor(DIRECTORY, SIGNED_IN, {"robots": {}})
    flow.run(_load("irobot-roomba"), ME | {"country_code": "US&evil=1#/../x"}, vendor)
    assert vendor.asked[0][1].endswith("/v1/discover/endpoints?country_code=US%26evil%3D1%23%2F..%2Fx")


def test_a_constant_that_reads_as_json_is_sent_as_that_value():
    """The 2025 robots' sign-in asks for its tokens with a flag and an object, not with text."""
    vendor = Vendor(DIRECTORY, SIGNED_IN, {"robots": {BLID: ROBOT}})
    (robot,) = flow.run(_load("irobot-roomba-v4"), ME, vendor)
    body = json.loads(vendor.asked[2][3])
    assert body["multiple_authorizer_token_support"] is True
    assert body["authorizer_params"] == {"devices_per_token": 5}
    assert robot.id == BLID
    assert flow._literal('"0"') == "0"  # in quotes, it is text


# --------------------------------------------------------------------------- #
# The eufyMake E1 flow: list carries secret_key + p2p_did, DSK fetch joins in.
# --------------------------------------------------------------------------- #
def _seal(name, text):
    return f"<{name} of {text}>"


def test_eufymake_e1_flow_yields_the_three_per_device_keys():
    printers = [
        {"station_sn": sn, "station_name": "E1", "secret_key": f"key-{sn}", "p2p_did": f"did-{sn}"}
        for sn in ("Z1", "Z2")
    ]
    keys = [{"station_sn": sn, "dsk_key": f"dsk-{sn}", "expiration": 123} for sn in ("Z2", "Z1")]
    vendor = Vendor(
        {"code": 0, "data": {"auth_token": "tok-123", "user_id": "42", "domain": "https://make-app.ankermake.com"}},
        {"code": 0, "data": printers},
        {"code": 0, "data": {"dsk_keys": keys}},
    )
    me = {"email": "nobody@example.com", "password": "pw", "region": "US"}
    found = flow.run(_load("eufymake-e1"), me, vendor, _seal)

    # The MQTT key and the id come from the list. The P2P key is joined from another reply, in another order.
    assert {d.id: d.credentials for d in found} == {
        sn: {"secret_key": f"key-{sn}", "p2p_did": f"did-{sn}", "dsk_key": f"dsk-{sn}"} for sn in ("Z1", "Z2")
    }
    login, listing, fetch = vendor.asked
    assert login[1] == "https://make-app.ankermake.com/v2/passport/login"
    assert login[2] == {  # and no X-Auth-Token yet
        "App_name": "anker_make", "Model_type": "PC", "Country": "US", "Content-Type": "application/json",
    }  # fmt: skip
    assert json.loads(login[3]) == {  # nothing about a captcha or a code: those are for a second try
        "email": "nobody@example.com",
        "password": "<password_seal of pw>",
        "client_secret_info": {"public_key": "<password_seal.public_key of None>"},
        "ab": "US",
    }
    assert listing[2]["X-Auth-Token"] == "tok-123" and listing[3] == b"{}"
    assert json.loads(fetch[3]) == {"station_sns": ["Z1", "Z2"], "invalid_dsks": {}}


def test_a_printer_without_keys_does_not_cost_you_the_others():
    printers = [{"station_sn": "Z1"}, {"station_sn": "Z2", "secret_key": "k"}]
    login = {"code": 0, "data": {"auth_token": "t", "domain": "https://make-app.ankermake.com"}}
    for keys in ({}, {"dsk_keys": None}, {"dsk_keys": [{"station_sn": "Z2"}, None]}):
        vendor = Vendor(login, {"code": 0, "data": printers}, {"code": 0, "data": keys})
        found = flow.run(_load("eufymake-e1"), {"email": "", "password": "", "region": "US"}, vendor, _seal)
        assert {d.id: d.credentials for d in found} == {"Z1": {}, "Z2": {"secret_key": "k"}}


@pytest.mark.parametrize("region, host", [("CA", "make-app"), ("DE", "make-app-eu")])
def test_eufymake_e1_regions_pick_the_host(region, host):
    vendor = Vendor({"code": 26006, "data": None})
    with pytest.raises(flow.FlowError) as stopped:
        flow.run(_load("eufymake-e1"), {"email": "", "password": "", "region": region}, vendor, _seal)
    assert stopped.value.meaning == "bad_credentials"
    assert vendor.asked[0][1].startswith(f"https://{host}.ankermake.com/")


def _attempt(request, values, reply):
    """One try at a call, as a client makes it that can ask a person for more.

    Returns the headers and fields it sends, and what the reply means.
    """
    _, _, headers, body = flow._call(request, values)
    outcome = flow._outcome(request, 200, reply)
    for name in (outcome or {}).get("clears", []):  # before the captures, which may bring a fresh one
        values.input.pop(name, None)
        values.capture.pop(name, None)
    flow._keep(request, reply, values)
    return headers, json.loads(body), "success" if outcome is None else outcome.get("meaning", "")


def test_eufymake_e1_login_survives_a_captcha_and_a_second_factor():
    token_flow = _load("eufymake-e1")["token_flow"]
    details = load_spec("eufymake-e1")["protocol_details"]["account_login"]
    login = token_flow["requests"][0]
    image = {i["name"]: i.get("image") for i in token_flow["inputs"]}["captcha_answer"]
    values = flow._Values({"email": "nobody@example.com", "password": "pw", "region": "US"}, _seal)

    captcha = json.loads(details["captcha"]["synthetic_reply_json"])
    headers, body, meaning = _attempt(login, values, captcha)
    assert meaning == "captcha_required"
    assert "X-Auth-Token" not in headers
    assert not {"captcha_id", "answer", "verify_code"} & set(body)
    assert values.get(image).startswith("data:image/png;base64,")

    # A wrong answer brings a new id, and the next attempt has to use that one.
    values.input["captcha_answer"] = "wrong"
    refused = {"code": 100033, "data": {**captcha["data"], "captcha_id": "second"}}
    _, body, meaning = _attempt(login, values, refused)
    assert (body["captcha_id"], body["answer"]) == (captcha["data"]["captcha_id"], "wrong")
    assert meaning == "captcha_invalid"
    assert "captcha_answer" not in values.input

    # Code 0, but not signed in.
    values.input["captcha_answer"] = "right"
    second = json.loads(details["second_factor"]["synthetic_reply_json"])
    assert second["code"] == login["success"]["equals"]
    _, body, meaning = _attempt(login, values, second)
    assert (body["captcha_id"], body["answer"]) == ("second", "right")
    assert meaning == "second_factor_required"

    # A wrong code: the temporary token is still good, the code is not.
    values.input["verification_code"] = "000000"
    expired = {"code": 26051, "data": None}
    _, body, meaning = _attempt(login, values, expired)
    assert not {"captcha_id", "answer"} & set(body)  # the accepted captcha is spent
    assert meaning == "second_factor_invalid"
    assert "verification_code" not in values.input

    values.input["verification_code"] = "123456"
    done = {"code": 0, "data": {"auth_token": "real", "user_id": "42", "fa_info": {"step": 0}}}
    headers, body, meaning = _attempt(login, values, done)
    assert (headers["X-Auth-Token"], headers["Country"]) == ("temporary", "US")
    assert body["verify_code"] == "123456"
    assert meaning == "success"
    assert values.capture["auth_token"] == "real"

    # The runner itself makes one try, so it stops at the first of these.
    vendor = Vendor(second)
    with pytest.raises(flow.FlowError) as stopped:
        flow.run(_load("eufymake-e1"), {"email": "", "password": "", "region": "US"}, vendor, _seal)
    assert stopped.value.meaning == "second_factor_required" and len(vendor.asked) == 1


def test_a_flow_that_needs_encryption_we_lack_sends_nothing():
    vendor = Vendor()
    with pytest.raises(flow.FlowError, match="password_seal"):
        flow.run(_load("eufymake-e1"), {"email": "", "password": "", "region": "US"}, vendor)
    assert vendor.asked == []


def test_eufymake_e1_mqtt_and_dsk_keys_are_distinct_credentials():
    """The whole point of the correction: two different per-device keys."""
    issues = _load("eufymake-e1")["issues_credentials"]
    assert issues["secret_key"]["request"] == "list_printers"
    assert issues["dsk_key"]["request"] == "fetch_dsk"
    assert "3DPrintAnkerMake" in issues["secret_key"]["notes"]  # the fixed MQTT IV
    assert "P2P" in issues["dsk_key"]["notes"]


# --------------------------------------------------------------------------- #
# Captured values are untrusted: URLs stay https, hosts stay hostnames, and a
# secret input never comes back out as a stored credential.
# --------------------------------------------------------------------------- #
@pytest.mark.parametrize("method", [m for _, m in FLOWS], ids=FLOW_IDS)
def test_every_flow_url_is_https_or_comes_from_a_checked_capture(method):
    for req in method["token_flow"]["requests"]:
        host = req.get("host")
        if host and host["source"] == "literal":
            assert host["value"].startswith("https://"), req["id"]
        elif host and host["source"] == "region_table":
            table = host["table"]
            for value in [table["default"], *(g["host"] for g in table.get("groups", []))]:
                assert value.startswith("https://"), req["id"]
        elif not host and not req["path"].startswith("{"):
            # A placeholder may sit in the host, as in accounts.{datacenter};
            # the scheme itself is never one.
            assert req["path"].startswith("https://"), req["id"]
        # Otherwise the base is a capture, which the runner checks when it has one.


@pytest.mark.parametrize(
    "datacenter",
    ["evil.example/x?", "evil.example/x", "us1.gigya.com@evil.example", "evil.example:8443", "evil.example#",
     "us1 gigya.com", "us1.gigya.com\nevil", "us1..com", "-.com", ""],
)  # fmt: skip
def test_a_captured_host_that_is_not_a_hostname_is_refused(datacenter):
    vendor, run = _roomba(DIRECTORY | {"gigya": {"api_key": "k", "datacenter_domain": datacenter}})
    with pytest.raises(flow.FlowError, match="nothing was sent"):
        run()
    assert len(vendor.asked) == 1  # so the password went nowhere


@pytest.mark.parametrize(
    "base",
    ["http://unauth3.prod.iot.irobotapi.com", "https://user@evil.example", "ftp://evil.example",
     "https://evil.example\\@good.example", "https://evil.example?", "https://evil.example#x", "https://[::1]",
     "https://192.168.1.50", "https://evil.example\n", "//evil.example", None, ""],
)  # fmt: skip
def test_a_captured_base_url_must_stay_https_with_a_plain_host(base):
    vendor, run = _roomba(DIRECTORY | {"deployments": {"v0.11": {"httpBase": base}}}, SIGNED_IN)
    with pytest.raises(flow.FlowError, match="nothing was sent"):
        run()
    assert len(vendor.asked) == 2


@pytest.mark.parametrize(
    "domain, base",
    [
        ("make-app.ankermake.com", "https://make-app.ankermake.com"),  # no scheme: https is assumed
        ("https://make-app.ankermake.com:8443/api/", "https://make-app.ankermake.com:8443/api"),
        ("http://make-app.ankermake.com", None),
    ],
)
def test_the_eufymake_api_host_capture_must_stay_https(domain, base):
    vendor = Vendor({"code": 0, "data": {"auth_token": "t", "domain": domain}}, {"code": 401})
    with pytest.raises(flow.FlowError):
        flow.run(_load("eufymake-e1"), {"email": "", "password": "", "region": "US"}, vendor, _seal)
    assert [url for _, url, _, _ in vendor.asked[1:]] == ([f"{base}/v1/app/query_fdm_list"] if base else [])


@pytest.mark.parametrize("method", [m for _, m in FLOWS], ids=FLOW_IDS)
def test_no_secret_input_is_an_issued_credential(method):
    """A secret input (a password, a one-time code) is used and never stored."""
    secrets = {i["name"] for i in method["token_flow"].get("inputs", []) if i.get("secret")}
    for name, issued in (method.get("issues_credentials") or {}).items():
        for key in ("source", "reply_path"):
            value = str(issued.get(key) or "")
            assert not any(value == f"input:{s}" for s in secrets), f"{name}.{key}"


def test_a_secret_input_never_comes_back_as_a_stored_value():
    """Run both real flows with distinctive secrets and look for them in the output."""
    secret = "S3cret-Never-Stored"
    _, roomba = _roomba(DIRECTORY, SIGNED_IN, {"robots": {BLID: ROBOT}}, password=secret)
    vendor = Vendor(
        {"code": 0, "data": {"auth_token": "t", "domain": "https://make-app.ankermake.com"}},
        {"code": 0, "data": [{"station_sn": "Z1", "secret_key": "k", "p2p_did": "d"}]},
        {"code": 0, "data": {"dsk_keys": [{"station_sn": "Z1", "dsk_key": "x"}]}},
    )
    me = {"email": "n@example.com", "password": secret, "region": "US", "verification_code": secret}
    found = roomba() + flow.run(_load("eufymake-e1"), me, vendor, _seal)
    assert [len(device.credentials) for device in found] == [2, 3]
    assert not any(secret in repr(device.credentials) for device in found)


# --------------------------------------------------------------------------- #
# Reading a reply, and making a call for real, against a server on this computer.
# --------------------------------------------------------------------------- #
@pytest.mark.parametrize(
    "path, want",
    [
        ("a.b[1].c", 2),
        ("a.b[].c", [1, 2]),
        ("map[v0.11].base", "x"),
        ("", {"a": {"b": [{"c": 1}, {"c": 2}]}, "map": {"v0.11": {"base": "x"}}}),
    ],
)
def test_a_reply_path_leads_somewhere(path, want):
    assert flow.dig({"a": {"b": [{"c": 1}, {"c": 2}]}, "map": {"v0.11": {"base": "x"}}}, path) == want


@pytest.mark.parametrize("path", ["x", "a.x", "a[0]", "b[7]", "b[x]", "b.c", "text.c", "none.c", "none[].c"])
def test_a_reply_path_that_leads_nowhere_says_so(path):
    with pytest.raises(flow.MISSING):
        flow.dig({"a": {}, "b": [1], "text": "t", "none": None}, path)


class _Server(BaseHTTPRequestHandler):
    def do_GET(self):
        self.server.got.append(self.rfile.read(int(self.headers.get("Content-Length", 0))))
        status, body = {"/yes": (200, b'{"a": 1}'), "/no": (500, b'{"reason": "no"}'), "/away": (302, b"{}")}.get(
            self.path, (404, b"<html>")
        )
        self.send_response(status)
        if status == 302:
            self.send_header("Location", "/yes")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    do_POST = do_GET

    def log_message(self, *_args):
        pass


@pytest.fixture(scope="module")
def server(tmp_path_factory):
    """An HTTPS server with a certificate of its own. Its ``got`` lists what reached it."""
    x509 = pytest.importorskip("cryptography.x509")
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import ec

    key = ec.generate_private_key(ec.SECP256R1())
    name = x509.Name([x509.NameAttribute(x509.NameOID.COMMON_NAME, "localhost")])
    now = datetime.datetime.now(datetime.timezone.utc)
    names = [x509.DNSName("localhost"), x509.IPAddress(ipaddress.ip_address("127.0.0.1"))]
    cert = (
        x509.CertificateBuilder()
        .subject_name(name)
        .issuer_name(name)
        .public_key(key.public_key())
        .serial_number(1)
        .not_valid_before(now - datetime.timedelta(days=1))
        .not_valid_after(now + datetime.timedelta(days=1))
        .add_extension(x509.SubjectAlternativeName(names), critical=False)
        .add_extension(x509.BasicConstraints(ca=True, path_length=None), critical=True)
        .sign(key, hashes.SHA256())
    )
    pem = tmp_path_factory.mktemp("tls") / "both.pem"
    pem.write_bytes(
        key.private_bytes(
            serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()
        )
        + cert.public_bytes(serialization.Encoding.PEM)
    )
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(pem)
    with HTTPServer(("127.0.0.1", 0), _Server) as httpd:
        httpd.handle_error = lambda *_args: None  # a client that hangs up is the point of one test
        httpd.socket = context.wrap_socket(httpd.socket, server_side=True)
        httpd.pem, httpd.url, httpd.got = pem, f"https://localhost:{httpd.server_port}", []
        threading.Thread(target=httpd.serve_forever, daemon=True).start()
        yield httpd
        httpd.shutdown()


@pytest.fixture
def trusted(server, monkeypatch):
    monkeypatch.setenv("no_proxy", "*")
    monkeypatch.setenv("SSL_CERT_FILE", str(server.pem))
    server.got.clear()
    return server


@pytest.mark.parametrize(
    "path, want", [("/yes", (200, {"a": 1})), ("/no", (500, {"reason": "no"})), ("/away", (302, {}))]
)
def test_a_refusal_is_a_reply_like_any_other_and_a_redirect_is_not_followed(trusted, path, want):
    assert flow.https("POST", trusted.url + path, {}, b"password") == want
    assert trusted.got == [b"password"]  # once


def test_a_web_page_is_no_answer(trusted):
    with pytest.raises(flow.FlowError, match="localhost answered HTTP 404"):
        flow.https("POST", trusted.url + "/page", {}, b"password")


def test_a_server_that_cannot_prove_who_it_is_gets_nothing(server, monkeypatch):
    monkeypatch.setenv("no_proxy", "*")
    server.got.clear()
    with pytest.raises(flow.FlowError, match="CERTIFICATE_VERIFY_FAILED") as stopped:
        flow.https("POST", server.url + "/yes", {}, b"password")
    assert stopped.value.meaning == "unreachable" and server.got == []


@pytest.mark.parametrize("url", ["http://127.0.0.1:9/", "file:///etc/passwd", "https:///x", "accounts.example.com"])
def test_anything_but_https_is_refused(url):
    with pytest.raises(flow.FlowError, match="nothing was sent"):
        flow.https("POST", url, {}, b"password")


def test_a_token_that_would_add_a_header_is_not_sent(trusted):
    with pytest.raises(flow.FlowError, match="nothing was sent") as stopped:
        flow.https("POST", trusted.url + "/yes", {"X-Auth-Token": "tok\r\nX-Evil: 1"}, b"password")
    assert "tok" not in str(stopped.value) and trusted.got == []


def test_a_server_that_is_not_there_is_unreachable(monkeypatch):
    monkeypatch.setenv("no_proxy", "*")
    with pytest.raises(flow.FlowError, match="could not reach 127.0.0.1") as stopped:
        flow.https("GET", "https://127.0.0.1:9/", {}, None)
    assert stopped.value.meaning == "unreachable"
