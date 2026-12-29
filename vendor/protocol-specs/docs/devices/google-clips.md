# Google Clips Camera (GC-6013)

> **Status**: Spec Available (untested)
> **Protocol**: BLE, plus Wi-Fi for downloads
> **Manufacturer**: Google
> **Manufacturer Status**: Abandoned

## Overview

Google sold this small camera in 2018 and 2019 and later withdrew its only app. A
Linux client, [openclips](https://github.com/kengggg/openclips), now does what the app
did: pair, capture, list, download and delete. No account and no internet are needed.

The facts come from that client. This project has not tried them on a camera.

Machine-readable spec: `device-specs/devices/google-clips.yaml`. Where this page and
the spec disagree, the spec wins.

!!! warning "Three requests can hang the camera"
    Never send request types 22, 36 and 40, and never use a long or prepared
    Bluetooth write. Each has left a camera unreachable until a factory reset, and that
    reset erases the pairing.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, one pairing after a factory reset |
| Method | `ble_direct` |
| Advertised data | Company 224 (Google). Bit 0 of the first byte is 1 while the camera can be paired |
| Passphrase protection | not_applicable (the camera never joins your network) |
| Confidence | medium (its author does it; not replayed) |

**Factory reset**: with the camera on, press the pinhole on the bottom for 15 seconds.
The light turns amber. After release, the top and bottom white lights alternate, and
the camera can be paired for one to two minutes.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `app_layer`: a P-256 key exchange, then AES-EAX |
| Bonding | `none` (the key is kept by the client, not by Bluetooth) |
| Unpairing without a reset | Not possible |

A client that loses its key needs another factory reset.

## Protocol Summary

| Characteristic | Direction | Carries |
|----------------|-----------|---------|
| `00010001-0003-1000-8000-001a11000100` | Client to camera | Requests |
| `80010001-0003-1000-8000-001a11000100` | Camera to client | Answers and state changes |

Every message is a length followed by a protobuf message. Once a session is open, the
message is encrypted and each direction counts its own messages. The spec has the key
schedule and test vectors.

### Taking and fetching pictures

1. Press the shutter button to wake the camera, connect and open a session.
2. Send the set-up messages, including `clear_update_required` once.
3. Open the lens cover. The camera starts by itself; no command starts it.
4. Shut the cover, send `complete_session`, and list the moments.
5. Send `open_wifi`. The answer holds a network name, a passphrase and a web address.
6. Join that network and `POST /fetch_moment` for each picture, while `keep_alive`
   keeps going over Bluetooth.

## Known problems

- On Linux, writing through BlueZ's D-Bus interface hangs the camera. Use single ATT
  writes at MTU 512.
- macOS, iOS, Windows and Android clients have not been tried.

## References

- [openclips](https://github.com/kengggg/openclips), with protocol and hardware notes
