#!/usr/bin/env python3
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Every page that says how to open a radio's transmit range carries the warning.

A MARS/CAP mod, a "TX unlock" menu entry and a widened band-limit field all do
the same thing: they let a radio transmit where its owner has no licence to.
The frequencies on the far side belong to police, fire, ambulance, aircraft and
marine users, so the page that explains the unlock has to say, before it
explains anything, that this is for an emergency or for someone with a
MARS/CAP-type authorisation.

Three things are held here:

* the full warning, word for word, on every page that describes an unlock;
* a warning box in each *section* that lists unlock steps, ahead of the steps,
  because a reader arrives at a section from a search result and never sees the
  top of the page;
* a detector, so that a new page which describes an unlock fails until it
  carries the warning too, instead of being missed by a hand-kept list.
"""
from __future__ import annotations

import re
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parent.parent

WARNING_TITLE = "Emergency or authorised MARS/CAP use only"

# The words themselves. Pages wrap and indent them differently (an MkDocs
# admonition in docs/, a GitHub alert in targets/), so both sides are compared
# after `_normalise`. Changing the wording means changing it on every page.
WARNING_BODY = """
Unlocking transmit does **not** give you permission to transmit. Outside the
bands your own licence covers, do not key up unless one of these is true:

1. **It is a real emergency.** Someone's life is in immediate danger and normal
   communications are down, as after a major earthquake. The US amateur rules
   then set aside their own band, mode and power limits (47 CFR 97.403 and
   97.405). If a phone works, call 911 or your local emergency number instead.
2. **You hold current authority for that exact frequency**, such as a MARS
   assignment, and the programme accepts your radio. Being a MARS or CAP member
   is not enough by itself. The US permission to use modified ham gear covers
   HF only, on MARS and SHARES networks, and CAP requires radios that meet
   federal (NTIA) standards.

A test, a drill, a radio check and curiosity do not count. These frequencies
carry police, fire, ambulance, aircraft, marine and military traffic, and your
signal can bury a call for help. In the US, wilful unlicensed transmission is a
federal crime (47 U.S.C. 301 and 501), and the FCC fined a licensed ham $34,000
for breaking in on a wildfire crew's channel, although they said they were
trying to help. Test into a dummy load, and lock the range again when you are
done.
"""

# Pages known to describe an unlock. Pinned by name so that rewording one of
# them past the detector below cannot quietly drop the warning.
MUST_CARRY_WARNING = (
    "docs/custom-firmware.md",
    "docs/mars-cap-mods.md",
    "targets/baofeng-uv17pro-family.md",
    "targets/baofeng-uv5r-family.md",
)

# Wording that means "this page tells you how to widen transmit".
UNLOCK_RE = re.compile(
    r"MARS/CAP mod"
    r"|\bTX[- ]unlock"
    r"|\bunlock(?:s|ed|ing)?\s+(?:the\s+)?(?:TX|transmit)"
    r"|\b(?:TX|transmit)(?:[- ]range)?\s+unlock"
    # `F Lock`, `F-LOCK`, or FLOCK in capitals; not a flock, nor Flock cameras.
    r"|\bF[ -]Lock\b|(?-i:\bFLOCK\b)"
    r"|\bopens?\s+transmit\b"
    r"|\bwiden(?:s|ed|ing)?\s+(?:a|the|its)\s+transmit\s+range",
    re.IGNORECASE,
)

# Pages that use the wording without describing an unlock, and why.
MENTIONS_ONLY = {
    "docs/index.md": "only links to the MARS/CAP page",
    "docs/keeping-devices-alive.md": "only links to the MARS/CAP page",
}

# A table with one of these columns either lists the steps that open transmit,
# or says which firmware arrives with transmit already open. Its section needs
# the warning box ahead of the table.
STEPS_COLUMNS = ("Opens transmit by", "Transmit limit")

# The box itself, in either of its two spellings: an MkDocs admonition in docs/
# and a GitHub alert in targets/. The title in running text is not a box.
WARNING_BOX_RE = re.compile(
    rf'^(?:!!! danger "{re.escape(WARNING_TITLE)}"'
    rf"|> \[!CAUTION\]\n> \*\*{re.escape(WARNING_TITLE)}\*\*)[ \t]*$",
    re.MULTILINE,
)


def _normalise(text: str) -> str:
    """Drop the markup that differs between an admonition and a quote block."""
    text = re.sub(r"^[ \t]*>[ \t]?", "", text, flags=re.MULTILINE)
    return re.sub(r"\s+", " ", text).strip()


def _pages() -> list[Path]:
    found = set((REPO_ROOT / "docs").rglob("*.md"))
    found |= set((REPO_ROOT / "targets").rglob("*.md"))
    return sorted(found)


def _rel(path: Path) -> str:
    return path.relative_to(REPO_ROOT).as_posix()


def _carries_full_warning(text: str) -> bool:
    return bool(WARNING_BOX_RE.search(text)) and _normalise(WARNING_BODY) in _normalise(
        text
    )


def _first_steps_table(text: str) -> int:
    """Where the first table that lists steps starts, or -1."""
    header = re.search(
        rf"^\|.*\| (?:{'|'.join(map(re.escape, STEPS_COLUMNS))}) \|", text, re.MULTILINE
    )
    return header.start() if header else -1


def _sections_missing_a_box(text: str) -> list[str]:
    """Headings of the sections whose steps are not preceded by a warning box."""
    missing = []
    for section in re.split(r"^(?=#{2,3} )", text, flags=re.MULTILINE):
        steps = _first_steps_table(section)
        if steps == -1:
            continue
        box = WARNING_BOX_RE.search(section)
        if box is None or box.start() > steps:
            missing.append(section.splitlines()[0])
    return missing


@pytest.mark.parametrize("rel", MUST_CARRY_WARNING)
def test_unlock_pages_carry_the_full_warning(rel: str) -> None:
    text = (REPO_ROOT / rel).read_text(encoding="utf-8")
    assert _carries_full_warning(text), (
        f"{rel} describes a transmit unlock and does not carry the standard "
        f"warning {WARNING_TITLE!r} word for word (see WARNING_BODY)"
    )


def test_every_page_describing_an_unlock_is_covered() -> None:
    missing = [
        _rel(path)
        for path in _pages()
        if _rel(path) not in MENTIONS_ONLY
        and UNLOCK_RE.search(text := path.read_text(encoding="utf-8"))
        and not _carries_full_warning(text)
    ]
    assert not missing, (
        "these pages describe opening a radio's transmit range and do not carry "
        f"the standard warning {WARNING_TITLE!r}: {missing}. Add it, or list the "
        "page in MENTIONS_ONLY with the reason."
    )


def test_every_steps_table_has_a_warning_box_above_it() -> None:
    offenders = [
        f"{_rel(path)}: {heading}"
        for path in _pages()
        for heading in _sections_missing_a_box(path.read_text(encoding="utf-8"))
    ]
    assert not offenders, (
        f"these sections list unlock steps, or firmware that transmits outside "
        f"the ham bands, without a {WARNING_TITLE!r} box ahead of the table: "
        f"{offenders}"
    )


def test_the_pages_with_steps_are_really_being_checked() -> None:
    """The check above passes on a page whose table columns were renamed."""
    for rel in ("docs/mars-cap-mods.md", "docs/custom-firmware.md"):
        text = (REPO_ROOT / rel).read_text(encoding="utf-8")
        assert _first_steps_table(text) != -1, (
            f"{rel} has no table with a {STEPS_COLUMNS} column; if the columns "
            "were renamed, rename them in STEPS_COLUMNS as well"
        )


BOX = f'!!! danger "{WARNING_TITLE}"\n    Read the full warning.\n'
TABLE = "| Radio | Opens transmit by | Sources |\n|---|---|---|\n| X | Y | Z |\n"


@pytest.mark.parametrize(
    ("text", "missing"),
    [
        (f"## A\n\n{BOX}\n{TABLE}", []),
        (f"## A\n\n{TABLE}", ["## A"]),
        # Underneath the steps is too late.
        (f"## A\n\n{TABLE}\n{BOX}", ["## A"]),
        # A box in one section does not cover the next one.
        (f"## A\n\n{BOX}\n{TABLE}\n### B\n\n{TABLE}", ["### B"]),
        # Naming the warning in a sentence is not showing it.
        (f"## A\n\n{WARNING_TITLE}.\n\n{TABLE}", ["## A"]),
        ("## A\n\n| Radio | Sources |\n|---|---|\n| X | Z |\n", []),
    ],
)
def test_the_section_check_itself(text: str, missing: list[str]) -> None:
    assert _sections_missing_a_box(text) == missing


@pytest.mark.parametrize(
    ("text", "found"),
    [
        ("Set `F Lock` first.", True),
        ('CHIRP: "F-LOCK" off', True),
        ("change `FLOCK` from `UNLOCK`", True),
        ("This is a MARS/CAP mod.", True),
        ("Menu 13 is a TX unlock.", True),
        ("a flock of birds, or a Flock camera", False),
        ("unlock the door, then transmit the code", False),
    ],
)
def test_the_wording_check_itself(text: str, found: bool) -> None:
    assert bool(UNLOCK_RE.search(text)) is found


def test_mentions_only_entries_are_still_needed() -> None:
    """An exemption for a page that no longer uses the wording is stale."""
    for rel in MENTIONS_ONLY:
        text = (REPO_ROOT / rel).read_text(encoding="utf-8")
        assert UNLOCK_RE.search(text), f"{rel} no longer needs its exemption"


def test_the_non_radio_section_opens_with_its_own_danger_box() -> None:
    """Mains, heat and vehicle firmware get a warning of their own, before any table."""
    text = (REPO_ROOT / "docs" / "custom-firmware.md").read_text(encoding="utf-8")
    section = text.split("## Everything that isn't a radio\n", 1)[1].split("\n## ", 1)[0]
    before_tables = section.split("\n| ", 1)[0]
    assert '!!! danger "Mains power, heat and vehicles"' in before_tables
    box = " ".join(before_tables.split())
    for phrase in ("plugged in", "3.3 V", "thermal-runaway", "EVSE", "public roads"):
        assert phrase in box, phrase
