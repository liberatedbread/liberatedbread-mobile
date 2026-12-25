#!/usr/bin/env python3
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Regenerate assets/fonts/LiberatedBreadIcons.ttf, the app's own glyphs.

The font holds only what Material Icons draws wrongly or not at all. The
strokes below are the source of truth: the .ttf is built from them and is
never edited by hand. Each glyph sits on Material's 24x24 grid (y down) with
Material's 2-unit outlined stroke, so it matches the icons it sits beside.

    pip install fonttools skia-pathops
    ./scripts/regen-icon-font.py

Code points are named in lib/core/icons/custom_glyphs.dart; keep the two in
step, and never reuse a code point for a different picture.
"""

from pathlib import Path

import pathops
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.svgLib.path import parse_path

OUT = Path(__file__).resolve().parent.parent / "assets/fonts/LiberatedBreadIcons.ttf"
UNITS = 960  # 40 font units per grid unit
SCALE = UNITS / 24
STROKE = 2

# name -> (code point, SVG path data stroked on the 24x24 grid)
GLYPHS = {
    # The filter itself: dust going in, a pleated panel, clean air coming out.
    "air_filter": (
        0xE000,
        "M9 3H15V21H9Z"
        "M9 9L15 6M9 14L15 11M9 19L15 16"
        "M19 8H22M19 12H22M19 16H22"
        "M5.5 7H5.51M2.5 10H2.51M5.5 13H5.51M2.5 16H2.51",
    ),
    # A tower purifier: louvred cabinet, with clean air curling out of it.
    "tower_purifier": (
        0xE001,
        "M5 3H8A2 2 0 0 1 10 5V19A2 2 0 0 1 8 21H5A2 2 0 0 1 3 19V5A2 2 0 0 1 5 3Z"
        "M6.5 7V11"
        "M14 9.5H18A2.5 2.5 0 1 0 15.5 7"
        "M14 13.5H18.5A2.5 2.5 0 1 1 16 16",
    ),
    # The air filter's panel laid flat, with a drop of clean water below it.
    "water_filter": (
        0xE002,
        "M3 8H21V14H3Z"
        "M7 14L10 8M12 14L15 8M17 14L20 8"
        "M7 3H7.01M12 3H12.01M17 3H17.01"
        "M12 17.5C12 17.5 9.75 19.2 9.75 20.5A2.25 1.75 0 0 0 14.25 20.5"
        "C14.25 19.2 12 17.5 12 17.5Z",
    ),
}


def outline(data):
    """The filled outline of [data] stroked at Material's weight."""
    path = pathops.Path()
    parse_path(data, path.getPen())
    path.stroke(STROKE, pathops.LineCap.ROUND_CAP, pathops.LineJoin.ROUND_JOIN, 4)
    path.convertConicsToQuads()
    path.simplify(fix_winding=True, keep_starting_points=False)
    pen = TTGlyphPen(None)
    # Flip y and scale from the grid to font units.
    path.draw(
        TransformPen(
            Cu2QuPen(pen, max_err=0.5, reverse_direction=True),
            (SCALE, 0, 0, -SCALE, 0, UNITS),
        )
    )
    return pen.glyph()


def main():
    glyphs = {".notdef": TTGlyphPen(None).glyph()}
    glyphs.update((name, outline(data)) for name, (_, data) in GLYPHS.items())
    # recalcTimestamp off and a fixed date: the same strokes give the same bytes.
    builder = FontBuilder(UNITS, isTTF=True)
    builder.font.recalcTimestamp = False
    builder.setupGlyphOrder(list(glyphs))
    builder.setupCharacterMap({code: name for name, (code, _) in GLYPHS.items()})
    builder.setupGlyf(glyphs)
    table = builder.font["glyf"]
    builder.setupHorizontalMetrics(
        {name: (UNITS, getattr(table[name], "xMin", 0)) for name in glyphs}
    )
    builder.setupHorizontalHeader(ascent=UNITS, descent=0)
    builder.setupNameTable(
        {"familyName": "LiberatedBreadIcons", "styleName": "Regular"}
    )
    builder.setupOS2(
        sTypoAscender=UNITS, sTypoDescender=0, usWinAscent=UNITS, usWinDescent=0
    )
    builder.setupPost()
    builder.updateHead(created=0, modified=0)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    builder.save(OUT)
    print(f"wrote {OUT} ({OUT.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
