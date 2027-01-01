# Sony Alpha and Cyber-shot cameras

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/LAN and BLE
> **Manufacturer**: Sony
> **Manufacturer Status**: Active

## Overview

Older Sony cameras can be driven over their own Wi-Fi with an interface that Sony
documented. Newer ones add Bluetooth, which the phone uses to wake the Wi-Fi and to send
its location.

Recent bodies no longer have the Wi-Fi interface. For those Sony has a separate desktop
SDK, which is not covered.

Machine-readable spec: `device-specs/devices/sony-alpha-camera.yaml`. Where this page
and the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Passphrase protection | unknown |
| Confidence | medium |

1. Start Smart Remote Control or Ctrl w/ Smartphone on the camera.
2. Join the Wi-Fi shown on the camera.
3. Send an SSDP search for urn:schemas-sony-com:service:ScalarWebAPI:1.
4. Take the address of the camera service from the description and POST JSON to it.
5. Call getAvailableApiList, and startRecMode if it is in the list.

**Resetting** (ILCE-7M3 guide): MENU, Setup, Setting Reset, Initialize.

## Wi-Fi

Every call is a POST with one JSON object, for example
`{"method":"actTakePicture","params":[],"id":1,"version":"1.0"}`.

| Method | Does |
|--------|------|
| `getAvailableApiList` | Lists what works now |
| `startRecMode` | Starts remote shooting |
| `actTakePicture` | Takes a picture |
| `startMovieRec`, `stopMovieRec` | Starts and stops a film |
| `actZoom` with `in` or `out`, `start` or `stop` | Zooms |
| `startLiveview` | Returns the address of the live stream |

## Bluetooth

Write `01` to characteristic `cc08` to switch the Wi-Fi on. Then read its name from
`cc06` and its password from `cc07`. The text starts at the fourth byte.

## How sure are we?

- **Well supported:** the Wi-Fi interface. Sony documented it in full.
- **From the app only:** everything about Bluetooth. Byte values are read from its code.
- **Less sure:** which camera has which. Ask the camera with getAvailableApiList.
- **Maybe:** the full form of the Bluetooth characteristic UUIDs. The app only compares their first eight digits; the rest here is the usual Bluetooth ending.
- Bluetooth shutter control (used by remotes) exists, but it is not in this research.

## References

- [sony_camera_remote_api](https://github.com/kota65535/sony_camera_remote_api): Client
  for the Wi-Fi interface.
- [alpharemote](https://github.com/Staacks/alpharemote): Bluetooth shutter remote for
  newer bodies. That part is not in this spec.
- [furble](https://github.com/gkoh/furble): Bluetooth remote for several camera makers.
