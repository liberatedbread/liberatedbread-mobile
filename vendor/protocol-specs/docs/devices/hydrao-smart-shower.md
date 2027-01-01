# HYDRAO Smart Shower Head (First, Aloe)

> **Status**: Spec from public sources and app static analysis (untested by this project)
> **Protocol**: BLE GATT (connect and poll; no pairing)
> **Manufacturer**: Smart & Blue (HYDRAO), Grenoble, France
> **Manufacturer Status**: Shutdown (judicial liquidation since 2026-06-02)

## Overview

HYDRAO shower heads have no battery. A small turbine in the water path
powers the electronics, so the head only boots and advertises while water is
running. It lights an LED ring whose colour changes as the shower passes four
volume thresholds, and it measures the shower's volume, water temperature and
duration. The phone app read these values over Bluetooth and synced them to
the vendor cloud.

Smart & Blue went into receivership in July 2025, and the court converted
that to judicial liquidation on 2026-06-02. A separate app, Hydrao Eco, was
still being released on 2026-05-26, shortly before that order; its future
support is unknown. The head itself never needed an app or the cloud: every reading in this spec
comes from an unbonded GATT read.

The measurement layouts come from three community projects that worked against real
hardware: the `adizanni/hydrao` Home Assistant integration (tested on an
Aloe), the `kamaradclimber/hydrao-dump` capture dissector, and a Jeedom BLEA
module plus gatttool reads posted to the Jeedom forum. The GATT table, role
names, and the history, control and firmware-update layouts come from static
analysis of the vendor app 1.7.3 and have not been tried on hardware.
`tests/test_hydrao_smart_shower_spec.py` checks an independent decoder
against the spec's vectors.

## Hardware

| Property | Value |
|----------|-------|
| Models | First, Aloe; also Yucca and Cereus. The first-generation Origin may not use this protocol |
| Power | Turbine generator in the water path; no battery |
| Radio | BLE peripheral, advertising name `HYDRAO_SHOWER` |
| Category / hierarchy | `sensor` + `["measurement", "other"]` |
| Firmware strings seen | `20180413`, `20181118`, `20200403`, `20210427` (Aloe/Yucca) |
| Hardware version seen | 8 (Aloe) |
| Companion app | HYDRAO (`com.smartandblue.hydrao`); later, Hydrao Eco (`com.hydrao.offlineB2c`). Neither is needed |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct`: run water, scan, connect, poll |
| Advertised name | `HYDRAO_SHOWER` (match the prefix `HYDRAO`) |
| Passphrase protection | `not_applicable` |
| Confidence | Medium (public, hardware-tested clients; not run by us) |

The link exists only while water runs. Connect during the shower and read
every couple of seconds. When the water stops, the head loses power and the
connection drops. That is the normal end of a session, not an error. Keep the
last values you read, because they cannot be read once the head is off.

**Factory reset**: Unknown. The head has no buttons. The app's attribute
table has two reset-related write characteristics. It writes `ca1f` only to
restart the head for a firmware update, and never writes `ca25`. Whether
either clears anything is unknown, so leave them alone.

**Rebinding**: There is no bond or network binding. A new client connects the
next time water runs, and the old phone is not needed.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| Bonding | `none` |
| One central at a time | Unknown |
| Confidence | Medium |

Close the vendor app on any phone in range. Otherwise it will compete with
your client for the short time the head is powered.

## Protocol Summary

### BLE Services

The vendor reused the 16-bit UUID `0x180f`, which is normally the SIG Battery
Service, for its own data service. **It carries no battery level.** Values
are little-endian. Because `0x180f` is a SIG number that ordinary battery
devices advertise, the spec does not list it as an identification UUID; the
`HYDRAO` name prefix is the matcher.

| UUID | Name | Layout |
|------|------|--------|
| `0000ca1c-0000-1000-8000-00805f9b34fb` | Volumes | `u16` rolling total (last N showers) L, `u16` current shower L |
| `0000ca32-0000-1000-8000-00805f9b34fb` | Temperature | `u16` current, `u16` shower average; raw / 2 = °C |
| `0000ca26-0000-1000-8000-00805f9b34fb` | Shower time | `u16` ticks; raw / 50 = seconds |
| `0000ca1d-0000-1000-8000-00805f9b34fb` | LED thresholds (R/W) | 4 × `[litres u8][R][G][B]` = 16 bytes |
| `00002a26-0000-1000-8000-00805f9b34fb` | Firmware revision | ASCII date code, e.g. `20181118` |
| `0000ca24-0000-1000-8000-00805f9b34fb` | Hardware version | `u16` |
| `0000ca28-0000-1000-8000-00805f9b34fb` | Device ID | 12 bytes; three byte-reversed 4-byte groups, hex, hyphen-joined |
| `0000ca21-0000-1000-8000-00805f9b34fb` | History index range | `u16` oldest index, `u16` newest index |
| `0000ca22-0000-1000-8000-00805f9b34fb` | History request (W) | `u16` index of the shower to fetch |
| `0000ca23-0000-1000-8000-00805f9b34fb` | History record | `u16` index, `u16` volume L; more bytes may follow |
| `0000ca27-0000-1000-8000-00805f9b34fb` | Turbine voltage | Unknown |
| `0000ca30-0000-1000-8000-00805f9b34fb` | Calibration | `u16`, unit unknown. Do not write it |
| `0000ca20-0000-1000-8000-00805f9b34fb` | End shower (W) | One byte `01` |
| `0000ca1e-0000-1000-8000-00805f9b34fb` | OTA request | One byte `00`, followed by `00` to `ca1f` |
| `0000ca1f-0000-1000-8000-00805f9b34fb` | Restart after the OTA request (W) | One byte `00` |
| `0000ca25-0000-1000-8000-00805f9b34fb` | Reset (W) | Payload unknown |
| `8a97f7c0-8506-11e3-baa7-0800200c9a66` | OTA service | Update path only, not a CSR mechanism as this page once said; the head advertises as `OTAServiceMgr` while updating |

**The rolling total is not a lifetime meter.** It sums the last N showers,
where N is a setting made in the app, so it can go down. Do not feed it to
anything that expects a monotonically increasing total.

**Temperature scale.** The capture dissector splits the temperature handle
into two `u16` fields and divides each by 100, but its author only called
the first field likely temperature, did not know what the second one is, and
wondered whether the byte order is reversed; the / 100 is unverified. The Home
Assistant integration was tested on real hardware, reads the fields as
current reading then shower average, and uses raw / 2. The spec adopts
raw / 2.

**Handles.** Some community tools address attributes by ATT handle rather
than by UUID: `0x0012` volumes, `0x0020` thresholds, `0x001a` temperature,
`0x000e` firmware, `0x0032` hardware, `0x0010` device ID, `0x001e` flow. The
thresholds, hardware and device ID handles are paired with their UUIDs
because the app uses the same layouts by UUID. The temperature pairing is
still a hypothesis, and the flow handle has no known UUID.

### Commands

#### Set LED thresholds (`ca1d`)

Send all 16 bytes in one write request (with response). Read the current
value first and send back the entries you are not changing.

| Offset | Length | Description |
|--------|--------|-------------|
| 0, 4, 8, 12 | 1 | Threshold volume in litres |
| 1–3, 5–7, 9–11, 13–15 | 3 | Colour for that threshold, R G B |

Example read: `08 00 ff 00 10 00 00 ff 18 ff 00 ff 20 ff 00 00`. This
decodes as 8 L green, 16 L blue, 24 L magenta and 32 L red. To change the
first threshold to 10 L, write
`0a 00 ff 00 10 00 00 ff 18 ff 00 ff 20 ff 00 00`.

A community client wrote this layout at handle `0x0020`, and the vendor app
writes the same layout to `ca1d` by UUID. The command keeps its cautious
`hypothesis` grade because this project has not replayed it.

## Firmware update

Four firmware images (Intel HEX, Arm Cortex-M, linked at `0x08003000`) ship
inside the vendor app 1.7.3: `20160126`, `20160920`, `20170201` and
`20180413`. The app only ever sends the first. Which models each one fits is
not established, and the later versions seen on Aloe units are not included.
The YAML describes the block protocol as read from the app. Nobody has
replayed it, and closing the tap cuts power in the middle of an update.

## Not covered

- **History download** (`ca21`–`ca23`). The layouts above come from the app
  alone. No public client implements it, so the spec declares no command.
- **Water flow.** The dissector decodes a `u16` / 100 L/min at handle
  `0x001e`. Its UUID is not established, so the spec declares no entity for
  it.
- **Calibration, reset, end-of-shower and firmware-update writes.**
- **The HYDRAO Connect gateway and the vendor's cloud API.**

See `remaining_unknowns` in the YAML for the full list. One GATT enumeration
of a live unit would settle most of the handle-to-UUID questions.

## References

- [adizanni/hydrao (Home Assistant integration, ESPHome example)](https://github.com/adizanni/hydrao)
- [kamaradclimber/hydrao-dump (MQTT bridge, Wireshark dissector)](https://github.com/kamaradclimber/hydrao-dump)
- [Jeedom community: Plugin Blea - HYDRAO (French)](https://community.jeedom.com/t/plugin-blea-hydrao/11622)
- [HYDRAO Aloe quick start guide (ManualsLib)](https://www.manualslib.com/manual/2815052/Hydrao-Aloe.html)
- [Smart & Blue company record (societe.com, French)](https://www.societe.com/societe/smart-and-blue-814127148.html)
