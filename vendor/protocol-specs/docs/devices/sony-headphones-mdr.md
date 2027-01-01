# Sony 1000X headphones

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic serial (RFCOMM), private service
> **Manufacturer**: Sony
> **Manufacturer Status**: Active

## Overview

Sony's 1000X headphones and earbuds and the LinkBuds share one protocol. It has two sets of
commands. Older models offer the **V1** service, newer ones **V2**. The same number can mean
different things in each, so choose by the service.

The machine-readable spec is
[`sony-headphones-mdr.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/sony-headphones-mdr.yaml).

## Hardware

| Property | Value |
|----------|-------|
| V2 models | WF-1000XM4, WF-1000XM5 and newer |
| V1 models | WH-1000XM2 and others of that time |
| Captured models | WH-1000XM2, WF-1000XM4, WF-1000XM5 |
| LE adverts | `LE_` and the model name, with a random address |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `bt_classic_pairing` |
| Passphrase protection | `not_applicable` |
| Confidence | Medium |

Pair them as headphones. Find the V2 service by SDP, or the V1 service if there is no V2, and open it. Start with the protocol information command.

**Factory reset:**

- *WH-1000XM2*: Unplug and turn off. Hold power and NC/AMBIENT together for more than 7 seconds.
- *WH-1000XM4*: Unplug and turn off. Hold power and CUSTOM together for 7 seconds or more.
- *WH-1000XM5*: Turn off and unplug. Hold power and NC/AMB together for about 7 seconds.
- *WF-1000XM4*: Put both earbuds in the case with the lid open. Touch both sensors for about 10 seconds.
- *WF-1000XM5*: Hold the button on the back of the charging case for 15 seconds or more.

Deletes all pairings and resets settings such as volume. Updated firmware stays.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `just_works` |
| Bonding | `required` |
| Confidence | Medium |

## Protocol Summary

`3e`, type, sequence, 4 length bytes, payload, sum, `3c`. The sum is the low byte of all
bytes from the type to the end of the payload. Between the ends, `3c`, `3d` and `3e` are
sent as `3d 2c`, `3d 2d` and `3d 2e`.

Answer every frame with an acknowledgement, and wait for one before you send the next.

| Action | Frame |
|---|---|
| Protocol information | `3e 0c 00 00 00 00 02 00 00 0e 3c` |
| V2: read the battery | `3e 0c 01 00 00 00 02 22 09 3a 3c` |
| V1: noise cancelling on | `3e 0c 01 00 00 00 08 68 02 11 02 02 01 00 00 95 3c` |

## How sure are we?

- **Confirmed in public captures:** the frame, the sum and the commands marked
  `confirmed`. Over 4,000 frames from three models fit. They were owners' captures, not ours.
- **Fuzzy:** the commands marked `reported` come from the vendor app. Noise control has
  several forms. An open client uses one form for the WH-1000XM5 and a longer one for the
  XM6, but no capture shows either.
- **Not known:** if any model takes commands over Bluetooth LE.

The worked examples are checked by
[`test_sony_headphones_mdr_spec.py`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/tests/test_sony_headphones_mdr_spec.py).

## References

- [Gadgetbridge](https://codeberg.org/Freeyourgadget/Gadgetbridge). Open-source Android app. Supports 19 Sony models.
- [mos9527/SonyHeadphonesClient](https://github.com/mos9527/SonyHeadphonesClient). Active open-source client, V2 first.
- [Plutoberth/SonyHeadphonesClient](https://github.com/Plutoberth/SonyHeadphonesClient). Archived desktop client with protocol notes.
- [WH-1000XM2 help guide](https://helpguide.sony.net/mdr/wh1000xm2/v1/en/print.pdf). Sony WH-1000XM2: pairing and reset.
- [WH-1000XM4 help guide](https://helpguide.sony.net/mdr/wh1000xm4/v1/en/print.pdf). Sony WH-1000XM4: pairing and reset.
- [WH-1000XM5 help guide](https://helpguide.sony.net/mdr/wh1000xm5/v1/en/print.pdf). Sony WH-1000XM5: pairing and reset.
- [WF-1000XM4 help guide](https://helpguide.sony.net/mdr/wf1000xm4/v1/en/print.pdf). Sony WF-1000XM4: pairing and reset.
- [WF-1000XM5 help guide](https://helpguide.sony.net/mdr/2963/v1/en/print.pdf). Sony WF-1000XM5: pairing and reset.
