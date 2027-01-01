# SENEC.Home V2.1 / V3 Battery

> **Status**: Spec Available (untested)
> **Protocol**: HTTPS on the home network
> **Manufacturer**: SENEC
> **Manufacturer Status**: Active

## Overview

These home batteries can be read on the home network without the SENEC cloud. V4, P4 and E4 cannot.

| Interface | Login | Good for |
|---|---|---|
| `POST /lala.cgi`, port 443 (80 on old V2.1) | none | all readings, and writes |
| REST, port 4424, firmware 4.4.0 or later | token, approved once in the portal | battery and meter |

## Reading it

Send the fields you want with empty strings; the answer fills them in. Values are typed text:

- `fl_43810000` is a big-endian float: 258.0
- `u3_00000064` is unsigned: 100
- `i3_FFFFFFFF` is signed: -1
- `VARIABLE_NOT_FOUND` means no reading, not zero

Grid power is positive when buying. Battery power is positive when charging.

Ask only for the fields you need. Large requests load the unit, and one V3 cut its answer off near 12 kB.

## Token for port 4424

Register once, then approve the entry in the end customer portal. Until then the unit answers 511. Do not register again on a 401: every try leaves an entry in the portal.

## Pairing

| Question | Answer |
|---|---|
| Is pairing required? | No |

## Writing it

Forced charge, storage mode and restart come from `ha-senec-v3` and are marked advanced. Nobody knows what storage mode does; its author suspects that it turns solar production off. `/lala.cgi` has no login, so anyone on the network can send them.

## How sure are we?

**Well supported**: the request shape, value types, field meanings and signs of `/lala.cgi` (several clients agree), and the token steps (measured on one V3).

**Maybe**:

- Clients disagree on `i3_`: unsigned in Python, signed in ioBroker. Signed is used here.
- The sign of `gridPower` on port 4424.
- Port 4424 on a V2.1.

Nothing here was run on hardware by this project.

## References

- <https://github.com/marq24/ha-senec-v3>
- <https://github.com/nobl/ioBroker.senec>
- <https://github.com/mchwalisz/pysenec>
