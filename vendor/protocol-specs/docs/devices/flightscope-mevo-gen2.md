# FlightScope Mevo Gen2

> **Status**: Spec Available (from an open-source client and app code; untested here)
> **Protocol**: Wi-Fi, binary frames over TCP 5100
> **Manufacturer**: FlightScope
> **Manufacturer Status**: Active

## Overview

A golf radar that measures each shot. It makes its own Wi-Fi network, named
`FS MG2-` and six digits. Shot data needs no internet and no account.

| Port | Use |
|---|---|
| TCP 5100 | Radar: settings, status, shots |
| TCP 1258 | Camera control: JSON, each message ended by a zero byte |
| HTTP 8080 | Camera video |

## Setup and Pairing

Turn the radar on and scan the QR code on it to join its Wi-Fi. Connect to its
fixed address, which is in the spec file. There is no login. No reset procedure
was found in the manual.

## Protocol

A frame is `F0`, then to, from, type, payload and checksum, then `F1`.

- Inside a frame, `F0` is sent as `FD 01`, `F1` as `FD 02`, `FD` as `FD 03` and `FA` as `FD 04`.
- The checksum is the 16-bit sum of the bytes **after** they are escaped.
- Numbers are high byte first.

`F0 40 10 AA 01 01 00 FC F1` asks the radar for its status.

Shots arrive only after a six-step start-up that ends with an arm command.
After each shot the client must confirm, wait and arm again. If it stops
halfway, the radar stops answering until you reconnect. Do not send the arm
command alone as a test. The spec lists both sequences.

| Type | Result |
|---|---|
| `D4` | Ball: speed, angles, carry, height, spin |
| `E8` | Early ball result |
| `ED` | Club: speed, path, attack angle, face angle |
| `EF` | Total spin and axis |

## How sure are we?

**Well supported:** the network name, address, frame, escaping and checksum. An
open-source client and the vendor's app agree.

**Maybe:**

- Shot layouts. One open-source client uses them. Most were worked out on the older Mevo+.
- The start-up and after-shot sequences. They come from that client only.
- Setting `0F`. Its use is not known.

**Not known:** where a Gen2 reports its battery and temperature. Do not use the
Mevo+ positions; they give wrong values.

**Where sources disagree:** one page of the notes says camera messages end with
a new line. The detailed page and the code use a zero byte.

## References

- [ironsight](https://github.com/divotmaker/ironsight)
- [FS Golf and firmware downloads](https://flightscope.com/pages/firmware-apps)
- [Spec file](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/flightscope-mevo-gen2.yaml)
