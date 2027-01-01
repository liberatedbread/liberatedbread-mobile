# eufy Security

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi, PPPP over UDP 32108
> **Manufacturer**: Anker Innovations (eufy)
> **Manufacturer Status**: Active

## Overview

Battery cameras, doorbells and HomeBase hubs. Most battery cameras talk to a HomeBase, which
talks to the home network.

**This page does not give local control.** It names the models, the local search and the
community project that does speak to them.

Machine-readable spec: `device-specs/devices/eufy-security.yaml`. Where this page and the
spec disagree, the spec wins.

## Hardware

| Model | Number |
|-------|--------|
| HomeBase 2 | T8010 |
| HomeBase 3 / S380 | T8030 |
| HomeBase S1 Pro | T9000 |
| eufyCam 2C, 2 Pro | T8113, T8140R |
| eufyCam 3 / S330, S3 Pro | T8160, T8162 (kit T8892) |
| eufyCam Solo, Solo Pro | T8130, T8131 |
| eufyCam C32, C33 | T8119 |
| Video Doorbell E340 | T8214 |
| Indoor Cam C120, E220, E210 | T8400X, T8410X / T8410C / T8441X, T8442X |

## Initial Setup

The eufy app and an account are needed. On a HomeBase 3 the SYNC / ALARM OFF button starts
pairing with a camera. No other way is known.

**Factory reset**: hold the button on a eufyCam Solo for 10 seconds. The HomeBase 3 has a reset
hole, but its hold time was not found.

## Protocol Summary

A community project, [eufy-security-client](https://github.com/bropat/eufy-security-client),
logs in to eufy's cloud and then talks to stations over UDP with the PPPP protocol.

- Search: broadcast `f1 30 00 02 00 00` to UDP 32108.
- Reply: `f1 41`, a length, then the id of the station.
- Cameras of other makers answer too, so compare the id with your eufy account.
- The keys for commands come from the cloud login.

See also the spec `pppp-p2p-camera`.

[Thingino](https://github.com/themactep/thingino-firmware/releases/tag/firmware-2026-12-13) publishes replacement firmware for
the C120, E220 and E210 indoor cameras. That gives a local video stream. It does not cover the
HomeBase or any battery camera.

## How sure are we?

**Well supported**: the models and radios, from guides and FCC filings.

**Maybe**: that the local UDP protocol works on every station. We rely on the community
project's own description.

**Not known**: which models answer the local search.

## References

- [HomeBase 3 guide](https://salesforce-knowledge-download.s3.us-west-2.amazonaws.com/000010581/en_US/000010581.pdf)
- [eufy-security-ws](https://github.com/bropat/eufy-security-ws)
- [eufy_security for Home Assistant](https://github.com/fuatakgun/eufy_security)
