<!-- Copyright 2026 Pigs Can Fly Labs LLC
     SPDX-License-Identifier: Apache-2.0 -->

# Radio source fixtures

Synthetic responses in the shape the real services answer with. Written by
hand rather than captured, so no third party's directory data is vendored
here — the point of a fixture is the shape, and the shape is what these pin.

The shapes were confirmed against the live services on 2026-08-28, and
myGMRS again on 2026-12-21:

- **myGMRS** (`https://api.mygmrs.com/repeaters?state=XX`, anonymous):
  `{"success": true, "info": {"total": N}, "items": [...]}`. Each item carries
  numeric `Latitude`/`Longitude` (or null), `ID`, `Name`, `Location`, `State`,
  `Modified`, `Type`, `Owner`, `ORI`, `Travel`, `Status`, `Radius`, `HAAT`,
  `AllowRequests`.
  - **No `Frequency` field** since the 2026-12-21 check (it was a string in
    MHz on 2026-08-28). The channel survives only in the owner-typed name —
    "Paris 700", "Taylor725", "HASLET_462.575", "Carlos 725 - Ch 22" — and
    about a third of names carry none at all.
  - **Paged.** 25 items by default; `limit` raises that to at most 50 for
    anonymous callers (above it: `{"success": false, "message": "limit
    cannot exceed 50 for anonymous requests; authenticate for higher
    limits"}`), and `skip` walks the rest. `page`, `pageSize`, `offset` and
    `start` are ignored. `info.total` is the whole state's count.
  - There is **no tone field of any kind**, which is why every listing the
    client builds says the tone is unpublished.
- **RepeaterBook** (`https://www.repeaterbook.com/api/export.php?state_id=NN`):
  refuses without an `X-RB-App-Token` header. Confirmed error bodies:
  - no header, or a header it does not know →
    `{"ok": false, "error_code": "auth_missing", "message": "Authorization required."}`
  - a header whose value is not token-shaped →
    `auth_invalid` / `"Invalid token header format."`
  - a value with the user-token prefix but the wrong shape →
    `auth_invalid` / `"Invalid user app token format."`

  The **success** shape could not be confirmed — it needs a token, which is
  requested from a logged-in RepeaterBook account. `repeaterbook_ct.json` is
  therefore written from their published column names, and the client's parser
  is deliberately tolerant of which wrapper key the rows arrive under and of
  the spelling of each column. When someone runs this against a real token,
  check the fixture against what actually comes back.
