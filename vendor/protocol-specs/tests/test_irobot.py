# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Tests for scripts/_irobot.py: which robot is which, and how their passwords are kept."""

from __future__ import annotations

import os

import pytest

import _irobot as irobot

LOCAL, CLOUD = irobot.SPECS
BLID = "3176D6C8B1234567"
PASSWORD = ":1:1486937829:gktkDoYpWaDxCfGh"


def _robot(specs, **said) -> irobot.Robot:
    return irobot._robot(specs, **{"blid": BLID, "name": "", "model": "", "software": "", "password": ""} | said)


@pytest.mark.parametrize("model, spec, title", [
    ("R694020", LOCAL, "Roomba 600 series (R694020)"),
    ("R890020", LOCAL, "Roomba 800 series (R890020)"),
    ("R980040", LOCAL, "Roomba 900 series (R980040)"),
    ("i755840", LOCAL, "Roomba i7 (i755840)"),
    ("S955840", LOCAL, "Roomba s9 (S955840)"),  # iRobot writes some in capitals
    ("s955840", LOCAL, "Roomba s9 (s955840)"),
    ("c975860", LOCAL, "Roomba Combo j9 (c975860)"),
    ("X085020", LOCAL, "Roomba Combo 10 Max (X085020)"),
    ("Y014020", LOCAL, "Roomba Combo Essential (Y014020)"),
    ("m613840", LOCAL, "Braava jet m6 (m613840)"),
    ("Y414040", CLOUD, "Roomba 115 Combo (Y414040)"),
    ("G185020", CLOUD, "Roomba 405 Combo (G185020)"),
    ("N185040", CLOUD, "Roomba 505 Combo (N185040)"),
    ("W155040", CLOUD, "Roomba 705 Vac (W155040)"),
    ("R285020", CLOUD, "Roomba 575 Combo (R285020)"),  # an R, like the 600 to 900 series
    ("R111840", None, "model R111840"),  # nobody has said whether this one works locally
    ("N", None, "model N"),
    ("", None, "model unknown"),
])  # fmt: skip
def test_a_model_number_tells_which_robots_need_the_cloud(specs, model, spec, title):
    robot = _robot(specs, model=model)
    assert (robot.spec, robot.title) == (spec, title)
    assert _robot(specs, model=model, name="Rosie").title == f"Rosie, {title}"


def test_no_model_is_in_both_lists(specs):
    prefixes = [
        variant["identification"]["model_prefix"].lower()
        for stem in irobot.SPECS
        for variant in specs[stem]["device"]["variants"]
        if "identification" in variant
    ]
    assert len(prefixes) == len(set(prefixes)) and {len(prefix) for prefix in prefixes} == {2}


@pytest.mark.parametrize("hostname, same", [
    (f"Roomba-{BLID}", True),
    (f"irobot-{BLID.lower()}.lan", True),
    (f"iRobot-{BLID[:9]}", True),  # cut short on the way
    (f"rosie {BLID}", True),
    ("Roomba-3176D6C8B1234568", False),  # its neighbour
    ("Roomba-3176", False),  # too short to tell
    ("Roomba", False),
    ("livingroom-roomba", False),
    ("", False),
])  # fmt: skip
def test_a_robot_is_known_by_the_id_in_its_network_name(specs, hostname, same):
    assert _robot(specs).goes_by(hostname) is same


def test_a_robot_that_is_awake_introduces_itself(specs):
    said = {"ver": "4", "hostname": f"iRobot-{BLID}", "robotname": "Dusty", "sku": "Y351020", "sw": "p25-105"}
    robot = irobot.introduced(said, specs)
    assert (robot.blid, robot.title, robot.spec) == (BLID, "Dusty, Roomba 104/105 Combo (Y351020)", CLOUD)
    assert irobot.introduced({"hostname": f"Roomba-{BLID}"}, specs) is None
    odd = irobot.introduced({"hostname": 5, "robotname": ["x"], "sku": {"a": 1}}, specs)
    assert (odd.blid, odd.spec) == ("", None)


def test_robots_without_an_id_are_nobody(specs):
    assert not _robot(specs, blid=None).goes_by(f"Roomba-{BLID}")


def test_saved_robots_come_back_as_they_were_and_only_you_can_read_them(specs, tmp_path):
    path = tmp_path / "router-setup" / "robots.yaml"
    robots = [
        _robot(specs, name="Rösie: 'the' \"robot\" 🤖", model="i755840", software="lewis+22.52", password=PASSWORD),
        _robot(specs, blid="0123456789012345", name="yes", model="123", password="1.0"),  # YAML knows other types
    ]
    assert irobot.load(path, specs) == []
    irobot.save(robots[:1], path)
    path.chmod(0o644)
    irobot.save(robots, path)
    assert irobot.load(path, specs) == robots
    if os.name != "nt":
        assert path.stat().st_mode & 0o777 == 0o600
    assert PASSWORD not in repr(robots)


@pytest.mark.parametrize("text", ["robots: 1", "- just text", "[", "5"])
def test_a_file_that_was_edited_wrong_is_named(specs, tmp_path, text):
    path = tmp_path / "robots.yaml"
    path.write_text(text, encoding="utf-8")
    with pytest.raises(SystemExit, match="robots.yaml is not laid out as it should be"):
        irobot.load(path, specs)


def test_a_name_from_the_cloud_cannot_steer_your_terminal(specs):
    robot = _robot(specs, name="Ro\x1b[2Jsie\n\u202e", model="i7\x07")
    assert robot.title == "Ro[2Jsie, Roomba i7 (i7)"
