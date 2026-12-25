<!-- Copyright 2026 Pigs Can Fly Labs LLC
     SPDX-License-Identifier: Apache-2.0 -->

# Bundled radio data

What ships in the app so the radio suggestions work with no network at all.

## `state_bounds.json`

Coarse geographic extents for the 50 states, DC and Puerto Rico, and the 13
Canadian provinces and territories.

- **Source:** <https://www2.census.gov/geo/tiger/GENZ2023/shp/cb_2023_us_state_20m.zip>
  — the US Census Bureau's cartographic boundary file at 1:20,000,000. A work
  of the United States government, and therefore public domain.
- **Source, Canada:** <https://naciscdn.org/naturalearth/50m/cultural/ne_50m_admin_1_states_provinces.zip>
  — Natural Earth, 1:50,000,000, public domain. The `fips` of a province is
  RepeaterBook's own selector (`CA08`), from
  <https://www.repeaterbook.com/api/geography.json>.
- **Retrieved:** the file records its own date in `retrieved`.
- **Regenerate:** `python3 scripts/regen-radio-state-bounds.py`

Why it exists: neither the RepeaterBook nor the myGMRS API has a proximity
query. Both are state-scoped. So "repeaters within 40 km of here" becomes "ask
these two or three states, then filter by distance locally", and that first
step needs to know roughly where each state is.

Bounding boxes, not polygons, and deliberately generous ones. Being too
generous costs one HTTP request whose listings the distance filter then drops.
Being too tight loses the repeater across a state line — which is precisely
the repeater someone standing near that line wants.

`boxes` is a list per state because of Alaska: the Aleutians run east past 180
degrees, so a single box for Alaska spans nearly the whole planet and would
make it a candidate from Florida. States that cross the antimeridian are split
at it.

## `postal_codes.txt`

A point for each US ZIP code and Canadian postal code, so a search can start
from a typed code with no network and no location permission.

- **Source:** <https://download.geonames.org/export/zip/> — GeoNames postal
  codes, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), which asks
  for the credit shown under the entry field. Modified: rounded, thinned and
  corrected as below.
- **Source:** the US Census Bureau's 2023 ZCTA gazetteer, public domain. It
  replaces GeoNames points that fall outside their own ZIP.
- **Regenerate:** `python3 scripts/regen-radio-postal-codes.py`

`@WA` opens a state or province; the lines after it are `code lat lon`, to two
decimals (about 1 km, the precision the app keeps of any position).

Canada has 900,000 codes, so mostly the first three characters stand for the
rest. In areas too spread out for that, usually rural, every full code is
listed too, and the app asks for all six characters.
Military post offices and the far US territories are left out.
