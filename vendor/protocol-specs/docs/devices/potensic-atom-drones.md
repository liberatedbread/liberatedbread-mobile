# Potensic Atom and Dreamer drone cameras

> **Status**: Spec available (untested)
> **Protocol**: WiFi
> **Manufacturer**: Potensic
> **Manufacturer Status**: Active

## Overview

Camera and file access on the older Potensic drones with a Wi-Fi link, the Dreamer family. The app reaches the Atom drones only through a USB cable to the remote control, so these requests are not known to work on them. The app asks a small web server on the drone for state, files and settings. Flight control uses another link that is only described as a frame here. This spec does not fly the drone.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Join the drone Wi-Fi |
| Confidence | low |

**Factory reset**: Not found in our sources.

## Pairing

No login was seen in the camera requests.

## Protocol Summary

The full machine-readable spec is `device-specs/devices/potensic-atom-drones.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The request paths, the address and the ports, as written in the app.

**Maybes**:

- Whether the Atom models answer them on any link.
- The picture command. Newer cameras take `start`; the oldest ones take `trigger` instead.

**Not known**:

- The network name and its password.
- The form of the answers.
- The meaning of the flight messages.

## References

- [potdroneflightparser](https://github.com/koen-aerts/potdroneflightparser)
- [potensic-proxy](https://github.com/sk7n4k3d/potensic-proxy)
