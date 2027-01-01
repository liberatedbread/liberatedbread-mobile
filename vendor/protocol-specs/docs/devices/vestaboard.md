# Vestaboard (Flagship and Note)

> **Status**: Spec Available, untested against hardware
> **Protocol**: Wi-Fi, HTTP with JSON on port 7000
> **Integration**: Local read and write with an API key
> **Manufacturer**: Vestaboard
> **Manufacturer Status**: Active

## Overview

Vestaboard documents a Local API for its flap displays. Once it is on, it works
without the vendor's cloud. The contract is in
[`vestaboard.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/vestaboard.yaml).

!!! warning "Turn on the Local API while you can"

    The key needs a token that Vestaboard emails to you after a review. We know
    no other way. Without a key, the board probably cannot be used if the
    service closes.

## Turn it on

1. Set the board up in the app and let it update.
2. Ask Vestaboard for Local API access and wait for the email.
3. Trade the token for a key:

```bash
curl -X POST -H "X-Vestaboard-Local-Api-Enablement-Token: TOKEN" \
  http://vestaboard.local:7000/local-api/enablement
```

Keep the `apiKey` from the reply. It is not the same thing as the token.

## Use it

Send the key in the header `X-Vestaboard-Local-Api-Key`.

| Goal | Request |
|---|---|
| Read the board | `GET /local-api/message` |
| Write the board | `POST /local-api/message` with a grid |
| Write with a transition | The same, with `characters`, `strategy`, `step_size`, `step_interval_ms` |

A grid is a list of rows. Flagship has 6 rows of 22 numbers. Note has 3 rows of
15. Use the board's IPv4 address if the host name does not work.

## Codes

| Codes | Meaning |
|---|---|
| 0 | Blank |
| 1 to 26 | A to Z |
| 27 to 35, then 36 | 1 to 9, then 0 |
| 37 to 60 | Punctuation, with gaps. See the spec |
| 62 | Degree sign on Flagship, heart on Note |
| 63 to 70 | Red, orange, yellow, green, blue, violet, white, black |

On a white board, 69 shows black and 70 shows white. Code 71 does not work locally.

## How sure are we?

- **Well supported:** paths, headers, grids, transitions and codes. They come from the vendor's pages. We did not run them on a board.
- **Sources disagree:** the vendor shows the read reply as a plain list. An open-source client expects `{"message": ...}`. Accept both.
- **Not known:** factory reset steps, and whether a key can be cancelled or read again.

## References

- [Local API introduction](https://docs.vestaboard.com/docs/local-api/introduction)
- [Local API endpoints](https://docs.vestaboard.com/docs/local-api/endpoints)
- [Character codes](https://docs.vestaboard.com/docs/charactercodes/)
- [vesta](https://github.com/jparise/vesta)
