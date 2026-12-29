# Plum Lightpad (P1000)

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (HTTPS, UDP, TCP), set up over BLE
> **Manufacturer**: Plum (formerly Ube)
> **Manufacturer Status**: Shutdown

## Overview

A wall dimmer with a touch surface, a glow ring, a motion sensor and an energy meter.
Plum, its cloud and its app are gone, but a pad can be set up and controlled without them:
Bluetooth carries the Wi-Fi password, and HTTPS on the home network does the rest.

The facts come from
[haas-plum-lightpad](https://github.com/pickerin/haas-plum-lightpad) and an
[older library](https://github.com/heathbar/plum-lightpad-python). This project has not
tried them on a pad.

Machine-readable spec: `device-specs/devices/plum-lightpad.yaml`. Where this page and the
spec disagree, the spec wins.

!!! warning "Mains wiring"
    120 V, neutral required, at most 400 W incandescent or 150 W LED. Not for sockets or
    motors.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Advertised name | `Plum Lightpad`, for 2 minutes after a 3-second hold |
| Passphrase protection | plaintext |
| Confidence | medium (public source; not replayed) |

1. Hold a finger on the glass for about 3 seconds. The ring flashes dark blue.
2. Connect over Bluetooth and send `set_wifi` with a 2.4 GHz network.
3. Broadcast `PLUM` on UDP port 43770. The pad answers with its id and port.
4. Send `get_info`. If the answer is 401, the pad still has the token of an old account.

**Factory reset**: send `factory_reset` over Bluetooth. It erases everything, the token
included. Leave the power on for several minutes afterwards.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No, unless the pad belonged to a Plum account |
| Security mode | `app_layer`: SHA-256 of the house token in a header |

If you have old scripts, phone backups or Home Assistant logs, look for the token there
before you reset a pad.

## Protocol Summary

| Port | Use |
|------|-----|
| UDP 43770 | Discovery |
| HTTPS 8443 | `POST /v2/<method>` with JSON |
| TCP 2708 | Events: brightness, power, motion. No sign-in |

| Method | Does |
|--------|------|
| `getLightpadInfo` | Firmware, addresses and Wi-Fi name |
| `getLightpadMetrics` | Brightness (0 to 255) and power in watts |
| `setLightpadLevel` | Set the brightness |
| `setLightpadConfig` | Change settings, such as the glow ring |

Pads from a Plum account want the same requests by load: `setLogicalLoadLevel` and so on,
with the `llid`.

The certificate is self-signed. Older firmware speaks TLS 1.1 at most.

## Not solved yet

Linking two pads to one light, and rooms and scenes, were set up by the cloud.

## References

- [haas-plum-lightpad](https://github.com/pickerin/haas-plum-lightpad)
- [plum-lightpad-python](https://github.com/heathbar/plum-lightpad-python)
