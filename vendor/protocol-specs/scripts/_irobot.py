#!/usr/bin/env python3
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Which robot is which, and which of them can do without iRobot's cloud.

A robot that is awake tells a scan its name, its id and its model. Most of the time
it is docked and asleep, and then the iRobot account it is on knows the same.
``router_setup.py irobot`` signs in to that once and saves what it says, with the
password each robot asks an app for on your own network. What the account doesn't
know is a robot's address, so the scan still has to find it.
"""

from __future__ import annotations

import re
from collections.abc import Callable
from dataclasses import dataclass, field
from pathlib import Path

import yaml

import _token_flow as flow

# One for the robots you can control directly, one for those that need the cloud.
# Each lists its models by the first characters of iRobot's model number.
SPECS = ("irobot-roomba", "irobot-roomba-v4")
SAVED = ("blid", "name", "model", "software", "password")

ADVICE = {
    "bad_credentials": "Check the email and password. They are the ones you use in the iRobot app.",
    "account_locked": "Wait ten minutes or so before you try again, because another try can keep it locked.",
    "unreachable": "If this network already blocks iRobot, with a Pi-hole list for example, sign in from another one.",
}
OTHER_ADVICE = "Close the iRobot app everywhere, wait a few minutes and try again."


@dataclass(frozen=True)
class Robot:
    blid: str  # iRobot's id for it, which is also in the name it goes by on the network
    name: str = ""  # the one you gave it
    model: str = ""  # iRobot's model number, such as i755840
    software: str = ""
    password: str = field(default="", repr=False)  # its own, not the account's
    spec: str | None = None  # the one that covers its model, or None for a model we don't know
    kind: str = ""  # what that model is called

    @property
    def title(self) -> str:
        what = f"{self.kind} ({self.model})" if self.kind else f"model {self.model or 'unknown'}"
        return f"{self.name}, {what}" if self.name else what

    def goes_by(self, hostname: str) -> bool:
        """Whether a network name has this robot's id in it. A long name can arrive cut short."""
        return any(self.blid.lower().startswith(part) for part in re.findall(r"[0-9a-z]{8,}", hostname.lower()))


def _model(number: str, specs: dict[str, dict]) -> tuple[str | None, str]:
    """The spec that covers a model number, and what that model is called."""
    for stem in SPECS:
        for variant in specs[stem]["device"]["variants"]:
            prefix = (variant.get("identification") or {}).get("model_prefix")
            if prefix and number.lower().startswith(prefix.lower()):
                return stem, variant["model"]
    return None, ""


def _robot(specs: dict[str, dict], password: object, **said: object) -> Robot:
    """A robot from what the account, or the saved file, says about it."""
    known = {key: flow.printable(str(value or ""), 60) for key, value in said.items()}
    spec, kind = _model(known["model"], specs)
    return Robot(**known, password=str(password or ""), spec=spec, kind=kind)


def introduced(said: dict, specs: dict[str, dict]) -> Robot | None:
    """The robot that sent this reply to a scan, if the reply gives its model."""
    if not said.get("sku"):
        return None
    blid = str(said.get("hostname") or "").partition("-")[2]
    return _robot(specs, "", blid=blid, name=said.get("robotname"), model=said["sku"], software=said.get("sw"))


def sign_in(email: str, password: str, specs: dict[str, dict], send: Callable = flow.https) -> list[Robot]:
    """The robots on an account. Its password is used for this and not kept."""
    methods = specs[SPECS[0]]["device"]["setup"]["methods"]
    method = next(m for m in methods if "token_flow" in m)
    # Always US. Every country that iRobot serves is sent to the same sign-in, and
    # one that it doesn't serve gets none (checked on 2026-12-27).
    inputs = {"country_code": "US", "email": email, "password": password}
    return [
        _robot(
            specs,
            found.credentials.get("password"),
            blid=found.id,
            name=found.entry.get("name"),
            model=found.entry.get("sku"),
            software=found.entry.get("softwareVer"),
        )
        for found in flow.run(method, inputs, send)
    ]


def load(path: Path, specs: dict[str, dict]) -> list[Robot]:
    """The robots saved earlier, if any."""
    if not path.exists():
        return []
    try:
        rows = yaml.safe_load(path.read_text(encoding="utf-8")) or []
        return [_robot(specs, **{key: row.get(key) for key in SAVED}) for row in rows]
    except (yaml.YAMLError, AttributeError, TypeError) as err:
        raise SystemExit(f"{path} is not laid out as it should be: {err}") from None


def save(robots: list[Robot], path: Path) -> None:
    """Write them where only you can read them, because a robot obeys whoever has its password."""
    path.parent.mkdir(exist_ok=True)
    path.touch(mode=0o600)
    path.chmod(0o600)  # in case it was there already
    rows = [{key: getattr(robot, key) for key in SAVED} for robot in robots]
    path.write_text(
        "# Written by: python scripts/router_setup.py irobot\n"
        "# Keep this file to yourself. Anybody on your network who has a robot's blid and\n"
        "# password can control it. A password's first colon is part of it.\n"
        "# To forget a robot, delete its lines.\n"
        + yaml.safe_dump(rows, sort_keys=False, allow_unicode=True),
        encoding="utf-8",
    )
