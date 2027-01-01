# eQ-3 Eqiva Bluetooth Radiator Thermostat

> **Status**: Spec Available (unverified) — active; huge EU install base
> **Protocol**: BLE
> **Manufacturer**: eQ-3 AG (Eqiva)
> **Manufacturer Status**: Active

## Overview

The Eqiva eQ-3 (CC-RT-BLE) Bluetooth radiator valve — a very common European smart TRV with no radio but BLE, so control is entirely local.

## Protocol Summary

Commands are read back and written on the vendor GATT characteristic, with status on a notify characteristic: `41 <°C×2>` set target, `40 00`/`40 40` auto/manual, `45 01` boost, `f0` factory reset. Raw targets are 9–60: 10–59 mean ordinary 5.0–29.5 °C targets, 9 is off and 60 is on (30.0 °C); 61 is unsupported. The status prefix uses zero-based offsets: response type 0, marker 1, mode 2, valve 3, marker 4 and target 5. Newer firmware (1.20+ per python-eq3bt) may need a one-time BLE pairing: hold the wheel until the display shows `PAIR`, then enter the 6-digit code it displays. Older firmware uses no code.

The valve advertises as `CC-RT-BLE` or `CC-RT-M-BLE` with service `3e135142-654f-9090-134a-a6ff5bb77046`. If it does not appear, check that Bluetooth is on: hold Mode/Menu for at least 3 seconds and choose `bLE`.

To factory-reset from the valve itself, hold Mode/Menu for at least 3 seconds, choose `rES`, press the wheel, and press it again when `COnF` shows. This erases all settings.

See `device-specs/devices/eqiva-eq3-ble-trv.yaml` for the full machine-readable spec.

## References

- <https://github.com/Heckie75/eQ-3-radiator-thermostat>
- <https://github.com/rytilahti/python-eq3bt>
