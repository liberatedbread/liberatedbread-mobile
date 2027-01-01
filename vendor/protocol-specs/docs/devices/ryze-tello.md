# Ryze Tello

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (UDP on port 8889, text and binary)
> **Manufacturer**: Ryze Tech (DJI)
> **Manufacturer Status**: No longer supported

## Overview

A small camera drone from 2018, with two relatives: the Tello EDU and the RoboMaster TT. It
makes its own WiFi network. Any program on that network can fly it, with no account.

Machine-readable spec: `device-specs/devices/ryze-tello.yaml`. Where this page and the spec
disagree, the spec wins.

!!! danger
    These commands start propellers. Take the propellers off while you test code. The
    `emergency` command stops the motors in the air, and the drone falls.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, each time you fly |
| Method | Join the drone's own network |
| Address | `192.168.10.1`, UDP port 8889 |
| Confidence | medium |

1. Press the power button once.
2. Join the network `TELLO-` and six characters. It has no password until you set one.
3. Send the text `command` to the drone. It answers `ok`.

A Tello EDU can also join your own network, with `ap NAME PASSWORD`.

**Factory reset**: with the drone on, hold the power button for 5 seconds. Fast yellow flashing
means the WiFi name and password are back to the defaults.

**Rebinding to a new network**: nothing to do for a Tello. An EDU takes a new `ap` command.

## Pairing

None. Anyone on the network has control, so set a password with `wifi NAME PASSWORD`.

## Protocol

### Text, the official way

| Command | Meaning |
|---------|---------|
| `command` | Start text mode |
| `takeoff`, `land`, `stop` | Take off, land, hover |
| `emergency` | Stop the motors at once |
| `up`, `down`, `left`, `right`, `forward`, `back` and 20 to 500 | Fly that many cm |
| `cw`, `ccw` and 1 to 360 | Turn that many degrees |
| `flip l`, `r`, `f` or `b` | Flip |
| `rc a b c d`, each -100 to 100 | Sticks: roll, pitch, throttle, yaw |
| `streamon`, `streamoff` | H.264 video to UDP port 11111 on your side |
| `battery?`, `speed?`, `time?`, `wifi?`, `sdk?`, `sn?` | Ask for a value |

The drone also sends its state as text to UDP port 8890 on your side. It lands by itself after
15 seconds without a command.

### Binary, what the phone app speaks

Send `conn_req:` and your video port (two bytes, low byte first) until video arrives. Each
frame is:

`cc`, length × 8 (2 bytes), CRC8, type, command (2), sequence (2), payload, CRC16 (2)

CRC8 starts at `0x77` and CRC16 at `0x3692`. A takeoff frame is
`cc 58 00 7c 68 54 00 e4 01 c2 16`. Stick frames go out every 20 ms.

The spec has about 40 commands, the flight data, the video header and the photo transfer. This
protocol has no emergency stop.

## How sure are we?

**Well supported**: the text commands are in Ryze's own guides. The binary framing is the same
in two app versions and two open drivers, and the takeoff frame checks out.

**Not checked**: this project flew no drone.

**Maybe**:

- New firmware may refuse to fly until the drone is activated online. We only know this from a
  message in the last app.
- The vendor app and the open drivers answer the drone's time request differently.
- TelloPy swaps two battery fields compared with the vendor app. We follow the app.
- Commands `0x0019`, `0x0031`, `0x0032`, `0x0080` and `0x1054` have guessed meanings.
- What happens when the binary stick frames stop is not known.

## References

- [Tello SDK 2.0 User Guide (PDF)](https://dl-cdn.ryzerobotics.com/downloads/Tello/Tello%20SDK%202.0%20User%20Guide.pdf)
- [RoboMaster TT SDK 3.0 User Guide (PDF)](https://dl.djicdn.com/downloads/RoboMaster+TT/Tello_SDK_3.0_User_Guide_en.pdf)
- [TelloPy](https://github.com/hanyazou/TelloPy)
- [gobot](https://github.com/hybridgroup/gobot)
