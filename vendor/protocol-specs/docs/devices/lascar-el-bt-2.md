# Lascar EasyLog EL-BT-2

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic (serial port)
> **Manufacturer**: Lascar Electronics
> **Manufacturer Status**: This model is discontinued

## Overview

A temperature and humidity logger with a screen. It stores up to 500,000 pairs of
readings. A client can read the present values and the settings at any time. To get the
stored readings it has to stop the recording.

Machine-readable spec: `device-specs/devices/lascar-el-bt-2.yaml`. Where this page and the
spec disagree, the spec wins.

## Hardware

| Property | Value |
|----------|-------|
| Radio | Bluetooth Classic, Class 2 |
| Range | -20 to 60 °C, 0 to 100 %RH |
| Protection | IP55 |
| Power | Rechargeable battery |
| Class of device | `0x00eb70` or `0x00eb71` |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, pair once |
| Method | Bluetooth Classic pairing |
| Confidence | medium |

1. Press the button on the logger. In power-save mode it listens for two minutes.
2. Pair with it. The code is `1234` unless the owner changed it.
3. Open the serial port `00001101-0000-1000-8000-00805f9b34fb`.

**Factory reset**: hold the button for 10 seconds, until the screen shows CLR. The code is
`1234` again. Nobody has checked whether stored readings survive, so download them first.

**Rebinding to a new host**: pair it with the same code.

## Pairing

Required, with a four-digit code. iPhones can't open this kind of link.

## Protocol

Commands are ASCII, with no CR or LF after them. Each answer has a fixed length.

| Command | Effect | Answer |
|---------|--------|--------|
| `/GD` | Present temperature and humidity | 4 bytes |
| `/RC` | Settings and state | 85 bytes |
| `/EL` | **Stops the recording** | 85 bytes, then the download |
| `/BL` and 85 bytes | **Starts a new recording** | `0b` |
| `SP,` and four digits | Changes the code | None known |

A reading is two big-endian numbers. Temperature in °C is `(raw - 4000) / 100`. Humidity in
% is `raw / 100`. So `19 64 11 94` is 25.0 °C and 45.0 %.

### Downloading

1. Send `/EL` and read 85 bytes. They hold the number of readings and the interval.
2. Send `00 00` and a checksum. Up to 1000 readings come back.
3. Repeat, each time with the checksum of the block before.
4. After the last block, send its checksum. `01` means all is well.

The checksum is CRC-16/CCITT-FALSE. It covers a 4000-byte buffer, even when the last block
is shorter. The spec has the details.

!!! warning "Firmware commands"
    `/WH`, `/WF` and `/RS` replace the firmware. Do not send them.

## How sure are we?

**Well supported**, from Lascar's own app: the commands, the answer lengths, the layout of
the settings, the scaling, the checksum and the default code.

**Never tried**: all of it. We had no logger.

**Maybe**:

- The logger probably ignores the first checksum of a download. The app's own value can't be
  right at that point.
- A new recording probably overwrites the old one.
- We don't know which Bluetooth name the logger shows.

## References

- [EL-BT-2 datasheet (PDF)](https://www.itm.com/pdfs/cache/www.itm.com/el-bt-2/datasheet/el-bt-2-datasheet.pdf)
- [EasyLog BT software](https://lascarelectronics.com/software/easylog-software/easylog-bt/)
