#!/usr/bin/env python3
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Regenerate assets/radio/postal_codes.txt from GeoNames and Census data.

What the file is for, and its format, is in assets/radio/README.md. Run
regen-radio-state-bounds.py first if that needs it: only codes in a state or
province it lists are kept.

Usage:
    python3 scripts/regen-radio-postal-codes.py        # downloads
    python3 scripts/regen-radio-postal-codes.py DIR    # DIR/{US,PR,CA}.zip,
                                                       # CA_full.zip, zcta.zip
"""
from __future__ import annotations

import io
import json
import math
import re
import statistics
import sys
import urllib.request
import zipfile
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path

GEONAMES_URL = "https://download.geonames.org/export/zip/{}.zip"
CA_FULL_URL = "https://download.geonames.org/export/zip/CA_full.csv.zip"
ZCTA_URL = (
    "https://www2.census.gov/geo/docs/maps-data/data/gazetteer/"
    "2023_Gazetteer/2023_Gaz_zcta_national.zip"
)
RADIO = Path(__file__).resolve().parent.parent / "assets/radio"
OUT = RADIO / "postal_codes.txt"

# How far outside its own ZIP a GeoNames point may sit and still be believed.
SLACK_KM = 10.0

# A Canadian area is spread out, and has its full codes listed, when a quarter
# of them are further than this from its point.
FAR_KM = 15.0

# Where GeoNames puts a Canadian code it could not place: mid-country.
PLACEHOLDER = (56.13, -106.35)

Point = tuple[float, float]


def load(directory: Path | None, name: str, url: str) -> bytes:
    if directory is not None:
        return (directory / f"{name}.zip").read_bytes()
    print(f"downloading {url}")
    with urllib.request.urlopen(url, timeout=120) as resp:
        return resp.read()


def read_table(raw: bytes, member: str | None = None) -> list[list[str]]:
    with zipfile.ZipFile(io.BytesIO(raw)) as zf:
        text = zf.read(member or zf.namelist()[0]).decode("utf-8")
    return [
        [cell.strip() for cell in line.split("\t")]
        for line in text.splitlines()
    ]


def distance_km(a: Point, b: Point) -> float:
    """Flat-earth distance: only ever compared with a few tens of km."""
    dlon = (a[1] - b[1]) * math.cos(math.radians((a[0] + b[0]) / 2))
    return 111.2 * math.hypot(a[0] - b[0], dlon)


def region_test(bounds: dict):
    """A predicate: is this point in (or within ~10 km of) that region?"""
    boxes = {state["code"]: state["boxes"] for state in bounds["states"]}

    def inside(region: str, point: Point) -> bool:
        return any(
            box["minLat"] - 0.1 <= point[0] <= box["maxLat"] + 0.1
            and box["minLon"] - 0.1 <= point[1] <= box["maxLon"] + 0.1
            for box in boxes.get(region, [])
        )

    return inside


def median_point(points: list[Point]) -> Point:
    return (
        statistics.median(p[0] for p in points),
        statistics.median(p[1] for p in points),
    )


def neighbourhood(code: str, codes: list[str], points: dict[str, Point]):
    """Where the numerically nearest ZIPs are, [codes] being sorted."""
    at = codes.index(code)
    near = codes[max(0, at - 5) : at] + codes[at + 1 : at + 6]
    return median_point([points[c] for c in near])


def add_canada(
    areas: list[list[str]],
    full: list[list[str]],
    points: dict[str, Point],
    region_of: dict[str, str],
    inside,
) -> None:
    """The three-character areas, and the full codes of spread-out ones.

    An area's published point is the centre of its shape, and a rural one can
    be the size of a country: X0A's is 1,700 km from Iqaluit, which is in it.
    The median of an area's full codes is among its people instead. Where even
    that is far from many of its full codes (rural ones name a village each),
    all of them are listed too. A few far ones in a compact area are not:
    those are mistakes, such as Calgary codes placed in Toronto.
    """
    for row in areas:
        point = (float(row[9]), float(row[10]))
        if re.fullmatch(r"[A-Z]\d[A-Z]", row[1]) and inside(row[4], point):
            points[row[1]] = point
            region_of[row[1]] = row[4]

    by_area: dict[str, list[tuple[str, str, Point]]] = defaultdict(list)
    for row in full:
        if re.fullmatch(r"[A-Z]\d[A-Z] \d[A-Z]\d", row[1]):
            point = (float(row[9]), float(row[10]))
            if not inside(row[4], point):
                continue
            if distance_km(point, PLACEHOLDER) < 1:
                continue
            by_area[row[1][:3]].append((row[1].replace(" ", ""), row[4], point))
    for area, codes in by_area.items():
        points[area] = median_point([point for _, _, point in codes])
        region_of[area] = Counter(r for _, r, _ in codes).most_common(1)[0][0]
        far = [c for c in codes if distance_km(c[2], points[area]) > FAR_KM]
        if len(far) * 4 < len(codes):
            continue
        for code, region, point in codes:
            points[code] = point
            region_of[code] = region


def main(argv: list[str]) -> int:
    directory = Path(argv[1]) if len(argv) > 1 else None
    bounds = json.loads((RADIO / "state_bounds.json").read_text())
    regions = {state["code"] for state in bounds["states"]}
    inside = region_test(bounds)

    points: dict[str, Point] = {}
    region_of: dict[str, str] = {}
    for country in ("US", "PR"):
        raw = load(directory, country, GEONAMES_URL.format(country))
        for row in read_table(raw, f"{country}.txt"):
            code, region = row[1], row[4]
            # GeoNames files Puerto Rico as a country, its municipalities as
            # the first-order divisions.
            if country == "PR":
                region = "PR"
            # Military post offices and the far territories: no repeater
            # directory query could be made from them.
            point = (float(row[9]), float(row[10]))
            if code in points or not inside(region, point):
                continue
            points[code] = point
            region_of[code] = region

    # GeoNames names the town, which is where people are; the Census centre
    # of a big rural ZIP can be empty forest. But some GeoNames points are
    # another town of the same name, 100 km off. So when the two disagree
    # by more than the ZIP is wide (taken as a disc of the same area), the
    # Census one wins. Not in Alaska, where some Census ones are the wrong
    # ones (99503 is in Anchorage, not 400 km west of it): there it is
    # whichever is nearer to the numerically neighbouring ZIPs.
    zips = sorted(points)
    original = dict(points)
    moved = 0
    for row in read_table(load(directory, "zcta", ZCTA_URL))[1:]:
        code = row[0]
        if code not in points:
            continue
        centre = (float(row[5]), float(row[6]))
        area_km2 = (float(row[1]) + float(row[2])) / 1e6
        reach = math.sqrt(area_km2 / math.pi) + SLACK_KM
        if distance_km(points[code], centre) <= reach:
            continue
        if region_of[code] == "AK":
            near = neighbourhood(code, zips, original)
            if distance_km(points[code], near) < distance_km(centre, near):
                continue
        points[code] = centre
        moved += 1

    add_canada(
        read_table(load(directory, "CA", GEONAMES_URL.format("CA")), "CA.txt"),
        read_table(load(directory, "CA_full", CA_FULL_URL)),
        points,
        region_of,
        inside,
    )

    by_region: dict[str, list[str]] = defaultdict(list)
    for code in sorted(points):
        lat, lon = points[code]
        by_region[region_of[code]].append(f"{code} {lat:.2f} {lon:.2f}")
    missing = regions - by_region.keys()
    if missing:
        print(f"no postal codes for {sorted(missing)}", file=sys.stderr)
        return 1

    retrieved = datetime.now(timezone.utc).date().isoformat()
    lines = [
        "# ZIP codes and Canadian postal codes, with a point each.",
        "# From GeoNames (https://www.geonames.org), CC BY 4.0, modified; and",
        "# the US Census Bureau ZCTA gazetteer, public domain.",
        f"# Retrieved {retrieved}. Regenerate: "
        "python3 scripts/regen-radio-postal-codes.py",
    ]
    for region in sorted(by_region):
        lines.append(f"@{region}")
        lines += by_region[region]
    OUT.write_text("\n".join(lines) + "\n")
    print(f"wrote {OUT} ({len(points)} codes, {moved} moved to the Census point)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
