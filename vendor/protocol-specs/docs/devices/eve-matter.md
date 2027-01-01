# Eve Matter accessories

> **Status**: Identify-only, untested against hardware
> **Protocol**: Matter (Thread or Wi-Fi per model), standard control
> **Manufacturer**: Eve Systems
> **Manufacturer Status**: Active

## Overview

Eve's Matter line spans a smart plug with metering, contact and motion sensors, a
weather/room sensor, a radiator thermostat and a water-leak sensor. They run on
Thread or Wi-Fi and are commissioned and controlled through the Matter standard,
so a home needs a Matter controller (and a Thread border router for the Thread
models). The contract is in
[`eve-matter.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/eve-matter.yaml).

This entry is **identify-only**: standard control (on/off, metering, sensor reads)
is plain Matter and is not re-documented. What it adds is Eve's
**manufacturer-specific cluster** and the record formats you need to read the
device's stored history.

## Recognise it

Eve's Matter vendor id is **0x130A**. On a commissioned device read Basic
Information (0x0028): `VendorID == 0x130A`, and check `ProductID` against the PID
table — but at least one PID (community lists cite 125 / 0x7D) is reported for more
than one product, so confirm the device type from the Descriptor rather than
trusting the PID alone.

## The Eve history cluster

The history/logging feature lives in the manufacturer cluster **0x130AFC01** (the
Matter successor to Eve's HomeKit `E863F…` characteristics). To read it:

- Eve timestamps count seconds from **2001-01-01 UTC** — add **978307200** to get
  a Unix timestamp.
- A **history-status** (metadata) record declares which fields are present, their
  order and scaling; the sample records follow that, not a fixed layout.
- A record whose type byte has the **high bit set (≥ 0x80)** is a special/metadata
  record (gap or config marker), not a normal sample — mask `0x80` to tell them
  apart.

## How sure are we?

- **Standard Matter:** commissioning, the control/telemetry clusters and
  Descriptor-driven endpoint discovery — from the CSA specification.
- **Eve-specific, community-RE'd:** the 0x130AFC01 cluster roles, the Eve epoch and
  the history record framing. Exact attribute ids and TLV schemas vary by model and
  firmware — confirm per device.
- **Fuzzy:** the definitive PID-to-model map (PID 125 ambiguity), per-model history
  columns, and the firmware-update path. The legacy HomeKit `E863F…` UUIDs are
  known only from community work and are not advertised by the app.

## References

- [Matter specifications (CSA)](https://csa-iot.org/developer-resource/specifications-download-request/)
