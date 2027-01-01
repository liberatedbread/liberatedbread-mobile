# Novatek WiFi Dashcams (VIOFO and others)

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (HTTP on port 80, RTSP, events on TCP 3333)
> **Manufacturer**: VIOFO and white-label brands
> **Manufacturer Status**: Active

## Overview

Many dashcams use a Novatek chip and its web interface. The camera makes its own WiFi network
and answers at `http://192.168.1.254/?custom=1&cmd=NUMBER`. There is no account and no login.
VIOFO is the best known brand.

Machine-readable spec: `device-specs/devices/novatek-dashcam.yaml`. Where this page and the
spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | Join the camera's own network |
| Network name | `VIOFO-...`; other brands differ |
| Confidence | medium |

1. Turn on WiFi on the camera. Its screen shows the name and password.
2. Join that network.
3. Send `cmd=3023` to take over, then `cmd=3012` to learn the model.

`cmd=3032&str=NAME:PASSWORD` puts the camera on your own network. VIOFO owners report that this
needs special firmware from VIOFO to stay on.

**Factory reset**: `cmd=3011`, or the camera's menu.

**Rebinding to a new network**: send `cmd=3032` again.

## Pairing

None. One client at a time; `cmd=3023` removes the other one. Change the WiFi password, as
the factory one is the same for everybody.

## Endpoints

| cmd | Meaning |
|-----|---------|
| `3012` | Firmware name, tells the model |
| `3016` | Heartbeat, every 5 seconds |
| `3014` | All settings |
| `2001&par=1`, `par=0` | Recording on, off |
| `2017` | Snapshot while recording |
| `2007&par=1`, `par=0` | Sound on, off |
| `3001&par=1`, `par=2` | Movie mode, playback mode |
| `2015&par=1`, then `2019` | Live view on, get its RTSP address |
| `3015` | List of files |
| `3005&str=`, `3006&str=` | Set date, time |
| `3029` | WiFi name and password |
| `4003&str=`, `4004` | **Delete** one file, all files |
| `3010&par=1` | **Format** the card |

Files download with a plain GET. Add `?custom=1&cmd=4001` for a thumbnail.

Answers are XML. `Status` 0 is good, and `-256` means this model does not know the command.

Numbers from 7000 up change with the model. Restart, for example, is 9095, 9423, 8230 or 8093.
Ask `3012` before you use one.

**Events**: connect to TCP port 3333 and read. Each message is XML with `Cmd` 3020 and an event
number: 1 and 2 recording started and stopped, 9 and 10 card in and out. The spec has the rest.

## How sure are we?

**Well supported**: three separately built apps and two open tools agree on the address, the
core numbers, the error codes, the files and events 1 to 10.

**Not checked**: this project used no camera and has no capture.

**Maybe**:

- The state of recording: two sources read it from different places. Use the events.
- VIOFO's privacy mode (9330 or 9467) erases the card when you turn it on. It is not settled
  whether the camera does that or the app.
- The numbers 3031 and 3002 may let the camera describe its own menu. VIOFO's apps don't use them.
- The meaning of an option number depends on the model. We list none.

## References

- [viofosync](https://github.com/RobXYZ/viofosync)
- [dashcam-transporter](https://github.com/steve192/dashcam-transporter)
