# Netatmo smoke alarm, CO alarm, door lock and camera

> **Status**: Identify only (untested)
> **Protocol**: BLE + WiFi (HomeKit)
> **Manufacturer**: Netatmo
> **Manufacturer Status**: Active

## Overview

Netatmo devices reach their app through the cloud. Locally, several of them are HomeKit accessories, and add Netatmo services of their own to the HomeKit ones. This spec is for recognising them and for naming those extra values. A HomeKit controller that holds the setup code is the way in.

In a Bluetooth scan, look for company number 341 (`0x0155`), which is Netatmo's own.

## Hardware

| Property | Value |
|----------|-------|
| Models | Smoke alarm, carbon monoxide alarm, door lock, cameras, Home Coach |
| Radio | Bluetooth LE or Wi-Fi with HomeKit, depending on the model |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | Netatmo app |
| Confidence | low |

**Factory reset**: Not found in our sources.

## Pairing

HomeKit pairing with the eight-digit setup code printed on the device. Only one owner at a time. The Home Coach also opens a classic Bluetooth serial channel for setup.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `00000004-4ddb-598f-a73f-006513f2db6b` | **Netatmo values** | |
| `00000000-4ddb-598f-a73f-006513f2db6b` | Hush mode | read |
| `00000001-4ddb-598f-a73f-006513f2db6b` | Test mode | read |
| `00000002-4ddb-598f-a73f-006513f2db6b` | Battery alarm state | read |
| `00000003-4ddb-598f-a73f-006513f2db6b` | Detection chamber status | read |
| `00000005-4ddb-598f-a73f-006513f2db6b` | Time of last smoke | read |
| `00000006-4ddb-598f-a73f-006513f2db6b` | Wi-Fi timestamps | read |
| `00000007-4ddb-598f-a73f-006513f2db6b` | Wi-Fi status | read |
| `00000008-4ddb-598f-a73f-006513f2db6b` | Setup messages | read |
| `0000000a-4ddb-598f-a73f-006513f2db6b` | Short serial number | read |
| `0000000c-4ddb-598f-a73f-006513f2db6b` | Current test mode | read |
| `00000012-4ddb-598f-a73f-006513f2db6b` | Carbon monoxide pre-alarm | read |
| `00000014-4ddb-598f-a73f-006513f2db6b` | Battery type | read |
| `00000019-4ddb-598f-a73f-006513f2db6b` | Carbon monoxide alarm | read |
| `0000001f-4ddb-598f-a73f-006513f2db6b` | Board number | read |
| `00000020-4ddb-598f-a73f-006513f2db6b` | Firmware version | read |
| `00000012-4ddb-598f-a73f-006513f2db6b` | **Smart key management** | |
| `0000000e-4ddb-598f-a73f-006513f2db6b` | Smart key number | read |
| `0000000f-4ddb-598f-a73f-006513f2db6b` | Start adding a smart key | read |
| `00000010-4ddb-598f-a73f-006513f2db6b` | Smart key result | read |
| `00000011-4ddb-598f-a73f-006513f2db6b` | Block a smart key | read |
| `00000016-4ddb-598f-a73f-006513f2db6b` | Smart key list | read |
| `00000017-4ddb-598f-a73f-006513f2db6b` | Dump the key list | read |
| `00000018-4ddb-598f-a73f-006513f2db6b` | Key list check value | read |
| `0000001c-4ddb-598f-a73f-006513f2db6b` | **Lock management** | |
| `00000015-4ddb-598f-a73f-006513f2db6b` | Secured indoor handle | read |
| `0000001a-4ddb-598f-a73f-006513f2db6b` | Bolt calibration target | read |
| `0000001b-4ddb-598f-a73f-006513f2db6b` | Bolt calibration state | read |
| `00000022-4ddb-598f-a73f-006513f2db6b` | Lock activation | read |
| `00000025-4ddb-598f-a73f-006513f2db6b` | Plugged in | read |
| `00000026-4ddb-598f-a73f-006513f2db6b` | Motor calibration | read |
| `00000027-4ddb-598f-a73f-006513f2db6b` | Motor calibration state | read |
| `00000028-4ddb-598f-a73f-006513f2db6b` | Motor calibration data | read |
| `00000029-4ddb-598f-a73f-006513f2db6b` | Mechanical fault | read |
| `ea22ea53-6227-55ea-ac24-73acf3eea0e8` | **Installation** | |
| `0000180e-c77f-11e2-8b8b-0800200c9a66` | **Setup protocol** | |
| `00002a19-c77f-11e2-8b8b-0800200c9a66` | Setup messages | write, notify |

The Netatmo values use the base `000000xx-4ddb-598f-a73f-006513f2db6b`. They sit next to the normal HomeKit services.

The full machine-readable spec is `device-specs/devices/netatmo-homekit-devices.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The UUIDs and what each is for.
- The company number in the advertisement.
- The service names `_netcom._tcp` and `_hap._tcp`.

**Maybes**:

- That all Wi-Fi devices announce `_netcom._tcp`.
- Read access for each value. The apps do not list it in one place.

**Not known**:

- The frame layout of the setup protocol.
- Which values can be written, and their number formats.
- Which devices announce _netcom._tcp after setup.

## References

- [pyatmo](https://github.com/jabesq-org/pyatmo)
- [Netatmo API documentation](https://dev.netatmo.com/apidocumentation)
