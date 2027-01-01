# REDARC RedVision TVMS

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth LE (carrying an RBUS / J1939-style CAN link)
> **Manufacturer**: REDARC Electronics
> **Manufacturer Status**: Active

## Overview

The RedVision Total Vehicle Management System centres on a DISP4300 display that bridges a
vehicle power bus ("RBUS", a J1939/NMEA-2000-style CAN) to a phone over BLE. It manages battery,
charger, solar, inverter and digital/analog I/O in RVs and caravans.

The display advertises over BLE **only while its Settings → Bluetooth screen is open**, and
serves one central at a time.

Machine-readable spec: `device-specs/devices/redarc-redvision.yaml`. Where this page and the
spec disagree, the spec wins.

!!! warning
    The output-switching, charge-mode and state-of-charge commands act on real loads and the
    battery management. They are marked `advanced` in the spec.

## Connecting

1. Open Settings → Bluetooth on the display (it now advertises as `REDARC DISP4300`).
2. Connect and subscribe to the data characteristic; this prompts pairing.
3. Enter the 6-digit passkey shown on the display (new per attempt).
4. Write Keep-Awake to `09022015-5160-4000-8001-524544415243` (resend every 60 s), then the 32 filters in
   the spec to `09022015-5160-4000-8002-524544415243`, 40 ms apart. The display starts streaming.

Match on the name prefix `REDARC DISP4300`. The vendor service
`09022015-5160-4000-8000-524544415243` (its trailing bytes spell "REDARC") is there after
connecting; whether it is also advertised is not recorded.

## Frame format

13 bytes: a 4-byte CAN id (`[pri/dp][PF][PS][source]`), then `0x08`, then an 8-byte little-endian
payload. `PGN = (dp<<16)|(PF<<8)|PS` when `PF ≥ 240`; otherwise `PS` is a destination and is
omitted. A field is `raw = (payload_u64 >> (byte*8+bit)) & mask`, and value `= (raw+offset)*scale`.

All the currents except the averaged load current are sent with 1,000,000 added:
`amps = (raw - 1000000) * 0.001`.

A parameter-set (control) frame is `2f 00 <dest> fa 08 <SPN_lo> <SPN_hi> 03 <index> <value LE32>`.
Example: switch digital channel 7 on at node `0x24` → `2f0024fa08cb00030701000000`.

## How sure are we?

**Reported (from the open MIT project `duarte-hub/redarc-rbus-esphome`, confirmed against the
vendor app's UUIDs)**: the frame format, field scaling, command vectors and the pairing flow. The
project's author verified the decode against their own unit.

**Fuzzy / maybe**:

- Whether the vendor service is in the advertisement.
- Dimmable / RGBW output control (unverified in the source).
- The fault-code table lives in the project's source and is not reproduced here.
- A value whose unit or scale is not listed is left raw on purpose.
