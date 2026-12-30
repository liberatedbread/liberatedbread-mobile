# IKAWA Home Coffee Roaster

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: IKAWA
> **Manufacturer Status**: Unsupported (the app is promised only until 31 December 2026)

## Overview

A small air roaster that follows a temperature and fan curve sent from an app. The
roaster speaks Bluetooth LE with no account and no key, and open clients already read and
replace its profile and follow a roast.

The facts come from [libikawa](https://github.com/nkraetzschmar/libikawa) and
[FreeKAWA](https://github.com/tylergunderson/freekawa-web). This project has not tried
them on a roaster. The Pro model is not covered.

Machine-readable spec: `device-specs/devices/ikawa-home-roaster.yaml`. Where this page
and the spec disagree, the spec wins.

!!! warning "A profile controls a heater"
    Stay with the roaster. Send a profile only while the state is 0 (idle): one sent
    during a roast can take effect at once. Read it back before roasting.

## Before the app goes

Save the profiles you like while the app still works. Its share links contain the whole
profile, and the open clients can read them.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | Starts with `IKAWA` |
| Passphrase protection | not_applicable (no network) |
| Confidence | medium (public source; not replayed) |

Close the IKAWA app first, then connect and subscribe to the answers.

## Pairing

None.

## Protocol Summary

| Characteristic | Carries |
|----------------|---------|
| `851a4582-19c1-4e6c-ab37-e7a03766ba16` | Requests, 20 bytes per write |
| `948c5059-7f00-46d9-ac55-bf090ae066e3` | Answers, 20 bytes per notification |

Both carry frames: `7E`, an escaped protobuf message, an escaped checksum, `7E`. The
checksum is CRC-16/MCRF4XX, high byte first.

| Request | Number | Does |
|---------|--------|------|
| Status | 11 | State, temperatures, fan and heater |
| Error | 10 | The last fault |
| Read profile | 15 | The profile the roaster will use |
| Write profile | 16 | Replace it |

Times are in tenths of a second and temperatures in tenths of a degree Celsius.

**Starting a roast** has no known request. Press the button on the roaster.

## References

- [FreeKAWA web app](https://tylergunderson.github.io/freekawa-web/)
- [freekawa-node](https://github.com/tylergunderson/freekawa-node)
- [libikawa](https://github.com/nkraetzschmar/libikawa), with a protocol analysis
