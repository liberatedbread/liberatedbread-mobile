# Cielo Breez / MRCOOL SmartHVAC Controller

> **Status**: Spec Available (untested)
> **Protocol**: BLE, lines of text (from app code only)
> **Manufacturer**: Cielo WiGle, also sold by MRCOOL

## Overview

Small thermostats and infrared controllers for ductless air conditioners. Older
ones use only Wi-Fi and the Cielo cloud. Newer ones also have Bluetooth.

The spec gives the command texts that the app builds. The layout of the state
answer is not known, so a client can send settings but cannot show the state.

## Initial Setup

Newer models take Wi-Fi details over Bluetooth: `MAC:?`, `SCAN`, the network
name as `SSID1:<name>`, then `PWD:<password>`. Older models make their own network at
`192.168.4.1` and use encrypted text on TCP port 9998.

## Bluetooth

| Models | Write | Answers |
|--------|-------|---------|
| Battery mini-stat | `ffe5` / `ffe9` | `ffe0` / `ffe4` |
| Newer Wi-Fi and Bluetooth models | `abf0` / `abf1` | `abf0` / `abf2` |

Names start with `Cielo_`, `SmartHVAC_` or `mrcool_`. The service numbers are
generic and do not identify the device.

Commands look like `TTM(SC1)` and end with CR LF. The spec lists them. A PIN is different: write
the PIN twice, as twelve plain digits, to `ffc1`.

## How sure are we?

Everything here comes from reading one version of the app. Nothing was captured
or tried.

**Fairly sure.** The service numbers and the command texts.

**Maybe.**

- The action command. Its mode and fan digits come from the app's own tables. It
  is not offered as a command, because nobody has tried it and it can start
  heating.
- The firmware (FOTA) image framing is in the spec but not offered as a
  command; a wrong image can ruin the module.
- PIN answer 2.
- Which models have Bluetooth. The MSTAT names a module without it.

## References

- [node-smartcielo](https://github.com/nicholasrobinson/node-smartcielo), cloud only

See `device-specs/devices/cielo-mrcool-smarthvac.yaml` for the full spec.
