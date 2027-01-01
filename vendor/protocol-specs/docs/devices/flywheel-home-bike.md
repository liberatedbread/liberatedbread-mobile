# Flywheel Home Bike ("FLY Anywhere")

> **Status**: Research (untested — no hardware run by this project)
> **Protocol**: BLE (Nordic UART Service transport)
> **Manufacturer**: Flywheel Sports (home bike by ICG / Life Fitness)
> **Manufacturer Status**: Shutdown (the Flywheel service and app are gone)

## Overview

The Flywheel "FLY Anywhere" home bike is a rebadged Life Fitness / ICG IC
indoor bike whose subscription service shut down, orphaning the bikes. It
streams live power, cadence, speed and (optional) heart rate over BLE and
accepts a small set of power-calibration commands. The machine-readable spec is
[`flywheel-home-bike.yaml`](https://github.com/…/device-specs/devices/flywheel-home-bike.yaml).

## Hardware

| Property | Value |
|----------|-------|
| Aliases | Flywheel FLY Anywhere; rebadged Life Fitness / ICG IC bike |
| Radio | BLE |
| Category / hierarchy | `fitness` + indoor bike |
| Companion apps | Flywheel (defunct) |

## Protocol summary

- **Transport**: the Nordic UART Service (`6e400001-b5a3-f393-e0a9-e50e24dcca9e`).
  The bike notifies live data on the TX characteristic and accepts calibration
  writes on the RX characteristic.
- **Identity**: an advertised name containing `flywheel` (any case). The NUS
  service is shared by many products, so it is not used as an identity.
- **Live stream** (notification frames beginning `ff … 0c …`): power (`u16`
  big-endian, W), cadence, speed (0.1 km/h), brake level, and heart rate at
  fixed offsets. See the `payload_formats` and `protocol_details` in the YAML.
- **Framing check**: each frame ends in a one-byte XOR of the frame body
  excluding the `0xff` sync byte. This is transcribed and checked against a
  community test frame in `tests/test_flywheel_home_bike_spec.py`.
- **Calibration commands** (RX): read calibration, set min, set max, reset. The
  three that change calibration are marked `advanced` — they rewrite the bike's
  power curve.

## How sure are we?

- **Confirmed**: the XOR framing check (reproduced against the gymnasticon
  project's test frame, which is a test vector and not our own recording).
- **Reported**: the NUS transport, the live-stream field offsets, and the four
  calibration commands, read from the vendor app. The power and cadence offsets
  also match the gymnasticon client. Nothing was re-run on hardware here.
- **Fuzzy**: the exact scaling of brake level, and whether heart rate is present
  on all units.

## References

- gymnasticon (open-source bridge implementing this protocol)
- ptx2, "unbricking a connected exercise bike with a Raspberry Pi"
