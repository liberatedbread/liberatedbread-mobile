"""BlackVue: file names and the older binary message header."""

# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
import json
import re
import struct
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/blackvue-dashcam.yaml").read_text(encoding="utf-8")
)
DETAILS = SPEC["protocol_details"]


def test_example_recording_names_match_the_documented_pattern():
    kinds = "".join(DETAILS["file_names"]["type_meanings"])
    directions = "".join(DETAILS["file_names"]["directions"])
    assert set(DETAILS["file_names"]["types_seen"].split()) == set(kinds)
    name = re.compile(rf"\d{{8}}_\d{{6}}_[{kinds}][{directions}][LS]?\.mp4")
    examples = {
        endpoint["path"]: endpoint["response_body"]["example"]
        for endpoint in SPEC["http_endpoints"]
        if "response_body" in endpoint
    }
    older = examples["/blackvue_vod.cgi"].split("\r\n")
    assert older[0] == "v:1.00"
    path, size = re.fullmatch(r"n:/Record/(.+),s:(\d+)", older[1]).groups()
    assert name.fullmatch(path) and int(size)
    for entry in json.loads(examples["/vodList"])["filelist"]:
        assert name.fullmatch(entry["filename"])


def test_binary_header_example():
    frame = bytes.fromhex(DETAILS["binary_socket"]["example"]["hex"])
    assert struct.unpack(">IHHI", frame) == (1, 1000, 2, 0)
