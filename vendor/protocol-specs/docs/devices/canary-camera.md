# Canary Camera

> **Status**: Identify-only (untested)
> **Protocol**: BLE for setup, cloud for everything else
> **Manufacturer**: Canary Connect
> **Manufacturer Status**: Active

## Overview

Home cameras that work only with Canary's cloud. Canary says that they open no port on your
network, so there is no local video. We know the BLE setup protocol well, but its key comes from
the cloud too.

Machine-readable spec: `device-specs/devices/canary-camera.yaml`. Where this page and the spec
disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, with a Canary account |
| Method | Canary app over BLE. The oldest models use a yellow audio cable |
| Confidence | medium |

1. On the Pro, hold your hand on top until the light pulses blue.
2. Follow the app.

**Factory reset**: none, says Canary. Unplug the camera for 1 minute to restart it. On the Flex,
hold the power button for 12 seconds.

**Rebinding to a new network**: make the camera ready again and use the app.

Before you give a camera away, remove it from your account.

## Pairing

No system pairing. The app gets a key for the camera from the cloud.

## Protocol

Service `00005500-d102-11e1-9b23-00025b00a5a5`. Messages go through
`00005501-d102-11e1-9b23-00025b00a5a5` in both directions, in pieces of 20 bytes.

A frame is `cc`, sequence, type, length, payload, CRC-8. The messages are JSON, encrypted with
AES-CBC.

| ID | Direction | Meaning |
|----|-----------|---------|
| `1`, `2` | To, from | Hello |
| `10`, `11` | To, from | List of networks |
| `03`, `4` | To, from | Join a network, result |
| `05`, `6` | To, from | Token for the account, accepted |
| `14`, `15` | To, from | State, with battery and firmware |

## How sure are we?

**From Canary**: the lights, the buttons, and that no port is open.

**From the app only**: the BLE protocol. This project used no camera.

**Maybe**:

- How long to hold your hand on the Pro: one help page says 5 seconds, another 30.
- The Flex probably uses the older of two ways to start the encryption.
- The service number looks like an example from a chip maker. Another product could have it.

## References

- [How to reset your Canary device](https://help.canary.is/hc/en-us/articles/4404383589011)
- [Why can't I pair with Bluetooth](https://help.canary.is/hc/en-us/articles/222586027)
- [How do I connect through a firewall](https://help.canary.is/hc/en-us/articles/211590367)
