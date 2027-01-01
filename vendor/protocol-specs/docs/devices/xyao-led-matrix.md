# XYAO LED Matrix

> **Status**: Research (not tested by this project)
> **Protocol**: BLE
> **Manufacturer**: Unconfirmed; likely GuangDong Xingyao Photoelectric Technology, which publishes the XYAO LED app
> **Manufacturer Status**: Active (the app is still offered)

## Overview

A 64×16 RGB LED panel controlled by the **XYAO LED** app (`com.smadom.xyaoled`). It shows
text, pictures and animations from a playlist that it loops.

**One part is unsolved.** Each connection starts with a handshake that holds a token nobody
knows how to work out. The panel ignores everything else until it accepts one. It does accept
an old handshake again, so you can record one from your own app and replay it.

## Hardware

| Property | Value |
|----------|-------|
| Display | 64×16 RGB; the only size on record |
| Radio | BLE |
| Bluetooth name | Starts with `XyaoLED` |
| FCC ID | None found |

## Initial setup and pairing

There is nothing to provision, no account and no pairing. The panel takes one connection at a
time, so close the phone app first.

1. Scan for the `XyaoLED` name and connect.
2. Subscribe to AE02.
3. Write your recorded handshake to AE01. A message starting `88 ff 00 05` means it worked.

**Connection password**: the owner can set an optional 4-digit password in the vendor app, and
setting it to `0000` clears it. The app will not connect with the wrong one. How it is sent is
not known, and replaying a handshake has not been checked on a panel with a password set.

**Factory reset**: switch the panel's power on and off 5 times, leaving it on for no more than
10 seconds each time. The vendor app gives this for a forgotten password; we have not tried it.
It restores factory settings and clears the password; what else it clears is not recorded.

**Rebinding**: disconnect the old client and connect the new one.

## Firmware updates

The vendor app can update the panel over Bluetooth with the JieLi update library, using the same
AE01 and AE02 characteristics as ordinary commands. The app warns that an interrupted update may
leave the panel unable to start. The update packets and image format are not recorded here.

## Protocol summary

| UUID | Role | Properties |
|------|------|------------|
| `0000ae00-0000-1000-8000-00805f9b34fb` | Control service | — |
| `0000ae01-0000-1000-8000-00805f9b34fb` | Commands | Write without response |
| `0000ae02-0000-1000-8000-00805f9b34fb` | Status | Notify |

AE00 is a stock service used by many unrelated products, so go by the name when scanning.

Every command is one frame. Numbers are little-endian:

```text
99 aa 00 2e ff 88 | total length u16 | type u16 | sequence u8 | parameters
```

| Type | Meaning | Parameters |
|------|---------|------------|
| `0x0000` | Handshake | Time and a 6-byte token |
| `0x0011` | Power | `01 01 01` on, `02 01 01` off |
| `0x0012` | Brightness | `01`, then 0–100 |
| `0x0005` | Clear the screen and playlist | `01 01 00 00 00 00` |
| `0x0204` | Prepare for an image | `ff 00` |
| `0x0207` | Image, or its first part | See the spec |
| `0x0209` | Rest of an animation | See the spec |

For example, power off is `99 aa 00 2e ff 88 0e 00 11 00 01 02 01 01`. Messages from the panel
end in a checksum, the sum of the bytes before it modulo 256; commands have none.

Pictures go up either as one-colour bitmaps or as a 64×16 GIF file. Each new picture joins the
playlist, so send the clear command first to replace what is there. The spec has both layouts
under `protocol_details.image_upload`.

## Open questions

- How the handshake token is worked out, and whether one panel's handshake works on another.
- How the connection password is sent, and whether it affects the handshake token.
- The firmware image format, where images come from and which versions exist.
- Other panel sizes, and whether the app's publisher also makes the panel.

## References

- [`samcgn/xyaoled-control`](https://github.com/samcgn/xyaoled-control): Python client and Home
  Assistant integration, and the source of the wire format here. It includes a tool that finds
  the handshake in a phone capture.
- [XYAO LED on Google Play](https://play.google.com/store/apps/details?id=com.smadom.xyaoled)
