# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Where the specs live and how to read them. Shared by scripts/ and tests/."""
from __future__ import annotations

import json
from pathlib import Path

import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent
DEVICE_SPECS_DIR = REPO_ROOT / "device-specs"
DEVICES_DIR = DEVICE_SPECS_DIR / "devices"
SCHEMA_PATH = DEVICE_SPECS_DIR / "schema.json"

# libyaml's parser reads the catalogue about ten times faster than PyYAML's
# own. PyYAML wheels include it; a source build without libyaml may not.
class _Loader(getattr(yaml, "CSafeLoader", yaml.SafeLoader)):
    """Rejects a key written twice in one mapping.

    PyYAML keeps the last one silently, so half of an edit can vanish while
    everything still validates.
    """

    def construct_mapping(self, node, deep=False):
        seen = set()
        for key, _ in node.value:
            if (key.tag, key.value) in seen and isinstance(key, yaml.ScalarNode):
                raise yaml.constructor.ConstructorError(
                    None, None, f"duplicate key {key.value!r}", key.start_mark
                )
            if isinstance(key, yaml.ScalarNode):
                seen.add((key.tag, key.value))
        return super().construct_mapping(node, deep)


def load_yaml(path: Path) -> object:
    """Parse one YAML file, safely."""
    return yaml.load(path.read_text(encoding="utf-8"), Loader=_Loader)


def load_schema() -> dict:
    """Load and return the parsed device-spec JSON Schema."""
    return json.loads(SCHEMA_PATH.read_text(encoding="utf-8"))


def discover_specs() -> list[Path]:
    """Return every spec YAML under device-specs/, sorted by path.

    Covers the top level plus every subdirectory (``examples/``, ``devices/``,
    …). ``schema.json`` is not a YAML file so it is naturally excluded.
    """
    return sorted(p for p in DEVICE_SPECS_DIR.rglob("*") if p.suffix in {".yaml", ".yml"})


def load_specs(specs_dir: Path = DEVICES_DIR) -> dict[str, dict]:
    """Every device spec, parsed and keyed by filename stem."""
    return {path.stem: load_yaml(path) or {} for path in sorted(specs_dir.glob("*.yaml"))}
