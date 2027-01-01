# Imou Cameras

> **Status**: Spec Available (untested)
> **Protocol**: WiFi, set up over Bluetooth LE
> **Manufacturer**: Imou (Dahua)
> **Manufacturer Status**: Active

## Overview

Home cameras from Dahua's consumer brand: Ranger, Cue, Bullet, Cruiser, Cell and the DB61
doorbell. Newer models take the Wi-Fi password over Bluetooth. After that the app works mostly
through Imou's cloud.

Imou smart locks use a different Bluetooth protocol and are not covered.

Machine-readable spec: `device-specs/devices/imou-camera.yaml`. Where this page and the
spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | The Imou Life app. Your own Bluetooth client may also work |
| Found by | Manufacturer field: `01` and the product code. Maybe also Bluetooth service `fdd0`. During set-up only |
| Passphrase protection | Encrypted, but the other end is not checked |
| Confidence | medium |

**Factory reset**: press and hold the reset button for 10 seconds. This comes from the manuals
of two models.

## Pairing

The safety code on the label is the first password for the local user `admin`.

## Protocol Summary

### Bluetooth set-up

Write to `fd01` and listen on `fd02`.

1. Swap secp256k1 public keys with message `00 01`. The key is the SHA-256 of the shared X value.
2. Ask for the product code, serial number and token with `00 10`.
3. Send the network name and password with `00 11`.
4. Ask for the state with `00 16` until it says 3, joined.

Messages after step 1 are encrypted with AES-256, turned into Base64 text and cut into pages.
Each page is `D0`, a page type, a length and up to 17 bytes. The spec has every field.

Someone nearby during set-up could sit between the phone and the camera and read the password.

### Local video

`rtsp://admin:<safety code>@<address>:554/cam/realmonitor?channel=1&subtype=0`

This is the usual Dahua address. See also [Amcrest and Dahua cameras](amcrest-dahua-camera.md).

## How sure are we?

**Well supported**: the Bluetooth messages. They were followed step by step in the vendor app.
Nobody here has sent them to a camera.

**Maybe**:

- Local video on port 554. The path is in the app but the port is the Dahua default.
- Port 37777 speaks the wider Dahua protocol.
- Set-up without an Imou account.

## References

- [Ranger 2 guide](https://static-website.imou.com/1f1762da-1de4-4e3b-9218-4b2c626dc1c8.pdf)
- [Cue 2 guide](https://static-website.imou.com/5c51bec7-e67f-420f-a6a5-e107d2478a10.pdf)
- [imou_life](https://github.com/user2684/imou_life) (cloud)
