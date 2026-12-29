# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""The device specs, for tests. Tests that take a fixture can use `specs`."""

from __future__ import annotations

from functools import cache

from _specs import DEVICES_DIR, load_specs, load_yaml


@cache
def catalogue() -> dict[str, dict]:
    """Every device spec by filename stem, parsed once per run.

    Every test gets the same objects. Deep-copy a spec before changing it, or
    use `load_spec`.
    """
    specs = load_specs()
    assert specs, f"no device specs found in {DEVICES_DIR}"
    return specs


def load_spec(stem: str) -> dict:
    """One device spec, parsed fresh, so the caller may change it."""
    return load_yaml(DEVICES_DIR / f"{stem}.yaml")
