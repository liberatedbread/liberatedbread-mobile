# SkyBell Chime

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (UDP search, HTTP)
> **Manufacturer**: SkyBell Technologies
> **Manufacturer Status**: Active

## Overview

A plug-in chime for SkyBell doorbells. It can be found on your network, and it takes web
requests for its version and the colour of its light. Two fixed messages play its doorbell and
motion sounds.

Machine-readable spec: `device-specs/devices/skybell-chime.yaml`. Where this page and the spec
disagree, the spec wins. The doorbell has [its own page](skybell-doorbell.md).

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | SkyBell app, over the chime's own network |
| Confidence | low |

The network starts with `SkyBellChime_` or `Skybell_Chime_`. The app sends one request with your
WiFi settings. It is in the spec, and nobody has tried it from another program.

**Factory reset**: not in our sources.

**Rebinding to a new network**: not in our sources.

## Pairing

None.

## Protocol

### Search

1. Listen on TCP port 5001.
2. Send the fixed search message to the broadcast address, UDP port 5000.
3. The chime connects to you and sends its address, serial number, MAC and WiFi name.

Both messages are encrypted with a key that is the same everywhere. The spec has it.

### Play a sound

Send `test_doorbell` or `test_motion` from the spec, as they are, to the broadcast address, UDP port 5000.

### Requests

All are `GET` on port 80, with the user `admin` and the password `admin123`:

```text
/SecurityCloud/v5/device/notification?cmd=raise_event&device_name=Chime&serial_no=000000000
  &uid=88888888&event_type=EVENT&event_time=UNIXTIME
```

| Event | Meaning |
|-------|---------|
| `CHIME:INFO:VERSION:GET` | Version and serial number |
| `CHIME:LED:STANDBY:GET` | Colour of the light |
| `CHIME:LED:STANDBY:R:10:G:0:B:40` | Set the colour |

!!! warning
    Every chime has the same password. Keep it on a network for smart devices only.

## How sure are we?

**Checked by us**: the key. The app's three fixed messages decrypt with it.

**From the app only**: the search, the answer and the requests. This project used no chime.

**Maybe**:

- The setup request is pieced together from the app. A step may be missing.
- The two sound messages may be the other way round: the app's button and its message on the screen
  disagree.

## References

- [SkyBell devices and features](https://support.skybell.com/hc/en-us/articles/34172253721613-SkyBell-Device-and-Feature-Chart)
