#!/usr/bin/env python3
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Regenerate assets/licenses/rust_crates.json from rust/Cargo.lock.

The app links a native library built from rust/, and with it every crate that
library depends on. Their licences have to reach the in-app licence page, which
only knows about Dart packages on its own; lib/core/rust_licenses.dart registers
this file with Flutter's LicenseRegistry.

Why a generated file rather than cargo-about or cargo-deny: neither is part of
this repo's toolchain, and the page needs only "which crates, under which
text". `cargo tree` and `cargo metadata` already answer that, from the lockfile
and the crate sources cargo has already downloaded. See assets/licenses/README.md.

Which crates: the ones that end up in the shipped library. That means normal
dependency edges (not dev or build), proc-macros excluded (they run in the
compiler and are not linked in), for the targets the app ships on. The app's
own crate is left out because it is the app's licence.

Texts: every LICENSE* / LICENCE* / COPYING* / NOTICE* / UNLICENSE file in each
crate's published source, verbatim. Identical texts are merged, so one Apache
2.0 body is listed once under every crate that ships it. The one exception is
ELECTED below: a crate that offers the GPL as one of two licences is listed
under the other one, which is the one the app takes it under.

Usage:
    python3 scripts/regen-rust-licenses.py           # rewrite the asset
    python3 scripts/regen-rust-licenses.py --check   # exit 1 if it is stale
"""
from __future__ import annotations

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RUST = ROOT / "rust"
OUT = ROOT / "assets/licenses/rust_crates.json"

# Android ABIs cargokit builds, iOS device + simulator, macOS, Linux and Windows
# desktop.
TARGETS = [
    "aarch64-linux-android",
    "armv7-linux-androideabi",
    "x86_64-linux-android",
    "i686-linux-android",
    "aarch64-apple-ios",
    "aarch64-apple-ios-sim",
    "x86_64-apple-ios",
    "aarch64-apple-darwin",
    "x86_64-apple-darwin",
    "x86_64-unknown-linux-gnu",
    "aarch64-unknown-linux-gnu",
    "x86_64-pc-windows-msvc",
]

LICENSE_FILE = re.compile(r"^(licen[cs]e|copying|notice|unlicense)", re.I)

# Texts a crate's published source lacks, or keeps below its top level. Paths
# are relative to the repo (scripts/rust-licenses/, see its README) or, when
# prefixed "crate:", to the crate's own source.
SUPPLEMENTS: dict[tuple[str, str], list[str]] = {
    ("dart-sys", "4.1.5"): [
        "scripts/rust-licenses/dart-sys-4.1.5-LICENSE-MIT.md",
        # The Dart SDK headers and dart_api_dl.c it compiles in.
        "crate:dart-sdk/LICENSE",
    ],
    ("flutter_rust_bridge", "2.9.0"): [
        "scripts/rust-licenses/flutter_rust_bridge-2.9.0-LICENSE",
    ],
}

# Crates offered under "X OR Y" where one of the two is a copyleft licence the
# app does not take them under. Only the named file is listed, so the licence
# page does not show GPL text for code the app uses under MIT. Keyed by name
# alone: the election outlives a version bump, and build() stops if the crate
# no longer offers a choice or no longer ships the file.
ELECTED: dict[str, str] = {
    "unescaper": "LICENSE-MIT",  # MIT OR GPL-3.0-only: used under MIT
}


def cargo(*args: str) -> str:
    return subprocess.run(
        ["cargo", *args],
        cwd=RUST,
        check=True,
        capture_output=True,
        text=True,
    ).stdout


def shipped_crates() -> set[tuple[str, str]]:
    target_args = [a for t in TARGETS for a in ("--target", t)]
    out = cargo(
        "tree", "--locked", "--edges", "normal,no-proc-macro",
        "--prefix", "none", "--format", "{p}", *target_args,
    )
    crates = set()
    for line in out.splitlines():
        parts = line.split()
        if len(parts) >= 2 and parts[1].startswith("v"):
            crates.add((parts[0], parts[1][1:]))
    return crates


def build() -> dict:
    wanted = shipped_crates()
    meta = json.loads(cargo("metadata", "--locked", "--format-version", "1"))
    own = set(meta["workspace_members"])
    by_text: dict[str, list[str]] = {}
    missing: list[str] = []
    not_linked: list[str] = []
    for pkg in meta["packages"]:
        if pkg["id"] in own:
            continue
        label = f"{pkg['name']} {pkg['version']}"
        if (pkg["name"], pkg["version"]) not in wanted:
            not_linked.append(label)
            continue
        src = Path(pkg["manifest_path"]).parent
        files = sorted(
            p for p in src.iterdir() if p.is_file() and LICENSE_FILE.match(p.name)
        )
        elected = ELECTED.get(pkg["name"])
        if elected is not None:
            if " OR " not in (pkg.get("license") or ""):
                sys.exit(f"{label} is in ELECTED but offers no choice of "
                         f"licence: {pkg.get('license')!r}")
            files = [p for p in files if p.name == elected]
            if not files:
                sys.exit(f"{label} is in ELECTED but ships no {elected}")
        texts = [read(p) for p in files]
        for extra in SUPPLEMENTS.get((pkg["name"], pkg["version"]), []):
            path = src / extra[6:] if extra.startswith("crate:") else ROOT / extra
            texts.append(read(path))
        if not texts:
            missing.append(label)
        for text in texts:
            by_text.setdefault(text, []).append(label)
    entries = [
        {"packages": sorted(set(names)), "text": text}
        for text, names in by_text.items()
    ]
    entries.sort(key=lambda e: (e["packages"][0], e["text"]))
    if missing:
        sys.exit(
            "no licence text for: " + ", ".join(sorted(missing))
            + "\nadd one under scripts/rust-licenses/ (see its README)"
        )
    shipped = sorted(
        {n for names in by_text.values() for n in names},
        key=lambda c: (c.split()[0].lower(), c),
    )
    return {
        "_generated_by": "scripts/regen-rust-licenses.py; do not edit",
        "crates": shipped,
        # The rest of Cargo.lock, so a test can tell a crate that was left out
        # on purpose from one nobody has looked at yet.
        "not_linked": sorted(not_linked, key=str.lower),
        "entries": entries,
    }


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace").strip()


def main() -> int:
    data = build()
    rendered = json.dumps(data, indent=1, ensure_ascii=False) + "\n"
    if "--check" in sys.argv[1:]:
        current = OUT.read_text(encoding="utf-8") if OUT.exists() else ""
        if current != rendered:
            print(f"{OUT.relative_to(ROOT)} is stale: run {Path(__file__).relative_to(ROOT)}",
                  file=sys.stderr)
            return 1
        return 0
    OUT.write_text(rendered, encoding="utf-8")
    print(f"wrote {OUT.relative_to(ROOT)}: {len(data['crates'])} crates, "
          f"{len(data['entries'])} distinct texts, {len(rendered)} bytes")
    return 0


if __name__ == "__main__":
    sys.exit(main())
