# GE Cync / C by GE Wi-Fi Devices (Local Server)

> **Status**: Identify-only (untested; needs a server of your own)
> **Protocol**: WiFi (TLS on TCP 23779, opened by the device)
> **Manufacturer**: GE Lighting, a Savant company
> **Manufacturer Status**: Active

## Overview

Bulbs, strips, plugs and wired switches with WiFi. They answer nothing on the home network.
Each one calls `cm.gelighting.com` and takes its orders over that connection. Answer that
name with a small server of your own, and you can control them at home with the original
firmware.

The facts come from two open servers, [baudneo/cync-lan](https://github.com/baudneo/cync-lan)
and [iburistu/cync-lan](https://github.com/iburistu/cync-lan). This project has not tried
them. For control over Bluetooth, see [GE Cync BLE mesh](ge-cync-ble-mesh.md).

Machine-readable spec: `device-specs/devices/ge-cync-xlink-wifi.yaml`. Where this page and
the spec disagree, the spec wins.

## Which devices

Works, according to cync-lan: Direct Connect bulbs, indoor and outdoor plugs, wired switches,
light strips, undercabinet lights and downlights. Devices with Bluetooth only work too, if
one WiFi device of the same home is connected.

Not covered: anything with a battery, cameras, the thermostat, products made with Tuya, and
Matter.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | Cync app, then a change to your DNS |
| Confidence | medium |

1. Add the device in the Cync app. This needs the account.
2. Export the device list with the open server's tool.
3. Start the server with TLS on TCP port 23779. A certificate you made yourself will do.
4. On your router, answer `cm.gelighting.com` with the server's address. Some devices use
   `cm-sec.gelighting.com` or `cm-ge.xlink.cn`.
5. Switch the device off and on.

**Factory reset**: it differs by product. On the full colour strip, hold the button for more
than 10 seconds.

**Rebinding to a new network**: in the Cync app.

!!! warning "Don't update the firmware"
    New firmware can end local control. Direct Connect White Smart Bulb 1.0.241 already
    refuses a private address for the server's name.

## Pairing

None. The device logs in to whoever answers the name, and doesn't check the certificate.

## Protocol

Every frame is a type, two zeros, a two-byte length and the data.

| From the device | Answer |
|-----------------|--------|
| `23` login | `28 00 00 00 02 00 00`, then an `a3` frame to take control |
| `c3` connect | `c8` and a fixed answer |
| `d3` ping, about every 20 seconds | `d8 00 00 00 00` |
| `43`, `83` state | `48`, `88` |

Commands are `73` frames. The spec has power, brightness, white temperature, colour and ten
effects, with two worked examples, and the state request.

On a double plug, the brightness byte is a set of bits: 1 for outlet 1 and 2 for outlet 2.

## How sure are we?

**Well supported**, from servers that run with real devices: the login, the answers, the
commands and the state.

**Thin**: one project worked out nearly all frames. Nobody has compared them with the vendor's
code.

**Maybe**:

- We don't know what the fixed answers mean.
- We don't know what happens when the end mark `7e` turns up inside a frame.
- Most of the `43` state record is not understood.
- Our two examples are computed, not recorded.

## References

- [baudneo/cync-lan](https://github.com/baudneo/cync-lan)
- [iburistu/cync-lan](https://github.com/iburistu/cync-lan)
- [Factory reset your device](https://cyncsupport.gelighting.com/factory-reset-your-device)
