# Intex PureSpa Wi-Fi Hot Tub

> **Status**: Spec Available (two open clients and the vendor app agree on the main parts; not run on our hardware)
> **Protocol**: Wi-Fi (TCP 8990, UDP 10549)
> **Manufacturer**: Intex
> **Manufacturer Status**: Active

## Overview

Wi-Fi PureSpa hot tubs from the time of the "Intex Link - Spa Management App" answer plain JSON on TCP port 8990, with no login and no cloud. Newer spas set up with the "INTEX Link" app are Tuya devices and do not use this protocol.

The machine-readable spec is [`device-specs/devices/intex-spa.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/intex-spa.yaml).

## How sure are we?

**Well supported.** The socket, the status reply and the toggles. Two open clients and the vendor app agree.

**From the vendor app only.** Finding the spa by UDP broadcast, and the green heater light bit.

**Maybe.**

- Sources disagree on the set-temperature frame. The spec uses the vendor app's and lists the other.
- Schedules, and a second frame family that starts with A5. Do not send these without a capture.

!!! warning "These commands heat water and start pumps"
    Keep the target at or below 40 °C (104 °F).

## Protocol Summary

| Item | Value |
|---|---|
| Control | TCP 8990, JSON, no login |
| Find it | UDP `spa_request` to port 10549, reply on 10500 |
| Checksum | 255 minus (sum of the earlier bytes modulo 255) |

| Action | `data` |
|---|---|
| Status | `8888060FEE0F01DA` |
| Power | `8888060F01400098` |
| Filter | `8888060F010004D4` |
| Heater | `8888060F010010C8` |
| Bubbles | `8888060F010400D4` |
| Jets | `8888060F011000C8` |
| Sanitizer | `8888060F010001D7` |
| Set 38 °C | `8888050F0C26A8` |

Example request: `{"data":"8888060FEE0F01DA","sid":"1","type":1}`

**Traps.** Every control flips a state; none of them sets one. The status has no unit flag: a target above 40 means °F. A water value of 180 or more is an error code.

## Initial Setup

Touch the Wi-Fi button on the panel for 5 seconds. The light flashes slowly. Send the Wi-Fi details with ESP-Touch within 2 minutes. No full factory reset is described.

## References

- [mathieu-mp/aio-intex-spa](https://github.com/mathieu-mp/aio-intex-spa)
- [mmeijerink87/homey-intex-spa](https://github.com/mmeijerink87/homey-intex-spa)
- [Owner's manual (PDF)](https://www.intexdevelopment.com/support/downloadmnl?filename=351PO_R0_2211_EN.pdf)
