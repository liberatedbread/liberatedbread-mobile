# MEATER / MEATER+ probe

> **Status**: Spec available, untested
> **Protocol**: BLE GATT
> **Manufacturer**: Apption Labs (active)

## Overview

A wireless meat probe. A local client can read the tip temperature, the air temperature and the battery without an account.

This page is for the original MEATER and MEATER+. For MEATER Pro and MEATER 2 Plus see [MEATER 2 Plus / Pro](meater-2-plus.md).

The machine-readable spec is [`meater-probe.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/meater-probe.yaml).

## Initial setup and pairing

| Property | Value |
|---|---|
| Setup required | No |
| Found by | Service `a75cc7fc-c956-488f-ac2a-2dbc08b63a04` |
| Pairing | None |
| Connections | One. Close the app and switch off the Block first |

**Factory reset**: not known.

## Safety

The maker's limits are 100 °C inside the food and 275 °C outside it. Check food with a
second thermometer.

## Protocol summary

| Characteristic | Use |
|---|---|
| `7edda774-045e-4bbf-909b-45d1991a2876` | Temperature, three low-byte-first 16-bit numbers |
| `2adb4877-68d8-4884-bd3c-d83853bf27b8` | Battery, times 10, capped at 100% |

Tip in °C is `(tip + 8) / 16`.

For the air temperature:

```text
extra   = max(0, (ambient - min(48, offset)) * 16 * 589 / 1487)
air °C  = (tip + extra + 8) / 16
```

Here `tip` is the raw number, not degrees. `13 01 30 00 30 00` gives 17.6875 °C for both.

Read every 20 seconds. Notifications alone are not reliable on these probes.

## How sure are we?

**Well supported**: tip, air temperature and battery. Three projects agree.

**Maybe**:

- Two extra bytes that some reads return.
- The log, cook set-up, charger and Block identifiers. Only their names are known, from the app.

## References

- [homeassistant-meater](https://github.com/Emkraan/homeassistant-meater)
- [meaterble](https://github.com/nathanfaber/meaterble)
- [MEATER safety sheet](https://traegergrills.a.bigcontent.io/v1/static/Owners-Manual-meater-Original)
