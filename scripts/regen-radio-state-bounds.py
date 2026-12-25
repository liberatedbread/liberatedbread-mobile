#!/usr/bin/env python3
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Regenerate assets/radio/state_bounds.json: US states, Canadian provinces.

The states come from Census TIGER data, the provinces from Natural Earth.

What the file is for, and why it holds boxes rather than polygons -- and two
for Alaska -- is in assets/radio/README.md.

Usage:
    python3 scripts/regen-radio-state-bounds.py            # downloads
    python3 scripts/regen-radio-state-bounds.py US.zip CA.zip   # local copies
"""
from __future__ import annotations

import io
import json
import struct
import sys
import urllib.request
import zipfile
from datetime import datetime, timezone
from pathlib import Path

SOURCE_URL = (
    "https://www2.census.gov/geo/tiger/GENZ2023/shp/cb_2023_us_state_20m.zip"
)
STEM = "cb_2023_us_state_20m"
CA_SOURCE_URL = (
    "https://naciscdn.org/naturalearth/50m/cultural/"
    "ne_50m_admin_1_states_provinces.zip"
)
CA_STEM = "ne_50m_admin_1_states_provinces"
OUT = Path(__file__).resolve().parent.parent / "assets/radio/state_bounds.json"

# RepeaterBook's own selectors for the provinces, which follow no published
# numbering: https://www.repeaterbook.com/api/geography.json
CA_STATE_IDS = {
    "AB": "CA01",
    "BC": "CA02",
    "MB": "CA03",
    "NB": "CA04",
    "NL": "CA05",
    "NS": "CA07",
    "NT": "CA13",
    "NU": "CA14",
    "ON": "CA08",
    "PE": "CA09",
    "QC": "CA10",
    "SK": "CA11",
    "YT": "CA12",
}


def read_dbf(data: bytes, encoding: str) -> list[dict[str, str]]:
    """Parse the dBase III attribute table shipped beside a shapefile."""
    numrec, hlen, rlen = struct.unpack_from("<IHH", data, 4)
    fields: list[tuple[str, int]] = []
    off = 32
    while data[off] != 0x0D:
        name = data[off : off + 11].split(b"\0")[0].decode("latin-1")
        fields.append((name, data[off + 16]))
        off += 32
    rows = []
    for i in range(numrec):
        rec = data[hlen + i * rlen : hlen + (i + 1) * rlen]
        pos = 1  # byte 0 is the deletion flag
        row = {}
        for name, flen in fields:
            row[name] = rec[pos : pos + flen].decode(encoding).strip(" \0")
            pos += flen
        rows.append(row)
    return rows


def read_shp_points(data: bytes) -> list[list[tuple[float, float]]]:
    """Return each record's (lon, lat) vertices.

    The per-record header carries a bounding box already, but it is the one
    that goes wrong at the antimeridian -- so the points are read and the
    boxes computed here, where the split can be made.
    """
    off = 100  # file header
    records = []
    while off < len(data):
        _num, clen = struct.unpack_from(">II", data, off)
        content = off + 8
        shape_type = struct.unpack_from("<I", data, content)[0]
        points: list[tuple[float, float]] = []
        if shape_type == 5:  # Polygon
            num_parts, num_points = struct.unpack_from("<II", data, content + 36)
            start = content + 44 + num_parts * 4
            for i in range(num_points):
                lon, lat = struct.unpack_from("<2d", data, start + i * 16)
                points.append((lon, lat))
        records.append(points)
        off = content + clen * 2
    return records


def boxes_for(points: list[tuple[float, float]]) -> list[dict[str, float]]:
    """One box, or two when the state crosses the antimeridian."""
    if not points:
        return []
    lons = [p[0] for p in points]
    groups = [points]
    if max(lons) - min(lons) > 180:
        east = [p for p in points if p[0] >= 0]
        west = [p for p in points if p[0] < 0]
        groups = [g for g in (east, west) if g]
    out = []
    for group in groups:
        out.append(
            {
                "minLon": round(min(p[0] for p in group), 4),
                "minLat": round(min(p[1] for p in group), 4),
                "maxLon": round(max(p[0] for p in group), 4),
                "maxLat": round(max(p[1] for p in group), 4),
            }
        )
    return out


def render(doc: dict) -> str:
    """The document as JSON, one state to a line.

    Indented one value to a line, 65 regions run to 900 lines, and a
    regenerated file's diff shows coordinates rather than which states moved.
    """
    lines = ["{"]
    for key, value in doc.items():
        if key != "states":
            lines.append(f"  {json.dumps(key)}: {json.dumps(value)},")
    states = [f"    {json.dumps(state)}" for state in doc["states"]]
    lines += ['  "states": [', ",\n".join(states), "  ]", "}"]
    return "\n".join(lines) + "\n"


def read_shapes(
    raw: bytes, stem: str, encoding: str
) -> list[tuple[dict[str, str], list[tuple[float, float]]]]:
    """Each record's attributes with its vertices."""
    with zipfile.ZipFile(io.BytesIO(raw)) as zf:
        rows = read_dbf(zf.read(f"{stem}.dbf"), encoding)
        shapes = read_shp_points(zf.read(f"{stem}.shp"))
    if len(rows) != len(shapes):
        raise SystemExit(
            f"{stem}: attribute and geometry record counts disagree"
        )
    return list(zip(rows, shapes))


def fetch(url: str) -> bytes:
    print(f"downloading {url}")
    with urllib.request.urlopen(url, timeout=120) as resp:
        return resp.read()


def main(argv: list[str]) -> int:
    if len(argv) not in (1, 3):
        print(__doc__, file=sys.stderr)
        return 2
    if len(argv) == 3:
        us_raw, ca_raw = (Path(name).read_bytes() for name in argv[1:])
    else:
        us_raw, ca_raw = fetch(SOURCE_URL), fetch(CA_SOURCE_URL)

    states = []
    for row, points in read_shapes(us_raw, STEM, "latin-1"):
        code = row.get("STUSPS", "")
        name = row.get("NAME", "")
        # The FIPS code is carried because RepeaterBook's export API keys on
        # it (state_id), while myGMRS uses the postal abbreviation. Having
        # both here means neither client has to hold a lookup table of its
        # own that could drift from the other's.
        fips = row.get("STATEFP", "")
        boxes = boxes_for(points)
        if not code or not boxes:
            continue
        states.append(
            {"code": code, "fips": fips, "name": name, "boxes": boxes}
        )
    states.sort(key=lambda s: s["code"])

    provinces = []
    for row, points in read_shapes(ca_raw, CA_STEM, "utf-8"):
        if row["adm0_a3"] != "CAN":
            continue
        code = row["iso_3166_2"].removeprefix("CA-")
        provinces.append(
            {
                "code": code,
                "fips": CA_STATE_IDS[code],
                "name": row["name_en"],
                "boxes": boxes_for(points),
            }
        )
    if len(provinces) != len(CA_STATE_IDS):
        print(f"expected 13 provinces, got {len(provinces)}", file=sys.stderr)
        return 1
    provinces.sort(key=lambda s: s["code"])

    doc = {
        "source": SOURCE_URL,
        "source_note": (
            "US Census Bureau cartographic boundary file, 1:20,000,000. A work "
            "of the United States government: public domain."
        ),
        "source_ca": CA_SOURCE_URL,
        "source_ca_note": (
            "Natural Earth admin 1 states and provinces, 1:50,000,000: public "
            "domain."
        ),
        "retrieved": datetime.now(timezone.utc).date().isoformat(),
        "regenerate": "python3 scripts/regen-radio-state-bounds.py",
        "states": states + provinces,
    }
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(render(doc))
    print(f"wrote {OUT} ({len(states)} states, {len(provinces)} provinces)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
