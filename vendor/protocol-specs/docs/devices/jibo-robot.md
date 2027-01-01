# Jibo Social Robot

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (WebSocket)
> **Manufacturer**: Jibo Inc.
> **Manufacturer Status**: Shut down

## Overview

A table robot from 2017. The maker's cloud closed in 2019. Over the home network Jibo takes
JSON commands to talk, look around, show things and take photos.

Jibo's own port needs a certificate that only the closed cloud could make. A Jibo that the
community has put into developer mode has a second port that needs none.

Machine-readable spec: `device-specs/devices/jibo-robot.yaml`. Where this page and the spec
disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | A community server and developer mode |
| Confidence | low |

Jibo joined Wi-Fi by reading picture codes from the phone. The codes held a token from the
cloud, so the original app cannot make them any more. The
[Jibo guide](https://jibo.guide/) and [Phoenix](https://github.com/Paskooter/phoenix) show
what the community does instead.

**Factory reset**: do not reset a working Jibo. It would need a cloud to be set up again.

**Rebinding to a new network**: this also needs new picture codes.

## Pairing

None on the open port. Anyone on the network can use the camera and the microphones.

## Protocol

1. `POST http://<address>:8160/request` with a list of the commands you want to use.
2. Connect to `ws://<address>:8160`.
3. Send `StartSession`. Use the session id from the answer in every later message.
4. Send `GetConfig` every 9 seconds to keep the session.

| Command | Use |
|---------|-----|
| `Say` | Talk |
| `LookAt` | Turn to a direction (in radians) or a person |
| `SetConfig` | Volume from 0 to 1 |
| `Display` | Show the eye, text or a picture |
| `TakePhoto`, `Video` | Camera |
| `Listen` | Listen |
| `Subscribe` | Events for touch, motion, people and screen |
| `Cancel` | Stop a command |

The spec has the messages, events and answer codes.

## How sure are we?

**Well supported**: the messages are in Jibo's own app, and a community client uses the same
ones.

**Maybe**:

- Port 8160 and its opening request come from that community client only. They probably need
  developer mode.
- Listening probably needs a cloud. The robot has its own recogniser on port 8088.

We have not tried a robot.

## References

- [rom-control](https://github.com/Jibo-Revival-Group/rom-control)
- [Jibo guide](https://jibo.guide/)
- [Phoenix](https://github.com/Paskooter/phoenix)
