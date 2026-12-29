#!/usr/bin/env python3
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Validate every device spec YAML against device-specs/schema.json.

Discovers all ``device-specs/**/*.yaml`` files (top-level, ``examples/`` and
``devices/``), validates each against the JSON Schema (draft 2020-12), and
prints a per-file ``PASS``/``FAIL`` line. On failure the offending JSON path
and message are printed. Exits non-zero if any spec fails so it can gate CI.

Usage:
    python scripts/validate_specs.py
"""
from __future__ import annotations

import sys
from collections.abc import Iterable
from pathlib import Path

import yaml
from jsonschema import Draft202012Validator

from _specs import (
    DEVICE_SPECS_DIR,
    REPO_ROOT,
    SCHEMA_PATH,
    discover_specs,
    load_schema,
    load_yaml,
)


def make_validator(schema: dict) -> Draft202012Validator:
    """A validator for *schema*, which is itself checked first.

    That surfaces schema authoring mistakes early rather than as opaque
    failures. It takes a while, so make one validator and reuse it.
    """
    Draft202012Validator.check_schema(schema)
    return Draft202012Validator(schema)


# The values each fixed-width integer parameter type can put on the wire.
INTEGER_RANGES = {
    "int8": (-(2**7), 2**7 - 1),
    "uint8": (0, 2**8 - 1),
    "int16": (-(2**15), 2**15 - 1),
    "uint16": (0, 2**16 - 1),
    "uint24": (0, 2**24 - 1),
    "int32": (-(2**31), 2**31 - 1),
    "uint32": (0, 2**32 - 1),
}


def allowed_out_of_range(node: object, path: str = "$") -> list[str]:
    """Return an error for each ``allowed`` value its parameter cannot encode.

    The schema can say a parameter is an ``int8`` and that it accepts 128; only
    a client finds out the two disagree, and the mobile app's answer is to
    reject the whole spec. ``allowed`` lists raw wire values, so the check is
    exact. ``min``/``max``/``default`` are left alone: with a ``scale`` or
    ``offset`` they are in the scaled unit, not the wire's.
    """
    errors: list[str] = []
    if isinstance(node, dict):
        bounds = INTEGER_RANGES.get(node.get("type")) if isinstance(node.get("type"), str) else None
        allowed = node.get("allowed")
        if bounds and isinstance(allowed, list):
            low, high = bounds
            for value in allowed:
                if isinstance(value, int) and not isinstance(value, bool) and not low <= value <= high:
                    errors.append(
                        f"{path}.allowed: {value} does not fit {node['type']} ({low}..{high})"
                    )
        for key, child in node.items():
            errors.extend(allowed_out_of_range(child, f"{path}.{key}"))
    elif isinstance(node, list):
        for index, child in enumerate(node):
            errors.extend(allowed_out_of_range(child, f"{path}[{index}]"))
    return errors


def document_errors(doc: object, validator: Draft202012Validator) -> list[str]:
    """Everything wrong with a parsed spec, as readable strings. Empty if valid."""
    if doc is None:
        return ["empty document"]

    errors = sorted(validator.iter_errors(doc), key=lambda e: list(e.absolute_path))
    return [f"{err.json_path}: {err.message}" for err in errors] + allowed_out_of_range(doc)


def load_and_check(path: Path, validator: Draft202012Validator) -> tuple[object, list[str]]:
    """Parse and validate one spec file. Return it with its errors."""
    try:
        doc = load_yaml(path)
    except yaml.YAMLError as exc:
        return None, [f"YAML parse error: {exc}"]
    return doc, document_errors(doc, validator)


def load_valid_specs(
    paths: Iterable[Path], validator: Draft202012Validator
) -> tuple[list[tuple[Path, dict]], int]:
    """Return ``([(path, spec), ...], invalid_count)`` for the generators.

    Invalid specs are reported on stderr and left out. The caller decides
    whether a partial set is usable.
    """
    valid = []
    invalid = 0
    for path in paths:
        doc, errors = load_and_check(path, validator)
        if errors:
            invalid += 1
            print(f"SKIP (invalid) {path.relative_to(REPO_ROOT)}", file=sys.stderr)
            for err in errors:
                print(f"    {err}", file=sys.stderr)
            continue
        valid.append((path, doc))
    return valid, invalid


def main() -> int:
    if not SCHEMA_PATH.exists():
        print(f"ERROR: schema not found at {SCHEMA_PATH}", file=sys.stderr)
        return 2

    validator = make_validator(load_schema())

    specs = discover_specs()
    if not specs:
        print(f"ERROR: no spec YAML files found under {DEVICE_SPECS_DIR}", file=sys.stderr)
        return 2

    failures = 0
    for path in specs:
        rel = path.relative_to(REPO_ROOT)
        _, errors = load_and_check(path, validator)
        if errors:
            failures += 1
            print(f"FAIL  {rel}")
            for err in errors:
                print(f"        {err}")
        else:
            print(f"PASS  {rel}")

    total = len(specs)
    print()
    print(f"{total - failures}/{total} specs passed.")
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
