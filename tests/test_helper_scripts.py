# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Small helper scripts: answers that were once wrong without any error."""

from __future__ import annotations

import socket
import threading
import urllib.error
from http.server import BaseHTTPRequestHandler, HTTPServer

import pytest
import yaml

import _lan_discovery as lan
import check_links
import generate_blocklists
import generate_verification_ref
import validate_glyphs
import vector_status
import wemo_control
import wemo_discover
import wemo_setup
from _specs import load_yaml


def test_a_key_written_twice_is_an_error(tmp_path):
    path = tmp_path / "spec.yaml"
    path.write_text("a:\n  b: 1\n  c: 2\n  b: 3\n")
    with pytest.raises(yaml.YAMLError, match="duplicate key 'b'"):
        load_yaml(path)


def test_merge_keys_and_repeated_values_still_load(tmp_path):
    path = tmp_path / "spec.yaml"
    path.write_text("x: &x {a: 1}\ny:\n  <<: *x\n  a: 2\nz: [1, 1]\n")
    assert load_yaml(path) == {"x": {"a": 1}, "y": {"a": 2}, "z": [1, 1]}


@pytest.mark.parametrize(
    ("error", "verdict"),
    [
        (socket.gaierror(socket.EAI_NONAME, "unknown"), "gone"),
        (socket.gaierror(socket.EAI_AGAIN, "try again"), "blocked"),
        (TimeoutError(), "blocked"),
    ],
)
def test_only_a_name_that_does_not_exist_is_a_gone_link(monkeypatch, error, verdict):
    def fail(*args, **kwargs):
        raise urllib.error.URLError(error)

    monkeypatch.setattr(check_links.urllib.request, "urlopen", fail)
    assert check_links.probe("https://notexample.com/manual.pdf")[0] == verdict
    assert check_links.probe("https://docs.example.com/manual.pdf") == ("ok", "placeholder")


@pytest.mark.parametrize(
    "body",
    [
        "<style>@import url(https://example.com/a.css);</style>",
        "<rect fill=\"url('https://example.com/a.svg#b')\"/>",
        '<rect style="fill: url(//example.com/a)"/>',
        '<animateTransform attributeName="transform"/>',
    ],
)
def test_a_glyph_cannot_reach_outside_itself(tmp_path, body):
    svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 9 9"><title>t</title>{}</svg>'
    path = tmp_path / "glyph.svg"
    path.write_text(svg.format(body))
    assert validate_glyphs.check_svg(path)
    path.write_text(svg.format('<rect fill="url(#gradient)"/>'))
    assert validate_glyphs.check_svg(path) == []


@pytest.mark.parametrize("option", ["--device=lg-webos", "--time-server=192.168.1.9"])
def test_a_blocklist_option_that_would_be_ignored_is_refused(option):
    with pytest.raises(SystemExit) as stop:
        generate_blocklists.main([option])
    assert stop.value.code == 2


def test_a_ticked_hci_line_does_not_mean_the_apk_is_collected():
    text = "## Evidence checklist\n- [ ] APK hash\n- [{}] HCI snoop\n"
    assert generate_verification_ref.extract_apk_collected(text.format("x"), []) != "YES"
    ticked = text.replace("[ ] APK", "[x] APK").format(" ")
    assert generate_verification_ref.extract_apk_collected(ticked, []) == "YES"


def test_vector_version_is_read_under_either_spelling():
    assert vector_status._first_of({"osVersion": "2.0"}, "osVersion", "os_version") == "2.0"
    assert vector_status._first_of({"os_version": "2.0"}, "osVersion", "os_version") == "2.0"
    assert vector_status._first_of({}, "osVersion", "os_version", default="?") == "?"


@pytest.mark.parametrize(
    "argv", [["--execute", "--device", "h", "status"], ["status", "--execute", "--device", "h"]]
)
def test_wemo_setup_takes_its_options_on_either_side(argv):
    args = wemo_setup.build_parser().parse_args(argv)
    assert (args.command, args.execute, args.device) == ("status", True, "h")
    assert not wemo_setup.build_parser().parse_args(["status"]).execute


@pytest.mark.parametrize("url", ["http://192.168.1.50:port/x", "not a url"])
def test_a_broken_location_url_is_a_value_error(url):
    with pytest.raises(ValueError):
        wemo_discover.parse_ip_port(url)


def test_a_device_that_hangs_up_is_reported_not_a_traceback(monkeypatch):
    def hang_up(**kwargs):
        raise ConnectionResetError("gone")

    monkeypatch.setattr(wemo_setup, "post_soap", hang_up)
    monkeypatch.setattr(wemo_control, "post_soap", hang_up)
    device = wemo_discover.WemoDevice(location_url="", ip="192.168.1.50", port=49153)
    monkeypatch.setattr(wemo_setup, "device_at", lambda host, port: device)
    client = wemo_setup.Client("192.168.1.50", execute=True)
    with pytest.raises(wemo_setup.SetupError, match="gone"):
        client.network_status()


def test_a_description_is_read_only_from_the_device_that_replied():
    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b"<root><name>lamp</name></root>")

        def log_message(self, *args):
            pass

    server = HTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        url = f"http://127.0.0.1:{server.server_port}/d.xml"
        assert lan.fetch_xml(url, "127.0.0.1", 2).findtext("name") == "lamp"
        for bad in (url.replace("127.0.0.1", "localhost"), "file:///etc/hostname"):
            with pytest.raises(ValueError, match="not its own"):
                lan.fetch_xml(bad, "127.0.0.1", 2)
    finally:
        server.shutdown()
        server.server_close()


def test_a_txt_key_without_a_value_is_empty():
    assert lan.decode_txt({b"flag": None, b"id": b"7"}) == {"flag": "", "id": "7"}
