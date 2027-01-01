# AM43 / A-OK / Zemismart Blind Motor

> **Status**: Spec Available (unverified)
> **Protocol**: BLE
> **Manufacturer**: Guangdong A-OK Technology Development Co., Ltd. (Huizhou); rebadged as Zemismart AM43 and others
> **Manufacturer Status**: Unsupported — vendor app gone from Google Play and the US App Store (checked 2026-11-02), best-known Homebridge plugin archived 2025

## Overview

A battery or solar-charged tubular motor that drops into a roller blind. The
vendor app ("Blind Engine") talks straight to the motor over BLE, with no hub
or cloud, and so can any other client: one GATT characteristic carries short
XOR-checked frames that open, close, stop and position the blind and read back
battery, position and light level.

Some look-alike motors sold under the AM43 name run **Tuya** firmware instead
(service `0x1910`, set up with Smart Life). They speak a different protocol and
are not covered here.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No (travel limits are set once, at the motor or in the vendor app) |
| Method | `ble_direct` |
| Advertised | Service `0000fe50-0000-1000-8000-00805f9b34fb`; the name is owner-set |
| Passphrase protection | not_applicable |
| Confidence | medium (six open-source clients agree) |

**Travel limits** — the fully-up and fully-down stops — must be set before
positions mean anything; until then the motor reports position `0xff`. Set them
with the buttons, or over BLE with command `0x22`, as the vendor app does: enter
limit mode, jog with open / close / stop, save. Watch the blind while doing it.
Status bits say whether each limit is set. The BLE sequence comes from the
vendor app's code and has not been tried on hardware here.

**Factory reset**: hold **SET** on the motor head. The LED goes solid red after
about 3 s; keep holding until it flashes red (about 10 s in total), then
release. Limits and settings are cleared. From the A-OK manual; not replayed.
The vendor app's factory-default reset does it over BLE (`0x22`, data
`00 00 01`). Whether either clears a changed PIN is unknown.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `app_layer` (optional PIN frame; community clients report 8888 as the default) |
| Bonding | `none` |
| One central at a time | Yes — close the vendor app or stop the hub holding it |
| Confidence | medium |

## Protocol Summary

| UUID | Name | Description |
|------|------|-------------|
| `0000fe50-0000-1000-8000-00805f9b34fb` | Service | |
| `0000fe51-0000-1000-8000-00805f9b34fb` | Command / reply | Write requests; replies arrive as notifications |

**Request**: `00 ff 00 00 | 9a | cmd | len | data | chk`, where `chk` is the XOR
of every byte from `9a` on. **Reply**: `9a | cmd | len | data | chk`, XOR of all
bytes = 0. A reply can span notifications, so reassemble on `len` (total is
`len` + 4), never on `9a`. For acting commands, reply byte 3 is `5a` (accepted) or `a5`
(rejected).

| cmd | Meaning | Example frame |
|-----|---------|---------------|
| `0a` | Move: `dd` open, `ee` close, `cc` stop | `00ff00009a0a01cc5d` (stop) |
| `0d` | Set position, percent **closed** (0 = open) | `00ff00009a0d0132a4` (50 %) |
| `17` | PIN login, big-endian uint16 | `00ff00009a170222b815` (8888) |
| `18` | Change PIN (advanced) | `00ff00009a180204d256` (1234) |
| `22` | Limits: `00` enter, `20` save, `40` exit; `000001` = factory reset (advanced) | `00ff00009a2203000100ba` (enter upper) |
| `11` | Write all settings (advanced; flags differ from the `a7` reply) | `00ff00009a1106361e00000012b7` |
| `14` | Set clock: weekday (0 = Sunday), hour, minute, second | `00ff00009a140401071e0092` |
| `15` | Timers: four slots | `00ff00009a1507010001643e071ecb` |
| `16` | Summer / winter light-sensor program | `00ff00009a16080001113708001200b9` |
| `35` | Rename | `00ff00009a3505426c696e64e7` ("Blind") |
| `a7` | Status: flags, rpm, position, length, diameter; `a8` (timers) and `a9` (season programs) replies follow | `00ff00009aa701013d` |
| `a2` | Battery (% at reply byte 7) | `00ff00009aa2010138` |
| `aa` | Light level (raw step at reply byte 4; byte 3 = 1 when a sensor is fitted) | `00ff00009aaa010130` |
| `a1` | Pushed by the motor on a position change (position at byte 4) | no request |

`tests/test_am43_spec.py` checks every frame in the spec against the XOR rule
and against the literal frames in am43-ctrl.

See `device-specs/devices/am43-blind-motor.yaml` for the full machine-readable
spec.

## References

- [buxtronix/am43](https://github.com/buxtronix/am43)
- [ESPHome AM43 component](https://esphome.io/components/cover/am43/)
- [openHAB AM43 binding](https://www.openhab.org/addons/bindings/bluetooth.am43/)
- [binsentsu/am43-ctrl](https://github.com/binsentsu/am43-ctrl)
- [A-OK AM43 manual (multilingual)](https://www.manualslib.mx/manual/676327/A-Ok-Am43.html)
