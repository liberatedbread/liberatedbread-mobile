# Polaroid Instant Cameras (OneStep+, Now+, I-2, Flip)

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth LE
> **Manufacturer**: Polaroid
> **Manufacturer Status**: Active

## Overview

Instant film cameras with a phone app. The app can trigger the shutter, and the picture comes
out on film. The OneStep+ part of this spec is enough to write a remote shutter. For the other
models the message numbers are known but most data layouts are not.

Machine-readable spec: `device-specs/devices/polaroid-instant-cameras.yaml`. Where this page and the
spec disagree, the spec wins.

!!! warning
    The models use the same numbers for different things. `13` asks a OneStep+ for its counters
    and makes a Flip eject film. Check the model before sending anything.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Found by | Exact names `OneStep Plus`, `Now+`, `I-2` and `Flip`. The last two are weak signs alone |
| Confidence | medium |

Turn on the camera and its Bluetooth. The plus button flashes blue on the OneStep+ and Now+.
The Flip shows `A`. Solid blue means another phone is connected.

**Factory reset**: on the Now+ (Generation 2), open the film door and hold the on/off button for more than 8 seconds.
Other models were not checked.

## Pairing

The phone pairs with the camera, then the app sends its own pairing message. One phone at a time.

## Protocol Summary

### OneStep+

Service `6e400001-…`, write to `6e400002-…`, listen on `6e400003-…`. Each message is `01`, type,
data length, data. Replies start with `02`.

| Message | Use |
|---------|-----|
| `01 00 08 00 00 00 00 00 00 00 01` | Pair. Send first |
| `01 03 00` | Ask for the state |
| `01 05 03 <keep film> <flash> <trim>` | Take a picture |
| `01 07 05 …` and `01 08 00` | Open and close the shutter by hand |
| `01 09 07 …` | Manual aperture and time |
| `01 0b 00` | End a double exposure |
| `01 0d 01 00` | Ask for the counters |

The state reply gives battery, film door, film pack, photos left, lens, light level and flash.

### Now+ and Flip

The same shape, with other numbers. Both use 9 to take a picture and 13 to eject film.

### Newer camera service

Service `5dbcea55-…` uses a 6-byte header and CBOR data. It can read film and battery, take a
picture, run the self-timer, list stored pictures and print. Which model has it is not proven.

### Flip firmware

Service `80790001-…` writes firmware. The spec describes it and offers no command.

## How sure are we?

**Well supported by one source**: names, services, message numbers and the whole OneStep+ state
layout. They were followed in the vendor app's code. No camera was used.

**Maybe**:

- Exposure trim 4 is probably the middle step.
- The order of the OneStep+ counters.
- Which service carries the Now+ and Flip messages. The I-2 has its own message numbers on the UART-style service.

**Not known**: aperture codes, the exposure time unit and the picture format.

## References

- [Connecting a OneStep+](https://support.polaroid.com/hc/en-us/articles/360008696733-How-to-connect-your-OneStep-to-the-Polaroid-app)
- [Now+ manual](https://support.polaroid.com/hc/en-us/articles/4404970167570-User-manual-and-quick-start-guide-of-Polaroid-Now-Plus-camera)
- [I-2 manual](https://support.polaroid.com/hc/en-us/articles/12703552699410-Polaroid-I-2-Instant-Camera-Quick-Start-guide-and-User-Manual)
