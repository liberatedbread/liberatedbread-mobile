# Ray-Ban Meta Gen 2

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth LE L2CAP, and WiFi for video
> **Manufacturer**: Meta / EssilorLuxottica
> **Manufacturer Status**: Active

## Overview

Camera glasses with speakers and microphones. Community clients can read the battery and stream
live video and sound without the Meta AI app.

Machine-readable spec: `device-specs/devices/ray-ban-meta-gen2.yaml`. Where this page and the
spec disagree, the spec wins.

!!! warning
    The glasses accept one owner. A community client must log in to Meta once to become that
    owner, and the Meta AI app then loses the glasses. Meta's client tokens are needed and are
    not published here.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, with a Meta login once |
| Method | Meta AI app, or a community client as the owner |
| Found by | Company number `0x01AB` with product number 266 (`0a 01`). Service `fd5f` means any Meta device |
| Confidence | medium |

Once paired, the glasses no longer advertise openly. Connect to the known address.

**Factory reset**: the steps were not found.

## Pairing

To start pairing mode, fold both arms and hold the capture button for about 5 seconds. The light
inside the frame blinks blue. Or put the glasses in the case and hold the button on its back.

Pair over Bluetooth first. Then the session proves the owner key. One session at a time.

## Protocol Summary

1. Open the LE L2CAP channel, usually number `0x80`. Characteristic `05acbe9f-…` lists others.
2. Swap P-256 keys. Both sides work out one AES key and one HMAC key for each direction.
3. Prove the owner key on service 36.
4. Read the battery on service 28.
5. For video, ask the glasses to make a Wi-Fi network on service 10, join it, and open a second
   encrypted session over TCP.
6. Start the stream on service 51350. Video is HEVC and sound is AAC-LC.

The spec has the frame layout, key steps, message headers, field numbers and message types.

## How sure are we?

**Well supported**: the frames, keys and messages. Two clients use them and their authors report
success. One is partly a port of the other, so this is not two separate findings.

**Maybe**:

- Other frames and firmware versions may act differently.
- Giving the glasses back to Meta AI has not been tried by one client's author.

**Not known**: settings, firmware updates, stored photos and the reset steps.

## References

- [Visor](https://github.com/macedonga/visor)
- [Visor protocol notes](https://visor.macedonga.com/protocol/)
- [meta-g-link-direct](https://github.com/RandyNorthrup/meta-g-link-direct)
