# IAMMETER Wi-Fi Energy Meter

> **Status**: Spec Available (untested)
> **Protocol**: HTTP, MQTT and Modbus TCP
> **Manufacturer**: IAMMETER
> **Manufacturer Status**: Active

## Overview

Clamp meters for one phase (WEM3080) or three (WEM3080T, WEM3046T, WEM3050T), and the WPC3700 controller for water heaters. The maker documents every local interface. None needs the cloud.

## Reading it

`GET /api/monitorjson` gives rows of voltage, current, power, forward energy, reverse energy, frequency and power factor. One phase has `Data`, three phases have `Datas`.

- `GET /api/energyhistory` gives 48 hours of counters in half-hour steps.
- In MQTT mode the meter sends the same rows to `device/<serial>/realtime` on your broker.
- Modbus TCP on port 502, unit 1, function 0x03. Energy is counted in 1/800 kWh.

The vendor app finds meters with an SSDP search for `urn:lewei50.com:iot`.

## Setup

Join the open hotspot `iMeter_` and the serial number, open `http://11.11.11.1`, sign in with `admin` / `admin`, and choose the home Wi-Fi. Pick the *Stand-Alone* or *MQTT* run mode to keep data at home.

## Pairing

| Question | Answer |
|---|---|
| Is pairing required? | No |

## Careful with

- `/api/setpower` on a WPC3700 turns on a heater of up to 3.7 kW.
- The energy counters can be cleared for good, but only over RS-485. The frames are in the spec.

## How sure are we?

**Well supported** (the maker's own pages): readings, history, MQTT, Modbus, the heater controller.

`GET /api/restart?reset=true` resets the meter to factory settings.

**Maybe**: the restart and login paths come from the vendor app only. Import and export swap if the clamp faces the other way.

Nothing here was run on hardware by this project.

## References

- <https://www.iammeter.com/newsshow/blog-fw-features>
- <https://www.iammeter.com/newsshow/news-modbus-tcp-energy-meter>
- <https://www.iammeter.com/newsshow/api-wpc3700>
