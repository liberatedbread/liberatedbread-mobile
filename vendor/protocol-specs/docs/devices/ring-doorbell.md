# Ring Doorbell, Camera and Chime

> **Status**: Identify-only (untested)
> **Protocol**: BLE for setup, cloud for everything else
> **Manufacturer**: Ring (Amazon)
> **Manufacturer Status**: Active

## Overview

There is no known way to use a Ring device without Ring's cloud. This page helps you recognise
one during setup, and keeps what we know about the setup protocol.

Machine-readable spec: `device-specs/devices/ring-doorbell.yaml`. Where this page and the spec
disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, with a Ring account |
| Method | Ring app |
| Confidence | low |

The app gets a setup number and a secret from the cloud and gives both to the device with your
WiFi password. Without them no setup is known to work.

**Factory reset**: our guides do not describe one.

**Rebinding to a new network**: use the Ring app.

## Pairing

No system pairing that we know of. The app and the device agree on their own encryption.

## Discovery

During setup, a Ring device advertises one of these:

- `9760face-a234-4686-9e00-fcbbee3373f7`, the Chime and probably other simple models
- `9760face-a234-4686-9e00-fcbbee000002`, a second family

Some models use Amazon's `fe03` instead. That is on many Amazon products and proves nothing.

## Setup protocol

Characteristics are `9760face-a234-4686-9e20-d087333c2cNN`:

| NN | Meaning |
|----|---------|
| `01`, `02` | Handshake, to and from the device |
| `03` | List of networks |
| `04` | Join a network |
| `05` | Search for networks |
| `06`, `0f` | Country, region |
| `07` | Setup state |
| `0d` | MAC address |

Other models make a WiFi network and answer at `http://192.168.240.1/gainspan/`. The paths are
in the spec.

## How sure are we?

**From the app's code only**: all UUIDs and paths. This project used no device.

**Maybe**:

- Which model uses which way is not known.
- Characteristic `07` is known by its name only.
- "No local control" means that we found none in the app. Nobody has searched the network ports
  of a running doorbell for this project.

## References

- [ring-client-api](https://github.com/dgreif/ring), a cloud client
- [python-ring-doorbell](https://github.com/python-ring-doorbell/python-ring-doorbell), a cloud client
- [Home Assistant Ring integration](https://www.home-assistant.io/integrations/ring/)
