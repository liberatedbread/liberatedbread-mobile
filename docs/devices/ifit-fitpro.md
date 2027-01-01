# iFit / FitPro 1 cardio equipment

> **Status**: Research (untested — no hardware run by this project)
> **Protocol**: BLE (FitPro 1)
> **Manufacturer**: iFIT (ICON Health & Fitness)
> **Manufacturer Status**: Active

## Overview

A family of ICON cardio machines — NordicTrack, ProForm, FreeMotion treadmills,
bikes, ellipticals and rowers — that speak the "FitPro" BLE protocol to the iFit
app. The machine-readable spec is
[`ifit-fitpro.yaml`](https://github.com/…/device-specs/devices/ifit-fitpro.yaml).
This covers FitPro 1 over Bluetooth; FitPro 2 is out of scope.

## Protocol summary

- **Service** `00001533-1412-efde-1523-785feabcd123`: write `…1534`, notify
  `…1535`.
- **Identity**: the advertised name begins `I_<type>` (`I_TL` treadmill, `I_EB`
  bike, `I_EL` elliptical, `I_RW` rower, etc.), with the FitPro service.
  Manufacturer data under company `0x01A5` carries the product code.
- **Messages**: `device | length | command | payload | sum-8`. Over Bluetooth
  each message gets a 4-byte prefix and is cut into 20-byte packets after an
  `FE 02` header packet.
- **Reading**: poll with `READ_WRITE_DATA` (`0x02`). A bitmask picks from about
  ninety numbered fields (speed, incline, resistance, cadence, power, distance,
  workout mode), and the reply packs the values in order. The console never sends
  data on its own.
- **Unlock**: writes are refused until `VERIFY_SECURITY` (`0x90`) succeeds. The
  phone derives a 32-byte token from the console's own serial record, model
  number and part number. The method is in the spec's `protocol_details.unlock`.

## Safety

Writing speed or workout mode can start a treadmill belt, and writing incline
moves the deck. The spec lists these fields but offers no write as a command. Have
a person at the machine with the safety key clipped on. Workout mode 8 means the
safety key is out: stop.

## How sure are we?

- **Checked by us**: the checksum, the packet format and the unlock token,
  against public community captures. The token we computed matched the one the
  console accepted in three captures (a bike, a rower and a treadmill).
- **Reported**: the services, name prefixes, command bytes and field list, from
  the iFit app.
- **Fuzzy / unknown**: the unit of the distance fields, a few fields the app does
  not name, and whether the console itself enforces the safety key.
- Nothing has been run on a machine by this project.

## References

- iFit app (`com.ifit.wolf`)
- qdomyos-zwift issue tracker (community captures)
