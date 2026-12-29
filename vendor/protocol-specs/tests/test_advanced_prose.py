"""Prose must not call a command advanced when its `advanced` flag says otherwise.

When #170/#171 narrowed `advanced` to real surprises (docs/CLEANROOM_RULES.md,
"Capability disclosure"), the flags came off but several entity notes and one
safety advisory kept saying "advanced". A consumer shows that text, so the
owner would be told a command is gated when nothing gates it.

These checks only look at text a consumer surfaces: entity notes, the device
safety advisory, and a command's own description/notes.
"""

from __future__ import annotations

import re

import pytest

ADVANCED_WORD = re.compile(r"\badvanced\b", re.IGNORECASE)
# "No advanced operation is bound here" says the opposite of a claim.
NEGATED = re.compile(r"\b(?:no|not)\s+advanced\b", re.IGNORECASE)
# A command's own text that opens by declaring itself advanced.
SELF_CLAIM = re.compile(r"(?:^|[.;:]\s+)advanced\b[.,:;]", re.IGNORECASE)
# "<name> is advanced" / "<name> are advanced"
NAMED_CLAIM = re.compile(r"`?([a-z][a-z0-9_]*)`? (?:is|are) (?:an? )?advanced\b")

COMMAND_KEYS = ("description", "template", "value", "opcode", "method", "path", "write", "payload")


def _commands(spec: dict) -> dict[str, dict]:
    """Every command-like mapping in the spec, by its name."""
    found: dict[str, dict] = {}

    def walk(node):
        if isinstance(node, dict):
            for key, value in node.items():
                if key == "commands" and isinstance(value, dict):
                    for name, body in value.items():
                        if isinstance(body, dict):
                            found.setdefault(name, body)
                walk(value)
        elif isinstance(node, list):
            for item in node:
                walk(item)

    walk(spec)
    for name, body in (spec.get("commands") or {}).items():
        if isinstance(body, dict):
            found.setdefault(name, body)
    return found


def _flagged(commands: dict[str, dict]) -> set[str]:
    return {name for name, body in commands.items() if body.get("advanced") is True}


def _stale(spec: dict) -> list[str]:
    commands = _commands(spec)
    flagged = _flagged(commands)
    problems: list[str] = []

    for entity in spec.get("entities") or []:
        notes = str(entity.get("notes") or "")
        if not ADVANCED_WORD.search(NEGATED.sub("", notes)):
            continue
        bound = set()
        for ref in (entity.get("commands") or {}).values():
            if isinstance(ref, dict):
                ref = ref.get("command")
            if isinstance(ref, str):
                bound.add(ref)
        named = {w for w in re.findall(r"[a-z][a-z0-9_]+", notes) if w in flagged}
        if not (bound & flagged) and not named:
            problems.append(f"entity {entity.get('name')!r}: {notes[:100]}")

    advisory = (spec.get("device") or {}).get("safety_advisory") or {}
    for field in ("summary", "detail"):
        text = str(advisory.get(field) or "")
        for name in NAMED_CLAIM.findall(text):
            if name in commands and name not in flagged:
                problems.append(f"safety_advisory.{field}: {name} is not flagged advanced")

    for name, body in commands.items():
        if name in flagged:
            continue
        for field in ("description", "notes"):
            text = str(body.get(field) or "")
            if SELF_CLAIM.search(text) or re.match(r"advanced\b(?! config)", text, re.IGNORECASE):
                problems.append(f"command {name}.{field} claims advanced: {text[:100]}")
    return problems


def test_detector_catches_a_stale_entity_note():
    spec = {
        "commands": {"lock": {"description": "Lock it."}},
        "entities": [{"name": "Lock", "commands": {"turn_on": "lock"}, "notes": "Advanced attended commands only."}],
    }
    assert _stale(spec)
    spec["commands"]["lock"]["advanced"] = True
    assert not _stale(spec)


def test_detector_catches_a_stale_advisory_claim():
    spec = {
        "device": {"safety_advisory": {"detail": "set_heat is advanced: start low."}},
        "commands": {"set_heat": {"description": "Set heat."}},
    }
    assert _stale(spec)


def test_no_prose_calls_an_unflagged_command_advanced(specs):
    failures = {stem: p for stem, spec in specs.items() if (p := _stale(spec))}
    if failures:
        pytest.fail(
            "Text calls a command advanced but its flag does not:\n"
            + "\n".join(f"{stem}: {line}" for stem, lines in failures.items() for line in lines)
        )
