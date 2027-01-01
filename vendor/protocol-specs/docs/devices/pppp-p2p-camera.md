# PPPP P2P Cameras (LookCam, CamHi, X5, A9)

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (UDP, search on port 32108)
> **Manufacturer**: Various, no brand name
> **Manufacturer Status**: Active

## Overview

Cheap WiFi cameras that you add by an id printed on them. On your own network the phone talks
to the camera directly. They all use a carrier called PPPP. Inside it there are at least
three different sets of commands:

| Kind | App | Commands | State of this spec |
|------|-----|----------|--------------------|
| LookCam | LookCam | JSON | Usable, untested |
| CamHi, HiChip | CamHi | Binary, encrypted | Numbers only, key not known |
| X5, A9 | YsxLite | Binary, lightly scrambled | Usable, and there is an open client |

Machine-readable spec: `device-specs/devices/pppp-p2p-camera.yaml`. Where this page and the
spec disagree, the spec wins.

!!! warning
    These cameras are weak by design. Block them from the internet at your router, and do not
    publish the id.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, 2.4 GHz WiFi |
| Method | The camera's own network |
| Confidence | low |

For an X5 or A9:

1. Hold the MODE button for 5 seconds if the blue light is not already flashing slowly.
2. Join the camera's own network. Its name is the camera's id.
3. Run `pair` from [cam-reverse](https://github.com/DavidVentura/cam-reverse) with the name
   and password of your network.

**Factory reset**: no procedure is recorded.

**Rebinding to a new network**: send new WiFi settings, or go back to step 1.

## Pairing

None. The id and the camera's password are enough.

## Protocol

Each packet is `f1`, a type, a 2-byte length (high byte first), and the data.

1. Send `f1 30 00 00` to UDP port 32108, as a broadcast.
2. The camera answers `f1 41` with its id in 20 bytes.
3. Send `f1 42` with the same 20 bytes. The camera does the same.
4. Send `f1 e0 00 00` about twice a second. Answer `f1 e0` with `f1 e1`.
5. Data goes in `f1 d0`: `d1`, channel, a 2-byte number, then the content. Confirm with `f1 d1`.

**LookCam** puts JSON between `a0 af af af` and `f4 f3 f2 f1`. Send `LoginDev` with `pwd` on
channel 1, then `OpenVideo`. Video comes on channel 0.

**X5 and A9** log in with command `0x2010` and start the video with `0x1030`. The video is a
row of JPEG pictures.

The spec has the layouts, and lists the commands that erase, unlock or reset. `selfDestruct` is
a real LookCam command and nobody knows what it does. Do not send it.

## How sure are we?

**Well supported**: the carrier. Two vendor libraries and an open client agree.

**Not checked**: this project used no camera and has no capture of these.

**Maybe**:

- LookCam packets should be readable on the air. CS2 can also scramble them.
- The byte after `f1 d1 ..`: the vendors write `d1`, the open client `d2`.
- Answers from LookCam cameras may have one byte less before the JSON.
- CamHi's second search, on ports 12109 and 12222, is read from machine code.
- That a camera works with its servers blocked is reported for X5 and A9 only.

## References

- [cam-reverse](https://github.com/DavidVentura/cam-reverse)
- Wladimir Palant, "An overview of the PPPP protocol for IoT cameras", palant.info, 2025-11-05
