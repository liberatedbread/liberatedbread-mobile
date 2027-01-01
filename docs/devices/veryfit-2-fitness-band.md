# Veryfit 2.0 Fitness Band (ID107 / ID111 class)

> **Status**: Research
> **Protocol**: BLE
> **Manufacturer**: Unknown ODM (sold under Makibes and other brands; companion app Veryfit 2.0, `com.veryfit.multi`)
> **Manufacturer Status**: Abandoned

## Overview

The ID107/ID111-class fitness bands (~2016, Nordic nRF51822, Si1142 heart-rate
sensor, Kionix kx022 accelerometer) are driven by the **Veryfit 2.0** app. This
spec was promoted from a mis-attribution appendix in
[m6-fitness-band.yaml](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/m6-fitness-band.yaml):
the protocol was derived from a clean-room decompile of Veryfit 2.0 V2.0.37
(`com.veryfit.multi`, APK sha256
`98fab69b465f77f84b44d7ea859678a115474999691e72b2c814716a8aa6d530`) and does
**not** apply to the Telink-based M6 band. It was corroborated on the wire by a
third-party BlueZ session against a real ID107 HR.

## Hardware

| Property | Value |
|----------|-------|
| Model Number | ID107 / ID107 HR / ID111 (family) |
| Chipset | Nordic nRF51822 |
| Radio | BLE 4.0 |
| Sensors | Si1142 optical HR, Kionix kx022 accelerometer |
| FCC ID | Not established |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Setup AP / advertised name | `ID107 HR`-style local name |
| Passphrase protection | not_applicable |
| Confidence | medium (public source + app analysis; not replayed here) |

No pairing or bonding exists anywhere in the protocol: scan for service
`00000af0`, connect, enable notifications on `00000af7`, send the bind frame,
and the band is bound. The band accepts one connection at a time, so "rebinding"
to a new client is just the new client connecting and binding — an explicit
unbind command also exists.

**Factory reset**: an over-the-air "one-key restore" exists (settings command
0x03, key 0x27), but its payload bytes and exact effect are not established —
treat as unknown and undocumented rather than guessed.

## Protocol Summary

All frames are **20 bytes, zero-padded**: byte 0 = command ID, byte 1 = key,
bytes 2–19 = key-specific payload.

### BLE Services

| UUID | Name | Description |
|------|------|-------------|
| `0x0AF0` | Veryfit 2.0 Command Service | Entire app protocol |
| `0x1530` | Nordic Legacy DFU | OTA via Nordic buttonless DFU (bootloader mode) |

Characteristics of `0x0AF0`: `0x0AF6` normal write, `0x0AF7` normal notify (also readable),
`0x0AF1` health write, `0x0AF2` health notify. Normal commands go to
`0x0AF6`/`0x0AF7`; health sync (command ID `0x08`) runs over
`0x0AF1`/`0x0AF2`.

Command IDs: firmware update `0x01`, get-info `0x02`, settings `0x03`,
bind/unbind `0x04`, notify `0x05`, app control `0x06`, BLE control `0x07`,
health data `0x08`, dump-stack `0x20`, log `0x21`, restart `0xF0`, factory
`0xAA`.

### Commands

#### Command: Bind (cmd `0x04`, key `0x01`)

**Request** (20 bytes, zero-padded):

| Offset | Length | Description |
|--------|--------|-------------|
| 0 | 1 | Command ID `0x04` |
| 1 | 1 | Key `0x01` (bind) |
| 2 | 1 | Platform marker `0x02` (Android) |
| 3 | 1 | Client Android API level (`Build.VERSION.SDK_INT`) |
| 4 | 2 | Magic `55 AA` |
| 6 | 14 | Zero padding |

**Response** (on `0x0AF7`): same cmd/key, byte 2 = `0x00` on success.

#### Command: Get real-time data (cmd `0x02`, key `0xA0`)

Request is `02 A0` followed by 18 zero bytes. The V2.0.37 app's parser
establishes this 20-byte response layout (all 32-bit fields little-endian):

| Offset | Field | Decode |
|--------|-------|--------|
| 2–5 | Steps | u32 count |
| 6–9 | Calorie counter | Raw; unit/scale unproven |
| 10–13 | Distance | u32 metres (app displays value × 0.001 km) |
| 14–17 | Active-time counter | Raw; unit/scale unproven |
| 18 | Heart rate | u8 |
| 19 | Padding | Zero |

Thus the public ID107 HR frame
`02 a0 23 00 00 00 01 00 00 00 19 00 00 00 92 00 00 00 00 00`
decodes to **35 steps, calorie counter 1, 25 m, active-time counter 146 and
heart rate 0**. Do not turn the raw counters into kcal, seconds or minutes
without further evidence.

#### Command: Get battery (cmd `0x02`, key `0x05`)

The response carries battery type at byte 2, raw u16le voltage at 3–4, status
at 5, **battery percent at byte 6**, current-use-time u32le counter at 7–10,
and total-use-time u32le counter at 11–14. Only byte 6 has a proven display
unit. Voltage scale, status values and time units remain unknown.

#### Command: Set time (cmd `0x03`, key `0x01`)

The app's builder emits an 8-byte payload: u16le year, then month, day, hour,
minute, second and weekday. Weekday is **Monday=0 through Sunday=6**. Pad the
10-byte command/key/payload sequence with ten zero bytes to the normal 20-byte
frame. This layout is app-backed and `reported`, not hardware-confirmed.

Other command/key tables are documented in the YAML. Health-record layouts,
notification text encoding and firmware-entry key/payload remain unknown;
a Ksix Compass capture shows the same `0x0AF0` service and command/key scheme in
an apparently newer, variable-length frame format. It corroborates the shared
set-time field order, battery bytes 0–6 (raw voltage probably in millivolts,
unproven) and the bind ack, but is not proof for ID107-class bands.

## Tools Used

- [x] apktool / smali static analysis of Veryfit 2.0 V2.0.37
- [x] Third-party BlueZ (bluetoothctl) on-wire GATT capture

## References

- [g7smy.co.uk — BLE on the Raspberry Pi (ID107 HR GATT capture)](https://www.g7smy.co.uk/2017/05/bluetooth-low-energy-ble-on-the-raspberry-pi/)
- [Veryfit 2.0 versions (uptodown)](https://veryfit-2-0.en.uptodown.com/android/versions)
- [4PDA ID107 thread](https://4pda.to/forum/index.php?showtopic=777752)
- [ID107 hardware notes](https://saturn.ffzg.hr/rot13/index.cgi?action=unplug)
- [M6 spec (mis-attribution history)](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/m6-fitness-band.yaml)

## Contributors

- Liberated Bread research (promoted from m6-fitness-band appendix, cross-checked 2026-08)

## Maybe also Timex iConnect Next

The app for the Timex iConnect Next watches holds the same Bluetooth service, `0af0`,
and the same characteristics. It probably uses a newer form of this protocol. Nobody has
compared the commands, so do not assume that they work on a Timex.
