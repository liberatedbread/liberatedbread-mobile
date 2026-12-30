# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Proves a `token_flow` can be executed from the spec alone.

`token_flow` (schema `$defs.setup_method.token_flow`) is the executable form of
a `cloud_account` onboarding method: the ordered HTTP calls that turn an
account sign-in into the per-device credentials a client stores. Two specs
carry one today — `irobot-roomba.yaml` (a Gigya assertion chained into the
iRobot IoT API) and `eufymake-e1.yaml` (an ECDH-sealed password, then a device
list and a per-device key fetch).

This module transcribes the consumer's side of a `token_flow` using nothing but
the standard library and PyYAML, the way `test_roomba_spec.py` does for the
local handshake. A small executor walks the requests in order, resolves every
`source:`/placeholder against the inputs and the values captured so far, feeds
each request a canned reply, and reads the result out. It proves two things:
that every flow in the repo is internally consistent (no `capture:` used before
it is produced, no dangling `input:`/`handshake:`/request id), and that the two
real flows, run against replies shaped like the vendors', yield the credentials
their `issues_credentials` promise.

It does NOT perform the ECDH seal: there is no stdlib P-256, and the server's
private half is not ours, so a round trip is impossible anyway. The seal is
stubbed, and what the test holds the spec to is the WIRING — that the sealed
password and the ephemeral public key land in the right body fields. As with
the rest of this repo: self-consistent and implementable, not proven on the
wire.
"""

from __future__ import annotations

import json
import re
from urllib.parse import quote, urlsplit

import pytest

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
        for method in methods:
            if "token_flow" in method:
                found.append((f"{stem}.yaml", method))
    return found


FLOWS = _methods_with_flows()
FLOW_IDS = [name for name, _ in FLOWS]


def _load(stem):
    for method in load_spec(stem)["device"]["setup"]["methods"]:
        if "token_flow" in method:
            return method
    raise AssertionError(f"no token_flow in {stem}")


# --------------------------------------------------------------------------- #
# A deliberately small token_flow executor.
# --------------------------------------------------------------------------- #
class FlowError(Exception):
    pass


def _subst(template, scope):
    """Fill {name} placeholders in a path/reply_path from the current scope."""

    def repl(match):
        key = match.group(1)
        if key not in scope:
            raise FlowError(f"unresolved placeholder {{{key}}} in {template!r}")
        return str(scope[key])

    return _PLACEHOLDER.sub(repl, template)


def _dig(body, reply_path, scope):
    """Navigate a dotted reply_path with [index]/[key]/[] segments.

    `[]` means 'collect this field across a list'. A bracketed name that is a
    capture is substituted first (deployments[current_deployment].httpBase).
    """
    path = _subst(reply_path, scope)
    tokens = re.findall(r"[^.\[\]]+|\[\]|\[[^\]]*\]", path)
    cur = body
    for tok in tokens:
        if tok == "[]":
            if not isinstance(cur, list):
                raise FlowError(f"[] on non-list at {reply_path!r}")
            return cur  # caller reads the trailing field off each element
        if tok.startswith("[") and tok.endswith("]"):
            inner = tok[1:-1]
            cur = cur[int(inner)] if inner.lstrip("-").isdigit() else cur[inner]
        else:
            cur = cur[tok]
    return cur


def _collect(body, reply_path, scope):
    """Like _dig, but for a `[]` path returns the field off every element."""
    path = _subst(reply_path, scope)
    if "[]" not in path:
        return _dig(body, reply_path, scope)
    before, after = path.split("[]", 1)
    arr = _dig(body, before.rstrip("."), scope)
    field = after.lstrip(".")
    return [_dig(el, field, {}) if field else el for el in arr]


def _available(expr, inputs, captures):
    """Whether an optional field's source can be resolved on this attempt."""
    kind, _, rest = expr.partition(":")
    if kind == "input":
        return rest in inputs
    if kind == "capture":
        return rest in captures
    return True  # literal / handshake / credential are always available


def _resolve_source(expr, inputs, captures, seal):
    kind, _, rest = expr.partition(":")
    if kind == "input":
        return inputs[rest]
    if kind == "capture":
        return captures[rest]
    if kind == "literal":
        return rest
    if kind == "credential":
        return f"<credential:{rest}>"
    if kind == "handshake":
        name, _, suffix = rest.partition(".")
        return seal(name, suffix or "sealed")
    raise FlowError(f"unknown source kind in {expr!r}")


_HOSTNAME = re.compile(
    r"(?=.{1,253}\Z)(?:(?!-)[A-Za-z0-9-]{1,63}(?<!-)\.)+[A-Za-z][A-Za-z0-9-]{0,62}(?<!-)\Z"
)


def _safe_base(value):
    """A captured base URL, as a client must accept it: https, a plain host."""
    url = str(value) if "://" in str(value) else f"https://{value}"
    _check_url(url)
    return url.rstrip("/")


def _check_url(url):
    parts = urlsplit(url)
    if parts.scheme != "https":
        raise FlowError(f"refusing a non-https URL {url!r}")
    if parts.username is not None or parts.password is not None or "@" in parts.netloc:
        raise FlowError(f"refusing user-info in {url!r}")
    if not _HOSTNAME.match(parts.hostname or ""):
        raise FlowError(f"refusing host {parts.hostname!r} in {url!r}")


def _url(req, inputs, captures):
    """Build a request's URL the way docs/api/spec-format.md tells a client to.

    A value in the host part is validated as a hostname, a captured base must be
    https, and a value in the path or query is percent-encoded.
    """
    scope = {**inputs, **captures}
    path = req["path"]
    host = req.get("host")
    base = ""
    if host:
        if host["source"] == "literal":
            base = host["value"]
        elif host["source"] == "region_table":
            table = host["table"]
            region = inputs.get("region")
            picked = [g["host"] for g in table.get("groups", []) if region in g["regions"]]
            base = picked[0] if picked else table["default"]
        else:
            base = captures[host["capture"]]
        base = _safe_base(base)
    elif path.startswith("{"):
        name, _, path = path[1:].partition("}")
        base = _safe_base(scope[name])
    else:
        scheme, sep, rest = path.partition("://")
        authority, slash, tail = rest.partition("/")
        authority = _subst(authority, scope)
        if not _HOSTNAME.match(authority):  # the whole host, before it is joined to anything
            raise FlowError(f"refusing host {authority!r} built from {req['path']!r}")
        base, path = f"{scheme}{sep}{authority}", f"{slash}{tail}"

    def encoded(match):
        key = match.group(1)
        if key not in scope:
            raise FlowError(f"unresolved placeholder {{{key}}} in {req['path']!r}")
        return quote(str(scope[key]), safe="")

    url = base + _PLACEHOLDER.sub(encoded, path)
    _check_url(url)
    return url


def run_flow(method, inputs, replies, seal=None):
    """Execute a token_flow against canned replies keyed by request id.

    Returns (captures, devices) where devices is the list the `result` block
    enumerates, each a dict of its issued credential values.
    """
    flow = method["token_flow"]
    captures = {}
    seal = seal or (lambda name, part: f"<{name}:{part}>")

    def scope():
        return {**inputs, **captures}

    urls = {}
    for req in flow["requests"]:
        rid = req["id"]
        # Resolving these is the point even though the reply is canned:
        # a placeholder or source that cannot resolve is the bug we catch.
        _subst(req["path"], scope())
        host = req.get("host")
        if host and host.get("source") == "capture":
            captures[host["capture"]]  # must already exist
        urls[rid] = _url(req, inputs, captures)
        for header in req.get("headers", []):
            if header.get("optional") and not _available(header["source"], inputs, captures):
                continue
            _resolve_source(header["source"], inputs, captures, seal)
        for field in req.get("body", []):
            if field.get("optional") and not _available(field["source"], inputs, captures):
                continue  # a retry-only field (captcha, 2FA) absent on this attempt
            _resolve_source(field["source"], inputs, captures, seal)
        reply = replies[rid]
        for cap in req.get("captures", []):
            try:
                captures[cap["name"]] = _collect(reply, cap["reply_path"], scope())
            except (KeyError, IndexError, FlowError):
                # A field that only some replies carry (a captcha id on a
                # captcha_required answer) is simply not produced when absent.
                pass

    devices = _extract_devices(method, replies)
    run_flow.urls = urls  # the last run's URLs, for the tests that look at them
    return captures, devices


def _leaf(reply_path):
    """The final field name of a reply_path ('data[].secret_key' -> secret_key)."""
    return re.split(r"[.\[\]]", reply_path.rstrip("]"))[-1]


def _extract_devices(method, replies):
    """Read the per-device credentials out, following result + issues_credentials.

    Credentials whose `request` is the result's own request are read from each
    device object; credentials from another request are joined back by the
    result's id_field (eufyMake's DSK fetch).
    """
    flow = method["token_flow"]
    result = flow.get("result")
    issues = method.get("issues_credentials", {})
    if not result:
        return []

    from_reply = replies[result["from"]]
    container = result["container"]
    if container == "map":
        mapping = _dig(from_reply, result["key_path"], {})
        devices = [{"_id": k, "_obj": v} for k, v in mapping.items()]
    elif container == "list":
        arr = _dig(from_reply, result["key_path"], {})
        idf = result["id_field"]
        devices = [{"_id": el[idf], "_obj": el} for el in arr]
    else:  # single
        devices = [{"_id": None, "_obj": from_reply}]

    for name in result.get("per_device", []):
        spec = issues[name]
        req = spec.get("request")
        rp = spec["reply_path"]
        if req and req != result["from"]:
            # A secondary request's reply, joined back onto each device. Matched
            # positionally here, since the canned replies share the device order.
            arr = _collect(replies[req], rp, {})
            for dev, value in zip(devices, arr, strict=False):
                dev[name] = value
        elif container == "map" and rp == result["key_path"]:
            for dev in devices:
                dev[name] = dev["_id"]  # the credential IS the map key (the BLID)
        else:
            for dev in devices:
                dev[name] = dev["_obj"].get(_leaf(rp))
    return devices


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
# The iRobot flow, driven against a reply shaped like the vendor's.
# --------------------------------------------------------------------------- #
ROOMBA_BLID = "3176D6C8B1234567"
ROOMBA_PASSWORD = ":1:1486937829:gktkDoYpWaDxCfGh"


def test_roomba_flow_yields_the_blid_and_password():
    method = _load("irobot-roomba")
    inputs = {"country_code": "US", "email": "nobody@example.com", "password": "pw"}
    replies = {
        "discover": {
            "gigya": {"api_key": "3_test_key", "datacenter_domain": "us1.gigya.com"},
            "current_deployment": "v011",
            "deployments": {"v011": {"httpBase": "https://unauth2.prod.iot.irobotapi.com"}},
        },
        "gigya_login": {
            "errorCode": 0,
            "UID": "abc-uid",
            "UIDSignature": "sig==",
            "signatureTimestamp": "1700000000",
        },
        "irobot_login": {
            "robots": {
                ROOMBA_BLID: {
                    "password": ROOMBA_PASSWORD,
                    "name": "Roomba",
                    "sku": "R981020",
                    "softwareVer": "3.x",
                }
            }
        },
    }
    captures, devices = run_flow(method, inputs, replies)

    # The discovery indirection resolved: the deployment named by
    # current_deployment supplied the API base the login was addressed to.
    assert captures["http_base"] == "https://unauth2.prod.iot.irobotapi.com"
    assert captures["gigya_uid"] == "abc-uid"
    assert len(devices) == 1
    dev = devices[0]
    assert dev["blid"] == ROOMBA_BLID
    assert dev["password"] == ROOMBA_PASSWORD


def test_roomba_flow_needs_the_login_base_before_it_can_log_in():
    """Drop the deployment the discovery named and the flow fails at resolve."""
    method = _load("irobot-roomba")
    inputs = {"country_code": "US", "email": "n@e.com", "password": "pw"}
    replies = {
        "discover": {
            "gigya": {"api_key": "k", "datacenter_domain": "us1.gigya.com"},
            "current_deployment": "v011",
            "deployments": {},  # the named deployment is missing
        },
        "gigya_login": {"errorCode": 0, "UID": "u", "UIDSignature": "s", "signatureTimestamp": "1"},
        "irobot_login": {"robots": {}},
    }
    with pytest.raises((FlowError, KeyError)):
        run_flow(method, inputs, replies)


# --------------------------------------------------------------------------- #
# The eufyMake E1 flow: list carries secret_key + p2p_did, DSK fetch joins in.
# --------------------------------------------------------------------------- #
E1_SN = "Z1AB2300000000A1"


def test_eufymake_e1_flow_yields_the_three_per_device_keys():
    method = _load("eufymake-e1")
    inputs = {"email": "nobody@example.com", "password": "pw", "region": "US"}

    sealed = {}

    def seal(name, part):
        # Stubbed seal: records that it was asked for the sealed password and
        # the ephemeral public key, so the test can assert the login wired both.
        sealed[part] = f"{name}/{part}"
        return sealed[part]

    replies = {
        "login": {
            "code": 0,
            "data": {
                "auth_token": "tok-123",
                "user_id": "42",
                "domain": "https://make-app.ankermake.com",
                "token_expires_at": 9999999999,
            },
        },
        "list_printers": {
            "code": 0,
            "data": [
                {
                    "station_sn": E1_SN,
                    "station_name": "E1",
                    "station_model": "E1",
                    "secret_key": "0123456789abcdef0123456789abcdef",
                    "p2p_did": "EUFY-123456-ABCDE",
                }
            ],
        },
        "fetch_dsk": {
            "code": 0,
            "data": {"dsk_keys": [{"station_sn": E1_SN, "dsk_key": "DSK-RAW-abc", "expiration": 123}]},
        },
    }
    captures, devices = run_flow(method, inputs, replies, seal=seal)

    assert captures["auth_token"] == "tok-123"
    assert captures["api_host"] == "https://make-app.ankermake.com"
    assert captures["station_sns"] == [E1_SN]  # the [] capture collected across data[]
    assert sealed["sealed"] and sealed["public_key"]  # both halves of the seal were used

    assert len(devices) == 1
    dev = devices[0]
    assert dev["_id"] == E1_SN
    assert dev["secret_key"] == "0123456789abcdef0123456789abcdef"  # MQTT key, from the list
    assert dev["p2p_did"] == "EUFY-123456-ABCDE"
    assert dev["dsk_key"] == "DSK-RAW-abc"  # P2P key, joined from the DSK fetch


def _classify(req, reply):
    """The outcome a client acts on: outcomes first, in order, then success."""

    def value(path):
        try:
            return _dig(reply, path, {})
        except (KeyError, IndexError, TypeError):
            return None  # absent, so it matches nothing

    for outcome in req["outcomes"]:
        if "reply_path" in outcome:
            wanted = outcome.get("in", [outcome.get("equals")])
            if value(outcome["reply_path"]) in wanted:
                return outcome["meaning"], outcome.get("clears", [])
    success = req["success"]
    done = value(success["reply_path"]) == success["equals"]
    return "success" if done else "other", []


def _attempt(req, inputs, captures, reply):
    """One try at a request: what it sends, what the reply means, what is kept."""

    def filled(items, key):
        return {
            item[key]: _resolve_source(item["source"], inputs, captures, lambda n, p: f"{n}/{p}")
            for item in items
            if not item.get("optional") or _available(item["source"], inputs, captures)
        }

    headers, body = filled(req["headers"], "name"), filled(req["body"], "field")
    meaning, spent = _classify(req, reply)
    for name in spent:  # before the captures, which may bring a fresh one
        inputs.pop(name, None)
        captures.pop(name, None)
    for cap in req["captures"]:
        try:
            captures[cap["name"]] = _collect(reply, cap["reply_path"], {})
        except (KeyError, IndexError, TypeError):
            pass
    return headers, body, meaning


def test_eufymake_e1_login_survives_a_captcha_and_a_second_factor():
    flow = _load("eufymake-e1")["token_flow"]
    details = load_spec("eufymake-e1")["protocol_details"]["account_login"]
    login = flow["requests"][0]
    image = {i["name"]: i.get("image") for i in flow["inputs"]}["captcha_answer"]
    inputs = {"email": "nobody@example.com", "password": "pw", "region": "US"}
    captures = {}

    captcha = json.loads(details["captcha"]["synthetic_reply_json"])
    headers, body, meaning = _attempt(login, inputs, captures, captcha)
    assert meaning == "captcha_required"
    assert "X-Auth-Token" not in headers
    assert not {"captcha_id", "answer", "verify_code"} & set(body)
    assert captures[image.removeprefix("capture:")].startswith("data:image/png;base64,")

    # A wrong answer brings a new id, and the next attempt has to use that one.
    inputs["captcha_answer"] = "wrong"
    refused = {"code": 100033, "data": {**captcha["data"], "captcha_id": "second"}}
    _, body, meaning = _attempt(login, inputs, captures, refused)
    assert (body["captcha_id"], body["answer"]) == (captcha["data"]["captcha_id"], "wrong")
    assert meaning == "captcha_invalid"
    assert "captcha_answer" not in inputs

    # Code 0, but not signed in.
    inputs["captcha_answer"] = "right"
    second = json.loads(details["second_factor"]["synthetic_reply_json"])
    assert second["code"] == login["success"]["equals"]
    _, body, meaning = _attempt(login, inputs, captures, second)
    assert (body["captcha_id"], body["answer"]) == ("second", "right")
    assert meaning == "second_factor_required"

    # A wrong code: the temporary token is still good, the code is not.
    inputs["verification_code"] = "000000"
    expired = {"code": 26051, "data": None}
    _, body, meaning = _attempt(login, inputs, captures, expired)
    assert not {"captcha_id", "answer"} & set(body)  # the accepted captcha is spent
    assert meaning == "second_factor_invalid"
    assert "verification_code" not in inputs

    inputs["verification_code"] = "123456"
    done = {"code": 0, "data": {"auth_token": "real", "user_id": "42", "fa_info": {"step": 0}}}
    headers, body, meaning = _attempt(login, inputs, captures, done)
    assert (headers["X-Auth-Token"], headers["Country"]) == ("temporary", "US")
    assert body["verify_code"] == "123456"
    assert meaning == "success"
    assert captures["auth_token"] == "real"

    # A refusal has `data: null`.
    assert _classify(login, {"code": 26006, "data": None})[0] == "bad_credentials"


def test_eufymake_e1_mqtt_and_dsk_keys_are_distinct_credentials():
    """The whole point of the correction: two different per-device keys."""
    method = _load("eufymake-e1")
    issues = method["issues_credentials"]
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
        # Otherwise the base is a capture, which _url checks at run time.


ROOMBA_REPLIES = {
    "discover": {
        "gigya": {"api_key": "k", "datacenter_domain": "us1.gigya.com"},
        "current_deployment": "v011",
        "deployments": {"v011": {"httpBase": "https://unauth2.prod.iot.irobotapi.com"}},
    },
    "gigya_login": {"errorCode": 0, "UID": "u", "UIDSignature": "s", "signatureTimestamp": "1"},
    "irobot_login": {"robots": {ROOMBA_BLID: {"password": ROOMBA_PASSWORD}}},
}


def _roomba(**discover):
    replies = {**ROOMBA_REPLIES, "discover": {**ROOMBA_REPLIES["discover"], **discover}}
    inputs = {"country_code": "US", "email": "n@example.com", "password": "pw"}
    return run_flow(_load("irobot-roomba"), inputs, replies)


def test_the_roomba_urls_are_https_and_a_query_value_is_encoded():
    method = _load("irobot-roomba")
    inputs = {"country_code": "US&evil=1", "email": "n@example.com", "password": "pw"}
    run_flow(method, inputs, ROOMBA_REPLIES)
    urls = run_flow.urls
    assert all(url.startswith("https://") for url in urls.values())
    assert urls["discover"].endswith("country_code=US%26evil%3D1")
    assert urls["gigya_login"] == "https://accounts.us1.gigya.com/accounts.login"
    assert urls["irobot_login"] == "https://unauth2.prod.iot.irobotapi.com/v2/login"


@pytest.mark.parametrize("gigya", [
    {"api_key": "k", "datacenter_domain": "evil.example/x?"},
    {"api_key": "k", "datacenter_domain": "us1.gigya.com@evil.example"},
    {"api_key": "k", "datacenter_domain": "evil.example:8443#"},
    {"api_key": "k", "datacenter_domain": "us1 gigya.com"},
])
def test_a_captured_host_that_is_not_a_hostname_is_refused(gigya):
    with pytest.raises(FlowError):
        _roomba(gigya=gigya)


@pytest.mark.parametrize("base", [
    "http://unauth2.prod.iot.irobotapi.com",
    "https://user@evil.example",
    "ftp://evil.example",
    "https://evil.example\\@good.example",
])
def test_a_captured_base_url_must_stay_https_with_a_plain_host(base):
    with pytest.raises(FlowError):
        _roomba(deployments={"v011": {"httpBase": base}})


def test_the_eufymake_api_host_capture_must_stay_https():
    method = _load("eufymake-e1")
    inputs = {"email": "n@example.com", "password": "pw", "region": "US"}
    replies = {
        "login": {"code": 0, "data": {"auth_token": "t", "user_id": "1", "domain": "http://evil.example"}},
        "list_printers": {"code": 0, "data": []},
        "fetch_dsk": {"code": 0, "data": {"dsk_keys": []}},
    }
    with pytest.raises(FlowError):
        run_flow(method, inputs, replies)
    replies["login"]["data"]["domain"] = "make-app.ankermake.com"  # no scheme: https is assumed
    run_flow(method, inputs, replies)
    assert run_flow.urls["list_printers"] == "https://make-app.ankermake.com/v1/app/query_fdm_list"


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
    _, roomba = run_flow(
        _load("irobot-roomba"),
        {"country_code": "US", "email": "n@example.com", "password": secret},
        ROOMBA_REPLIES,
    )
    _, e1 = run_flow(
        _load("eufymake-e1"),
        {"email": "n@example.com", "password": secret, "region": "US", "verification_code": secret},
        {
            "login": {"code": 0, "data": {"auth_token": "t", "user_id": "1",
                                          "domain": "https://make-app.ankermake.com"}},
            "list_printers": {"code": 0, "data": [{"station_sn": E1_SN, "secret_key": "k", "p2p_did": "d"}]},
            "fetch_dsk": {"code": 0, "data": {"dsk_keys": [{"station_sn": E1_SN, "dsk_key": "x"}]}},
        },
    )
    assert roomba and e1
    for device in [*roomba, *e1]:
        assert secret not in repr({k: v for k, v in device.items() if k != "_obj"})
