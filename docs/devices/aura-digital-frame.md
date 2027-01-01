# Aura Digital Frame

> **Status**: Identify-only (untested)
> **Protocol**: BLE for setup, cloud for photos
> **Manufacturer**: Aura Home
> **Manufacturer Status**: Active

## Overview

Photo frames that get their pictures from Aura's cloud. The Ink models, with electronic paper,
also take a picture straight over BLE.

Machine-readable spec: `device-specs/devices/aura-digital-frame.yaml`. Where this page and the
spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, with an Aura account |
| Method | Aura app over BLE |
| Confidence | medium |

1. Plug in the frame and open the app close to it.
2. Check that the frame and the phone show the same 4-digit code.
3. Choose your WiFi network.

**Factory reset**: not in our sources.

**Rebinding to a new network**: use the Aura app.

## Pairing

The user compares a 4-digit code. How it protects the connection is not known.

## Protocol

The app looks for a name that starts with `aura-`, in capitals or not.

It encrypts WiFi settings and commands with the RSA key in the frame's certificate, in blocks of
100 bytes, and writes the result as Base64. Probably there is no RSA padding.

We know 21 characteristics. The spec has them all. Some useful ones:

| Characteristic | Meaning |
|----------------|---------|
| `bd984507-f885-4645-befa-d89d032242e0` | Certificate with an RSA key |
| `bd984507-f885-4645-befa-d89d032242e1` | WiFi settings, encrypted JSON |
| `bd984507-f885-4645-befa-d89d032242e5` | Online or not |
| `bd984507-f885-4645-befa-d89d032242e7` | Serial number |
| `d118ae0c-262d-4e7a-9635-4b18c3901384` | Command, as an encrypted word |
| `7f6c19a8-68d2-4c8a-a1a6-a828fe6d08e1` | File transfer |

Don't try the words `reset` and `reconfigure`. They probably clear the frame.

## How sure are we?

**From Aura**: the 4-digit code, and that only the Ink models take photos over BLE.

**From the app's code only**: the name to look for, the characteristics, the
encryption steps and the command words.

**Not known**: the service, what the 4-digit code does, and how a photo is sent.

**Maybe**: the file transfer may be how the Ink models get their photos. We only saw it used in
the other direction.

## References

- [Issues with Bluetooth](https://help.auraframes.com/hc/en-us/articles/360049412494-Issues-with-Bluetooth)
- [Show Now](https://help.auraframes.com/hc/en-us/articles/360004046533-Instantly-Displaying-Photos-Via-Show-Now-Video)
