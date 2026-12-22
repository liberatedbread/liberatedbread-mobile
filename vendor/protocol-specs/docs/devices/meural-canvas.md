# Netgear Meural Canvas I & II

> **Status**: Spec Available, untested against hardware
> **Protocol**: Wi-Fi — unauthenticated local HTTP/JSON on TCP 80
> **Manufacturer**: Netgear (Meural)
> **Manufacturer Status**: Abandoned — product line discontinued 2024

## Overview

The Meural Canvas (first generation, MC227) and Canvas II (MC315 / MC321 /
MC327) Wi-Fi digital art frames run an unauthenticated HTTP server on TCP 80
that Netgear documents as a browser "remote controller" at
`http://<canvas-ip>/remote/`. That surface drives everything an owner needs
locally — read the frame's state, sleep and wake it, set brightness, move
between artworks, switch gallery and push an image — with no account, no token
and no cloud round-trip.

Netgear ended the Meural line in 2024. The cloud service was still answering in
2026, but is a when-not-if shutdown risk; the local surface below is why a
frame outlives it. A micro-SD card organised into folders `meural1`–`meural4`
gives a fully offline content path.

The machine-readable contract is
[`meural-canvas.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/meural-canvas.yaml).
It comes from Netgear's own support articles and five independent open-source
clients; no frame was contacted for this spec and its tests use synthetic
replies, not device captures.

!!! warning "Unauthenticated on the LAN — keep port 80 off the internet"

    Anything that can reach TCP 80 on the frame has full control, including the
    Wi-Fi-provisioning endpoints and a clock endpoint that a public teardown
    reports passes its argument to a shell (an unauthenticated
    command-execution path). Keep the frame on a trusted LAN and never expose
    port 80 to the internet.

## Compatibility

| Model | Generation | Notes |
|---|---|---|
| MC227 | Canvas (first generation) | Reset button on the back near the ports |
| MC315 / MC321 / MC327 | Canvas II | Reset button on a long side behind a hinged panel; MC327 is the 27-inch size |

All speak the same `/remote/` surface. The exact model-to-generation table is
not fully confirmed; see the spec's `remaining_unknowns`.

## Response envelope

Every `/remote/` endpoint returns a JSON envelope and a client reads the inner
`response`:

```json
{"status": "pass", "response": { ... }}
```

`status` is `pass` or `fail`. Command endpoints are `GET` even when they change
state; only image upload and Wi-Fi provisioning are `POST`.

## Initial Setup

| Property | Value |
|---|---|
| Setup required | Yes, once to join Wi-Fi |
| Recommended route | Account-free SoftAP web page |
| Steady-state account or pairing | None |
| Confidence | Low — neither route replayed by this project |

Two routes put the frame on Wi-Fi:

- **Account-free (recommended).** After a factory reset the frame broadcasts
  its own network (`meural-<artist>-<nnn>`). Join it from a phone or laptop,
  open the frame's `/remote` page at its SoftAP gateway (the fixed address is
  in the spec's `setup` block), and pick the home 2.4 GHz network and
  passphrase there — no Meural app and no NETGEAR account. Community-reported;
  the passphrase is sent to the frame over plain HTTP.
- **Vendor QR.** Install the Meural app, sign in to a Meural/MyNETGEAR account,
  add the Canvas and scan the on-screen QR code; the app sends the Wi-Fi
  credentials. Needed only if the SoftAP route is unavailable, and for the art
  store and firmware updates.

Once the frame is on the LAN, local control needs nothing further.

## Factory Reset and Rebinding

Vendor-documented reset (Netgear KB000061371, covering MC227 / MC315 / MC321 /
MC327): **unplug the frame, press and hold the recessed reset button, plug the
power back in while still holding, and keep holding for about 20 seconds** until
the Meural logo appears, then release and let it reboot. The button is on the
back near the micro-USB and micro-SD ports on the first-generation Canvas, and
on a long side behind a hinged panel on Canvas II. A community report for a
2nd-generation unit describes a shorter ~10-second hold-while-powering-on
variant. This resets Wi-Fi and the owner binding; whether it wipes downloaded
artwork or the SD card is unverified.

To move the frame to a new network **without** a physical reset, use the
on-frame menu: wave down, **Wi-Fi → Clear all connections**, then re-run the
walkthrough (KB000061058). A client with LAN reach can also use the advanced
POST provisioning endpoints.

## Protocol Summary

### Discovery

The Canvas publishes no mDNS or SSDP service. Reach it by an owner-supplied
address or a DHCP reservation, or scan the LAN for a host whose DHCP hostname
matches `<artist>-<nnn>` on a Netgear OUI, and **confirm** it with
`GET /remote/identify/` — a Meural returns the `{"status":"pass","response":…}`
envelope with its serial in `response.product`. Do not claim a device on
hostname or OUI alone.

### Endpoints

| Method | Path | Purpose |
|---|---|---|
| GET | `/remote/identify/` | Identity probe; serial in `response.product` |
| GET | `/remote/control_check/system/` | System object: backlight, lux, orientation, Wi-Fi, free space |
| GET | `/remote/control_check/sleep/` | `response` boolean — asleep? |
| GET | `/remote/get_backlight/` | Backlight level 0–100 |
| GET | `/remote/get_galleries_json/` | Galleries `{id, name}` (ids 1–4 are SD-card folders) |
| GET | `/remote/get_gallery_status_json/` | `current_gallery`, `current_gallery_name`, `current_item` |
| GET | `/remote/get_frame_items_by_gallery_json/{id}` | Items in a gallery |
| GET | `/remote/control_command/resume` \| `/suspend` | Wake / sleep the display |
| GET | `/remote/control_command/set_backlight/{0-100}` | Set brightness |
| GET | `/remote/control_command/als_calibrate/off/` | Disable auto-brightness |
| GET | `/remote/control_command/set_key/{left\|right\|up\|down}` | Navigate (left/right = prev/next; up = info card) |
| GET | `/remote/control_command/set_orientation/{landscape\|portrait}` | Orientation lock |
| GET | `/remote/control_command/change_gallery/{id}` | Switch gallery (incl. SD folders 1–4) |
| GET | `/remote/control_command/change_item/{id}` | Jump to an artwork |
| POST | `/remote/postcard` | Push an image (multipart field `photo`) |
| GET | `/remote/control_command/rtc/{payload}/` | **Advanced** — set clock; reported shell-eval hazard |
| POST | `/remote/control_command_post/connect_to_new_wifi/` | **Advanced** — join a new network |
| POST | `/remote/control_command_post/delete_wifi_connection/` | **Advanced** — delete a saved network |

### Pushing an image (postcard)

`POST /remote/postcard` as `multipart/form-data` with a single part named
`photo` whose body is the raw image bytes. The part's `Content-Type` must be
`image/jpeg` or `image/png` — firmware rejects `image/jpg`, so send JPEG as
`image/jpeg`. The image shows immediately and is not uploaded to the cloud.

### Navigation and state

`set_key/left` and `set_key/right` move to the previous and next artwork; swap
them when the frame's gestureFlip setting is on. `set_key/up` toggles the
information card. The display's sleep state is read from
`control_check/sleep/` (`true` = asleep) and set with `suspend`/`resume`.
Backlight is 0–100; one community driver reports an off-by-one in older
firmware, so clamp client-side.

## Offline content (micro-SD)

Canvas II plays images and video from a micro-SD card in up to four folders
named `meural1`–`meural4`. These appear as galleries with id `1`–`4` and are
selected with the same `change_gallery` command, so a frame can run fully
air-gapped once images are on the card. The frame reports no per-item metadata
(title, artist, thumbnail) for SD-card content.

## References

- [Netgear: control the Canvas without the app (remote controller)](https://kb.netgear.com/000060746/Can-I-control-the-Canvas-without-a-mobile-app-or-gesture-control-and-if-so-how)
- [Netgear: factory reset the Meural Canvas](https://kb.netgear.com/000061371/How-do-I-reset-my-Meural-Canvas-back-to-factory-default-settings)
- [Netgear: set up the Meural Canvas (QR onboarding)](https://kb.netgear.com/000062234/How-do-I-set-up-my-Meural-Canvas)
- [GuySie/ha-meural](https://github.com/GuySie/ha-meural)
- [GuySie/local-meural (cloud-free)](https://github.com/GuySie/local-meural)
- [dsackr/ha-digital-frames — local Meural transport](https://github.com/dsackr/ha-digital-frames/blob/main/custom_components/digital_frames/meural.py)
